import AppKit
import SwiftUI

struct NowPlaying: Equatable {
    var appName: String      // "Google Chrome", "Apple Müzik", "Spotify"…
    var bundleID: String?
    var title: String
    var artist: String
    var isPlaying: Bool
}

enum MediaCommand: Int {
    case playPause = 2, next = 4, previous = 5
}

/// Sistemdeki "Şimdi Çalıyor" bilgisini okur: Chrome, Safari, YouTube, Spotify, Apple Müzik…
/// MediaRemote'a doğrudan erişim macOS 15.4+ ile kısıtlandığı için küçük bir köprü
/// (MediaBridge.dylib) /usr/bin/perl içinde çalıştırılır ve JSON satırları okunur.
/// Köprü çalışmazsa Spotify/Apple Müzik için AppleScript'e geri döner.
@MainActor
final class MusicController: ObservableObject {
    @Published var now: NowPlaying?
    /// Albüm kapağı / video küçük resmi
    @Published var artwork: NSImage?
    /// Kapaktan çıkarılan vurgu rengi (ses dalgası bunu kullanır)
    @Published var tint: Color = .white

    private let queue = DispatchQueue(label: "centik.music")
    private var process: Process?
    private var buffer = Data()
    private var failures = 0
    private var fallbackTimer: Timer?

    private static var bridgeFiles: (dylib: String, script: String)? {
        guard let res = Bundle.main.resourceURL else { return nil }
        let d = res.appendingPathComponent("MediaBridge.dylib").path
        let s = res.appendingPathComponent("run.pl").path
        return FileManager.default.fileExists(atPath: d) ? (d, s) : nil
    }

    init() {
        if !startBridge() { startFallback() }
    }

    // MARK: Köprü

