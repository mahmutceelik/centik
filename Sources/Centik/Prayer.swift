import Foundation
import SwiftUI

struct PrayerTime: Identifiable, Equatable {
    let name: String
    let date: Date
    var id: String { name }
}

/// Bir sonraki vakte kısa süre kaldığında kapalı çentikte gösterilir.
struct PrayerAlert: Equatable {
    let name: String
    let minutes: Int
}

/// Namaz vakitleri: Aladhan API, Diyanet yöntemi (method=13). Günlük önbellekli.
@MainActor
final class PrayerStore: ObservableObject {
    static let cities = [
        "Adana", "Adıyaman", "Afyonkarahisar", "Ağrı", "Aksaray", "Amasya", "Ankara", "Antalya", "Ardahan", "Artvin",
        "Aydın", "Balıkesir", "Bartın", "Batman", "Bayburt", "Bilecik", "Bingöl", "Bitlis", "Bolu", "Burdur",
        "Bursa", "Çanakkale", "Çankırı", "Çorum", "Denizli", "Diyarbakır", "Düzce", "Edirne", "Elazığ", "Erzincan",
        "Erzurum", "Eskişehir", "Gaziantep", "Giresun", "Gümüşhane", "Hakkari", "Hatay", "Iğdır", "Isparta", "İstanbul",
        "İzmir", "Kahramanmaraş", "Karabük", "Karaman", "Kars", "Kastamonu", "Kayseri", "Kilis", "Kırıkkale", "Kırklareli",
        "Kırşehir", "Kocaeli", "Konya", "Kütahya", "Malatya", "Manisa", "Mardin", "Mersin", "Muğla", "Muş",
        "Nevşehir", "Niğde", "Ordu", "Osmaniye", "Rize", "Sakarya", "Samsun", "Siirt", "Sinop", "Sivas",
        "Şanlıurfa", "Şırnak", "Tekirdağ", "Tokat", "Trabzon", "Tunceli", "Uşak", "Van", "Yalova", "Yozgat", "Zonguldak",
    ]

    /// Kapalı çentikte geri sayım bu kadar dakika kala başlar
    static let alertWindow = 15

    @Published var city: String {
        didSet {
            UserDefaults.standard.set(city, forKey: "prayer.city")
            today = []; tomorrow = []
            Task { await load() }
        }
    }
    @Published var notifyInNotch: Bool {
        didSet { UserDefaults.standard.set(notifyInNotch, forKey: "prayer.notify"); tick() }
    }
    @Published private(set) var today: [PrayerTime] = []
    @Published private(set) var tomorrow: [PrayerTime] = []
    @Published private(set) var now = Date()
    @Published private(set) var alert: PrayerAlert?
    @Published private(set) var error: String?

    private var timer: Timer?
    private var loadedDay: String?

    init() {
        city = UserDefaults.standard.string(forKey: "prayer.city") ?? "İstanbul"
        notifyInNotch = UserDefaults.standard.object(forKey: "prayer.notify") as? Bool ?? true
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer?.tolerance = 2
        Task { await load() }
    }

    /// Sıradaki vakit (yatsıdan sonra yarının imsakı)
    var next: PrayerTime? {
        today.first { $0.date > now } ?? tomorrow.first
    }

    /// Gösterilecek liste: yatsıdan sonra yarının vakitleri
    var displayed: [PrayerTime] {
        today.contains { $0.date > now } || tomorrow.isEmpty ? today : tomorrow
    }

    func countdownText(to p: PrayerTime) -> String {
        let mins = Int(ceil(p.date.timeIntervalSince(now) / 60))
        let h = mins / 60, m = mins % 60
        let suffix = Self.dativeSuffix(p.name)
        if h == 0 { return L("\(p.name)\(suffix) \(m) dk", "\(p.name) in \(m) min") }
        return m == 0 ? L("\(p.name)\(suffix) \(h) sa", "\(p.name) in \(h) h")
                      : L("\(p.name)\(suffix) \(h) sa \(m) dk", "\(p.name) in \(h) h \(m) min")
    }

    /// Türkçe yönelme eki: Akşam'a, Öğle'ye, Güneş'e, İmsak'a…
    static func dativeSuffix(_ name: String) -> String {
        switch name {
        case "İmsak", "Akşam": return "'a"
        case "Güneş": return "'e"
        case "Öğle", "İkindi": return "'ye"
        case "Yatsı": return "'ya"
        default: return "'e"
        }
    }

    func tick() {
        now = Date()
        let day = Self.dayKey(now)
        if loadedDay != nil, loadedDay != day { Task { await load() } }

        var newAlert: PrayerAlert?
        if notifyInNotch, let n = next {
            let mins = Int(ceil(n.date.timeIntervalSince(now) / 60))
            if mins > 0, mins <= Self.alertWindow { newAlert = PrayerAlert(name: n.name, minutes: mins) }
        }
        if newAlert != alert { alert = newAlert }
    }

    func load() async {
        let d = Date()
        let tmr = Calendar.current.date(byAdding: .day, value: 1, to: d)!
        async let a = fetch(day: d)
        async let b = fetch(day: tmr)
        let (t1, t2) = await (a, b)
        if let t1 { today = t1; loadedDay = Self.dayKey(d); error = nil } else { error = L("Vakitler alınamadı", "Couldn't load prayer times") }
        if let t2 { tomorrow = t2 }
        tick()
    }

