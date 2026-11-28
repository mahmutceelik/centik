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
        let cal = Calendar.current
        func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date {
            cal.date(bySettingHour: h, minute: m, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
        }
        state.agenda.setDemo(events: [
            .init(id: "1", title: "Tasarım toplantısı", start: Date().addingTimeInterval(-600), end: Date().addingTimeInterval(1800), allDay: false, color: .blue, calendar: "İş (Google)"),
            .init(id: "2", title: "Spor salonu", start: Date().addingTimeInterval(7200), end: Date().addingTimeInterval(10800), allDay: false, color: .green, calendar: "Kişisel"),
            .init(id: "3", title: "Annemin doğum günü 🎂", start: at(1, 0), end: at(2, 0), allDay: true, color: .pink, calendar: "Aile"),
            .init(id: "4", title: "Sunum provası", start: at(1, 10, 30), end: at(1, 11, 30), allDay: false, color: .blue, calendar: "İş (Google)"),
        ], reminders: [
            .init(id: "a", title: "Faturayı öde", due: Date().addingTimeInterval(-86400), color: .red, list: "Ev"),
            .init(id: "b", title: "Çentik demo videosunu çek", due: Date().addingTimeInterval(3600), color: .orange, list: "Proje"),
            .init(id: "c", title: "Market alışverişi", due: at(1, 18), color: .green, list: "Ev"),
            .init(id: "d", title: "README'yi güncelle", due: nil, color: .orange, list: "Proje"),
            .init(id: "e", title: "Kitap: 30 sayfa", due: nil, color: .purple, list: "Kişisel"),
            .init(id: "f", title: "Twitter'da paylaş 🚀", due: nil, color: .orange, list: "Proje"),
        ])
        state.shelf.items = [URL(fileURLWithPath: "/System/Applications/Notes.app"),
                             URL(fileURLWithPath: "/etc/hosts")]
        // Kapalı hal + canlı etkinlik
        state.isOpen = false
        state.nowPlaying = state.music.now
        render(state, to: dir.appendingPathComponent("kapali.png"), height: 60)
        state.prayerAlert = PrayerAlert(name: "Akşam", minutes: 12)
        render(state, to: dir.appendingPathComponent("kapali-vakit.png"), height: 60)
        state.prayerAlert = nil
        await state.prayer.load()
        state.isOpen = true

        for tab in NotchTab.allCases {
            state.tab = tab
            render(state, to: dir.appendingPathComponent("\(tab).png"), height: state.openSize.height + 20)
        }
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
        save(OnboardingView(prefs: prefs).background(Color(white: 0.96)), to: dir.appendingPathComponent("hosgeldin.png"))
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
            .background(Color(white: 0.85))
        let r = ImageRenderer(content: view)
        r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
    }
}
