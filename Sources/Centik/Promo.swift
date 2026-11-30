import AppKit
import AVFoundation
import SwiftUI

/// `--promo <çıktı.mp4>`: Apple reklamı tarzı 15 sn'lik tanıtım videosu (1080×1350, 60 fps).
/// Her kare uygulamanın gerçek arayüzüyle çizilir; sonra macOS sistem sesleri eklenir.
@MainActor
enum Promo {
    static let W = 1080, H = 1350, fps = 60
    static let duration = 15.0

    // Zaman çizelgesi (saniye)
    static let tOpen = 4.6, tClose = 12.6
    static let tabs: [(Double, NotchTab)] = [(0, .muzik), (7.35, .ai), (9.1, .hava), (10.85, .yol)]
    static let captions: [(Double, Double, String, Bool)] = [   // başlangıç, bitiş, metin, ortada mı
        (0.35, 2.05, "Her MacBook'ta\nbir boşluk var.", true),
        (2.55, 4.15, "Şimdiye kadar\nhiçbir şey yapmadı.", false),
        (4.75, 5.6, "Artık yapıyor.", false),
        (5.8, 7.3, "Ne çalıyorsa.", false),
        (7.5, 9.05, "Yapay zekân çalışırken\narkana yaslan.", false),
        (9.25, 10.8, "Şemsiye alayım mı?", false),
        (11.0, 12.55, "Eve kaç dakika?", false),
    ]
    /// (zaman, sistem sesi, ses düzeyi)
    static let sounds: [(Double, String, Float)] = [
        (4.62, "Pop", 0.55), (7.35, "Tink", 0.25), (8.55, "Glass", 0.45),
        (9.1, "Tink", 0.25), (10.85, "Tink", 0.25), (12.62, "Pop", 0.4), (13.25, "Purr", 0.5),
    ]

    // MARK: Yardımcı eğriler

    /// Sönümlü yay (SwiftUI .spring benzeri): 0→1, hafif taşmalı
    static func spring(_ x: Double, response: Double = 0.42, damping: Double = 0.78) -> Double {
        guard x > 0 else { return 0 }
        let w0 = 2 * Double.pi / response, z = damping, wd = w0 * sqrt(1 - z * z)
        return 1 - exp(-z * w0 * x) * (cos(wd * x) + (z * w0 / wd) * sin(wd * x))
    }
    static func ease(_ x: Double) -> Double { let c = max(0, min(1, x)); return c * c * (3 - 2 * c) }
    static func window(_ t: Double, _ a: Double, _ b: Double, fade: Double = 0.28) -> Double {
        guard t >= a, t <= b + fade else { return 0 }
        return min(ease((t - a) / fade), 1 - ease((t - b) / fade))
    }

    // MARK: Çalıştır

