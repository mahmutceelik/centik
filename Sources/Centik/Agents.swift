import AppKit
import Network
import SwiftUI

/// Yapay zekâ ajanları (Claude Code, Codex) çentikte: ne yapıyor, onay mı bekliyor, bitti mi.
/// Ajanların "hook" mekanizması olayları yalnızca bu Mac'teki Çentik'e (127.0.0.1) gönderir.
@MainActor
final class AgentStore: ObservableObject {
    nonisolated static let port: UInt16 = 47391

    enum State: Equatable { case working, waiting, done }

    struct Step: Identifiable, Equatable { let id = UUID(); let date: Date; let text: String; let icon: String }

    struct Session: Identifiable, Equatable {
        let id: String
        var agent: String          // "Claude Code" / "Codex"
        var project: String
        var state: State
        var detail: String
        var updated: Date
        var steps: [Step]
    }

    @Published private(set) var sessions: [Session] = [] { didSet { scheduleExpiry() } }
    /// Sekmede kullanım mı canlı durum mu gösterilsin
    @Published var showUsage = false
    let usage = ClaudeUsageStore()
    @Published private(set) var listening = false
    @Published private(set) var lastError: String?

    private var listener: NWListener?
    private var expiry: Timer?

    /// En son hareketli oturum
    var current: Session? { sessions.max { $0.updated < $1.updated } }

    /// Kapalı çentikte gösterilecek mi (bitti/onay bekliyor kısa süre, çalışıyor sürekli)
    var activity: Session? {
        guard let s = current else { return nil }
        return Date().timeIntervalSince(s.updated) < Self.visibleSeconds(s.state) ? s : nil
    }
    private static func visibleSeconds(_ st: State) -> TimeInterval { st == .done ? 8 : 600 }

