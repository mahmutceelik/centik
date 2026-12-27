import AppKit
import SwiftUI

/// Uygulama içi güncelleme: GitHub'daki son sürüme bakar, tek tıkla indirir, doğrular, değiştirir ve yeniden açar.
/// İndirme uygulamanın içinden yapıldığı için macOS karantina işareti koymaz; güncellemelerde "Yine de Aç" çıkmaz.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    nonisolated static let repo = "mahmutceelik/centik"

    struct Release: Equatable {
        let version: String
        let notes: String
        let dmg: URL
        let page: URL
    }

    enum State: Equatable { case idle, checking, downloading, installing, failed(String) }

    @Published private(set) var available: Release?
    @Published private(set) var state: State = .idle
    @Published private(set) var lastCheck: Date?
    /// Son kurulum hatası; panel rozetinde gösterilir, yeni bir deneme başlayınca temizlenir
    @Published private(set) var failure: String?
    @Published var autoCheck: Bool { didSet { UserDefaults.standard.set(autoCheck, forKey: "update.auto") } }

    private var timer: Timer?

    var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    private init() {
        autoCheck = UserDefaults.standard.object(forKey: "update.auto") as? Bool ?? true
        // Önceki açılışta kurulum başlatıldıysa sonucuna bak: sürüm hâlâ eskiyse kurulum tamamlanamamış
        let d = UserDefaults.standard
        if let pending = d.string(forKey: "update.pending") {
            d.removeObject(forKey: "update.pending")
            if Self.isNewer(pending, than: current) {
                fail(L("Çentik \(pending) kurulamadı, eski sürüm açık kaldı. Ayrıntı: ~/Library/Logs/Centik-update.log", "Couldn't install Çentik \(pending), so the old version is still running. Details: ~/Library/Logs/Centik-update.log"))
            }
        }
    }

    static let logPath = NSHomeDirectory() + "/Library/Logs/Centik-update.log"

    private func fail(_ message: String) {
        state = .failed(message)
        failure = message
    }

    /// Açılıştan kısa süre sonra ve 6 saatte bir kontrol
    func startSchedule() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.autoCheck else { return }
            Task { await self.check() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.autoCheck else { return }
                Task { await self.check() }
            }
        }
    }

    /// "1.2.10" > "1.2.9"
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }, pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    @discardableResult
    func check() async -> Release? {
        guard state != .downloading, state != .installing else { return available }
        state = .checking
        defer { if state == .checking { state = .idle } }
        // Test için: CENTIK_UPDATE_FEED aynı biçimde bir JSON'a işaret edebilir
        let feed = ProcessInfo.processInfo.environment["CENTIK_UPDATE_FEED"]
            ?? "https://api.github.com/repos/\(Self.repo)/releases/latest"
        var req = URLRequest(url: URL(string: feed)!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Centik-Updater", forHTTPHeaderField: "User-Agent")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        var j: [String: Any]
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           json["tag_name"] is String {
            j = json
        } else if ProcessInfo.processInfo.environment["CENTIK_UPDATE_FEED"] == nil, let fb = await Self.fallbackRelease() {
            // API sınırına takıldık (IP başına saatte 60 istek; ortak IP'lerde hızla dolar) → API'siz yol
            j = fb
        } else {
            state = .failed(L("Güncelleme bilgisi alınamadı", "Couldn't check for updates")); return nil
        }
        let tag = j["tag_name"] as! String
        lastCheck = Date()
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let assets = j["assets"] as? [[String: Any]] ?? []
        let dmgURL = assets.first { ($0["name"] as? String) == "Centik.dmg" }?["browser_download_url"] as? String
            ?? assets.first { (($0["name"] as? String) ?? "").hasSuffix(".dmg") }?["browser_download_url"] as? String
        guard Self.isNewer(version, than: current), let dmgURL, let dmg = URL(string: dmgURL) else {
            available = nil; return nil
        }
        let notes = (j["body"] as? String ?? "")
            .replacingOccurrences(of: "**", with: "")
            .components(separatedBy: "\n").filter { !$0.hasPrefix("🌐") && !$0.isEmpty }
            .prefix(10).joined(separator: "\n")
        let r = Release(version: version, notes: notes, dmg: dmg,
                        page: URL(string: j["html_url"] as? String ?? "https://github.com/\(Self.repo)/releases")!)
        available = r
        return r
    }

    /// API'ye gerek olmadan son sürümü bulur: github.com/…/releases/latest → …/releases/tag/vX.Y.Z yönlendirmesi.
    /// API yanıtıyla aynı biçimde sözlük döndürür (sürüm notları olmadan).
    nonisolated static func fallbackRelease() async -> [String: Any]? {
        var req = URLRequest(url: URL(string: "https://github.com/\(repo)/releases/latest")!)
        req.httpMethod = "HEAD"
        req.setValue("Centik-Updater", forHTTPHeaderField: "User-Agent")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (_, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let final = http.url, final.path.contains("/releases/tag/") else { return nil }
        let tag = final.lastPathComponent
        guard tag.hasPrefix("v"), tag.dropFirst().split(separator: ".").allSatisfy({ Int($0) != nil }) else { return nil }
        return [
            "tag_name": tag,
            "html_url": final.absoluteString,
            "body": "",
            "assets": [["name": "Centik.dmg",
                        "browser_download_url": "https://github.com/\(repo)/releases/download/\(tag)/Centik.dmg"]],
        ]
    }

    /// Kullanıcıya sor, onay verirse kur
    func promptAndInstall() {
        guard let r = available else { return }
        let alert = NSAlert()
        alert.messageText = L("Çentik \(r.version) hazır", "Çentik \(r.version) is ready")
        var info = L("Şu anki sürüm: \(current)", "Current version: \(current)")
        if let f = failure { info += L("\n\n⚠️ Son deneme başarısız oldu: \(f)", "\n\n⚠️ The last attempt failed: \(f)") }
        if !r.notes.isEmpty { info += "\n\n\(r.notes.prefix(600))" }
        alert.informativeText = info
        alert.addButton(withTitle: failure == nil ? L("Şimdi güncelle", "Update now") : L("Tekrar dene", "Try again"))
        alert.addButton(withTitle: L("Sonra", "Later"))
        alert.addButton(withTitle: L("Sürüm notları", "Release notes"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: Task { await install() }
        case .alertThirdButtonReturn: NSWorkspace.shared.open(r.page)
        default: break
        }
    }

    // MARK: Kurulum

    func install() async {
        guard let r = available else { return }
        let target = Bundle.main.bundleURL
        let dir = target.deletingLastPathComponent()
        failure = nil
        guard FileManager.default.isWritableFile(atPath: dir.path) else {
            fail(L("\(dir.path) klasörüne yazılamıyor; yeni sürümü elle indirip kurman gerekiyor.", "Can't write to \(dir.path); please download and install the new version yourself."))
            NSWorkspace.shared.open(r.page); return
        }
        state = .downloading
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("centik-update-\(UUID().uuidString.prefix(8))")
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let dmgPath = work.appendingPathComponent("Centik.dmg")
        do {
            let (tmp, _) = try await URLSession.shared.download(from: r.dmg)
            try FileManager.default.moveItem(at: tmp, to: dmgPath)
        } catch {
            try? FileManager.default.removeItem(at: work)
            fail(L("İndirilemedi: \(error.localizedDescription)", "Download failed: \(error.localizedDescription)")); return
        }

        state = .installing
        let result: Result<URL, UpdateFailure> = await Task.detached { [current = self.current] in
            let mount = work.appendingPathComponent("mnt").path
            func sh(_ path: String, _ args: [String]) -> (Int32, String) {
                let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
                let out = Pipe(); p.standardOutput = out; p.standardError = out
                do { try p.run() } catch { return (-1, "\(error)") }
                p.waitUntilExit()
                return (p.terminationStatus, String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
            }
            let att = sh("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noverify", "-mountpoint", mount, dmgPath.path])
            guard att.0 == 0 else { return .failure(UpdateFailure(message: L("Disk görüntüsü açılamadı", "Couldn't open the disk image"))) }
            defer { _ = sh("/usr/bin/hdiutil", ["detach", mount, "-force"]) }
            guard let appName = (try? FileManager.default.contentsOfDirectory(atPath: mount))?.first(where: { $0.hasSuffix(".app") }) else {
                return .failure(UpdateFailure(message: L("Güncellemede uygulama bulunamadı", "The update doesn't contain the app")))
            }
            let src = URL(fileURLWithPath: mount).appendingPathComponent(appName)
            // Doğrulama: aynı uygulama mı, daha yeni mi, imzası sağlam mı
            guard let info = NSDictionary(contentsOf: src.appendingPathComponent("Contents/Info.plist")),
                  info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  let v = info["CFBundleShortVersionString"] as? String, Updater.isNewer(v, than: current) else {
                return .failure(UpdateFailure(message: L("İndirilen dosya Çentik'in yeni bir sürümü değil; kurulmadı", "The download isn't a newer version of Çentik, so it wasn't installed")))
            }
            guard sh("/usr/bin/codesign", ["--verify", "--deep", "--strict", src.path]).0 == 0 else {
                return .failure(UpdateFailure(message: L("İmza doğrulanamadı; kurulmadı", "Couldn't verify the signature, so it wasn't installed")))
            }
            let staged = work.appendingPathComponent(appName)
            guard sh("/usr/bin/ditto", [src.path, staged.path]).0 == 0 else { return .failure(UpdateFailure(message: L("Kopyalanamadı", "Couldn't copy the app"))) }
            return .success(staged)
        }.value

        switch result {
        case .failure(let f): try? FileManager.default.removeItem(at: work); fail(f.message)
        case .success(let staged): relaunch(replacing: target, with: staged)
        }
    }

    /// Uygulama kapandıktan sonra eskisini yenisiyle değiştirip açan küçük betik.
    /// Eskisi önce yedeğe alınır; yenisi yerine konamazsa yedek geri konur ve eski sürüm açılır.
    /// Her adım ~/Library/Logs/Centik-update.log dosyasına yazılır.
    private func relaunch(replacing target: URL, with staged: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let q = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let work = staged.deletingLastPathComponent()
        let backup = work.appendingPathComponent("eski-" + target.lastPathComponent)
        let script = """
        T=\(q(target.path)); N=\(q(staged.path)); B=\(q(backup.path)); W=\(q(work.path))
        exec >>\(q(Self.logPath)) 2>&1
        echo "--- $(date '+%Y-%m-%d %H:%M:%S') güncelleme: \(current) → yeni sürüm"
        i=0; while kill -0 \(pid) 2>/dev/null; do sleep 0.2; i=$((i+1)); [ $i -gt 300 ] && { echo "uygulama kapanmadı, vazgeçildi"; exit 1; }; done
        rm -rf "$B"
        if ! mv "$T" "$B"; then
            echo "eski sürüm yerinden alınamadı; dokunulmadı"; open "$T"; exit 1
        fi
        if mv "$N" "$T"; then
            xattr -dr com.apple.quarantine "$T" 2>/dev/null
            echo "kuruldu"; open "$T"; rm -rf "$W"
        else
            echo "yeni sürüm yerine konamadı; eski sürüm geri yükleniyor"
            rm -rf "$T"; mv "$B" "$T" && open "$T"
            exit 1
        fi
        """
        // Kendi oturumunda başlat (setsid): uygulama giriş öğesi olarak açılmışsa da kapanırken betik öldürülmez
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
        let args = ["/bin/sh", "-c", script]
        var argv: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var child: pid_t = 0
        guard posix_spawn(&child, "/bin/sh", nil, &attr, &argv, environ) == 0 else {
            fail(L("Yeniden başlatılamadı", "Couldn't restart")); return
        }
        if let v = available?.version { UserDefaults.standard.set(v, forKey: "update.pending") }
        NSApp.terminate(nil)
    }
}

struct UpdateFailure: Error { let message: String }

// MARK: - Görünümler

/// Panel başlığında küçük rozet
struct UpdateBadge: View {
    @ObservedObject var updater = Updater.shared
    var body: some View {
        if let r = updater.available {
            let busy = updater.state == .downloading || updater.state == .installing
            let failed = updater.failure != nil && !busy
            let tint: Color = failed ? .orange : .green
            Button { updater.promptAndInstall() } label: {
                HStack(spacing: 4) {
                    Image(systemName: busy ? "arrow.down.circle" : failed ? "exclamationmark.triangle.fill" : "arrow.up.circle.fill")
                    Text(updater.state == .downloading ? L("İndiriliyor…", "Downloading…") : updater.state == .installing ? L("Kuruluyor…", "Installing…")
                         : failed ? L("Güncellenemedi", "Update failed") : r.version)
                }
                .font(.system(size: 10, weight: .bold))
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Capsule().fill(tint.opacity(0.25)))
                .foregroundStyle(tint)
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .help(failed ? L("Çentik \(r.version) kurulamadı: \(updater.failure ?? "") — tekrar denemek için tıkla", "Couldn't install Çentik \(r.version): \(updater.failure ?? "") — click to try again")
                         : L("Yeni sürüm: Çentik \(r.version) — güncellemek için tıkla", "New version: Çentik \(r.version) — click to update"))
        }
    }
}

/// Ayarlar bölümü
struct UpdateSettings: View {
    @ObservedObject var updater = Updater.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Güncellemeler", "Updates")).font(.headline)
            HStack {
                Text(L("Sürüm \(updater.current)", "Version \(updater.current)")).foregroundStyle(.secondary)
                Spacer()
                if let r = updater.available {
                    Button(L("Çentik \(r.version)'a güncelle", "Update to Çentik \(r.version)")) { updater.promptAndInstall() }
                } else {
                    Button(updater.state == .checking ? L("Denetleniyor…", "Checking…") : L("Şimdi denetle", "Check now")) { Task { await updater.check() } }
                        .disabled(updater.state == .checking)
                }
            }
            Button { updater.autoCheck.toggle() } label: {
                HStack(spacing: 10) { CheckMark(on: updater.autoCheck); Text(L("Güncellemeleri otomatik denetle", "Check for updates automatically")); Spacer() }
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            switch updater.state {
            case .failed(let m): Text(m).font(.caption).foregroundStyle(.red).textSelection(.enabled)
            case .downloading: Text(L("İndiriliyor…", "Downloading…")).font(.caption).foregroundStyle(.secondary)
            case .installing: Text(L("Kuruluyor, Çentik birazdan yeniden açılacak…", "Installing, Çentik will reopen in a moment…")).font(.caption).foregroundStyle(.secondary)
            default:
                if updater.available == nil, let l = updater.lastCheck {
                    Text(L("Güncel ✓ (son denetim \(l.formatted(.dateTime.hour().minute().locale(Lang.locale))))", "Up to date ✓ (checked \(l.formatted(.dateTime.hour().minute().locale(Lang.locale))))"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
