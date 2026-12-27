import AppKit

// Paketin dili ilk kullanımda belirlenir; izin pencereleri ilk açılışta da doğru dilde olsun diye en başta.
// Görüntü, test ve tanıtım kipleri ayarlara dokunmaz
if !CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }) { Lang.syncSystemLanguage() }

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // Dock'ta simge yok
    withExtendedLifetime(delegate) { app.run() }
}