    @discardableResult
    private func startBridge() -> Bool {
        guard let files = Self.bridgeFiles else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [files.script, files.dylib, "centik_stream"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { self?.consume(data) }
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.bridgeDied() }
        }
        do { try p.run() } catch { return false }
        process = p
        return true
    }

    private func bridgeDied() {
        process = nil
        failures += 1
        if failures >= 3 { startFallback(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.startBridge() }
    }

    private func consume(_ data: Data) {
        failures = 0
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            if let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { apply(obj) }
        }
    }

    /// Ekran görüntüsü/video modu: köprüden gelen gerçek veriyi yok say
    var frozen = false

    private func apply(_ o: [String: Any]) {
        guard !frozen else { return }
        let title = (o["title"] as? String) ?? ""
        guard !title.isEmpty else {
            if now != nil { now = nil; setArtwork(nil) }
            return
        }
        let bundle = o["bundle"] as? String
        let rate = (o["rate"] as? NSNumber)?.doubleValue ?? 0
        let playing = (o["playing"] as? Bool) ?? (rate > 0)
        let new = NowPlaying(appName: Self.appName(bundle), bundleID: bundle, title: title,
                             artist: (o["artist"] as? String) ?? "", isPlaying: playing)
        if now != new { now = new }

        // Köprü kapağı yalnızca değiştiğinde gönderir
        if let b64 = o["artwork"] as? String, let d = Data(base64Encoded: b64) {
            setArtwork(NSImage(data: d))
        } else if o["noArtwork"] as? Bool == true, artwork != nil {
            setArtwork(nil)
        }
    }

    private static func appName(_ bundle: String?) -> String {
        switch bundle {
        case "com.apple.Music": return L("Apple Müzik", "Apple Music")
        case "com.spotify.client": return "Spotify"
        case "com.google.Chrome": return "Google Chrome"
        case "com.apple.Safari": return "Safari"
        case nil: return L("Medya", "Media")
        default:
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle!) {
                return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            }
            return bundle!
        }
    }

    func send(_ command: MediaCommand) {
        if process != nil, let files = Self.bridgeFiles {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            p.arguments = [files.script, files.dylib, "centik_send"]
            var env = ProcessInfo.processInfo.environment
            env["CENTIK_CMD"] = String(command.rawValue)
            p.environment = env
            try? p.run()
            // İyimser güncelleme: tuş anında tepki versin
            if command == .playPause, var n = now { n.isPlaying.toggle(); now = n }
        } else {
            sendFallback(command)
        }
    }

    // MARK: Yedek: AppleScript (Spotify / Apple Müzik)

    private func startFallback() {
        guard fallbackTimer == nil else { return }
        fallbackTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshFallback() }
        }
    }

    private static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private func refreshFallback() {
        let spotify = Self.isRunning("com.spotify.client")
        let music = Self.isRunning("com.apple.Music")
        guard spotify || music else { now = nil; return }
        queue.async { [weak self] in
            var results: [NowPlaying] = []
            if spotify, let r = Self.query(app: "Spotify", bundle: "com.spotify.client") { results.append(r) }
            if music, let r = Self.query(app: "Music", bundle: "com.apple.Music") { results.append(r) }
            let best = results.first(where: \.isPlaying) ?? results.first
            DispatchQueue.main.async { [weak self] in
                guard let self, self.now != best else { return }
                self.now = best
            }
        }
    }

    nonisolated private static func query(app: String, bundle: String) -> NowPlaying? {
        let src = """
        tell application "\(app)"
            if player state is stopped then return ""
            return (player state as string) & "||" & (name of current track) & "||" & (artist of current track)
        end tell
        """
        var err: NSDictionary?
        guard let out = NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue, err == nil else { return nil }
        let parts = out.components(separatedBy: "||")
        guard parts.count >= 3 else { return nil }
        return NowPlaying(appName: app == "Music" ? L("Apple Müzik", "Apple Music") : app, bundleID: bundle,
                          title: parts[1], artist: parts[2], isPlaying: parts[0] == "playing")
    }

    private func sendFallback(_ command: MediaCommand) {
        guard let bundle = now?.bundleID else { return }
        let app = bundle == "com.spotify.client" ? "Spotify" : "Music"
        let cmd = ["playpause", "next track", "previous track"][[MediaCommand.playPause, .next, .previous].firstIndex(of: command)!]
        queue.async {
            var err: NSDictionary?
            _ = NSAppleScript(source: "tell application \"\(app)\" to \(cmd)")?.executeAndReturnError(&err)
        }
    }

    // MARK: Kapak rengi

    func setArtwork(_ image: NSImage?) {
        withAnimation(.easeInOut(duration: 0.4)) {
            artwork = image
            tint = image.map(Self.accentColor(of:)) ?? .white
        }
    }

    /// Kapağın baskın canlı rengini bulur; siyah zemin üzerinde parlasın diye açar.
    nonisolated static func accentColor(of image: NSImage) -> Color {
        let n = 16
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let _ = Optional(ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))),
              let px = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return .white }

        var r = 0.0, g = 0.0, b = 0.0, total = 0.0
        for i in 0..<(n * n) {
            let pr = Double(px[i * 4]) / 255, pg = Double(px[i * 4 + 1]) / 255, pb = Double(px[i * 4 + 2]) / 255
            let mx = max(pr, pg, pb), mn = min(pr, pg, pb)
            let sat = mx == 0 ? 0 : (mx - mn) / mx
            let w = sat * sat * mx + 0.01 // canlı ve parlak pikseller ağır basar
            r += pr * w; g += pg * w; b += pb * w; total += w
        }
        let c = NSColor(srgbRed: r / total, green: g / total, blue: b / total, alpha: 1)
        var h: CGFloat = 0, sa: CGFloat = 0, br: CGFloat = 0
        c.getHue(&h, saturation: &sa, brightness: &br, alpha: nil)
        if sa < 0.18 { return Color(white: 0.92) } // renksiz kapak → yumuşak beyaz
        return Color(hue: h, saturation: min(sa * 1.1, 0.75), brightness: max(br, 0.92))
    }

}

struct MusicWidget: View {
    @ObservedObject var music: MusicController

    var body: some View {
        if let now = music.now {
            HStack(spacing: 14) {
                ArtworkView(music: music, size: 84, corner: 10)
                VStack(alignment: .leading, spacing: 3) {
                    Text(now.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(now.artist).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    Text(now.appName)
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.35))
                }
                Spacer()
                HStack(spacing: 18) {
                    control("backward.fill") { music.send(.previous) }
                    control(now.isPlaying ? "pause.fill" : "play.fill", size: 26) { music.send(.playPause) }
                    control("forward.fill") { music.send(.next) }
                }
                .padding(.trailing, 6)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "music.note.list").font(.system(size: 26)).foregroundStyle(.white.opacity(0.4))
                Text(L("Şu an bir şey çalmıyor", "Nothing is playing")).font(.system(size: 13, weight: .medium))
                Text(L("Spotify, Apple Müzik, Chrome veya Safari'de bir şey oynat", "Play something in Spotify, Apple Music, Chrome or Safari"))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private func control(_ icon: String, size: CGFloat = 18, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size)).frame(width: 34, height: 34).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Albüm kapağı; yoksa degrade yer tutucu.
struct ArtworkView: View {
    @ObservedObject var music: MusicController
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        Group {
            if let img = music.artwork {
                Image(nsImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [.pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}
