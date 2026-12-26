import Foundation
import SwiftUI

/// Claude Code kullanımı: ~/.claude/projects altındaki oturum kayıtlarından (yalnızca bu Mac'te) hesaplanır.
/// Her yanıtın "usage" alanı toplanır; aynı mesajın tekrarlanan kayıtları (akış parçaları) bir kez sayılır.
/// 5 saatlik pencere: ilk mesajın saatinden başlar, 5 saat sürer (Claude plan limitlerinin sıfırlandığı aralık).
@MainActor
final class ClaudeUsageStore: ObservableObject {
    struct Totals: Equatable {
        var input = 0, output = 0, cacheWrite = 0, cacheRead = 0, messages = 0
        var total: Int { input + output + cacheWrite + cacheRead }
        mutating func add(_ o: Totals) {
            input += o.input; output += o.output; cacheWrite += o.cacheWrite; cacheRead += o.cacheRead; messages += o.messages
        }
    }

    struct Snapshot: Equatable {
        var window = Totals()
        var windowStart: Date?
        var today = Totals()
        var todaySessions = 0
        var days: [(date: Date, tokens: Int)] = []   // son 7 gün
        var topProject: String?
        var topProjectShare = 0
        var model: String?
        static func == (a: Snapshot, b: Snapshot) -> Bool {
            a.window == b.window && a.windowStart == b.windowStart && a.today == b.today && a.days.map(\.tokens) == b.days.map(\.tokens)
        }
    }

    @Published private(set) var snap = Snapshot()
    @Published private(set) var loading = false
    @Published private(set) var lastScan: Date?
    private var scanning = false

    var windowEnd: Date? { snap.windowStart.map { $0.addingTimeInterval(5 * 3600) } }
    var windowActive: Bool { (windowEnd ?? .distantPast) > Date() }

    func refreshIfNeeded() {
        if let l = lastScan, Date().timeIntervalSince(l) < 60 { return }
        refresh()
    }

    func refresh() {
        guard !scanning else { return }
        scanning = true; loading = snap.days.isEmpty
        Task.detached(priority: .utility) {
            let s = Self.scan()
            await MainActor.run {
                self.snap = s; self.lastScan = Date(); self.loading = false; self.scanning = false
            }
        }
    }

    /// Hemen tara ve bekle (snapshot/test için)
    func scanNow() async {
        let s = await Task.detached(priority: .userInitiated) { Self.scan() }.value
        snap = s; lastScan = Date(); loading = false
    }

    private struct Entry { let date: Date; let t: Totals; let session: String; let project: String; let model: String }

    nonisolated private static func scan() -> Snapshot {
        let fm = FileManager.default
        let root = fm.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let cal = Calendar.current
        let weekStart = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: Date()))!
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()

        var entries: [Entry] = []
        var seen = Set<String>()
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { return Snapshot() }
        for case let url as URL in en where url.pathExtension == "jsonl" {
            // Son 7 günde değişmemiş dosyaları atla
            if let m = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, m < weekStart { continue }
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { continue }
            for line in data.split(separator: 0x0A) {
                // Hızlı ön eleme: yalnızca usage içeren satırlar
                guard line.count > 50, line.range(of: Data("\"usage\"".utf8)) != nil,
                      let d = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      let msg = d["message"] as? [String: Any], let u = msg["usage"] as? [String: Any],
                      let ts = d["timestamp"] as? String, let date = iso.date(from: ts) ?? iso2.date(from: ts),
                      date >= weekStart else { continue }
                let model = msg["model"] as? String ?? ""
                if model == "<synthetic>" { continue }
                let key = "\(msg["id"] as? String ?? "")|\(d["requestId"] as? String ?? "")"
                if key != "|" { if seen.contains(key) { continue }; seen.insert(key) }
                func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
                let t = Totals(input: n("input_tokens"), output: n("output_tokens"),
                               cacheWrite: n("cache_creation_input_tokens"), cacheRead: n("cache_read_input_tokens"), messages: 1)
                let cwd = d["cwd"] as? String ?? ""
                var project = cwd.isEmpty ? "?" : (cwd as NSString).lastPathComponent
                if project.hasPrefix("scratch-") || cwd.contains("/scratch-workspaces/") { project = L("geçici klasör", "temporary folder") }
                entries.append(Entry(date: date, t: t, session: d["sessionId"] as? String ?? "",
                                     project: project, model: model))
            }
        }
        entries.sort { $0.date < $1.date }

        var s = Snapshot()
        // 5 saatlik pencereler: saat başına yuvarlanmış başlangıç, 5 saat ya da arada 5 saat boşluk olunca yeni pencere
        var blockStart: Date?
        var block = Totals()
        var last: Date?
        for e in entries {
            if let bs = blockStart, e.date < bs.addingTimeInterval(5 * 3600), let l = last, e.date.timeIntervalSince(l) < 5 * 3600 {
                block.add(e.t)
            } else {
                blockStart = cal.dateInterval(of: .hour, for: e.date)?.start ?? e.date
                block = e.t
            }
            last = e.date
        }
        s.windowStart = blockStart
        s.window = block

        let todayStart = cal.startOfDay(for: Date())
        var sessions = Set<String>(), projects: [String: Int] = [:], models: [String: Int] = [:]
        var perDay: [Date: Int] = [:]
        for e in entries {
            perDay[cal.startOfDay(for: e.date), default: 0] += e.t.total
            if e.date >= todayStart {
                s.today.add(e.t); sessions.insert(e.session)
                projects[e.project, default: 0] += e.t.total
                models[e.model, default: 0] += e.t.total
            }
        }
        s.todaySessions = sessions.count
        s.days = (0..<7).map { i in
            let d = cal.date(byAdding: .day, value: i, to: weekStart)!
            return (d, perDay[d] ?? 0)
        }
        if let top = projects.max(by: { $0.value < $1.value }), s.today.total > 0 {
            s.topProject = top.key; s.topProjectShare = Int((Double(top.value) / Double(s.today.total) * 100).rounded())
        }
        s.model = models.max(by: { $0.value < $1.value })?.key
        return s
    }

    /// 1234567 → "1,2 Mn", 45678 → "45,7 bin"
    static func compact(_ v: Int) -> String {
        let tr = Lang.locale, d = Double(v)
        if d >= 1_000_000_000 { return (d / 1e9).formatted(.number.precision(.fractionLength(1)).locale(tr)) + L(" Mr", " B") }
        if d >= 1_000_000 { return (d / 1e6).formatted(.number.precision(.fractionLength(1)).locale(tr)) + L(" Mn", " M") }
        if d >= 1_000 { return (d / 1e3).formatted(.number.precision(.fractionLength(d >= 100_000 ? 0 : 1)).locale(tr)) + L(" bin", "K") }
        return "\(v)"
    }

    static func modelName(_ id: String?) -> String {
        guard let id else { return "—" }
        let parts = id.replacingOccurrences(of: "claude-", with: "").split(separator: "-")
        guard let family = parts.first else { return id }
        let ver = parts.dropFirst().prefix(2).joined(separator: ".")
        return family.prefix(1).uppercased() + family.dropFirst() + (ver.isEmpty ? "" : " " + ver)
    }

    /// Ekran görüntüsü modu
    func setDemo(_ s: Snapshot) { snap = s; lastScan = Date() }
}

