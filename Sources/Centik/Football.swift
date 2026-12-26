import AppKit
import SwiftUI

/// Takım. `id` ESPN kimliğidir: kayıtlı seçimler ve logolar buna bağlı, değiştirme.
/// Maç verisi Highlightly'den gelir; oradaki kimliği `MatchStore` ada göre bulur.
struct Team: Codable, Equatable, Identifiable, Hashable {
    let id: String
    let name: String
    var logo: URL { URL(string: "https://a.espncdn.com/i/teamlogos/soccer/500/\(id).png")! }
}

enum Teams {
    static let superLig: [Team] = [
        .init(id: "432", name: "Galatasaray"), .init(id: "436", name: "Fenerbahçe"),
        .init(id: "1895", name: "Beşiktaş"), .init(id: "997", name: "Trabzonspor"),
        .init(id: "7914", name: "Başakşehir"), .init(id: "11429", name: "Samsunspor"),
        .init(id: "789", name: "Göztepe"), .init(id: "6870", name: "Kasımpaşa"),
        .init(id: "20729", name: "Eyüpspor"), .init(id: "7648", name: "Konyaspor"),
        .init(id: "9078", name: "Alanyaspor"), .init(id: "7656", name: "Çaykur Rizespor"),
        .init(id: "20070", name: "Gaziantep FK"), .init(id: "996", name: "Gençlerbirliği"),
        .init(id: "995", name: "Kocaelispor"), .init(id: "19267", name: "Erzurumspor FK"),
        .init(id: "132335", name: "Amed SFK"), .init(id: "132334", name: "Çorum FK"),
    ]
    static let europe: [Team] = [
        .init(id: "86", name: "Real Madrid"), .init(id: "83", name: "Barcelona"),
        .init(id: "382", name: "Manchester City"), .init(id: "364", name: "Liverpool"),
        .init(id: "360", name: "Manchester United"), .init(id: "359", name: "Arsenal"),
        .init(id: "363", name: "Chelsea"), .init(id: "367", name: "Tottenham"),
        .init(id: "132", name: "Bayern Münih"), .init(id: "124", name: "Dortmund"),
        .init(id: "111", name: "Juventus"), .init(id: "103", name: "Milan"),
        .init(id: "110", name: "Inter"), .init(id: "114", name: "Napoli"),
        .init(id: "160", name: "PSG"),
    ]
    static let all = superLig + europe

    /// Highlightly'deki adı bizdekinden farklı olabilecek takımlar (`normalize` edilmiş hâliyle)
    private static let aliases: [String: Set<String>] = [
        "7914": ["istanbul basaksehir"], "7656": ["rizespor"], "20070": ["gaziantep"],
        "19267": ["erzurumspor", "bb erzurumspor"], "132335": ["amed", "amedspor"], "132334": ["corum"],
        "132": ["bayern munchen", "bayern munich"], "124": ["borussia dortmund"], "103": ["ac milan"],
        "110": ["inter milan"], "160": ["paris saint germain"], "367": ["tottenham hotspur"],
    ]

    /// "Fenerbahçe" → "fenerbahce", "Paris Saint-Germain" → "paris saint germain"
    static func normalize(_ s: String) -> String {
        s.replacingOccurrences(of: "ı", with: "i")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    /// Kaynaktaki ada tam uyan takım. Kısmi eşleşme yok: "Barcelona W" ya da "Inter Turku" karışmasın.
    static func find(name: String) -> Team? {
        let n = normalize(name)
        return all.first { normalize($0.name) == n || aliases[$0.id]?.contains(n) == true }
    }

    /// Takımın oynadığı lig (Highlightly'deki ülke ve lig adı)
    static func league(of t: Team) -> (country: String, name: String) {
        switch t.id {
        case "86", "83": return ("Spain", "La Liga")
        case "382", "364", "360", "359", "363", "367": return ("England", "Premier League")
        case "132", "124": return ("Germany", "Bundesliga")
        case "111", "103", "110", "114": return ("Italy", "Serie A")
        case "160": return ("France", "Ligue 1")
        default: return ("Turkey", "Super Lig")
        }
    }
}

struct Match: Identifiable, Equatable {
    struct Side: Equatable {
        let id: String; let name: String; let score: String?; let home: Bool
        var logo: URL? = nil   // listemizde olmayan rakipler için
    }
    let id: String
    let date: Date
    let us: Side
    let them: Side
    let competition: String
    let state: String       // pre / in / post
    let detail: String      // "FT", "67'", ...

