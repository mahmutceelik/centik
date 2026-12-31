import Foundation

/// TheSportsDB v1 istemcisi (ücretsiz ortak anahtar). İstekleri sınırlar ve diskte önbellekler.
/// Koşullar: https://www.thesportsdb.com/docs_terms_of_use.php
/// Ortak anahtarla dağıtım ve `eventsround.php` kullanımı için TheSportsDB'den e-postayla izin alındı
/// (Aralık 2026). Şartı: kaynak belirtmek (`SportsDBCredit`, README). İstek sınırı IP başınadır.
/// Görsellerinin lisansı tek tek doğrulanmadığı için armaları kullanılmaz.
@MainActor
final class SportsDB {
    static let shared = SportsDB()
    typealias Event = [String: Any]
    struct Round: Hashable { let league: String; let number: Int; let season: String }

    private static let base = "https://www.thesportsdb.com/api/v1/json/123/"

    /// ESPN id → TheSportsDB id
    static let ids: [String: String] = [
        "432": "133804", "436": "133807", "1895": "133794", "997": "133796", "7914": "134589", "11429": "133797",
        "789": "135891", "6870": "133834", "20729": "138977", "7648": "133835", "9078": "135676", "7656": "133885",
        "20070": "138092", "996": "133798", "995": "133870", "19267": "134272", "132335": "138959", "132334": "138951",
        "86": "133738", "83": "133739", "382": "133613", "364": "133602", "360": "133612", "359": "133604",
        "363": "133610", "367": "133616", "132": "133664", "124": "133650", "111": "133676", "103": "133667",
        "110": "133681", "114": "133670", "160": "133714",
    ]
    private static let teams = Dictionary(uniqueKeysWithValues: Teams.all.compactMap { t in ids[t.id].map { ($0, t) } })
    /// Hafta hafta oynanan ligler; diğerleri (kupa, Avrupa) tur numarasıyla gelir
    private static let leagues: Set<String> = ["4339", "4328", "4335", "4331", "4332", "4334"]

    // MARK: Sorgular

    /// Takımın katıldığı turnuvalar (lig önce)
    func competitions(teamID: String) async throws -> [String] {
        guard let t = try await get("lookupteam.php?id=\(teamID)", maxAge: { _ in 7 * 86400 }).first else { throw URLError(.badServerResponse) }
        let all = ([""] + (2...7).map(String.init)).compactMap { t["idLeague\($0)"] as? String }.filter { !$0.isEmpty && $0 != "0" }
        return all.filter(Self.leagues.contains) + all.filter { !Self.leagues.contains($0) }
    }

    /// Gösterilecek haftalar: ligde şimdikinin çevresi, kupalarda son ve sıradaki tur
    func rounds(of league: String) async throws -> [Round] {
        func round(_ path: String) async throws -> Round? {
            guard let e = try await get("\(path).php?id=\(league)", maxAge: { _ in 6 * 3600 }).first,
                  let n = Self.int(e["intRound"]), let season = e["strSeason"] as? String else { return nil }
            return Round(league: league, number: n, season: season)
        }
        let next = try await round("eventsnextleague")
        if Self.leagues.contains(league) {
            var now = next
            if now == nil { now = try await round("eventspastleague") }
            guard let r = now else { return [] }
            return [0, -1, 1, -2, 2].map { r.number + $0 }.filter { $0 > 0 }
                .map { Round(league: league, number: $0, season: r.season) }
        }
        let last = try await round("eventspastleague")
        var seen = Set<Round>()
        // 0: tur bilgisi yok (ör. kupa grupları); o liste kesik geldiği için istenmez
        return [last, next].compactMap { $0 }.filter { $0.number > 0 && seen.insert($0).inserted }
    }

    /// "eventslast" / "eventsnext": ücretsiz katmanda yalnızca bir iç saha maçı döner
    func teamEvents(_ path: String, teamID: String) async throws -> [Event] {
        try await get("\(path).php?id=\(teamID)") { _ in 3 * 3600 }
    }

    func events(in r: Round) async throws -> [Event] {
        try await get("eventsround.php?id=\(r.league)&r=\(r.number)&s=\(r.season)") { events in
            let now = Date()
            if !events.isEmpty, events.allSatisfy(Self.isFinished) { return 30 * 86400 }
            // Yeni oynanmış ama sonucu gelmemiş maç varsa daha sık bak
            let waiting = events.contains { e in
                guard !Self.isFinished(e), let d = Self.date(e) else { return false }
                return (1.75 * 3600..<24 * 3600).contains(now.timeIntervalSince(d))
            }
            return waiting ? 1500 : 6 * 3600
        }
    }

