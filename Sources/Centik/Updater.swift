import AppKit
import SwiftUI

/// Uygulama içi güncelleme: GitHub'daki son sürüme bakar, tek tıkla indirir, doğrular, değiştirir ve yeniden açar.
/// İndirme uygulamanın içinden yapıldığı için macOS karantina işareti koymaz; güncellemelerde "Yine de Aç" çıkmaz.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    static let repo = "mahmutceelik/centik"

    struct Release: Equatable {
        let version: String
        let notes: String
        let dmg: URL
        let page: URL
    }

    enum State: Equatable { case idle, checking, downloading, installing, failed(String) }

    @Published private(set) var available: Release?
    @Published private(set) var state: State = .idle
    @Published private(set) var lastCheck: Date?
    @Published var autoCheck: Bool { didSet { UserDefaults.standard.set(autoCheck, forKey: "update.auto") } }

    private var timer: Timer?

    var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    private init() {
        autoCheck = UserDefaults.standard.object(forKey: "update.auto") as? Bool ?? true
    }

    /// Açılıştan kısa süre sonra ve 6 saatte bir kontrol
    func startSchedule() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.autoCheck else { return }
            Task { await self.check() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.autoCheck else { return }
                Task { await self.check() }
            }
        }
    }

    /// "1.2.10" > "1.2.9"
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }, pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    @discardableResult
    func check() async -> Release? {
        guard state != .downloading, state != .installing else { return available }
        state = .checking
        defer { if state == .checking { state = .idle } }
        // Test için: CENTIK_UPDATE_FEED aynı biçimde bir JSON'a işaret edebilir
        let feed = ProcessInfo.processInfo.environment["CENTIK_UPDATE_FEED"]
            ?? "https://api.github.com/repos/\(Self.repo)/releases/latest"
        var req = URLRequest(url: URL(string: feed)!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Centik-Updater", forHTTPHeaderField: "User-Agent")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = j["tag_name"] as? String else {
            state = .failed("Güncelleme bilgisi alınamadı"); return nil
        }
        lastCheck = Date()
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let assets = j["assets"] as? [[String: Any]] ?? []
        let dmgURL = assets.first { ($0["name"] as? String) == "Centik.dmg" }?["browser_download_url"] as? String
            ?? assets.first { (($0["name"] as? String) ?? "").hasSuffix(".dmg") }?["browser_download_url"] as? String
        guard Self.isNewer(version, than: current), let dmgURL, let dmg = URL(string: dmgURL) else {
            available = nil; return nil
        }
        let notes = (j["body"] as? String ?? "")
            .replacingOccurrences(of: "**", with: "")
            .components(separatedBy: "\n").filter { !$0.hasPrefix("🌐") && !$0.isEmpty }
            .prefix(10).joined(separator: "\n")
        let r = Release(version: version, notes: notes, dmg: dmg,
                        page: URL(string: j["html_url"] as? String ?? "https://github.com/\(Self.repo)/releases")!)
        available = r
        return r
    }

    /// Kullanıcıya sor, onay verirse kur
    func promptAndInstall() {
        guard let r = available else { return }
        let alert = NSAlert()
        alert.messageText = "Çentik \(r.version) hazır"
        alert.informativeText = "Şu anki sürüm: \(current)\n\n\(r.notes.prefix(600))"
        alert.addButton(withTitle: "Şimdi güncelle")
        alert.addButton(withTitle: "Sonra")
        alert.addButton(withTitle: "Sürüm notları")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: Task { await install() }
        case .alertThirdButtonReturn: NSWorkspace.shared.open(r.page)
        default: break
        }
    }

    // MARK: Kurulum

    func install() async {
        guard let r = available else { return }
        let target = Bundle.main.bundleURL
        let dir = target.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: dir.path) else {
            state = .failed("\(dir.path) klasörüne yazılamıyor; yeni sürümü elle indirip kurman gerekiyor.")
            NSWorkspace.shared.open(r.page); return
        }
        state = .downloading
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("centik-update-\(UUID().uuidString.prefix(8))")
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let dmgPath = work.appendingPathComponent("Centik.dmg")
        do {
            let (tmp, _) = try await URLSession.shared.download(from: r.dmg)
            try FileManager.default.moveItem(at: tmp, to: dmgPath)
        } catch { state = .failed("İndirilemedi: \(error.localizedDescription)"); return }

        state = .installing
        let result: Result<URL, UpdateFailure> = await Task.detached { [current = self.current] in
            let mount = work.appendingPathComponent("mnt").path
            func sh(_ path: String, _ args: [String]) -> (Int32, String) {
                let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
                let out = Pipe(); p.standardOutput = out; p.standardError = out
                do { try p.run() } catch { return (-1, "\(error)") }
                p.waitUntilExit()
                return (p.terminationStatus, String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
            }
            let att = sh("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noverify", "-mountpoint", mount, dmgPath.path])
            guard att.0 == 0 else { return .failure(UpdateFailure(message: "Disk görüntüsü açılamadı")) }
            defer { _ = sh("/usr/bin/hdiutil", ["detach", mount, "-force"]) }
            guard let appName = (try? FileManager.default.contentsOfDirectory(atPath: mount))?.first(where: { $0.hasSuffix(".app") }) else {
                return .failure(UpdateFailure(message: "Güncellemede uygulama bulunamadı"))
            }
            let src = URL(fileURLWithPath: mount).appendingPathComponent(appName)
            // Doğrulama: aynı uygulama mı, daha yeni mi, imzası sağlam mı
            guard let info = NSDictionary(contentsOf: src.appendingPathComponent("Contents/Info.plist")),
                  info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  let v = info["CFBundleShortVersionString"] as? String, Updater.isNewer(v, than: current) else {
                return .failure(UpdateFailure(message: "İndirilen dosya Çentik'in yeni bir sürümü değil; kurulmadı"))
            }
            guard sh("/usr/bin/codesign", ["--verify", "--deep", "--strict", src.path]).0 == 0 else {
                return .failure(UpdateFailure(message: "İmza doğrulanamadı; kurulmadı"))
            }
            let staged = work.appendingPathComponent(appName)
            guard sh("/usr/bin/ditto", [src.path, staged.path]).0 == 0 else { return .failure(UpdateFailure(message: "Kopyalanamadı")) }
            return .success(staged)
        }.value

        switch result {
        case .failure(let f): state = .failed(f.message)
        case .success(let staged): relaunch(replacing: target, with: staged)
        }
    }

    /// Uygulama kapandıktan sonra eskisini yenisiyle değiştirip açan küçük betik
    private func relaunch(replacing target: URL, with staged: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let q = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let script = """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf \(q(target.path))
        mv \(q(staged.path)) \(q(target.path))
        xattr -dr com.apple.quarantine \(q(target.path)) 2>/dev/null
        open \(q(target.path))
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script]
        do { try p.run() } catch { state = .failed("Yeniden başlatılamadı"); return }
        NSApp.terminate(nil)
    }
}

struct UpdateFailure: Error { let message: String }

// MARK: - Görünümler

/// Panel başlığında küçük rozet
struct UpdateBadge: View {
    @ObservedObject var updater = Updater.shared
    var body: some View {
        if let r = updater.available {
            Button { updater.promptAndInstall() } label: {
                HStack(spacing: 4) {
                    Image(systemName: updater.state == .downloading || updater.state == .installing ? "arrow.down.circle" : "arrow.up.circle.fill")
                    Text(updater.state == .downloading ? "İndiriliyor…" : updater.state == .installing ? "Kuruluyor…" : r.version)
                }
                .font(.system(size: 10, weight: .bold))
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Capsule().fill(Color.green.opacity(0.25)))
                .foregroundStyle(.green)
            }
            .buttonStyle(.plain)
            .help("Yeni sürüm: Çentik \(r.version) — güncellemek için tıkla")
        }
    }
}

/// Ayarlar bölümü
struct UpdateSettings: View {
    @ObservedObject var updater = Updater.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Güncellemeler").font(.headline)
            HStack {
                Text("Sürüm \(updater.current)").foregroundStyle(.secondary)
                Spacer()
                if let r = updater.available {
                    Button("Çentik \(r.version)'a güncelle") { updater.promptAndInstall() }
                } else {
                    Button(updater.state == .checking ? "Denetleniyor…" : "Şimdi denetle") { Task { await updater.check() } }
                        .disabled(updater.state == .checking)
                }
            }
            Button { updater.autoCheck.toggle() } label: {
                HStack(spacing: 10) { CheckMark(on: updater.autoCheck); Text("Güncellemeleri otomatik denetle"); Spacer() }
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            switch updater.state {
            case .failed(let m): Text(m).font(.caption).foregroundStyle(.red)
            case .downloading: Text("İndiriliyor…").font(.caption).foregroundStyle(.secondary)
            case .installing: Text("Kuruluyor, Çentik birazdan yeniden açılacak…").font(.caption).foregroundStyle(.secondary)
            default:
                if updater.available == nil, let l = updater.lastCheck {
                    Text("Güncel ✓ (son denetim \(l.formatted(.dateTime.hour().minute().locale(Locale(identifier: "tr_TR")))))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
