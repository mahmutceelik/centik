import AppKit
import SwiftUI

/// `--snapshot <klasör>`: her sekmeyi PNG olarak kaydeder ve çıkar (ekran izni gerekmez).
@MainActor
enum Snapshot {
    static func runIfRequested() async -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return false }
        let dir = URL(fileURLWithPath: args[i + 1])
        // Gerçek tercihleri bozmamak için sakla, sonda geri yükle
        let prefs = Preferences.shared
        let saved = (prefs.tabOrder, prefs.enabled, prefs.backgroundHex, prefs.onboarded)
        defer { (prefs.tabOrder, prefs.enabled, prefs.backgroundHex, prefs.onboarded) = saved }
        prefs.tabOrder = NotchTab.allCases
        prefs.enabled = Set(NotchTab.allCases)
        prefs.backgroundHex = "000000"

        let state = NotchState()
        state.notchSize = CGSize(width: 185, height: 32)
        state.isOpen = true
        state.snapshotMode = true
        await state.market.fetch()
        state.music.now = NowPlaying(appName: "Google Chrome", bundleID: "com.google.Chrome", title: "Gesi Bağları", artist: "Örnek Sanatçı", isPlaying: true)
        // Örnek kapak: turkuaz-mavi degrade
        let art = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { r in
            NSGradient(colors: [.systemTeal, .systemBlue, .black])?.draw(in: r, angle: -45); return true
        }
        state.music.setArtwork(art)
        DemoData.apply(to: state)
        state.matches.overrideTeam = Teams.superLig[0]
        // Maç kaynağının istek sınırı var: önbellek boşsa gelen kadarıyla yetin
        Task { await state.matches.fetch() }
        for _ in 0..<100 {
            try? await Task.sleep(for: .milliseconds(200))
            if !state.matches.loading { break }
        }
        await state.weather.loadDemo(city: "İstanbul")
        let now = Date()
        state.places.setDemo(here: "Şişli, İstanbul", places: [
            (SavedPlace(name: "Ev", address: "Üsküdar, İstanbul", lat: 41.02, lon: 29.02), PlaceETA(minutes: 38, km: 14.2, updated: now)),
            (SavedPlace(name: "İş", address: "Maslak, İstanbul", lat: 41.11, lon: 29.02), PlaceETA(minutes: 22, km: 9.6, updated: now)),
        ])
        state.clipboard.setDemo(["github.com/mahmutceelik/centik", "Toplantı notları: Perşembe 14:00, ürün sunumu",
                                 "brew install --cask centik", "Saygı yaşamdan uzun sürer.",
                                 "mahmut@ornek.com", "İstanbul, Kadıköy — Moda Caddesi No: 12"])
        state.shelf.items = [URL(fileURLWithPath: "/System/Applications/Notes.app"),
                             URL(fileURLWithPath: "/etc/hosts")]
        // Kapalı hal + canlı etkinlik
        state.isOpen = false
        state.nowPlaying = state.music.now
        render(state, to: dir.appendingPathComponent("kapali.png"), height: 60)
        state.prayerAlert = PrayerAlert(name: L("Akşam", "Maghrib"), minutes: 12)
        render(state, to: dir.appendingPathComponent("kapali-vakit.png"), height: 60)
        state.prayerAlert = nil
        state.rainAlert = WeatherStore.RainAlert(prob: 70, hour: Date())
        render(state, to: dir.appendingPathComponent("kapali-yagmur.png"), height: 60)
        state.rainAlert = nil
        state.focus.setDemo(remaining: 18 * 60 + 42, total: 25 * 60, done: 3)
        state.volume.setDemo(level: 0.62)
        let t0 = Date()
        state.agents.setDemo([AgentStore.Session(id: "demo", agent: "Claude Code", project: "centik", state: .working,
            detail: "Düzenliyor: NotchView.swift", updated: t0, steps: [
                .init(date: t0.addingTimeInterval(-95), text: "Yeni görev", icon: "text.bubble"),
                .init(date: t0.addingTimeInterval(-80), text: "Kodda arıyor", icon: "magnifyingglass"),
                .init(date: t0.addingTimeInterval(-60), text: "Okuyor: NotchState.swift", icon: "doc.text"),
                .init(date: t0.addingTimeInterval(-30), text: "Komut: ./build.sh", icon: "terminal"),
                .init(date: t0, text: "Düzenliyor: NotchView.swift", icon: "pencil")])])
        // Yeni kapalı durumlar
        render(state, to: dir.appendingPathComponent("kapali-ses.png"), height: 60)
        state.volume.setDemo(level: 0.62, flash: false)
        render(state, to: dir.appendingPathComponent("kapali-ai.png"), height: 60)
        let savedAgents = state.agents.sessions
        state.agents.setDemo([])
        render(state, to: dir.appendingPathComponent("kapali-odak.png"), height: 60)
        state.focus.stop()
        state.move.setDemo(phase: .remind, sitting: 52, stood: 4)
        render(state, to: dir.appendingPathComponent("kapali-hareket.png"), height: 60)
        state.move.setDemo(phase: .idle, sitting: 32, stood: 4)
        state.focus.setDemo(remaining: 18 * 60 + 42, total: 25 * 60, done: 3)
        state.agents.setDemo(savedAgents)
        await state.prayer.loadDemo(city: "İstanbul")
        state.isOpen = true

        for tab in NotchTab.allCases {
            state.tab = tab
            render(state, to: dir.appendingPathComponent("\(tab).png"), height: state.openSize.height + 20)
        }
        // Claude Code kullanımı: gerçek veri yalnızca CENTIK_REAL_USAGE ile (yerel kontrol), yoksa örnek
        if ProcessInfo.processInfo.environment["CENTIK_REAL_USAGE"] != nil {
            await state.agents.usage.scanNow()
        } else {
            let cal = Calendar.current, today = cal.startOfDay(for: Date())
            var demo = ClaudeUsageStore.Snapshot()
            demo.windowStart = cal.dateInterval(of: .hour, for: Date().addingTimeInterval(-2 * 3600 - 600))?.start
            demo.window = .init(input: 1_200, output: 84_000, cacheWrite: 410_000, cacheRead: 3_900_000, messages: 212)
            demo.today = .init(input: 2_000, output: 131_000, cacheWrite: 690_000, cacheRead: 6_800_000, messages: 348)
            demo.todaySessions = 3
            demo.days = (0..<7).map { i in (cal.date(byAdding: .day, value: i - 6, to: today)!, [3_100_000, 5_400_000, 1_200_000, 0, 6_900_000, 4_300_000, 7_600_000][i]) }
            demo.topProject = "centik"; demo.topProjectShare = 78; demo.model = "claude-opus-5-5"
            state.agents.usage.setDemo(demo)
        }
        state.agents.showUsage = true
        state.tab = .ai
        render(state, to: dir.appendingPathComponent("ai-kullanim.png"), height: state.openSize.height + 20)
        state.agents.showUsage = false

        // Renkli arka plan örneği
        prefs.backgroundHex = "0B1A33"
        state.tab = .muzik
        render(state, to: dir.appendingPathComponent("renkli.png"), height: state.openSize.height + 20)
        prefs.backgroundHex = "000000"

        // Paylaşım görseli
        if let img = QuoteCard(quote: Quotes.forDay(), background: Color(hex: "0B1A33")).renderPNG(),
           let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: dir.appendingPathComponent("soz-paylasim.png"))
        }

        // Pencereler
        prefs.enabled = [.muzik, .raf, .kur, .takvim]
        save(SettingsView(prefs: prefs, nativeControls: false).background(Color(white: 0.96)), to: dir.appendingPathComponent("ayarlar.png"))
        prefs.enabled.formUnion([.yol, .animsatici])
        for (page, name) in [(OnboardingModel.Page.sections, "hosgeldin"), (.welcome, "tur-1"), (.permissions, "tur-3")] {
            save(OnboardingView(prefs: prefs, model: OnboardingModel(page: page)).background(Color(white: 0.96)), to: dir.appendingPathComponent("\(name).png"))
        }
        save(MarketPickerView(prefs: prefs).background(Color(white: 0.96)), to: dir.appendingPathComponent("piyasa-sec.png"))
        save(TeamPickerView(prefs: prefs) {}.background(Color(white: 0.96)), to: dir.appendingPathComponent("takim-sec.png"))
        return true
    }

    private static func save(_ view: some View, to url: URL) {
        let r = ImageRenderer(content: view.environment(\.colorScheme, .light))
        r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
    }

    private static func render(_ state: NotchState, to url: URL, height: CGFloat) {
        let view = NotchView().environmentObject(state)
            .frame(width: state.openSize.width + 40, height: height)
            .background(CommandLine.arguments.contains("--seffaf") ? Color.clear : Color(white: 0.85))
        let r = ImageRenderer(content: view)
        r.isOpaque = false
        r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
    }
}
