import SwiftUI
import Combine

enum NotchTab: String, CaseIterable, Identifiable, Codable {
    case muzik, ai, odak, raf, vakit, hava, yol, kur, takvim, animsatici, futbol, pano

    var id: String { rawValue }
    var title: String {
        switch self {
        case .muzik: return L("Müzik", "Music")
        case .ai: return L("Yapay Zekâ", "AI")
        case .odak: return L("Odak", "Focus")
        case .raf: return L("Raf", "Shelf")
        case .vakit: return L("Vakit", "Prayer")
        case .hava: return L("Hava", "Weather")
        case .yol: return L("Yol", "Travel")
        case .kur: return L("Piyasa", "Markets")
        case .takvim: return L("Takvim", "Calendar")
        case .animsatici: return L("Anımsatıcı", "Reminders")
        case .futbol: return L("Maçlar", "Matches")
        case .pano: return L("Pano", "Clipboard")
        }
    }
    var icon: String {
        switch self {
        case .muzik: return "music.note"
        case .ai: return "sparkles"
        case .odak: return "timer"
        case .raf: return "tray.full"
        case .vakit: return "moon.stars"
        case .hava: return "cloud.sun"
        case .yol: return "car"
        case .kur: return "chart.line.uptrend.xyaxis"
        case .takvim: return "calendar"
        case .animsatici: return "checklist"
        case .futbol: return "soccerball"
        case .pano: return "doc.on.clipboard"
        }
    }
    var blurb: String {
        switch self {
        case .muzik: return L("Spotify, Apple Müzik, Chrome, YouTube…", "Spotify, Apple Music, Chrome, YouTube…")
        case .ai: return L("Claude Code ve Codex ne yapıyor, bitti mi", "What Claude Code and Codex are doing")
        case .odak: return L("Pomodoro odak zamanlayıcısı", "Pomodoro focus timer")
        case .raf: return L("Dosyaları çentiğe bırak, sonra al", "Drop files on the notch, grab them later")
        case .vakit: return L("81 il için namaz vakitleri ve hatırlatma", "Prayer times for Turkish cities")
        case .hava: return L("Hava durumu ve şemsiye al/alma önerisi", "Forecast and umbrella advice (Türkiye)")
        case .yol: return L("Neredesin, eve kaç dakika (trafikle)", "Where you are, minutes to home (traffic)")
        case .kur: return L("Döviz, altın, Bitcoin ve Ethereum", "Currencies, gold, Bitcoin and Ethereum")
        case .takvim: return L("Apple ve Google Takvim etkinliklerin", "Your Apple and Google Calendar events")
        case .animsatici: return L("Apple Anımsatıcılar'daki yapılacakların", "Your to-dos from Apple Reminders")
        case .futbol: return L("Takımının son ve sıradaki maçları", "Your team's recent and upcoming matches")
        case .pano: return L("Kopyaladığın son yazılar", "Text you copied recently")
        }
    }
}

@MainActor
final class NotchState: ObservableObject {
    @Published var isOpen = false
    @Published var tab: NotchTab = .muzik
    let prefs = Preferences.shared
    @Published var dropTargeted = false
    /// Ekran görüntüsü modu: ImageRenderer'ın çizemediği parçaları kapatır
    var snapshotMode = false
    /// Tanıtım videosu: panel açılma oranı (nil = normal davranış)
    var openProgress: CGFloat?

    /// Gerçek çentik boyutu (ekrandan hesaplanır)
    var notchSize = CGSize(width: 200, height: 32)
    /// Açıldığında panelin boyutu
    let openSize = CGSize(width: 620, height: 252)

    let music = MusicController()
    let shelf = ShelfStore()
    let market = MarketStore()
    let prayer = PrayerStore()
    let agenda = AgendaStore()
    let quotes = QuoteStore()
    let matches = MatchStore()
    let clipboard = ClipboardStore()
    let weather = WeatherStore()
    let places = PlacesStore()
    let volume = VolumeStore()
    let focus = FocusStore()
    let agents = AgentStore()
    let move = MoveStore.shared