    var isLive: Bool { state == "in" }
    /// G / B / M
    var result: String? {
        guard state == "post", let a = Int(us.score ?? ""), let b = Int(them.score ?? "") else { return nil }
        return a > b ? "G" : a == b ? "B" : "M"
    }
}

/// Kullanıcının kendi ücretsiz Highlightly anahtarı (Anahtar Zinciri'nde)
@MainActor
final class MatchKey: ObservableObject {
    static let shared = MatchKey()
    static let signUp = URL(string: "https://highlightly.net/login")!
    @Published var draft = ""
    @Published private(set) var value: String

    private init() {
        // Ekran görüntüsü modunda anahtar ortamdan da verilebilir
        let env = CommandLine.arguments.contains("--snapshot") ? ProcessInfo.processInfo.environment["CENTIK_HIGHLIGHTLY_KEY"] : nil
        value = env ?? Keychain.get("highlightlyKey") ?? ""
    }

    func save() {
        let k = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return }
        set(k)
    }
    func remove() { set("") }

    private func set(_ k: String) {
        Keychain.set(k, for: "highlightlyKey") // boşsa siler
        value = k; draft = ""
        NotificationCenter.default.post(name: .teamChanged, object: nil)
    }
}

/// Maç programı: Highlightly Football API. Tüm turnuvalar (lig, kupa, Avrupa).
/// Ücretsiz katman günde 100 istek verir; yenileme aralıkları buna göre seçildi.
@MainActor
final class MatchStore: ObservableObject {
    @Published private(set) var past: [Match] = []
    @Published private(set) var upcoming: [Match] = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    private var nextFetch = Date.distantPast
    private var nextLive = Date.distantPast
    private var remaining = 100   // bugünkü kalan istek hakkı
    private var generation = 0    // takım/anahtar değişince eski yanıtlar atılır
    private var timer: Timer?

    private static let base = "https://soccer.highlightly.net"
    private static let fullInterval: TimeInterval = 3 * 3600   // 2 istek → günde en çok 16
    private static let liveInterval: TimeInterval = 120        // 1 istek → maç başına yaklaşık 60

    /// Ekran görüntüsü/demo için tercihleri değiştirmeden takım vermek
    var overrideTeam: Team?
    var team: Team? { overrideTeam ?? Preferences.shared.favoriteTeam }
    var needsKey: Bool { team != nil && MatchKey.shared.value.isEmpty }
    var live: Match? { upcoming.first(where: \.isLive) ?? past.first(where: \.isLive) }