    /// Rozetin süresi dolunca görünümü bir kez yenile (sürekli yoklamadan)
    private func scheduleExpiry() {
        expiry?.invalidate(); expiry = nil
        guard let s = current else { return }
        let left = Self.visibleSeconds(s.state) - Date().timeIntervalSince(s.updated)
        guard left > 0 else { return }
        expiry = Timer.scheduledTimer(withTimeInterval: left + 0.1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.objectWillChange.send() }
        }
    }
    var needsAttention: Bool {
        guard let a = activity else { return false }
        return a.state == .waiting || a.state == .done
    }

    func start() {
        guard listener == nil else { return }
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.stateUpdateHandler = { [weak self] st in
                MainActor.assumeIsolated {
                    switch st {
                    case .ready: self?.listening = true
                    case .failed(let e): self?.listening = false; self?.lastError = L("Dinleyici başlatılamadı: \(e)", "Couldn't start the listener: \(e)")
                    default: break
                    }
                }
            }
            l.start(queue: .main)
            listener = l
        } catch { lastError = L("Dinleyici başlatılamadı: \(error.localizedDescription)", "Couldn't start the listener: \(error.localizedDescription)") }
    }

    nonisolated private func accept(_ c: NWConnection) {
        c.start(queue: .main)
        receive(c, buffer: Data())
    }

    /// Basit HTTP: başlıkları ve Content-Length kadar gövdeyi oku
    nonisolated private func receive(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, done, _ in
            var buf = buffer
            if let data { buf.append(data) }
            if let range = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buf[..<range.lowerBound], as: UTF8.self)
                let len = head.split(separator: "\r\n").first { $0.lowercased().hasPrefix("content-length:") }
                    .flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
                let body = buf[range.upperBound...]
                if body.count >= len || done {
                    let path = head.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
                    let json = (try? JSONSerialization.jsonObject(with: Data(body))) as? [String: Any] ?? [:]
                    c.send(content: Data("HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n".utf8),
                           completion: .contentProcessed { _ in c.cancel() })
                    MainActor.assumeIsolated { self?.handle(path: path, json: json) }
                    return
                }
            }
            if done || buf.count > 2_000_000 { c.cancel(); return }
            self?.receive(c, buffer: buf)
        }
    }

    // MARK: Olaylar

    func handle(path: String, json: [String: Any]) {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return }
        let agent = parts[0] == "codex" ? "Codex" : "Claude Code"
        let event = parts[1]
        let sid = (json["session_id"] as? String) ?? (json["thread-id"] as? String) ?? agent
        let cwd = (json["cwd"] as? String) ?? ""
        let project = cwd.isEmpty ? agent : (cwd as NSString).lastPathComponent

        var s = sessions.first { $0.id == sid } ?? Session(id: sid, agent: agent, project: project, state: .working,
                                                           detail: L("Başladı", "Started"), updated: Date(), steps: [])
        if !cwd.isEmpty { s.project = project }

        switch event {
        case "UserPromptSubmit":
            showUsage = false
            s.state = .working; s.detail = L("Düşünüyor…", "Thinking…"); s.steps = []
            add(&s, L("Yeni görev", "New task"), "text.bubble")
        case "PreToolUse":
            let (text, icon) = Self.describe(tool: json["tool_name"] as? String ?? "", input: json["tool_input"] as? [String: Any] ?? [:])
            s.state = .working; s.detail = text
            add(&s, text, icon)
        case "Notification":
            let msg = (json["message"] as? String ?? "").lowercased()
            s.state = .waiting
            s.detail = msg.contains("permission") ? L("İzin bekliyor", "Needs permission") : msg.contains("waiting") ? L("Yanıtını bekliyor", "Waiting for your reply") : L("Seni bekliyor", "Waiting for you")
            add(&s, s.detail, "hand.raised.fill")
            chime("Ping")
        case "Stop", "notify":
            s.state = .done; s.detail = L("Bitti", "Done")
            add(&s, L("Tamamlandı", "Completed"), "checkmark.circle.fill")
            chime("Glass")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.usage.refresh() }
        case "SessionEnd":
            sessions.removeAll { $0.id == sid }; return
        default:
            return
        }
        s.updated = Date()
        sessions.removeAll { $0.id == sid }
        sessions.append(s)
        sessions = Array(sessions.suffix(6))
    }

    private func add(_ s: inout Session, _ text: String, _ icon: String) {
        if s.steps.last?.text == text { return }
        s.steps.append(Step(date: Date(), text: text, icon: icon))
        s.steps = Array(s.steps.suffix(12))
    }

    private func chime(_ name: String) {
        guard UserDefaults.standard.object(forKey: "agents.sound") as? Bool ?? true else { return }
        NSSound(named: name)?.play()
    }

    static func describe(tool: String, input: [String: Any]) -> (String, String) {
        let file = ((input["file_path"] as? String) ?? (input["path"] as? String)).map { ($0 as NSString).lastPathComponent }
        switch tool {
        case "Read": return (L("Okuyor: \(file ?? "dosya")", "Reading: \(file ?? "file")"), "doc.text")
        case "Edit", "MultiEdit": return (L("Düzenliyor: \(file ?? "dosya")", "Editing: \(file ?? "file")"), "pencil")
        case "Write": return (L("Yazıyor: \(file ?? "dosya")", "Writing: \(file ?? "file")"), "square.and.pencil")
        case "NotebookEdit": return (L("Not defteri düzenliyor", "Editing notebook"), "pencil")
        case "Bash":
            let cmd = (input["command"] as? String ?? "").split(separator: "\n").first.map(String.init) ?? ""
            return (L("Komut: \(cmd.prefix(36))", "Command: \(cmd.prefix(36))"), "terminal")
        case "Grep", "Glob": return (L("Kodda arıyor", "Searching code"), "magnifyingglass")
        case "WebFetch", "WebSearch": return (L("Web'de arıyor", "Searching the web"), "globe")
        case "Task", "Agent": return (L("Alt görev çalıştırıyor", "Running a subtask"), "person.2")
        case "TodoWrite": return (L("Plan yapıyor", "Planning"), "checklist")
        default:
            return (tool.hasPrefix("mcp__") ? L("Araç: \(tool.split(separator: "_").last ?? "")", "Tool: \(tool.split(separator: "_").last ?? "")") : L("Çalışıyor: \(tool)", "Running: \(tool)"), "gearshape")
        }
    }

    /// Ekran görüntüsü modu
    func setDemo(_ s: [Session]) { sessions = s }
}

// MARK: - Kurulum (hook ekleme / kaldırma)

