import AppKit
import SwiftUI

/// Kenarlıksız, odak çalmayan ve menü çubuğunun üstüne çıkabilen panel.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: NotchPanel!
    private let state = NotchState()
    private var timer: Timer?
    private var lastMouse = NSPoint.zero
    private var lastMouseMove = Date()
    /// Çentiğin olduğu ekran; yalnızca ekran düzeni değişince yeniden aranır
    private var screenFrame = NSRect.zero
    private var closeWorkItem: DispatchWorkItem?
    private var statusMenu: StatusMenu?
    /// `--acik` ile açılırsa panel sürekli açık kalır (demo/ekran görüntüsü için)
    private let pinnedOpen = CommandLine.arguments.contains("--acik")
    private let demoMode = CommandLine.arguments.contains("--demo")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Tanıtım videosu üret
        if let i = CommandLine.arguments.firstIndex(of: "--promo"), i + 1 < CommandLine.arguments.count {
            let out = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            // --boyut 1080x1080 gibi (varsayılan 1080x1350)
            if let j = CommandLine.arguments.firstIndex(of: "--boyut"), j + 1 < CommandLine.arguments.count {
                let d = CommandLine.arguments[j + 1].split(separator: "x").compactMap { Int($0) }
                if d.count == 2 { Promo.W = d[0]; Promo.H = d[1] }
            }
            let styles: [(String, Promo.Style)] = [("--tiktok", .tiktok), ("--kurulum", .kurulum), ("--gun", .gun), ("--once-sonra", .onceSonra), ("--manifest", .manifest)]
            if let s = styles.first(where: { CommandLine.arguments.contains($0.0) }) { Promo.style = s.1; Promo.W = 1080; Promo.H = 1920 }
            if let k = CommandLine.arguments.firstIndex(of: "--reklam"), k + 1 < CommandLine.arguments.count {
                Promo.style = .ad; PromoAd.variant = CommandLine.arguments[k + 1]; Promo.W = 1080; Promo.H = 1920
            }
            Task { @MainActor in await Promo.run(out: out); exit(0) }
            return
        }
        // Geliştirici testi: hareket hatırlatıcı mantığı (sanal zamanla, istatistik yazmadan)
        if CommandLine.arguments.contains("--test-move") {
            let m = MoveStore(); m.persist = false; m.minutes = 50; m.quietNights = false; m.enabled = true
            let t0 = Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: Date())!
            func at(_ min: Double, idle: Double) -> String {
                m.tick(idle: idle, now: t0.addingTimeInterval(min * 60))
                return "\(Int(min)). dk (boşta \(Int(idle)) sn): oturma \(m.sittingMinutes) dk, durum \(m.phase), bugün kalkış \(m.stoodToday)"
            }
            print(at(0, idle: 2)); print(at(30, idle: 5)); print(at(49, idle: 3)); print(at(51, idle: 4))
            print(at(56, idle: 240))   // 4 dk uzaklaştı
            print(at(57, idle: 1))     // döndü → aferin
            print(at(70, idle: 2))
            exit(0)
        }
        // Geliştirici testi: güncellemeyi (CENTIK_UPDATE_FEED ile) sormadan kur
        if CommandLine.arguments.contains("--test-update") {
            Task { @MainActor in
                let u = Updater.shared
                if let f = u.failure { print("önceki kurulum:", f) }
                guard let r = await u.check() else { print("güncelleme yok, durum:", u.state); exit(0) }
                print("bulundu:", r.version, "→ kuruluyor")
                await u.install()
                print("durum:", u.state); exit(1)
            }
            return
        }
        // Geliştirici testi: hangi dil seçilirdi
        if CommandLine.arguments.contains("--test-dil") {
            print(Lang.choice.rawValue, L("Türkçe", "English"), Date().formatted(.dateTime.hour().minute().locale(Lang.locale)))
            exit(0)
        }
        // Geliştirici testi: geri bildirim formlarının adresleri
        if CommandLine.arguments.contains("--test-feedback") {
            print(Feedback.bugURL); print(Feedback.ideaURL)
            exit(0)
        }
        // Geliştirici testi: hook kurulumunu verilen kopya dosyada dene
        if CommandLine.arguments.contains("--test-hooks") {
            do {
                try AgentSetup.installClaude(); print("kuruldu:", AgentSetup.claudeInstalled)
                try AgentSetup.installClaude(); print("ikinci kurulum (tekrar etmemeli) tamam")
                if CommandLine.arguments.contains("--ve-kaldir") { try AgentSetup.uninstallClaude(); print("kaldırıldı:", !AgentSetup.claudeInstalled) }
            } catch { print("hata:", error) }
            exit(0)
        }
        if CommandLine.arguments.contains("--snapshot") {
            Task { _ = await Snapshot.runIfRequested(); NSApp.terminate(nil) }
            return
        }
        createPanel()
        PlacesWindow.store = state.places
        if demoMode {
            Demo.run(state: state, screen: targetScreen) { [weak self] open in self?.setOpen(open) }
            return
        }
        Updater.shared.startSchedule()
        state.volume.start()
        state.move.start()
        state.agents.start()
        statusMenu = StatusMenu()
        OnboardingWindow.showIfNeeded()
        TeamPickerWindow.showIfNeeded()
        NotificationCenter.default.addObserver(forName: .marketChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.market.reset() }
        }
        NotificationCenter.default.addObserver(forName: .teamChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.matches.reset() }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        // Fare konumunu yokla: erişilebilirlik izni gerektirmez.
        setPolling(0.05)
    }

    /// Fare çentikten uzaktayken daha seyrek yokla
    private func setPolling(_ interval: TimeInterval) {
        guard timer?.timeInterval != interval else { return }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer?.tolerance = interval * 0.2
    }

    private func pollInterval(mouse: NSPoint, in screen: NSRect) -> TimeInterval {
        if state.isOpen { return 0.05 }
        let energy = EnergyMode.shared
        if !energy.screenOn { return 1 }
        if mouse != lastMouse { lastMouse = mouse; lastMouseMove = Date() }
        if abs(mouse.x - screen.midX) < 450, screen.maxY - mouse.y < 300, mouse.y <= screen.maxY + 1,
           Date().timeIntervalSince(lastMouseMove) < 5 { return 0.05 }
        // Fare uzun süredir duruyorsa (yazı yazma, video) daha da seyrek
        return energy.light || Date().timeIntervalSince(lastMouseMove) > 30 ? 0.3 : 0.15
    }

    /// Çentikli ekranı (dahili ekran) bul; yoksa ana ekranı kullan.
    private var targetScreen: NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func measureNotch(on screen: NSScreen) -> CGSize {
        let top = screen.safeAreaInsets.top
        if top > 0,
           let left = screen.auxiliaryTopLeftArea?.width,
           let right = screen.auxiliaryTopRightArea?.width {
            return CGSize(width: screen.frame.width - left - right, height: top)
        }
        // Çentiksiz ekran: menü çubuğunda sahte bir çentik göster
        return CGSize(width: 190, height: NSStatusBar.system.thickness)
    }

    private func createPanel() {
        let screen = targetScreen
        state.notchSize = measureNotch(on: screen)

        panel = NotchPanel(
            contentRect: panelFrame(on: screen),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar + 1
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.ignoresMouseEvents = true

        let host = NSHostingView(rootView: NotchView().environmentObject(state))
        host.sizingOptions = []
        panel.contentView = host
        panel.orderFrontRegardless()
    }

    private func panelFrame(on screen: NSScreen) -> NSRect {
        screenFrame = screen.frame
        let s = state.openSize
        let w = s.width + 40, h = s.height + 20 // gölge/animasyon payı
        return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
    }

    @objc private func screensChanged() {
        let screen = targetScreen
        state.notchSize = measureNotch(on: screen)
        panel.setFrame(panelFrame(on: screen), display: true)
    }

    private func tick() {
        if demoMode { return }
        if pinnedOpen { if !state.isOpen { setOpen(true) }; return }
        let mouse = NSEvent.mouseLocation
        let top = screenFrame.maxY, mid = screenFrame.midX
        defer { setPolling(pollInterval(mouse: mouse, in: screenFrame)) }

        if !state.isOpen {
            // Çentik alanı (biraz genişletilmiş)
            let n = state.closedSize
            let hot = NSRect(x: mid - n.width / 2 - 10, y: top - n.height - 4,
                             width: n.width + 20, height: n.height + 4)
            if hot.contains(mouse) { setOpen(true) }
        } else {
            let o = state.openSize
            let area = NSRect(x: mid - o.width / 2, y: top - o.height,
                              width: o.width, height: o.height).insetBy(dx: -12, dy: -12)
            if area.contains(mouse) {
                closeWorkItem?.cancel(); closeWorkItem = nil
            } else if closeWorkItem == nil {
                let item = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated { self?.setOpen(false) }
                }
                closeWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: item)
            }
        }
    }

    private func setOpen(_ open: Bool) {
        closeWorkItem = nil
        guard state.isOpen != open else { return }
        panel.ignoresMouseEvents = !open
        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
            state.isOpen = open
        }
        if open {
            NotificationCenter.default.post(name: .notchOpened, object: nil)
            if state.prefs.isEnabled(.kur) { state.market.refreshIfNeeded() }
            state.agenda.refreshStatus(); state.agenda.reload(); state.agenda.refreshGoogleIfNeeded()
            if state.prefs.isEnabled(.futbol) { state.matches.refreshIfNeeded() }
            if state.prefs.isEnabled(.hava) { state.weather.refreshIfNeeded() }
            if state.prefs.isEnabled(.ai) && AgentSetup.claudeInstalled { state.agents.usage.refreshIfNeeded() }
            if state.prefs.isEnabled(.yol) { state.places.refreshIfNeeded() }
        }
    }
}