// MARK: - Görünüm

struct ClaudeUsageView: View {
    @ObservedObject var usage: ClaudeUsageStore
    private let tr = Lang.locale

    var body: some View {
        if usage.loading {
            Text(L("Kullanım hesaplanıyor…", "Calculating usage…")).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    windowCard
                    stat(L("BUGÜN", "TODAY"), ClaudeUsageStore.compact(usage.snap.today.total) + " token",
                         L("\(usage.snap.today.messages) yanıt · \(usage.snap.todaySessions) oturum", "\(usage.snap.today.messages) replies · \(usage.snap.todaySessions) sessions"))
                    weekCard
                }
                HStack(spacing: 10) {
                    if let p = usage.snap.topProject {
                        Label(L("En çok: \(p) %\(usage.snap.topProjectShare)", "Most: \(p) \(usage.snap.topProjectShare)%"), systemImage: "folder").lineLimit(1)
                    }
                    Label(ClaudeUsageStore.modelName(usage.snap.model), systemImage: "cpu")
                    Label(L("Çıktı: ", "Output: ") + ClaudeUsageStore.compact(usage.snap.today.output), systemImage: "text.alignleft")
                    Spacer()
                    Text(L("Plan limiti %'si için Claude'da /usage", "For plan limit %, use /usage in Claude")).foregroundStyle(.white.opacity(0.35))
                }
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    private var windowCard: some View {
        let active = usage.windowActive
        let left = usage.windowEnd.map { max(0, $0.timeIntervalSinceNow) } ?? 0
        let progress = active ? 1 - left / (5 * 3600) : 0
        return VStack(alignment: .leading, spacing: 4) {
            Text(L("5 SAATLİK PENCERE", "5-HOUR WINDOW")).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.5))
            Text(active ? ClaudeUsageStore.compact(usage.snap.window.total) + " token" : L("Pencere kapalı", "No active window"))
                .font(.system(size: 16, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(claudeColor).frame(width: g.size.width * progress)
                }
            }.frame(height: 4)
            Text(active ? L("Sıfırlanma \(usage.windowEnd!.formatted(.dateTime.hour().minute().locale(tr))) · \(Self.left(left)) kaldı", "Resets \(usage.windowEnd!.formatted(.dateTime.hour().minute().locale(tr))) · \(Self.left(left)) left")
                        : L("İlk mesajınla yeni pencere başlar", "A new window starts with your next message"))
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(claudeColor.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(claudeColor.opacity(0.35)))
    }

    private func stat(_ title: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.5))
            Text(value).font(.system(size: 16, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Text(sub).font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
        }
        .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
    }

    private var weekCard: some View {
        let maxV = max(1, usage.snap.days.map(\.tokens).max() ?? 1)
        let total = usage.snap.days.map(\.tokens).reduce(0, +)
        return VStack(alignment: .leading, spacing: 4) {
            Text(L("SON 7 GÜN · ", "LAST 7 DAYS · ") + ClaudeUsageStore.compact(total)).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.5))
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(usage.snap.days.enumerated()), id: \.offset) { i, d in
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(i == usage.snap.days.count - 1 ? claudeColor : Color.white.opacity(0.35))
                            .frame(height: max(2, 34 * CGFloat(d.tokens) / CGFloat(maxV)))
                        Text(d.date.formatted(.dateTime.weekday(.narrow).locale(tr)))
                            .font(.system(size: 8)).foregroundStyle(.white.opacity(0.4))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
    }

    static func left(_ s: TimeInterval) -> String {
        let m = Int(s / 60)
        return m >= 60 ? L("\(m / 60) sa \(m % 60) dk", "\(m / 60) h \(m % 60) min") : L("\(m) dk", "\(m) min")
    }
}
