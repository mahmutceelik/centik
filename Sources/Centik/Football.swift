import AppKit
import SwiftUI

/// Takım (ESPN kimliğiyle)
struct Team: Codable, Equatable, Identifiable, Hashable {
    let id: String
    let name: String
    // Ad arayüz diline göre değişebilir; takımı kimliği belirler
    static func == (a: Team, b: Team) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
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
        .init(id: "132", name: L("Bayern Münih", "Bayern Munich")), .init(id: "124", name: "Dortmund"),
        .init(id: "111", name: "Juventus"), .init(id: "103", name: "Milan"),
        .init(id: "110", name: "Inter"), .init(id: "114", name: "Napoli"),
        .init(id: "160", name: "PSG"),
    ]
    static let all = superLig + europe
    /// ESPN İngilizce adlarının Türkçesi (bilinen takımlar için)
    static func turkishName(id: String, fallback: String) -> String {
        all.first { $0.id == id }?.name ?? fallback
    }
}

struct Match: Identifiable, Equatable {
    struct Side: Equatable { let id: String; let name: String; let score: String?; let home: Bool }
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

/// Maç programı: TheSportsDB'nin ücretsiz, herkese açık v1 API'si. Lig, kupa ve Avrupa maçları.
/// Canlı skor ücretsiz katmanda yok: maç, bitince sonucuyla "Son maçlar"a geçer.
/// Takım id'leri ESPN'inkidir (kayıtlı seçimler ve logolar buna bağlı); eşleştirme `SportsDB.ids`'te.
@MainActor
final class MatchStore: ObservableObject {
    @Published private(set) var past: [Match] = []
    @Published private(set) var upcoming: [Match] = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    private var nextFetch = Date.distantPast
    private var generation = 0   // takım değişince süren yükleme bırakılır
    private var timer: Timer?
    private var task: Task<Void, Never>?

    /// Ekran görüntüsü/demo için tercihleri değiştirmeden takım vermek
    var overrideTeam: Team?
    var team: Team? { overrideTeam ?? Preferences.shared.favoriteTeam }
    var live: Match? { upcoming.first(where: \.isLive) ?? past.first(where: \.isLive) }

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshIfNeeded() }
        }
        refreshIfNeeded()
    }

    func refreshIfNeeded() {
        guard Date() >= nextFetch, !loading else { return }
        task?.cancel()
        task = Task { await fetch() }
    }

    func reset() {
        generation += 1
        past = []; upcoming = []; error = nil; loading = false
        task?.cancel()
        task = Task { await fetch() }
    }

    /// Yanıtlar diskte önbelleklenir; çoğu yenileme ağa hiç çıkmaz. Maçlar geldikçe gösterilir.
    func fetch() async {
        guard !Task.isCancelled else { return }   // başlamadan iptal edilmiş yükleme
        guard let team, let id = SportsDB.ids[team.id] else { past = []; upcoming = []; return }
        let gen = generation
        nextFetch = Date().addingTimeInterval(1800); loading = true
        defer { if gen == generation { loading = false } }
        var all: [Match] = [], failed = false
        // Önce diskteki (belki eski) maçlar hemen görünsün, sonra yenilensin
        if past.isEmpty && upcoming.isEmpty { apply(SportsDB.shared.cachedMatches(teamID: id), partial: true) }
        // Takımın son ve sıradaki iç saha maçı: listesi eksik gelen kupaları da kapsar
        for path in ["eventslast", "eventsnext"] {
            guard let events = try? await SportsDB.shared.teamEvents(path, teamID: id) else { failed = true; continue }
            guard gen == generation else { return }
            all += events.compactMap { SportsDB.match($0, teamID: id) }
            apply(all, partial: true)
        }
        do {
            for comp in try await SportsDB.shared.competitions(teamID: id) {
                let rounds: [SportsDB.Round]
                do { rounds = try await SportsDB.shared.rounds(of: comp) } catch { failed = true; continue }
                for r in rounds {
                    guard gen == generation else { return }
                    guard let events = try? await SportsDB.shared.events(in: r) else { failed = true; continue }
                    guard gen == generation else { return }
                    all += events.compactMap { SportsDB.match($0, teamID: id) }
                    apply(all, partial: true)
                }
            }
        } catch { failed = true }
        guard gen == generation, !Task.isCancelled else { return }
        if failed { nextFetch = Date().addingTimeInterval(600) } else { apply(all, partial: false) }
        error = !(past.isEmpty && upcoming.isEmpty) ? nil
            : failed ? L("Maç bilgisi alınamadı", "Couldn't load matches") : L("Gösterilecek maç yok", "No matches to show")
    }

    /// `partial`: yükleme sürerken ekrandaki eski maçları silme
    private func apply(_ matches: [Match], partial: Bool) {
        var seen = Set<String>()
        let every = matches + (partial ? past + upcoming : [])
        // Aynı maçın bitmiş hâli önce: eski bir "sıradaki" yanıtı sonucu gizlemesin
        let unique = (every.filter { $0.state == "post" } + every.filter { $0.state != "post" }).filter { seen.insert($0.id).inserted }
        let old = Date().addingTimeInterval(-4 * 3600)   // saati geçmiş ama oynanmamış (ertelenmiş) maçlar
        past = unique.filter { $0.state == "post" }.sorted { $0.date > $1.date }
        upcoming = unique.filter { $0.state != "post" && $0.date > old }.sorted { $0.date < $1.date }
    }

    static func turkishCompetition(_ s: String) -> String {
        let l = s.lowercased()
        if l.contains("super lig") { return "Süper Lig" }
        if l.contains("champions") || l.contains("league phase") { return L("Şampiyonlar Ligi", "Champions League") }
        if l.contains("europa league") { return L("Avrupa Ligi", "Europa League") }
        if l.contains("conference") { return L("Konferans Ligi", "Conference League") }
        if l.contains("turkish cup") || l.contains("türkiye") { return L("Türkiye Kupası", "Turkish Cup") }
        if l.contains("super cup") { return L("Süper Kupa", "Super Cup") }
        for name in ["Premier League", "La Liga", "Bundesliga", "Serie A", "Ligue 1"] where l.hasSuffix(name.lowercased()) { return name }
        if l.contains("friendly") { return L("Hazırlık", "Friendly") }
        return s
    }

    /// Ekran görüntüsü modu için
    func setDemo(past: [Match], upcoming: [Match]) { self.past = past; self.upcoming = upcoming; nextFetch = Date().addingTimeInterval(1800) }
}