    /// Başlama saati gelmiş ama bitmemiş maç (en çok 3,5 saat; ertelenen maç hakkı tüketmesin)
    private var current: Match? {
        upcoming.first { (0..<3.5 * 3600).contains(Date().timeIntervalSince($0.date)) }
    }

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        refreshIfNeeded()
    }

    private func tick() {
        if let m = current, Date() >= nextLive {
            // Hak azaldıysa seyrek sor
            nextLive = Date().addingTimeInterval((remaining < 15 ? 600 : Self.liveInterval) - 5)
            Task { await refreshLive(m) }
        } else {
            refreshIfNeeded()
        }
    }

    func refreshIfNeeded() {
        guard Date() >= nextFetch, !loading else { return }
        Task { await fetch() }
    }

    func reset() {
        generation += 1
        past = []; upcoming = []; error = nil; loading = false
        nextFetch = .distantPast; nextLive = .distantPast
        Task { await fetch() }
    }

    func fetch() async {
        guard let team, !needsKey else { past = []; upcoming = []; error = nil; return }
        let gen = generation
        nextFetch = Date().addingTimeInterval(Self.fullInterval); loading = true
        defer { if gen == generation { loading = false } }
        do {
            let id = try await sourceID(for: team)
            let season = String(Self.season())
            async let h = get("/matches", ["homeTeamId": String(id), "season": season])
            async let a = get("/matches", ["awayTeamId": String(id), "season": season])
            let all = try await (h + a).compactMap { Self.parse($0, team: team, sourceID: id) }
            guard gen == generation else { return }
            error = nil
            apply(all)
        } catch {
            guard gen == generation else { return }
            self.error = (error as? SourceError)?.text ?? "Maç bilgisi alınamadı"
            // Hata sürerken hakkı tüketme
            nextFetch = Date().addingTimeInterval((error as? SourceError) == .network ? 300 : 3600)
        }
    }

    private func refreshLive(_ m: Match) async {
        guard let team, !needsKey else { return }
        let gen = generation
        guard let id = try? await sourceID(for: team),
              let new = try? await get("/matches/\(m.id)", [:]).first.flatMap({ Self.parse($0, team: team, sourceID: id) }),
              gen == generation else { return }
        apply((past + upcoming).filter { $0.id != new.id } + [new])
    }

    private func apply(_ matches: [Match]) {
        var seen = Set<String>()
        let unique = matches.filter { seen.insert($0.id).inserted }
        past = unique.filter { $0.state == "post" }.sorted { $0.date > $1.date }
        // Tarihi geçmiş ama oynanmamış (ertelenmiş, belirsiz) maçları sıradaki diye gösterme
        let old = Date().addingTimeInterval(-4 * 3600)
        upcoming = unique.filter { $0.state == "in" || ($0.state == "pre" && $0.date > old) }.sorted { $0.date < $1.date }
    }

    // MARK: Highlightly

    private enum SourceError: Error {
        case network, key, quota, team
        var text: String {
            switch self {
            case .network: return "Maç bilgisi alınamadı"
            case .key: return "Highlightly anahtarı geçersiz. Ayarlar'dan değiştirebilirsin."
            case .quota: return "Günlük maç verisi hakkı doldu"
            case .team: return "Takım veri kaynağında bulunamadı"
            }
        }
    }

    private func get(_ path: String, _ query: [String: String]) async throws -> [[String: Any]] {
        var c = URLComponents(string: Self.base + path)!
        if !query.isEmpty { c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var r = URLRequest(url: c.url!)
        r.setValue(MatchKey.shared.value, forHTTPHeaderField: "x-rapidapi-key")
        guard let (data, resp) = try? await URLSession.shared.data(for: r), let http = resp as? HTTPURLResponse else { throw SourceError.network }
        if let n = http.value(forHTTPHeaderField: "x-ratelimit-requests-remaining").flatMap({ Int($0) }) { remaining = n }
        switch http.statusCode {
        case 200: break
        case 401, 403: throw SourceError.key
        case 429: throw SourceError.quota
        default: throw SourceError.network
        }
        let json = try? JSONSerialization.jsonObject(with: data)
        guard let list = json as? [[String: Any]] ?? (json as? [String: Any])?["data"] as? [[String: Any]] else { throw SourceError.network }
        return list
    }

    /// Takımın Highlightly kimliği: ligindeki maçlardan ada göre bulunur, sonra saklanır.
    private func sourceID(for team: Team) async throws -> Int {
        let store = "matches.highlightly.\(team.id)"
        let saved = UserDefaults.standard.integer(forKey: store)
        if saved > 0 { return saved }
        let l = Teams.league(of: team)
        let list = try await get("/matches", ["countryName": l.country, "leagueName": l.name, "season": String(Self.season())])
        for m in list {
            for k in ["homeTeam", "awayTeam"] {
                if let t = m[k] as? [String: Any], let id = t["id"] as? Int, let name = t["name"] as? String, Teams.find(name: name) == team {
                    UserDefaults.standard.set(id, forKey: store)
                    return id
                }
            }
        }
        throw SourceError.team
    }

    /// Sezon, başladığı yılla anılır (2026-27 → 2026)
    static func season(_ d: Date = Date()) -> Int {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: d)
        return c.month! >= 7 ? c.year! : c.year! - 1
    }

    static func parse(_ e: [String: Any], team: Team, sourceID: Int) -> Match? {
        let iso = ISO8601DateFormatter(), isoMs = ISO8601DateFormatter()
        isoMs.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let id = e["id"] as? Int, let ds = e["date"] as? String, let date = isoMs.date(from: ds) ?? iso.date(from: ds),
              let h = e["homeTeam"] as? [String: Any], let a = e["awayTeam"] as? [String: Any] else { return nil }
        let st = e["state"] as? [String: Any] ?? [:]
        let score = ((st["score"] as? [String: Any])?["current"] as? String)?
            .split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
        func side(_ t: [String: Any], home: Bool) -> Match.Side {
            let name = t["name"] as? String ?? "?"
            let known = (t["id"] as? Int) == sourceID ? team : Teams.find(name: name)
            return .init(id: known?.id ?? "", name: known?.name ?? name,
                         score: score.count == 2 ? score[home ? 0 : 1] : nil, home: home,
                         logo: known == nil ? (t["logo"] as? String).flatMap { URL(string: $0) } : nil)
        }
        let home = side(h, home: true), away = side(a, home: false)
        let weAreHome = (h["id"] as? Int) == sourceID
        guard weAreHome || (a["id"] as? Int) == sourceID else { return nil }
        let desc = st["description"] as? String ?? ""
        guard let state = matchState(desc) else { return nil }
        let clock = (st["clock"] as? Int).map { "\($0)'" } ?? ""
        let detail = desc == "Half time" ? "Devre" : desc == "Penalties" ? "Pen." : clock
        return Match(id: String(id), date: date, us: weAreHome ? home : away, them: weAreHome ? away : home,
                     competition: turkishCompetition((e["league"] as? [String: Any])?["name"] as? String ?? ""),
                     state: state, detail: detail)
    }

    /// nil: gösterilmeyecek maç (iptal, yarıda kalmış)
    private static func matchState(_ s: String) -> String? {
        switch s {
        case "First half", "Second half", "Half time", "Extra time", "Break time", "Penalties", "In progress", "Interrupted": return "in"
        case "Finished", "Finished after penalties", "Finished after extra time", "Awarded": return "post"
        case "Cancelled", "Abandoned", "Suspended": return nil
        default: return "pre"
        }
    }

    static func turkishCompetition(_ s: String) -> String {
        let l = s.lowercased()
        if l.contains("super lig") { return "Süper Lig" }
        if l.contains("champions") || l.contains("league phase") { return "Şampiyonlar Ligi" }
        if l.contains("europa league") { return "Avrupa Ligi" }
        if l.contains("conference") { return "Konferans Ligi" }
        if l.contains("turkish cup") || l.contains("türkiye") { return "Türkiye Kupası" }
        if l.contains("super cup") { return "Süper Kupa" }
        if l.contains("friendly") { return "Hazırlık" }
        return s
    }

    /// Ekran görüntüsü modu için
    func setDemo(past: [Match], upcoming: [Match]) { self.past = past; self.upcoming = upcoming; nextFetch = Date().addingTimeInterval(Self.fullInterval) }
}