    private static func dayKey(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "dd-MM-yyyy"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: d)
    }

    /// "Şanlıurfa" → "Sanliurfa" (API için)
    private static func ascii(_ s: String) -> String {
        let map: [Character: String] = ["ç": "c", "Ç": "C", "ğ": "g", "Ğ": "G", "ı": "i", "İ": "I",
                                        "ö": "o", "Ö": "O", "ş": "s", "Ş": "S", "ü": "u", "Ü": "U"]
        return s.map { map[$0] ?? String($0) }.joined()
    }

    private func fetch(day: Date) async -> [PrayerTime]? {
        let key = Self.dayKey(day)
        let cacheKey = "prayer.cache.\(city).\(key)"
        var timings = UserDefaults.standard.dictionary(forKey: cacheKey) as? [String: String]

        if timings == nil {
            var c = URLComponents(string: "https://api.aladhan.com/v1/timingsByCity/\(key)")!
            c.queryItems = [.init(name: "city", value: Self.ascii(city)),
                            .init(name: "country", value: "Turkey"),
                            .init(name: "method", value: "13")]
            guard let (data, _) = try? await URLSession.shared.data(from: c.url!),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let t = (json["data"] as? [String: Any])?["timings"] as? [String: String] else { return nil }
            timings = t
            UserDefaults.standard.set(t, forKey: cacheKey)
        }
        guard let timings else { return nil }

        // Diyanet'teki "İmsak" = API'deki Fajr
        let order: [(String, String)] = [(L("İmsak", "Fajr"), "Fajr"), (L("Güneş", "Sunrise"), "Sunrise"), (L("Öğle", "Dhuhr"), "Dhuhr"),
                                         (L("İkindi", "Asr"), "Asr"), (L("Akşam", "Maghrib"), "Maghrib"), (L("Yatsı", "Isha"), "Isha")]
        let cal = Calendar.current
        return order.compactMap { name, apiKey in
            guard let raw = timings[apiKey]?.split(separator: " ").first else { return nil }
            let hm = raw.split(separator: ":").compactMap { Int($0) }
            guard hm.count == 2,
                  let date = cal.date(bySettingHour: hm[0], minute: hm[1], second: 0, of: day) else { return nil }
            return PrayerTime(name: name, date: date)
        }
    }

    /// Ekran görüntüsü modu: kullanıcının şehrini değiştirmeden belirli bir şehirle yükle
    func loadDemo(city demoCity: String) async {
        let real = UserDefaults.standard.string(forKey: "prayer.city")
        city = demoCity          // didSet kaydeder ve yükler
        await load()
        if let real { UserDefaults.standard.set(real, forKey: "prayer.city") } else { UserDefaults.standard.removeObject(forKey: "prayer.city") }
    }

    /// Ekran görüntüsü modu için
    func setDemo(today: [PrayerTime], now: Date) {
        self.today = today; self.now = now
    }
}

private let gold = Color(red: 0.98, green: 0.80, blue: 0.42)

struct PrayerWidget: View {
    @ObservedObject var prayer: PrayerStore
    var nativeControls = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                if let n = prayer.next {
                    Image(systemName: "moon.stars.fill").foregroundStyle(gold)
                    Text(prayer.countdownText(to: n))
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                } else {
                    Text(prayer.error ?? L("Yükleniyor…", "Loading…")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                if nativeControls {
                    Toggle(L("Çentikte hatırlat", "Remind me in the notch"), isOn: $prayer.notifyInNotch)
                        .toggleStyle(.switch).controlSize(.mini)
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                        .help(L("Vakte \(PrayerStore.alertWindow) dakika kala kapalı çentikte geri sayım göster", "Show a countdown in the closed notch \(PrayerStore.alertWindow) minutes before"))
                    Menu {
                        ForEach(PrayerStore.cities, id: \.self) { c in
                            Button(c) { prayer.city = c }
                        }
                    } label: {
                        Label(prayer.city, systemImage: "mappin.and.ellipse").font(.system(size: 11, weight: .medium))
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                } else {
                    Label(prayer.city, systemImage: "mappin.and.ellipse")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                }
            }

            HStack(spacing: 8) {
                ForEach(prayer.displayed) { p in card(p) }
            }
        }
    }

    private func card(_ p: PrayerTime) -> some View {
        let isNext = prayer.next == p
        let passed = p.date <= prayer.now
        return VStack(alignment: .leading, spacing: 4) {
            Text(p.name).font(.system(size: 11, weight: .medium))
                .foregroundStyle(isNext ? gold : .white.opacity(0.6))
            Text(p.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                .font(.system(size: 17, weight: .semibold).monospacedDigit())
                .environment(\.locale, Lang.locale)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(isNext ? gold.opacity(0.16) : Color.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isNext ? gold.opacity(0.6) : .clear, lineWidth: 1))
        .opacity(passed && !isNext ? 0.45 : 1)
    }
}

/// Kapalı çentik: solda hilal, sağda kalan dakika.
struct PrayerActivityView: View {
    let alert: PrayerAlert
    let height: CGFloat

    var body: some View {
        HStack {
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(gold)
            Spacer()
            Text(L("\(alert.minutes) dk", "\(alert.minutes) min"))
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(gold)
        }
        .frame(height: height)
        .help(L("\(alert.name)\(PrayerStore.dativeSuffix(alert.name)) \(alert.minutes) dk", "\(alert.name) in \(alert.minutes) min"))
    }
}