    static func run(out: URL) async {
        let prefs = Preferences.shared
        let saved = (prefs.tabOrder, prefs.enabled, prefs.backgroundHex, prefs.showQuote)
        defer { (prefs.tabOrder, prefs.enabled, prefs.backgroundHex, prefs.showQuote) = saved }
        prefs.tabOrder = [.muzik, .ai, .hava, .yol, .vakit, .kur, .futbol, .takvim]
        prefs.enabled = Set(prefs.tabOrder)
        prefs.backgroundHex = "000000"
        prefs.showQuote = false

        let state = NotchState()
        state.snapshotMode = true
        state.notchSize = CGSize(width: 185, height: 32)
        DemoData.apply(to: state)
        state.music.frozen = true
        state.music.now = NowPlaying(appName: "Spotify", bundleID: "com.spotify.client", title: "Gece Yolculuğu",
                                     artist: "Örnek Sanatçı", isPlaying: true)
        state.music.setArtwork(NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: [.systemPink, .systemPurple, .systemIndigo])?.draw(in: r, angle: -50); return true
        })
        state.volume.setDemo(level: 0.6, flash: false)
        await state.weather.loadDemo(city: "İstanbul")
        let now = Date()
        state.places.setDemo(here: "Şişli, İstanbul", places: [
            (SavedPlace(name: "Ev", address: "Üsküdar", lat: 41.02, lon: 29.02), PlaceETA(minutes: 38, km: 14.2, updated: now)),
            (SavedPlace(name: "İş", address: "Maslak", lat: 41.11, lon: 29.02), PlaceETA(minutes: 22, km: 9.6, updated: now)),
        ])

        // Video yazıcı
        let silent = out.deletingPathExtension().appendingPathExtension("sessiz.mp4")
        try? FileManager.default.removeItem(at: silent)
        guard let writer = try? AVAssetWriter(outputURL: silent, fileType: .mp4) else { print("yazıcı açılamadı"); return }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 14_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H,
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let total = Int(duration * Double(fps))
        let icon = NSImage(named: NSImage.applicationIconName) ?? NSImage()
        for f in 0..<total {
            let t = Double(f) / Double(fps)
            configure(state, at: t)
            let frame = PromoFrame(t: t, state: state, icon: icon)
            let r = ImageRenderer(content: frame)
            r.scale = 1
            guard let cg = r.cgImage, let pb = pixelBuffer(cg, pool: adaptor.pixelBufferPool) else { continue }
            while !input.isReadyForMoreMediaData { try? await Task.sleep(nanoseconds: 2_000_000) }
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps)))
            if f % 120 == 0 { print("kare \(f)/\(total)") }
        }
        input.markAsFinished()
        await writer.finishWriting()
        print("görüntü bitti, sesler ekleniyor")
        await mixAudio(video: silent, out: out)
        try? FileManager.default.removeItem(at: silent)
        print("Hazır: \(out.path)")
    }

    /// O anki kare için uygulama durumunu ayarla
    static func configure(_ s: NotchState, at t: Double) {
        // Panel açılıp kapanma
        if t < tOpen { s.openProgress = 0 }
        else if t < tClose { s.openProgress = CGFloat(spring(t - tOpen)) }
        else { s.openProgress = CGFloat(max(0, 1 - spring(t - tClose, response: 0.38, damping: 0.9))) }
        s.isOpen = (s.openProgress ?? 0) >= 0.5
        // Sekme
        s.tab = tabs.last { t >= $0.0 }!.1
        // Kapalı çentik: başta boş (mesaj "boşluk"), kapanışta müzik çalıyor
        s.nowPlaying = t >= tClose ? s.music.now : nil
        // Yapay zekâ: önce düzenliyor, sonra bitti
        let t0 = Date()
        if t >= 7.35 && t < tClose {
            let done = t >= 8.55
            s.agents.setDemo([AgentStore.Session(
                id: "promo", agent: "Claude Code", project: "centik", state: done ? .done : .working,
                detail: done ? "Bitti" : "Düzenliyor: NotchView.swift", updated: t0,
                steps: [.init(date: t0.addingTimeInterval(-70), text: "Yeni görev", icon: "text.bubble"),
                        .init(date: t0.addingTimeInterval(-50), text: "Okuyor: NotchState.swift", icon: "doc.text"),
                        .init(date: t0.addingTimeInterval(-25), text: "Komut: ./build.sh", icon: "terminal"),
                        .init(date: t0.addingTimeInterval(-5), text: "Düzenliyor: NotchView.swift", icon: "pencil")]
                    + (done ? [.init(date: t0, text: "Tamamlandı", icon: "checkmark.circle.fill")] : []))])
        } else {
            s.agents.setDemo([])
        }
    }

    // MARK: Piksel arabelleği

    static func pixelBuffer(_ cg: CGImage, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) }
        else { CVPixelBufferCreate(nil, W, H, kCVPixelFormatType_32BGRA, nil, &pb) }
        guard let pb else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: W, height: H, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.setFillColor(.black); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
        return pb
    }

    // MARK: Ses

    static func mixAudio(video: URL, out: URL) async {
        let comp = AVMutableComposition()
        let vAsset = AVURLAsset(url: video)
        guard let vTrack = try? await vAsset.loadTracks(withMediaType: .video).first,
              let ct = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return }
        let range = CMTimeRange(start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 600))
        try? ct.insertTimeRange(range, of: vTrack, at: .zero)

        var params: [AVMutableAudioMixInputParameters] = []
        for (time, name, vol) in sounds {
            let url = URL(fileURLWithPath: "/System/Library/Sounds/\(name).aiff")
            let a = AVURLAsset(url: url)
            guard let at = try? await a.loadTracks(withMediaType: .audio).first,
                  let len = try? await a.load(.duration),
                  let track = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            try? track.insertTimeRange(CMTimeRange(start: .zero, duration: len), of: at, at: CMTime(seconds: time, preferredTimescale: 600))
            let p = AVMutableAudioMixInputParameters(track: track)
            p.setVolume(vol, at: .zero)
            params.append(p)
        }
        let mix = AVMutableAudioMix(); mix.inputParameters = params
        try? FileManager.default.removeItem(at: out)
        guard let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else { return }
        ex.outputURL = out; ex.outputFileType = .mp4; ex.audioMix = mix; ex.timeRange = range
        ex.shouldOptimizeForNetworkUse = true
        await ex.export()
    }
}

