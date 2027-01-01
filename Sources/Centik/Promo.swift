import AppKit
import AVFoundation
import SwiftUI

/// `--promo <çıktı.mp4>`: Apple reklamı tarzı tanıtım videosu (1080×1350, 60 fps), bütün özellikler.
/// Her kare uygulamanın gerçek arayüzüyle çizilir; her özelliğin kodla üretilmiş kendi sesi vardır.
@MainActor
enum Promo {
    static var W = 1080, H = 1350
    /// Video türü. Dikey TikTok sürümleri (1080×1920):
    /// `--tiktok` "yapabildiği 7 şey" (PromoTikTok.swift), `--kurulum` adım adım kurulum (PromoInstall.swift),
    /// `--gun` "çentiğimle bir günüm" (PromoDay.swift), `--reklam a|b|c` ~10 sn reklam videoları (PromoAd.swift),
    /// `--once-sonra` bölünmüş ekran (PromoVS.swift), `--manifest` trend videosu (PromoMF.swift)
    enum Style { case reklam, tiktok, kurulum, gun, ad, onceSonra, manifest }
    static var style = Style.reklam
    static let fps = 60

    enum ClosedDemo { case music, agent, rain, prayer }

    struct Seg {
        let tab: NotchTab
        let caption: String
        var closed: ClosedDemo? = nil
        var closedFor: Double = 0          // panel açılmadan önce kapalı çentikte geçen süre
        let sound: String
        var soundAt: Double = 0.2
        var volume: Float = 0.8
    }

    static let introEnd = 3.6
    static let segDur = 2.8
    static let segs: [Seg] = [
        .init(tab: .muzik, caption: "Ne çalıyorsa, çentikte.", closed: .music, closedFor: 1.4, sound: "melody", soundAt: 0, volume: 0.55),
        .init(tab: .ai, caption: "Yapay zekân çalışırken\narkana yaslan.", closed: .agent, closedFor: 1.5, sound: "bell", soundAt: 0.8, volume: 0.6),
        .init(tab: .odak, caption: "Odaklan.\nGerisini çentik bekler.", sound: "bowl", soundAt: 0.3, volume: 0.6),
        .init(tab: .raf, caption: "Dosyaları çentiğe bırak.", sound: "vacuum", soundAt: 0.25, volume: 0.7),
        .init(tab: .pano, caption: "Kopyaladığın her şey burada.", sound: "paper", soundAt: 0.3, volume: 0.75),
        .init(tab: .hava, caption: "Şemsiye alayım mı?", closed: .rain, closedFor: 1.2, sound: "rain", soundAt: 0, volume: 0.6),
        .init(tab: .yol, caption: "Eve kaç dakika?", sound: "horn", soundAt: 0.45, volume: 0.45),
        .init(tab: .vakit, caption: "Vakti kaçırma.", closed: .prayer, closedFor: 1.2, sound: "choir", soundAt: 0, volume: 0.6),
        .init(tab: .kur, caption: "Dolar, altın, Bitcoin.", sound: "trink", soundAt: 0.35, volume: 0.6),
        .init(tab: .futbol, caption: "Takımının son ve\nsıradaki maçları.", sound: "crowd", soundAt: 0, volume: 0.7),
        .init(tab: .takvim, caption: "Günün, bir bakışta.", sound: "ticktock", soundAt: 0.25, volume: 0.6),
        .init(tab: .animsatici, caption: "Yapılacaklar, tek tıkla.", sound: "ding", soundAt: 1.0, volume: 0.6),
    ]
    static var segsEnd: Double { introEnd + Double(segs.count) * segDur }
    static var duration: Double { segsEnd + 5.2 }

    static func segStart(_ i: Int) -> Double { introEnd + Double(i) * segDur }
    static func segIndex(_ t: Double) -> Int? {
        guard t >= introEnd, t < segsEnd else { return nil }
        return min(segs.count - 1, Int((t - introEnd) / segDur))
    }

    /// Panelin açılıp kapandığı anlar
    static let events: [(Double, Bool)] = {
        var ev: [(Double, Bool)] = []
        var open = false
        for (i, s) in segs.enumerated() {
            let t0 = segStart(i)
            if s.closedFor > 0 {
                if open { ev.append((t0, false)); open = false }
                ev.append((t0 + s.closedFor, true)); open = true
            } else if !open { ev.append((t0, true)); open = true }
        }
        ev.append((segsEnd, false))
        return ev
    }()