// MARK: - Görünümler

private let tr = Locale(identifier: "tr_TR")

struct TeamLogo: View {
    let id: String
    var url: URL? = nil
    var size: CGFloat = 18
    var body: some View {
        AsyncImage(url: url ?? URL(string: "https://a.espncdn.com/i/teamlogos/soccer/500/\(id).png")) { img in
            img.resizable().scaledToFit()
        } placeholder: {
            Image(systemName: "shield.fill").resizable().scaledToFit().foregroundStyle(.white.opacity(0.25))
        }
        .frame(width: size, height: size)
    }
}

struct MatchesWidget: View {
    @ObservedObject var store: MatchStore

    var body: some View {
        if store.team == nil {
            VStack(spacing: 8) {
                Image(systemName: "soccerball").font(.system(size: 24)).foregroundStyle(.white.opacity(0.4))
                Text("Takımını seç, maçlarını burada gör").font(.system(size: 13, weight: .medium))
                Button("Takım seç") { TeamPickerWindow.show() }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.16)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.past.isEmpty && store.upcoming.isEmpty && store.needsKey {
            VStack(spacing: 8) {
                Image(systemName: "key.fill").font(.system(size: 20)).foregroundStyle(.white.opacity(0.4))
                Text("Maçlar için ücretsiz Highlightly anahtarını ekle").font(.system(size: 13, weight: .medium))
                Button("Anahtar ekle") { MatchKeyWindow.show() }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.16)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.past.isEmpty && store.upcoming.isEmpty {
            Text(store.error ?? "Yükleniyor…").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(alignment: .top, spacing: 18) {
                column("SON MAÇLAR", store.past.prefix(3).map { $0 }, past: true)
                column("SIRADAKİ MAÇLAR", store.upcoming.prefix(3).map { $0 }, past: false)
            }
        }
    }

    private func column(_ title: String, _ items: [Match], past: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.45))
            ForEach(items) { m in row(m, past: past) }
            if items.isEmpty {
                Text(past ? "Henüz maç yok" : "Planlanmış maç yok")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ m: Match, past: Bool) -> some View {
        HStack(spacing: 8) {
            Text(m.date.formatted(.dateTime.day().month(.abbreviated).locale(tr)))
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 44, alignment: .leading)
            TeamLogo(id: m.them.id, url: m.them.logo)
            VStack(alignment: .leading, spacing: 0) {
                Text(m.them.name + (m.us.home ? "" : " (D)"))
                    .font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(past ? m.competition
                          : m.competition + " · " + m.date.formatted(.dateTime.weekday(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(tr)))
                    .font(.system(size: 9)).foregroundStyle(.white.opacity(0.4)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if m.isLive {
                Text("\(m.us.score ?? "0")-\(m.them.score ?? "0") · \(m.detail)")
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Color.red.opacity(0.75)))
            } else if let r = m.result {
                Text("\(m.us.score ?? "")-\(m.them.score ?? "")")
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(r == "G" ? Color.green.opacity(0.55) : r == "M" ? Color.red.opacity(0.55) : Color.white.opacity(0.2)))
            }
        }
    }
}