// MARK: - Kare görünümü

struct PromoFrame: View {
    let t: Double
    @ObservedObject var state: NotchState
    let icon: NSImage

    private let W = CGFloat(Promo.W), H = CGFloat(Promo.H)
    private let panelScale: CGFloat = 1.5

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            screen
            captions
            ending
        }
        .frame(width: W, height: H)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    // Ekran: 2,2 sn'de belirir, yaklaşarak gelir; kapanışta geri çekilip kaybolur
    private var screen: some View {
        let appear = Promo.ease((t - 2.2) / 0.9)
        let zoomIn = 0.82 + 0.18 * Promo.ease((t - 2.2) / 1.6)
        let out = Promo.ease((t - 12.95) / 0.5)
        let push = 0.15 * Promo.ease((t - 5.0) / 2.0) * (1 - Promo.ease((t - 12.3) / 0.5))
        let scale = (zoomIn + push) * (1 - 0.12 * out)
        return ZStack(alignment: .top) {
            // Masaüstü (ekran) — mor degrade, yumuşak ışık
            RoundedRectangle(cornerRadius: 70, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.2, blue: 0.62), Color(red: 0.12, green: 0.1, blue: 0.32),
                                              Color(red: 0.05, green: 0.05, blue: 0.14)], startPoint: .top, endPoint: .bottom))
                .overlay(RadialGradient(colors: [Color(red: 1, green: 0.5, blue: 0.6).opacity(0.35), .clear],
                                        center: UnitPoint(x: 0.5, y: 0.0), startRadius: 10, endRadius: 700))
                .overlay(RoundedRectangle(cornerRadius: 70, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 2))
                .frame(width: W * 1.5, height: H * 1.2)
            // Çentik / panel (gerçek arayüz)
            NotchView().environmentObject(state)
                .frame(width: 700, height: 300)
                .scaleEffect(panelScale, anchor: .top)
                .frame(width: W, height: 300 * panelScale, alignment: .top)
            cursor
        }
        .frame(width: W, height: H, alignment: .top)
        .scaleEffect(scale, anchor: .top)
        .offset(y: 70 * (1 - appear) + 40)
        .opacity(appear * (1 - out))
    }

    // İmleç: 4,0–4,6 sn çentiğe gider, açılınca kaybolur
    private var cursor: some View {
        let k = Promo.ease((t - 3.95) / 0.65)
        let from = CGPoint(x: W * 0.7, y: 520), to = CGPoint(x: W / 2 + 6, y: 26)
        let p = CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k)
        let alpha = Promo.window(t, 3.9, 4.75, fade: 0.2)
        return Image(systemName: "cursorarrow")
            .font(.system(size: 46, weight: .regular))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 3)
            .position(p)
            .opacity(alpha)
    }

    private var captions: some View {
        ZStack {
            ForEach(Array(Promo.captions.enumerated()), id: \.offset) { _, c in
                let a = Promo.window(t, c.0, c.1)
                if a > 0.001 {
                    Text(c.2)
                        .font(.system(size: c.3 ? 76 : 64, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .lineSpacing(4)
                        .opacity(a)
                        .offset(y: 22 * (1 - a))
                        .blur(radius: 6 * (1 - a))
                        .position(x: W / 2, y: c.3 ? H / 2 : H * 0.64)
                }
            }
        }
        .frame(width: W, height: H)
    }

    // Kapanış: simge, isim, alt yazı
    private var ending: some View {
        let s = Promo.spring(t - 13.15, response: 0.55, damping: 0.72)
        let a = Promo.ease((t - 13.1) / 0.4)
        let a2 = Promo.ease((t - 13.55) / 0.45)
        return VStack(spacing: 26) {
            Image(nsImage: icon).resizable().frame(width: 250, height: 250)
                .scaleEffect(0.6 + 0.4 * s)
                .shadow(color: Color(red: 1, green: 0.45, blue: 0.6).opacity(0.35), radius: 40)
            Text("Çentik").font(.system(size: 104, weight: .bold)).foregroundStyle(.white)
            VStack(spacing: 14) {
                Text("Ücretsiz · Türkçe · Açık kaynak").font(.system(size: 38, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                Text("github.com/mahmutceelik/centik").font(.system(size: 30, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(red: 1, green: 0.6, blue: 0.7))
            }
            .opacity(a2)
            .offset(y: 16 * (1 - a2))
        }
        .opacity(a)
        .frame(width: W, height: H)
    }
}