    static var captions: [(Double, Double, String, Bool)] {
        var c: [(Double, Double, String, Bool)] = [
            (0.3, 1.75, "Her MacBook'ta\nbir boşluk var.", true),
            (2.05, 3.35, "Şimdiye kadar\nhiçbir şey yapmadı.", false),
        ]
        for (i, s) in segs.enumerated() { c.append((segStart(i) + 0.15, segStart(i) + segDur - 0.3, s.caption, false)) }
        c.append((segsEnd + 0.2, segsEnd + 1.6, "Hepsi çentiğinde.", true))
        return c
    }

    static var sounds: [(Double, String, Float)] {
        var list = segs.enumerated().map { (segStart($0.offset) + $0.element.soundAt, $0.element.sound, $0.element.volume) }
        list.append((segsEnd + 1.9, "swell", 0.55))
        return list
    }

    // MARK: Eğriler

    static func spring(_ x: Double, response: Double = 0.42, damping: Double = 0.78) -> Double {
        guard x > 0 else { return 0 }
        let w0 = 2 * Double.pi / response, z = damping, wd = w0 * sqrt(1 - z * z)
        return 1 - exp(-z * w0 * x) * (cos(wd * x) + (z * w0 / wd) * sin(wd * x))
    }
    static func ease(_ x: Double) -> Double { let c = max(0, min(1, x)); return c * c * (3 - 2 * c) }
    static func window(_ t: Double, _ a: Double, _ b: Double, fade: Double = 0.25) -> Double {
        guard t >= a, t <= b + fade else { return 0 }
        return min(ease((t - a) / fade), 1 - ease((t - b) / fade))
    }

    static func openProgress(_ t: Double) -> Double {
        guard let e = events.last(where: { $0.0 <= t }) else { return 0 }
        let dt = t - e.0
        return e.1 ? spring(dt) : max(0, 1 - spring(dt, response: 0.36, damping: 0.92))
    }

    /// Kapalıyken kamera yakınlığı: girişte geniş, özelliklerde çentiğe yakın, sonda yine geniş
    static func closedZoom(_ t: Double) -> Double {
        if t < introEnd { return 1.0 }
        if t < segsEnd { return 1.0 + 1.0 * ease((t - introEnd) / 0.6) }
        return 2.0 - 1.0 * ease((t - segsEnd) / 0.7)
    }
    static let openZoom = 1.1
    static var demoPast: [Match] = [], demoUpcoming: [Match] = []

    // MARK: Çalıştır