enum AgentSetup {
    static let marker = "127.0.0.1:\(AgentStore.port)"
    static let claudeEvents = ["UserPromptSubmit", "PreToolUse", "Notification", "Stop", "SessionEnd"]
    static var claudeSettings: URL {
        if let t = ProcessInfo.processInfo.environment["CENTIK_TEST_CLAUDE_SETTINGS"] { return URL(fileURLWithPath: t) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }
    static var codexConfig: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/config.toml") }

    static func hookCommand(_ event: String) -> String {
        "curl -s -m 1 --data-binary @- http://\(marker)/claude/\(event) >/dev/null 2>&1 || true"
    }

    static var claudeInstalled: Bool {
        (try? String(contentsOf: claudeSettings, encoding: .utf8))?.contains(marker) ?? false
    }
    static var codexInstalled: Bool {
        (try? String(contentsOf: codexConfig, encoding: .utf8))?.contains(marker) ?? false
    }

    /// Claude Code ayarlarına Çentik hook'larını ekler (önce yedek alır, varsa eskilerini değiştirir)
    @discardableResult
    static func installClaude() throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: claudeSettings), !data.isEmpty {
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw NSError(domain: "Centik", code: 1, userInfo: [NSLocalizedDescriptionKey: L("settings.json okunamadı", "Couldn't read settings.json")])
            }
            root = obj
            let backup = claudeSettings.appendingPathExtension("centik-yedek")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: claudeSettings, to: backup)
        }
        var hooks = stripped(root["hooks"] as? [String: Any] ?? [:])
        for e in claudeEvents {
            var list = hooks[e] as? [[String: Any]] ?? []
            var entry: [String: Any] = ["hooks": [["type": "command", "command": hookCommand(e)]]]
            if e == "PreToolUse" { entry["matcher"] = "*" }
            list.append(entry)
            hooks[e] = list
        }
        root["hooks"] = hooks
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try out.write(to: claudeSettings, options: .atomic)
        return claudeSettings
    }

    static func uninstallClaude() throws {
        guard let data = try? Data(contentsOf: claudeSettings),
              var root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let hooks = stripped(root["hooks"] as? [String: Any] ?? [:])
        if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try out.write(to: claudeSettings, options: .atomic)
    }

    /// Çentik'in eklediği hook girdilerini çıkarır, kullanıcının kendi hook'larına dokunmaz
    private static func stripped(_ hooks: [String: Any]) -> [String: Any] {
        var h = hooks
        for (event, value) in hooks {
            guard let list = value as? [[String: Any]] else { continue }
            let kept = list.compactMap { entry -> [String: Any]? in
                var e = entry
                let inner = (entry["hooks"] as? [[String: Any]] ?? []).filter { !(($0["command"] as? String) ?? "").contains(marker) }
                if inner.isEmpty { return nil }
                e["hooks"] = inner
                return e
            }
            if kept.isEmpty { h.removeValue(forKey: event) } else { h[event] = kept }
        }
        return h
    }

    /// Codex: config.toml'a notify satırı ekler (zaten başka bir notify varsa dokunmaz)
    static func installCodex() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: codexConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = (try? String(contentsOf: codexConfig, encoding: .utf8)) ?? ""
        if text.contains(marker) { return }
        if text.split(separator: "\n").contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("notify") }) {
            throw NSError(domain: "Centik", code: 2, userInfo: [NSLocalizedDescriptionKey: L("config.toml'da zaten bir 'notify' ayarı var; Çentik ona dokunmadı.", "config.toml already has a 'notify' setting; Çentik left it alone.")])
        }
        if !text.isEmpty {
            let backup = codexConfig.appendingPathExtension("centik-yedek")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: codexConfig, to: backup)
        }
        let line = "# Çentik: görev bitince çentikte haber ver\nnotify = [\"curl\", \"-s\", \"-m\", \"1\", \"http://\(marker)/codex/notify\", \"--data-binary\"]\n\n"
        try (line + text).write(to: codexConfig, atomically: true, encoding: .utf8)
    }

    static func uninstallCodex() throws {
        guard let text = try? String(contentsOf: codexConfig, encoding: .utf8) else { return }
        let kept = text.components(separatedBy: "\n").filter { !$0.contains(marker) && $0 != "# Çentik: görev bitince çentikte haber ver" }
        try kept.joined(separator: "\n").write(to: codexConfig, atomically: true, encoding: .utf8)
    }

    /// Kullanıcıdan onay alıp kurar
    @MainActor
    static func confirmAndInstall(claude: Bool) -> String {
        let alert = NSAlert()
        alert.messageText = claude ? L("Claude Code'a bağlansın mı?", "Connect to Claude Code?") : L("Codex'e bağlansın mı?", "Connect to Codex?")
        alert.informativeText = claude
            ? L("Çentik, ~/.claude/settings.json dosyasına küçük \"hook\"lar ekleyecek. Bunlar Claude Code'un durumunu (çalışıyor, düzenliyor, onay bekliyor, bitti) yalnızca bu Mac'teki Çentik'e bildirir; Claude'un davranışını değiştirmez. Önce dosyanın yedeği alınır. İstediğin zaman Ayarlar'dan kaldırabilirsin.", "Çentik will add small \"hooks\" to ~/.claude/settings.json. They report Claude Code's status (working, editing, needs approval, done) only to Çentik on this Mac, and don't change how Claude behaves. The file is backed up first. You can remove them in Settings any time.")
            : L("Çentik, ~/.codex/config.toml dosyasına bir \"notify\" satırı ekleyecek; Codex görevini bitirince çentikte haber verir. Önce dosyanın yedeği alınır.", "Çentik will add a \"notify\" line to ~/.codex/config.toml, so the notch tells you when Codex finishes. The file is backed up first.")
        alert.addButton(withTitle: L("Bağla", "Connect"))
        alert.addButton(withTitle: L("Vazgeç", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return L("Vazgeçildi", "Cancelled") }
        do {
            if claude { try installClaude() } else { try installCodex() }
            return claude ? L("Claude Code'a bağlandı. Yeni başlattığın oturumlarda görünür.", "Connected to Claude Code. It shows up in sessions you start from now on.") : L("Codex'e bağlandı.", "Connected to Codex.")
        } catch { return L("Bağlanamadı: \(error.localizedDescription)", "Couldn't connect: \(error.localizedDescription)") }
    }
}