/// Kapalı çentikte canlı skor
struct LiveMatchView: View {
    let match: Match
    let height: CGFloat
    var useLogo = true
    var body: some View {
        HStack {
            Group {
                if useLogo { TeamLogo(id: match.us.id, size: height - 12) }
                else { Image(systemName: "soccerball").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white) }
            }
            Spacer()
            HStack(spacing: 4) {
                Circle().fill(Color.red).frame(width: 5, height: 5)
                Text("\(match.us.score ?? "0")-\(match.them.score ?? "0")")
                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
            }
        }
        .frame(height: height)
    }
}

// MARK: - Takım seçimi

struct TeamPickerView: View {
    @ObservedObject var prefs: Preferences
    var onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Hangi takımı tutuyorsun? ⚽️").font(.system(size: 22, weight: .bold))
                Text("Geçmiş ve gelecek maçlarını, maç sırasında da canlı skoru çentikte gösterelim.")
                    .foregroundStyle(.secondary)
            }
            section("Süper Lig", Teams.superLig)
            section("Avrupa", Teams.europe)
            HStack {
                Button("Takım tutmuyorum / ilgilenmiyorum") {
                    prefs.chooseTeam(nil); onDone()
                }
                .controlSize(.large)
                Spacer()
                Text("Sonra Ayarlar'dan değiştirebilirsin.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 620)
    }

    private func section(_ title: String, _ teams: [Team]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(teams) { t in
                    let selected = prefs.favoriteTeam == t
                    Button { prefs.chooseTeam(t); onDone() } label: {
                        VStack(spacing: 4) {
                            TeamLogo(id: t.id, size: 34)
                            Text(t.name).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10)
                            .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.accentColor : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Veri anahtarı

struct MatchKeyView: View {
    @ObservedObject var key = MatchKey.shared
    var onSave: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Maç verisi anahtarı").font(.headline)
            if key.value.isEmpty {
                Text("Maçlar Highlightly'den gelir. Ücretsiz hesap aç (günde 100 istek), anahtarını kopyala ve buraya yapıştır.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                SecureField("Highlightly API anahtarı", text: $key.draft).textFieldStyle(.roundedBorder)
                HStack {
                    Button("Kaydet") { key.save(); onSave() }
                        .disabled(key.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Ücretsiz anahtar al") { NSWorkspace.shared.open(MatchKey.signUp) }.buttonStyle(.link)
                }
            } else {
                HStack {
                    Label("Anahtar kayıtlı", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Spacer()
                    Button("Kaldır") { key.remove() }
                }
            }
        }
    }
}
