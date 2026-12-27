import AppKit
import SwiftUI

/// Arayüz dili. Her metin kodda iki dilde yan yana durur: `L("Bugün", "Today")`
func L(_ tr: String, _ en: String) -> String { Lang.isTurkish ? tr : en }

enum Lang: String, CaseIterable {
    case auto, tr, en

    static let key = "app.language"

    /// Kayıtlı seçim. İlk çalıştırmada kaydedilir: İngilizce gelmeden önce Çentik'i kullananlar
    /// macOS'ları İngilizce olsa da Türkçe kalır, yeni kullanıcılar sistem dilini izler.
    static var choice: Lang {
        let d = UserDefaults.standard
        if let c = d.string(forKey: key).flatMap(Lang.init(rawValue:)) { return c }
        let first: Lang = d.bool(forKey: "prefs.onboarded") ? .tr : .auto
        d.set(first.rawValue, forKey: key)
        return first
    }

    /// macOS'un Çentik adına gösterdiği pencereler (izin soruları, renk seçici) de aynı dilde olsun:
    /// uygulamaya özel dil, Sistem Ayarları'ndaki gibi AppleLanguages ile belirlenir
    static func syncSystemLanguage(_ l: Lang = choice) {
        let d = UserDefaults.standard, k = "AppleLanguages"
        if l == .auto { return }
        if d.stringArray(forKey: k)?.first?.hasPrefix(l.rawValue) != true { d.set([l.rawValue], forKey: k) }
    }

    /// Uygulama açıkken değişmez; seçim değişince Çentik yeniden açılır.
    /// `--dil tr|en` ile geçici olarak seçilebilir (ekran görüntüsü, test).
    static let isTurkish: Bool = {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--dil"), i + 1 < a.count { return a[i + 1] != "en" }
        if a.contains("--promo") || a.contains("--demo") { return true }   // tanıtım videoları Türkçe
        switch choice {
        case .tr: return true
        case .en: return false
        case .auto: return Locale.preferredLanguages.first?.hasPrefix("tr") ?? true
        }
    }()

    /// Tarih ve sayı biçimi. İngilizcede en_GB: saatler 24 saatlik gösterilir
    static let locale = Locale(identifier: isTurkish ? "tr_TR" : "en_GB")

    var title: String {
        switch self {
        case .auto: return L("Otomatik (macOS dili)", "Automatic (macOS language)")
        case .tr: return "Türkçe"
        case .en: return "English"
        }
    }

    /// Seçimi kaydet ve Çentik'i yeni dille yeniden aç
    @MainActor static func select(_ l: Lang) {
        guard l != choice else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh",
                       String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        guard (try? p.run()) != nil else { return }
        // Seçimi ancak yeniden açılış hazırsa kaydet
        UserDefaults.standard.set(l.rawValue, forKey: key)
        if l == .auto { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        syncSystemLanguage(l)
        NSApp.terminate(nil)
    }
}

struct LanguageSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Dil", "Language")).font(.headline)
            HStack(spacing: 8) {
                ForEach(Lang.allCases, id: \.self) { l in
                    Button { Lang.select(l) } label: {
                        Text(l.title).font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Lang.choice == l ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.07)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(L("Seçince Çentik kapanıp yeni dille açılır.", "Çentik restarts in the new language."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