    static func run(out: URL) async {
        let prefs = Preferences.shared
        let saved = (prefs.tabOrder, prefs.enabled, prefs.backgroundHex, prefs.showQuote)
        defer { (prefs.tabOrder, prefs.enabled, prefs.backgroundHex, prefs.showQuote) = saved }
        prefs.tabOrder = [.muzik, .ai, .odak, .raf, .pano, .hava, .yol, .vakit, .kur, .futbol, .takvim, .animsatici]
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
        state.weather.setDemoRain(city: "İstanbul")
        await state.prayer.loadDemo(city: "İstanbul")
        state.market.setDemo([
            Quote(id: "fx:USD", name: "Dolar", price: 51.69, change: 0.20),
            Quote(id: "fx:EUR", name: "Euro", price: 56.40, change: -0.29),
            Quote(id: "fx:GBP", name: "Sterlin", price: 67.20, change: -0.08),
            Quote(id: "gold:GRA", name: "Gram Altın", price: 5965, change: 2.58),
            Quote(id: "gold:CEYREKALTIN", name: "Çeyrek Altın", price: 10171, change: 1.49),
            Quote(id: "crypto:bitcoin", name: "Bitcoin", price: 49481, change: 1.16, symbol: "$", subtitle: "₺2,57 Mn"),
            Quote(id: "crypto:ethereum", name: "Ethereum", price: 1613, change: 1.75, symbol: "$", subtitle: "₺83.640"),
        ])
        let now = Date()
        state.places.setDemo(here: "Şişli, İstanbul", places: [
            (SavedPlace(name: "Ev", address: "Üsküdar", lat: 41.02, lon: 29.02), PlaceETA(minutes: 38, km: 14.2, updated: now)),
            (SavedPlace(name: "İş", address: "Maslak", lat: 41.11, lon: 29.02), PlaceETA(minutes: 22, km: 9.6, updated: now)),
        ])
        state.matches.overrideTeam = Teams.superLig[0]
        let gs = Teams.superLig[0], cal = Calendar.current
        func side(_ t: Team, _ sc: String?, _ home: Bool) -> Match.Side { .init(id: t.id, name: t.name, score: sc, home: home) }
        demoPast = [
            Match(id: "p1", date: cal.date(byAdding: .day, value: -4, to: now)!, us: side(gs, "3", false), them: side(Teams.superLig[3], "1", true), competition: "Süper Lig", state: "post", detail: "FT"),
            Match(id: "p2", date: cal.date(byAdding: .day, value: -8, to: now)!, us: side(gs, "1", true), them: side(Teams.europe[0], "1", false), competition: "Şampiyonlar Ligi", state: "post", detail: "FT"),
        ]
        func evening(_ days: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(bySettingHour: h, minute: m, second: 0, of: cal.date(byAdding: .day, value: days, to: now)!)! }
        demoUpcoming = [
            Match(id: "u1", date: evening(3, 20), us: side(gs, nil, true), them: side(Teams.superLig[2], nil, false), competition: "Süper Lig", state: "pre", detail: ""),
            Match(id: "u2", date: evening(8, 19), us: side(gs, nil, false), them: side(Teams.superLig[1], nil, true), competition: "Süper Lig", state: "pre", detail: ""),
        ]
        state.clipboard.setDemo(["github.com/mahmutceelik/centik", "Toplantı: Perşembe 14:00", "Saygı yaşamdan uzun sürer.",
                                 "brew install --cask centik", "İstanbul, Kadıköy — Moda Cad. No: 12", "Akşam market listesi"])

        // Sesler (kodla üretilir, telifsiz)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("centik-promo-sesler")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let masterURL = tmp.appendingPathComponent("karisim.m4a")
        try? FileManager.default.removeItem(at: masterURL)
        let (duration, cues): (Double, [(Double, String, Float)]) = switch style {
        case .reklam: (self.duration, sounds)
        case .tiktok: (PromoTT.duration, PromoTT.sounds)
        case .kurulum: (PromoInstall.duration, PromoInstall.sounds)
        case .gun: (PromoDay.duration, PromoDay.sounds)
        case .ad: (PromoAd.duration, PromoAd.sounds)
        case .onceSonra: (PromoVS.duration, PromoVS.sounds)
        case .manifest: (PromoMF.duration, PromoMF.sounds)
        }
        do { try PromoSounds.write(PromoSounds.mixdown(duration: duration, cues: cues), to: masterURL); print("ses karışımı hazır") }
        catch { print("ses yazılamadı:", error) }

        // Görüntü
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
            let view: AnyView
            switch style {
            case .reklam: configure(state, at: t); view = AnyView(PromoFrame(t: t, state: state, icon: icon))
            case .tiktok: PromoTT.configure(state, at: t); view = AnyView(TTFrame(t: t, state: state, icon: icon))
            case .kurulum: PromoInstall.configure(state, at: t); view = AnyView(InstallFrame(t: t, state: state, icon: icon, prefs: prefs))
            case .gun: PromoDay.configure(state, at: t); view = AnyView(DayFrame(t: t, state: state, icon: icon))
            case .ad: PromoAd.configure(state, at: t); view = AnyView(AdFrame(t: t, state: state, icon: icon))
            case .onceSonra: PromoVS.configure(state, at: t); view = AnyView(VSFrame(t: t, state: state, icon: icon))
            case .manifest: PromoMF.configure(state, at: t); view = AnyView(MFFrame(t: t, state: state, icon: icon))
            }
            let r = ImageRenderer(content: view)
            r.scale = 1
            guard let cg = r.cgImage, let pb = pixelBuffer(cg, pool: adaptor.pixelBufferPool) else { continue }
            while !input.isReadyForMoreMediaData { try? await Task.sleep(nanoseconds: 2_000_000) }
            if !adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps))) {
                print("kare eklenemedi \(f):", writer.error.map { "\($0)" } ?? "?"); break
            }
            if f % 300 == 0 { print("kare \(f)/\(total)") }
        }
        input.markAsFinished()
        await writer.finishWriting()
        print("yazıcı durumu:", writer.status.rawValue, writer.error.map { "\($0)" } ?? "hata yok")
        Waveform.frameTime = nil
        print("görüntü bitti, sesler ekleniyor")
        if await mixAudio(video: silent, audio: masterURL, out: out) {
            try? FileManager.default.removeItem(at: silent)
        } else {
            print("UYARI: ses eklenemedi, sessiz video korunuyor: \(silent.path)")
        }
        print("Hazır: \(out.path) (\(String(format: "%.1f", duration)) sn)")
    }

    /// O anki kare için uygulama durumunu ayarla
    static func configure(_ s: NotchState, at t: Double) {
        Waveform.frameTime = t
        let p = openProgress(t)
        s.openProgress = CGFloat(p)
        s.isOpen = p >= 0.5
        let i = segIndex(t)
        let seg = i.map { segs[$0] }
        let local = i.map { t - segStart($0) } ?? 0
        if let seg { s.tab = seg.tab }

        // Varsayılan: kapalı çentikte hiçbir etkinlik yok
        s.nowPlaying = nil; s.rainAlert = nil; s.prayerAlert = nil
        s.matches.setDemo(past: demoPast, upcoming: demoUpcoming)
        s.agents.setDemo([])
        s.focus.stop()

        guard let seg else {
            if t >= segsEnd { s.nowPlaying = s.music.now }   // kapanışta müzik dalgası
            return
        }
        apply(s, tab: seg.tab, local: local)
    }

    /// Bir sekmenin sahnesindeki demo durumu (`local`: sahnenin başından beri geçen süre)
    static func apply(_ s: NotchState, tab: NotchTab, local: Double, aiDoneAt: Double = 0.8) {
        let now = Date()
        switch tab {
        case .muzik: s.nowPlaying = s.music.now
        case .ai:
            let done = local >= aiDoneAt
            s.agents.setDemo([AgentStore.Session(
                id: "promo", agent: "Claude Code", project: "centik", state: done ? .done : .working,
                detail: done ? "Bitti" : "Düzenliyor: NotchView.swift", updated: now,
                steps: [.init(date: now.addingTimeInterval(-70), text: "Yeni görev", icon: "text.bubble"),
                        .init(date: now.addingTimeInterval(-50), text: "Okuyor: NotchState.swift", icon: "doc.text"),
                        .init(date: now.addingTimeInterval(-25), text: "Komut: ./build.sh", icon: "terminal"),
                        .init(date: now.addingTimeInterval(-5), text: "Düzenliyor: NotchView.swift", icon: "pencil")]
                    + (done ? [.init(date: now, text: "Tamamlandı", icon: "checkmark.circle.fill")] : []))])
        case .odak:
            s.focus.setDemo(remaining: 18 * 60 + 42 - local, total: 25 * 60, done: 3)
        case .raf:
            let files = [URL(fileURLWithPath: "/System/Applications/Notes.app"), URL(fileURLWithPath: "/System/Applications/Preview.app"),
                         URL(fileURLWithPath: "/etc/hosts")]
            s.shelf.items = local < 0.75 ? [] : local < 1.05 ? Array(files.prefix(1)) : local < 1.3 ? Array(files.prefix(2)) : files
        case .hava: s.rainAlert = WeatherStore.RainAlert(prob: 80, hour: now)
        case .vakit: s.prayerAlert = PrayerAlert(name: "Akşam", minutes: 12)
        case .animsatici:
            s.agenda.completing = local >= 1.0 ? ["a"] : []
        default: break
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

    static func mixAudio(video: URL, audio: URL, out: URL) async -> Bool {
        let comp = AVMutableComposition()
        let vAsset = AVURLAsset(url: video)   // varlığı canlı tut (iz ona zayıf bağlı)
        guard let vTrack = try? await vAsset.loadTracks(withMediaType: .video).first,
              let vRange = try? await vTrack.load(.timeRange),
              let ct = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return false }
        // Gerçek görüntü süresini kullan (kare yuvarlaması yüzünden hedeften birkaç ms kısa olabilir)
        let range = CMTimeRange(start: .zero, duration: vRange.duration)
        do { try ct.insertTimeRange(vRange, of: vTrack, at: .zero) } catch { print("görüntü eklenemedi:", error); return false }
        let a = AVURLAsset(url: audio)
        if let at = try? await a.loadTracks(withMediaType: .audio).first, let len = try? await a.load(.duration),
           let track = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? track.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(len, range.duration)), of: at, at: .zero)
        }
        try? FileManager.default.removeItem(at: out)
        guard let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else { return false }
        do {
            try await ex.export(to: out, as: .mp4)
            return true
        } catch {
            print("dışa aktarma hatası:", error)
            return false
        }
    }
}

