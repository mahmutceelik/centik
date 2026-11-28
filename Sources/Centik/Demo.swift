import AppKit
import SwiftUI

/// Örnek takvim/anımsatıcı/raf verisi (snapshot ve demo videosu için; kişisel veri göstermez)
@MainActor
enum DemoData {
    static func apply(to state: NotchState) {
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
                             URL(fileURLWithPath: "/System/Applications/Preview.app"),
                             URL(fileURLWithPath: "/etc/hosts")]
    }
}

/// `--demo`: tanıtım videosu için kendi kendine oynayan senaryo.
/// Arkadaki pencereleri masaüstü resmiyle örter, sekmeleri gezer, sonunda tercihleri geri yükleyip çıkar.
@MainActor
enum Demo {
    private static var backdrop: NSWindow?

    static func run(state: NotchState, screen: NSScreen, setOpen: @escaping (Bool) -> Void) {
        let prefs = Preferences.shared
        let saved = (prefs.tabOrder, prefs.enabled, prefs.backgroundHex, prefs.showQuote)
        prefs.tabOrder = [.muzik, .raf, .vakit, .kur, .takvim, .animsatici]
        prefs.enabled = Set(NotchTab.allCases)
        prefs.backgroundHex = "000000"
        prefs.showQuote = true
        DemoData.apply(to: state)
        showBackdrop(on: screen)
        CGWarpMouseCursorPosition(CGPoint(x: 20, y: screen.frame.height - 20)) // imleç kadraj dışına

        Task { @MainActor in
            func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
            func tab(_ t: NotchTab) { withAnimation(.easeOut(duration: 0.2)) { MainActor.assumeIsolated { state.tab = t } } }

            // Müzik çalmıyorsa başlat
            await wait(1.2)
            var startedMusic = false
            if state.music.now?.isPlaying != true { state.music.send(.playPause); startedMusic = true }
            await wait(3.3)                         // kapalı çentik + ses dalgası

            tab(.muzik); setOpen(true); await wait(3.0)
            tab(.raf); await wait(2.2)
            tab(.vakit); await wait(2.4)
            tab(.kur); await wait(2.6)
            tab(.takvim); await wait(2.4)
            tab(.animsatici); await wait(1.0)
            if let first = state.agenda.reminders.first { state.agenda.complete(first) }
            await wait(1.6)
            state.quotes.next(); await wait(1.6)
            setOpen(false); await wait(2.2)         // tekrar kapalı + dalga
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) {
                MainActor.assumeIsolated { state.prayerAlert = PrayerAlert(name: "Akşam", minutes: 12) }
            }
            await wait(2.6)

            if startedMusic { state.music.send(.playPause) }
            (prefs.tabOrder, prefs.enabled, prefs.backgroundHex, prefs.showQuote) = saved
            NSApp.terminate(nil)
        }
    }

    /// Masaüstü resmini menü çubuğunun da üstüne serer (açık pencereler ve menüler görünmesin).
    private static func showBackdrop(on screen: NSScreen) {
        let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1) // panelin altında
        w.ignoresMouseEvents = true
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = NSImageView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.imageScaling = .scaleProportionallyUpOrDown
        if let url = NSWorkspace.shared.desktopImageURL(for: screen), let img = NSImage(contentsOf: url) {
            view.image = img
            view.imageScaling = .scaleAxesIndependently
        }
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor(red: 0.1, green: 0.1, blue: 0.2, alpha: 1).cgColor
        w.contentView = view
        w.setFrame(screen.frame, display: true)
        w.orderFrontRegardless()
        backdrop = w
    }
}
