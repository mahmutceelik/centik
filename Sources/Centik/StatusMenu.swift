import AppKit
import ServiceManagement

/// Menü çubuğu simgesi: girişte başlat, ayarlar, çıkış.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let loginItem = NSMenuItem(title: "Girişte Başlat", action: #selector(toggleLogin), keyEquivalent: "")
    private let updateItem = NSMenuItem(title: "Güncellemeleri Denetle…", action: #selector(update), keyEquivalent: "")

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
        let settings = NSMenuItem(title: "Ayarlar…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let tour = NSMenuItem(title: "Tanıtım Turu…", action: #selector(openTour), keyEquivalent: "")
        tour.target = self
        menu.addItem(tour)
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(.separator())
        let bug = NSMenuItem(title: "Sorun Bildir…", action: #selector(reportBug), keyEquivalent: "")
        bug.target = self
        menu.addItem(bug)
        let idea = NSMenuItem(title: "Öneri Yaz…", action: #selector(suggest), keyEquivalent: "")
        idea.target = self
        menu.addItem(idea)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Çentik'ten Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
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
                a.messageText = "Çentik güncel ✓"
                a.informativeText = "Kullandığın sürüm (\(u.current)) en yenisi."
                NSApp.activate(ignoringOtherApps: true); a.runModal()
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if let r = Updater.shared.available { updateItem.title = "⬆︎ Çentik \(r.version)'a güncelle…" }
        else { updateItem.title = "Güncellemeleri Denetle…" }
        switch SMAppService.mainApp.status {
        case .enabled: loginItem.state = .on; loginItem.title = "Girişte Başlat"
        case .requiresApproval: loginItem.state = .mixed; loginItem.title = "Girişte Başlat (onay bekliyor…)"
        default: loginItem.state = .off; loginItem.title = "Girişte Başlat"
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
            alert.messageText = "Girişte başlatma ayarlanamadı"
            alert.informativeText = "Çentik'i Uygulamalar klasörüne taşıyıp tekrar dene.\n\n\(error.localizedDescription)"
            alert.runModal()
        }
    }
}