    /// Diskteki bütün yanıtlardan takımın maçları, yaşına bakmadan (en yeni yanıt önce). Çok eskileri siler.
    func cachedMatches(teamID: String) -> [Match] {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
        return dated.sorted { $0.1 > $1.1 }.flatMap { file, saved -> [Match] in
            if Date().timeIntervalSince(saved) > 60 * 86400 { try? FileManager.default.removeItem(at: file); return [] }
            guard file.lastPathComponent.hasPrefix("events"), let data = try? Data(contentsOf: file) else { return [] }
            return (Self.list(data) ?? []).compactMap { Self.match($0, teamID: teamID) }
        }
    }

    // MARK: Çözümleme

    static func match(_ e: Event, teamID: String) -> Match? {
        guard let id = e["idEvent"] as? String, let date = date(e),
              let h = e["idHomeTeam"] as? String, let a = e["idAwayTeam"] as? String, h == teamID || a == teamID else { return nil }
        let status = (e["strStatus"] as? String ?? "").uppercased()
        if ["CANC", "ABD", "CANCELLED", "ABANDONED"].contains(status) { return nil }
        let done = isFinished(e)
        func side(_ key: String, _ tid: String, home: Bool) -> Match.Side {
            let known = teams[tid]
            return .init(id: known?.id ?? "", name: known?.name ?? e["str\(key)Team"] as? String ?? "?",
                         score: done ? int(e["int\(key)Score"]).map(String.init) : nil, home: home)
        }
        let home = side("Home", h, home: true), away = side("Away", a, home: false)
        return Match(id: id, date: date, us: h == teamID ? home : away, them: h == teamID ? away : home,
                     competition: MatchStore.turkishCompetition(e["strLeague"] as? String ?? ""),
                     state: done ? "post" : "pre", detail: "")
    }

    private static func isFinished(_ e: Event) -> Bool {
        ["FT", "AET", "PEN", "AP", "AWD", "WO", "MATCH FINISHED"].contains((e["strStatus"] as? String ?? "").uppercased())
    }

    private static func int(_ v: Any?) -> Int? { v as? Int ?? (v as? String).flatMap { Int($0) } }

    /// Zamanlar UTC'dir, sonunda "Z" olmadan gelir
    private static func date(_ e: Event) -> Date? {
        guard let s = e["strTimestamp"] as? String, s.count >= 19 else { return nil }
        return ISO8601DateFormatter().date(from: s.prefix(19) + "Z")
    }

    // MARK: Ağ ve önbellek

    private static let folder: URL = {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Centik/thesportsdb")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    private var sent: [Date] = []

    /// Önbellekteki yanıt `maxAge`'den gençse onu, değilse ağdakini döndürür; ağ yoksa eskisiyle yetinir.
    private func get(_ path: String, maxAge: ([Event]) -> TimeInterval) async throws -> [Event] {
        let file = Self.folder.appendingPathComponent(path.map { $0.isLetter || $0.isNumber || $0 == "-" ? String($0) : "_" }.joined() + ".json")
        let cached = (try? Data(contentsOf: file)).flatMap(Self.list)
        if let cached, let saved = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(saved) < maxAge(cached) { return cached }
        do {
            let data = try await download(path)
            guard let list = Self.list(data) else { throw URLError(.cannotParseResponse) }
            try? data.write(to: file, options: .atomic)
            return list
        } catch {
            if let cached { return cached }
            throw error
        }
    }

    /// Yanıt tek anahtarlı bir sözlüktür ("events", "teams"…); sonuç yoksa değeri null gelir.
    private static func list(_ data: Data) -> [Event]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let v = json.values.first else { return nil }
        return v is NSNull ? [] : v as? [Event]
    }

    /// Belgede sınır 30 istek/dk, pratikte 10 civarında, bazen daha erken 429 geliyor: dakikada en çok 8.
    private func download(_ path: String) async throws -> Data {
        for attempt in 0..<2 {
            sent.removeAll { Date().timeIntervalSince($0) > 61 }
            while sent.count >= 8 {
                try await Task.sleep(for: .seconds(max(1, 61 - Date().timeIntervalSince(sent[0]))))
                sent.removeAll { Date().timeIntervalSince($0) > 61 }
            }
            try Task.checkCancellation()   // takım değiştiyse hakkı harcama
            sent.append(Date())
            let r = URLRequest(url: URL(string: Self.base + path)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            let (data, resp) = try await URLSession.shared.data(for: r)
            let http = resp as? HTTPURLResponse
            if http?.statusCode == 200 { return data }
            guard http?.statusCode == 429, attempt == 0 else { break }
            let wait = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 60
            try await Task.sleep(for: .seconds(min(max(wait, 1), 90) + 1))
        }
        throw URLError(.badServerResponse)
    }
}
