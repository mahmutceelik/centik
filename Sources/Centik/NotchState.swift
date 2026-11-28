import SwiftUI
import Combine

enum NotchTab: String, CaseIterable, Identifiable, Codable {
    case muzik, raf, vakit, hava, yol, kur, takvim, animsatici, futbol, pano

    var id: String { rawValue }
    var title: String {
        switch self {
        case .muzik: return "Müzik"
        case .raf: return "Raf"
        case .vakit: return "Vakit"
        case .hava: return "Hava"
        case .yol: return "Yol"
        case .kur: return "Piyasa"
        case .takvim: return "Takvim"
        case .animsatici: return "Anımsatıcı"
        case .futbol: return "Maçlar"
        case .pano: return "Pano"
        }
    }
    var icon: String {
        switch self {
        case .muzik: return "music.note"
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
        case .muzik: return "Spotify, Apple Müzik, Chrome, YouTube…"
        case .raf: return "Dosyaları çentiğe bırak, sonra al"
        case .vakit: return "81 il için namaz vakitleri ve hatırlatma"
        case .hava: return "Hava durumu ve şemsiye al/alma önerisi"
        case .yol: return "Neredesin, eve kaç dakika (trafikle)"
        case .kur: return "Döviz, altın, Bitcoin ve Ethereum"
        case .takvim: return "Apple ve Google Takvim etkinliklerin"
        case .animsatici: return "Apple Anımsatıcılar'daki yapılacakların"
        case .futbol: return "Takımının maçları ve canlı skor"
        case .pano: return "Kopyaladığın son yazılar"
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
    var closedSize: CGSize {
        guard liveActivity else { return notchSize }
        let wing = notchSize.height + (activePrayerAlert == nil && liveMatch != nil ? 28 : 14)
        return CGSize(width: notchSize.width + wing * 2, height: notchSize.height)
    }

    private var bag: AnyCancellable?
    private var prayerBag: AnyCancellable?

    private var prefsBag: AnyCancellable?
    private var matchBag: AnyCancellable?
    private var rainBag: AnyCancellable?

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
