import SwiftUI
import Combine

enum NotchTab: String, CaseIterable, Identifiable, Codable {
    case muzik, raf, vakit, kur, takvim, animsatici

    var id: String { rawValue }
    var title: String {
        switch self {
        case .muzik: return "Müzik"
        case .raf: return "Raf"
        case .vakit: return "Vakit"
        case .kur: return "Piyasa"
        case .takvim: return "Takvim"
        case .animsatici: return "Anımsatıcı"
        }
    }
    var icon: String {
        switch self {
        case .muzik: return "music.note"
        case .raf: return "tray.full"
        case .vakit: return "moon.stars"
        case .kur: return "chart.line.uptrend.xyaxis"
        case .takvim: return "calendar"
        case .animsatici: return "checklist"
        }
    }
    var blurb: String {
        switch self {
        case .muzik: return "Spotify, Apple Müzik, Chrome, YouTube…"
        case .raf: return "Dosyaları çentiğe bırak, sonra al"
        case .vakit: return "81 il için namaz vakitleri ve hatırlatma"
        case .kur: return "Döviz, altın, Bitcoin ve Ethereum"
        case .takvim: return "Apple ve Google Takvim etkinliklerin"
        case .animsatici: return "Apple Anımsatıcılar'daki yapılacakların"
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

    /// Kapalıyken müzik çalıyorsa: çentik yanlara genişler (canlı etkinlik)
    @Published var nowPlaying: NowPlaying?
    /// Vakte az kaldıysa (müzikten önceliklidir)
    @Published var prayerAlert: PrayerAlert?
    /// Kapalı çentikte gösterilecek vakit uyarısı (Vakit bölümü açıksa)
    var activePrayerAlert: PrayerAlert? { prefs.isEnabled(.vakit) ? prayerAlert : nil }
    var musicActivity: Bool { prefs.isEnabled(.muzik) && nowPlaying?.isPlaying == true }
    var liveActivity: Bool { activePrayerAlert != nil || musicActivity }

    /// Kapalı haldeki boyut: canlı etkinlik varken iki yana kanat eklenir
    var closedSize: CGSize {
        guard liveActivity else { return notchSize }
        let wing = notchSize.height + 14
        return CGSize(width: notchSize.width + wing * 2, height: notchSize.height)
    }

    private var bag: AnyCancellable?
    private var prayerBag: AnyCancellable?

    private var prefsBag: AnyCancellable?

    init() {
        // Tercihler değişince görünümü yenile; seçili sekme gizlendiyse ilkine geç
        prefsBag = prefs.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.objectWillChange.send()
                let visible = self.prefs.visibleTabs
                if !visible.contains(self.tab), let first = visible.first { self.tab = first }
            }
        }
        if let first = prefs.visibleTabs.first { tab = first }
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