// MARK: - Görünümler

let claudeColor = Color(red: 0.85, green: 0.47, blue: 0.34)

struct AgentsWidget: View {
    @ObservedObject var store: AgentStore
    @ObservedObject var usage: ClaudeUsageStore
    @ObservedObject var setup = AgentSetupModel.shared

    init(store: AgentStore) { self.store = store; self.usage = store.usage }

    var body: some View {
        if setup.claude && (store.showUsage || store.current == nil) {
            VStack(alignment: .leading, spacing: 6) {
                ClaudeUsageView(usage: usage)
                if store.current != nil {
                    Button { store.showUsage = false } label: {
                        Label(L("Canlı duruma dön", "Back to live status"), systemImage: "sparkles").font(.system(size: 10, weight: .medium))
                    }.buttonStyle(.plain).foregroundStyle(claudeColor)
                }
            }
            .onAppear { usage.refreshIfNeeded() }
        } else if let s = store.current {
            sessionView(s)
        } else if !setup.claude && !setup.codex {
            HStack(spacing: 14) {
                Image(systemName: "sparkles").font(.system(size: 28)).foregroundStyle(claudeColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Yapay zekân çalışırken başka işe bak", "Do something else while your AI works")).font(.system(size: 13, weight: .semibold))
                    Text(L("Claude Code ya da Codex ne yapıyor, onay mı bekliyor, bitti mi? Çentikte gör, bitince sesle haber alsın.", "See in the notch what Claude Code or Codex is doing, whether it needs approval, and hear a sound when it's done."))
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                VStack(spacing: 6) {
                    connectButton(L("Claude Code'a bağla", "Connect Claude Code"), claude: true)
                    connectButton(L("Codex'e bağla", "Connect Codex"), claude: false)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
            .frame(maxHeight: .infinity)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "sparkles").font(.system(size: 24)).foregroundStyle(claudeColor.opacity(0.8))
                Text(L("Bağlı. Bir görev başlattığında burada görünecek.", "Connected. Your next task will show up here.")).font(.system(size: 13, weight: .medium))
                Text([setup.claude ? "Claude Code" : nil, setup.codex ? "Codex" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func connectButton(_ title: String, claude: Bool) -> some View {
        Button(title) { setup.status = AgentSetup.confirmAndInstall(claude: claude); setup.refresh() }
            .buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(width: 150)
            .background(Capsule().fill(Color.white.opacity(0.16)))
    }

    private func sessionView(_ s: AgentStore.Session) -> some View {
        let color: Color = s.state == .waiting ? .orange : s.state == .done ? .green : claudeColor
        return HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").foregroundStyle(claudeColor)
                    Text(s.agent).font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.6))
                    Text("· \(s.project)").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                }
                Text(s.state == .done ? L("Bitti ✓", "Done ✓") : s.state == .waiting ? s.detail : L("Çalışıyor", "Working"))
                    .font(.system(size: 22, weight: .bold)).foregroundStyle(color)
                if s.state == .working {
                    Text(s.detail).font(.system(size: 12, weight: .medium)).lineLimit(1)
                }
                Text(L("Son hareket: \(s.updated.formatted(.dateTime.hour().minute().second().locale(Lang.locale)))", "Last activity: \(s.updated.formatted(.dateTime.hour().minute().second().locale(Lang.locale)))"))
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
                if setup.claude {
                    Button { store.showUsage = true; usage.refreshIfNeeded() } label: {
                        Label(L("Kullanım", "Usage"), systemImage: "chart.bar.fill").font(.system(size: 10, weight: .medium))
                    }.buttonStyle(.plain).foregroundStyle(claudeColor)
                }
            }
            .frame(width: 230, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(s.steps.suffix(5).reversed()) { st in
                    HStack(spacing: 7) {
                        Image(systemName: st.icon).font(.system(size: 10)).frame(width: 14).foregroundStyle(.white.opacity(0.6))
                        Text(st.text).font(.system(size: 11)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(st.date.formatted(.dateTime.hour().minute().locale(Lang.locale)))
                            .font(.system(size: 9).monospacedDigit()).foregroundStyle(.white.opacity(0.35))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Kapalı çentik: ajan durumu
struct AgentActivityView: View {
    let session: AgentStore.Session
    let height: CGFloat
    var animated = true
    @ObservedObject private var energy = EnergyMode.shared

    var body: some View {
        let color: Color = session.state == .waiting ? .orange : session.state == .done ? .green : claudeColor
        HStack {
            Group {
                if animated && energy.animates && session.state == .working {
                    SparklesLayer(color: color).frame(width: 18, height: 18)
                } else {
                    Image(systemName: session.state == .done ? "checkmark.circle.fill" : session.state == .waiting ? "hand.raised.fill" : "sparkles")
                }
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
            Spacer()
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(color).lineLimit(1)
        }
        .frame(height: height)
    }

    private var label: String {
        switch session.state {
        case .done: return L("Bitti", "Done")
        case .waiting: return L("Onay", "Approve")
        case .working:
            return session.detail.split(separator: ":").first.map(String.init) ?? L("Çalışıyor", "Working")
        }
    }
}

@MainActor
final class AgentSetupModel: ObservableObject {
    static let shared = AgentSetupModel()
    @Published var claude = AgentSetup.claudeInstalled
    @Published var codex = AgentSetup.codexInstalled
    @Published var status: String?
    func refresh() { claude = AgentSetup.claudeInstalled; codex = AgentSetup.codexInstalled }
}

/// Ayarlar bölümü
struct AgentSettings: View {
    @ObservedObject var setup = AgentSetupModel.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Yapay zekâ ajanları", "AI agents")).font(.headline)
            row("Claude Code", installed: setup.claude, claude: true)
            row("Codex", installed: setup.codex, claude: false)
            if let s = setup.status { Text(s).font(.caption).foregroundStyle(.secondary) }
        }
    }
    private func row(_ name: String, installed: Bool, claude: Bool) -> some View {
        HStack {
            Image(systemName: installed ? "checkmark.circle.fill" : "circle").foregroundStyle(installed ? .green : .secondary)
            Text(name)
            Spacer()
            if installed {
                Button(L("Bağlantıyı kaldır", "Disconnect")) {
                    do { if claude { try AgentSetup.uninstallClaude() } else { try AgentSetup.uninstallCodex() }; setup.status = L("\(name) bağlantısı kaldırıldı", "\(name) disconnected") }
                    catch { setup.status = error.localizedDescription }
                    setup.refresh()
                }
            } else {
                Button(L("Bağla", "Connect")) { setup.status = AgentSetup.confirmAndInstall(claude: claude); setup.refresh() }
            }
        }
    }
}