    /// Kapalıyken müzik çalıyorsa: çentik yanlara genişler (canlı etkinlik)
    @Published var nowPlaying: NowPlaying?
    /// Vakte az kaldıysa (müzikten önceliklidir)
    @Published var prayerAlert: PrayerAlert?
    /// Kapalı çentikte gösterilecek vakit uyarısı (Vakit bölümü açıksa)
    var activePrayerAlert: PrayerAlert? { prefs.isEnabled(.vakit) ? prayerAlert : nil }
    var musicActivity: Bool { prefs.isEnabled(.muzik) && nowPlaying?.isPlaying == true }
    /// Takımın şu an oynuyorsa canlı skor
    var liveMatch: Match? { prefs.isEnabled(.futbol) ? matches.live : nil }
    /// 2 saat içinde yağmur başlayacaksa
    @Published var rainAlert: WeatherStore.RainAlert?
    var activeRainAlert: WeatherStore.RainAlert? { prefs.isEnabled(.hava) ? rainAlert : nil }
    var liveActivity: Bool { activePrayerAlert != nil || liveMatch != nil || activeRainAlert != nil || musicActivity }

    /// Kapalı haldeki boyut: canlı etkinlik varken iki yana kanat eklenir
    /// Kapalı çentikte o an ne gösterilecek (öncelik sırasıyla)
    enum Closed {
        case volume, agentAttention(AgentStore.Session), prayer(PrayerAlert), match(Match), move, focus
        case agentWorking(AgentStore.Session), rain(WeatherStore.RainAlert), music
    }

    var closedActivity: Closed? {
        if volume.flash { return .volume }
        let agent = prefs.isEnabled(.ai) ? agents.activity : nil
        if let a = agent, a.state != .working { return .agentAttention(a) }
        if let p = activePrayerAlert { return .prayer(p) }
        if let m = liveMatch { return .match(m) }
        if move.phase != .idle { return .move }
        if let a = agent { return .agentWorking(a) }
        if focus.phase != .idle || focus.banner != nil { return .focus }
        if let r = activeRainAlert { return .rain(r) }
        if musicActivity { return .music }
        return nil
    }

    var closedSize: CGSize {
        guard let c = closedActivity else { return notchSize }
        let extra: CGFloat = switch c {
        case .agentAttention, .agentWorking: 46
        case .match: 28
        case .focus: 24
        case .volume, .move: 22
        default: 14
        }
        let wing = notchSize.height + extra
        return CGSize(width: notchSize.width + wing * 2, height: notchSize.height)
    }

    private var bag: AnyCancellable?
    private var prayerBag: AnyCancellable?

    private var prefsBag: AnyCancellable?
    private var matchBag: AnyCancellable?
    private var rainBag: AnyCancellable?
    private var extraBags: [AnyCancellable] = []

    /// Pano yalnızca bölüm açıkken izlenir
    func updateClipboardWatching() {
        if prefs.isEnabled(.pano) { clipboard.start() } else { clipboard.stop() }
    }

    init() {
        // Tercihler değişince görünümü yenile; seçili sekme gizlendiyse ilkine geç
        prefsBag = prefs.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.objectWillChange.send()
                self.updateClipboardWatching()
                let visible = self.prefs.visibleTabs
                if !visible.contains(self.tab), let first = visible.first { self.tab = first }
            }
        }
        if let first = prefs.visibleTabs.first { tab = first }
        matchBag = matches.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { self?.objectWillChange.send() } }
        }
        updateClipboardWatching()
        move.isFocusing = { [weak self] in
            guard let f = self?.focus else { return false }
            return f.phase == .focus && !f.paused
        }
        for o in [volume.objectWillChange, focus.objectWillChange, agents.objectWillChange, move.objectWillChange] {
            extraBags.append(o.sink { [weak self] in
                DispatchQueue.main.async { withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) { self?.objectWillChange.send() } }
            })
        }
        rainBag = weather.$rainAlert.removeDuplicates().sink { [weak self] a in
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { self?.rainAlert = a }
        }
        bag = music.$now.removeDuplicates().sink { [weak self] now in
            guard let self else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { self.nowPlaying = now }
        }
        prayerBag = prayer.$alert.removeDuplicates().sink { [weak self] alert in
            guard let self else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { self.prayerAlert = alert }
        }
    }
}
