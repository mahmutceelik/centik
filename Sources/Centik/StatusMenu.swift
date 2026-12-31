import AppKit
import ServiceManagement

/// Menü çubuğu simgesi: girişte başlat, ayarlar, çıkış.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let loginItem = NSMenuItem(title: L("Girişte Başlat", "Start at Login"), action: #selector(toggleLogin), keyEquivalent: "")
    private let updateItem = NSMenuItem(title: L("Güncellemeleri Denetle…", "Check for Updates…"), action: #selector(update), keyEquivalent: "")

    override init() {
        super.init()
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "Çentik")
            button.image?.isTemplate = true
        }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let menu = NSMenu()
        menu.delegate = self
        let title = NSMenuItem(title: "Çentik \(version)", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        updateItem.target = self
        menu.addItem(updateItem)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: L("Ayarlar…", "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let tour = NSMenuItem(title: L("Tanıtım Turu…", "Take the Tour…"), action: #selector(openTour), keyEquivalent: "")
        tour.target = self
        menu.addItem(tour)
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(.separator())
        let bug = NSMenuItem(title: L("Sorun Bildir…", "Report a Problem…"), action: #selector(reportBug), keyEquivalent: "")
        bug.target = self
        menu.addItem(bug)
        let idea = NSMenuItem(title: L("Öneri Yaz…", "Suggest an Idea…"), action: #selector(suggest), keyEquivalent: "")
        idea.target = self
        menu.addItem(idea)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L("Çentik'ten Çık", "Quit Çentik"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        item.menu = menu

        enableOnFirstLaunch()
    }

    /// Uygulamalar klasöründen ilk kez açıldığında girişte başlatmayı otomatik aç.
    private func enableOnFirstLaunch() {
        let key = "login.autoEnabled"
        guard !UserDefaults.standard.bool(forKey: key),
              Bundle.main.bundlePath.hasPrefix("/Applications/") else { return }
        UserDefaults.standard.set(true, forKey: key)
        try? SMAppService.mainApp.register()
    }

    @objc private func update() {
        let u = Updater.shared
        if u.available != nil { u.promptAndInstall(); return }
        Task { @MainActor in
            if await u.check() != nil { u.promptAndInstall() }
            else {
                let a = NSAlert()
                a.messageText = L("Çentik güncel ✓", "Çentik is up to date ✓")
                a.informativeText = L("Kullandığın sürüm (\(u.current)) en yenisi.", "You have the latest version (\(u.current)).")
                NSApp.activate(ignoringOtherApps: true); a.runModal()
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if let r = Updater.shared.available { updateItem.title = L("⬆︎ Çentik \(r.version)'a güncelle…", "⬆︎ Update to Çentik \(r.version)…") }
        else { updateItem.title = L("Güncellemeleri Denetle…", "Check for Updates…") }
        switch SMAppService.mainApp.status {
        case .enabled: loginItem.state = .on; loginItem.title = L("Girişte Başlat", "Start at Login")
        case .requiresApproval: loginItem.state = .mixed; loginItem.title = L("Girişte Başlat (onay bekliyor…)", "Start at Login (needs approval…)")
        default: loginItem.state = .off; loginItem.title = L("Girişte Başlat", "Start at Login")
        }
    }

    @objc private func openTour() { OnboardingWindow.show() }
    @objc private func reportBug() { Feedback.reportBug() }
    @objc private func suggest() { Feedback.suggest() }
    @objc private func openSettings() { SettingsWindow.show() }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = L("Girişte başlatma ayarlanamadı", "Couldn't change start at login")
            alert.informativeText = L("Çentik'i Uygulamalar klasörüne taşıyıp tekrar dene.\n\n\(error.localizedDescription)", "Move Çentik to the Applications folder and try again.\n\n\(error.localizedDescription)")
            alert.runModal()
        }
    }
}
