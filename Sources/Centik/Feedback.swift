import AppKit
import SwiftUI

/// Geri bildirim: GitHub'daki hazır formu, sürüm bilgileri doldurulmuş olarak tarayıcıda açar.
/// Kendiliğinden hiçbir şey gönderilmez; kullanıcı formu görür ve kendisi yollar.
@MainActor
enum Feedback {
    static let repo = "https://github.com/mahmutceelik/centik"

    static func reportBug() { NSWorkspace.shared.open(bugURL) }
    static func suggest() { NSWorkspace.shared.open(ideaURL) }

    static var bugURL: URL {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return form("hata.yml", ["surum": version, "macos": system])
    }

    static var ideaURL: URL { form("ozellik.yml", [:]) }

    /// "macOS 27.2.0, Mac15,12, Apple Silicon"
    static var system: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        // Rosetta altında da gerçek işlemciyi söyler (derleme mimarisini değil)
        var arm: Int32 = 0, size = MemoryLayout<Int32>.size
        let chip = sysctlbyname("hw.optional.arm64", &arm, &size, nil, 0) == 0 && arm == 1 ? "Apple Silicon" : "Intel"
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion), \(model), \(chip)"
    }

    private static var model: String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "Mac" }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buf, &size, nil, 0) == 0 else { return "Mac" }
        return String(cString: buf)
    }

    /// Alan adları .github/ISSUE_TEMPLATE içindeki formların id'leriyle aynı olmalı
    private static func form(_ template: String, _ fields: [String: String]) -> URL {
        var c = URLComponents(string: repo + "/issues/new")!
        c.queryItems = [URLQueryItem(name: "template", value: template)]
            + fields.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }
}

/// Ayarlar'ın altındaki yardım bölümü. Çıkış burada da var: menü çubuğu doluysa macOS
/// Çentik'in simgesini çentiğin arkasında gizleyebiliyor.
struct FeedbackSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Yardım ve geri bildirim", "Help and feedback")).font(.headline)
            Text(L("Form tarayıcıda açılır; Çentik ve macOS sürümün yazılı gelir, sen göndermeden hiçbir şey paylaşılmaz. GitHub hesabı gerekir.", "The form opens in your browser with your Çentik and macOS versions filled in. Nothing is shared until you send it. You need a GitHub account."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L("Sorun bildir", "Report a problem")) { Feedback.reportBug() }
                Button(L("Öneri yaz", "Suggest an idea")) { Feedback.suggest() }
                Spacer()
                Button(L("Çentik'ten Çık", "Quit Çentik")) { NSApp.terminate(nil) }
            }
        }
    }
}