// MARK: - Görünümler

private let tr = Lang.locale

struct TeamLogo: View {
    let id: String
    var size: CGFloat = 18
    var body: some View {
        AsyncImage(url: URL(string: "https://a.espncdn.com/i/teamlogos/soccer/500/\(id).png")) { img in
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
                Text(L("Takımını seç, maçlarını burada gör", "Choose your team to see its matches here")).font(.system(size: 13, weight: .medium))
                Button(L("Takım seç", "Choose team")) { TeamPickerWindow.show() }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.16)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.past.isEmpty && store.upcoming.isEmpty {
            Text(store.error ?? L("Yükleniyor…", "Loading…")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(alignment: .top, spacing: 18) {
                column(L("SON MAÇLAR", "RECENT"), store.past.prefix(3).map { $0 }, past: true)
                column(L("SIRADAKİ MAÇLAR", "UPCOMING"), store.upcoming.prefix(3).map { $0 }, past: false)
            }
        }
    }

    private func column(_ title: String, _ items: [Match], past: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.45))
            ForEach(items) { m in row(m, past: past) }
            if items.isEmpty {
                Text(past ? L("Henüz maç yok", "No matches yet") : L("Planlanmış maç yok", "Nothing scheduled"))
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
            TeamLogo(id: m.them.id)
            VStack(alignment: .leading, spacing: 0) {
                Text(m.them.name + (m.us.home ? "" : L(" (D)", " (A)")))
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

/// Kaynak belirtmek TheSportsDB'nin kullanım şartı; kaldırma.
struct SportsDBCredit: View {
    var body: some View {
        Button { NSWorkspace.shared.open(URL(string: "https://www.thesportsdb.com")!) } label: {
            Text(L("Maç verisi: TheSportsDB", "Match data: TheSportsDB")).underline().font(.caption).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Takım seçimi

struct TeamPickerView: View {
    @ObservedObject var prefs: Preferences
    var onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Hangi takımı tutuyorsun? ⚽️", "Which team do you support? ⚽️")).font(.system(size: 22, weight: .bold))
                Text(L("Son ve sıradaki maçlarını çentikte gösterelim. Canlı skor yok; sonuç maç bitince gelir.", "See recent and upcoming matches in the notch. No live scores; results arrive after the game."))
                    .foregroundStyle(.secondary)
                SportsDBCredit()
            }
            section("Süper Lig", Teams.superLig)
            section(L("Avrupa", "Europe"), Teams.europe)
            HStack {
                Button(L("Takım tutmuyorum / ilgilenmiyorum", "I don't follow a team")) {
                    prefs.chooseTeam(nil); onDone()
                }
                .controlSize(.large)
                Spacer()
                Text(L("Sonra Ayarlar'dan değiştirebilirsin.", "You can change this later in Settings.")).font(.caption).foregroundStyle(.secondary)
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