// MARK: - Kare görünümü

struct PromoFrame: View {
    let t: Double
    @ObservedObject var state: NotchState
    let icon: NSImage

    private let W = CGFloat(Promo.W), H = CGFloat(Promo.H)
    private let panelScale: CGFloat = 1.5
    /// Dikey (ör. TikTok 1080×1920) videoda ekranı aşağı al: üstteki uygulama çubuğunun altında kalsın, boşluk dengelensin.
    private var topInset: CGFloat { max(0, (H - 1350) * 0.6) }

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

    private var screen: some View {
        let appear = Promo.ease((t - 1.8) / 0.9)
        let zoomIn = 0.82 + 0.18 * Promo.ease((t - 1.8) / 1.5)
        let out = Promo.ease((t - (Promo.segsEnd + 1.6)) / 0.5)
        let p = min(1, max(0, Promo.openProgress(t)))
        let cz = Promo.closedZoom(t)
        let camera = (cz + (Promo.openZoom - cz) * p) * (t < Promo.introEnd ? zoomIn : 1)
        let scale = camera * (1 - 0.12 * out)
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 70, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.2, blue: 0.62), Color(red: 0.12, green: 0.1, blue: 0.32),
                                              Color(red: 0.05, green: 0.05, blue: 0.14)], startPoint: .top, endPoint: .bottom))
                .overlay(RadialGradient(colors: [Color(red: 1, green: 0.5, blue: 0.6).opacity(0.35), .clear],
                                        center: UnitPoint(x: 0.5, y: 0.0), startRadius: 10, endRadius: 700))
                .frame(width: W * 1.5, height: H * 1.2)
            NotchView().environmentObject(state)
                .frame(width: 700, height: 300)
                .scaleEffect(panelScale, anchor: .top)
                .frame(width: W, height: 300 * panelScale, alignment: .top)
            cursor
        }
        .frame(width: W, height: H, alignment: .top)
        .scaleEffect(scale, anchor: .top)
        .offset(y: 70 * (1 - appear) + 40 + topInset)
        .opacity(appear * (1 - out))
    }

    private var cursor: some View {
        let k = Promo.ease((t - 2.95) / 0.6)
        let from = CGPoint(x: W * 0.7, y: 520), to = CGPoint(x: W / 2 + 6, y: 26)
        let pt = CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k)
        return Image(systemName: "cursorarrow")
            .font(.system(size: 46)).foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 3)
            .position(pt)
            .opacity(Promo.window(t, 2.9, 3.65, fade: 0.2))
    }

    private var captions: some View {
        ZStack {
            ForEach(Array(Promo.captions.enumerated()), id: \.offset) { _, c in
                let a = Promo.window(t, c.0, c.1)
                if a > 0.001 {
                    Text(c.2)
                        .font(.system(size: c.3 ? 76 : 62, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .lineSpacing(4)
                        .opacity(a)
                        .offset(y: 22 * (1 - a))
                        .blur(radius: 6 * (1 - a))
                        .position(x: W / 2, y: c.3 ? H / 2 : H * 0.66)
                }
            }
        }
        .frame(width: W, height: H)
    }

    private var ending: some View {
        let t0 = Promo.segsEnd + 1.9
        let s = Promo.spring(t - t0, response: 0.55, damping: 0.72)
        let a = Promo.ease((t - t0) / 0.4)
        let a2 = Promo.ease((t - t0 - 0.45) / 0.45)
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
            .opacity(a2).offset(y: 16 * (1 - a2))
        }
        .opacity(a)
        .frame(width: W, height: H)
    }
}
