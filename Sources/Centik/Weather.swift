import Foundation
import SwiftUI

/// Hava durumu: Open-Meteo (ücretsiz, anahtarsız). Konum izni istemez; şehir seçilir (varsayılan: Vakit şehri).
@MainActor
final class WeatherStore: ObservableObject {
    struct Hour: Identifiable {
        let date: Date
        let temp: Double
        let rain: Int        // yağış ihtimali %
        let precip: Double   // mm
        let code: Int
        var id: Date { date }
    }

    struct Advice: Equatable {
        enum Level { case take, maybe, none, snow }
        let level: Level
        let title: String
        let detail: String
    }

    /// Kapalı çentikte: 2 saat içinde yağmur başlayacaksa
    struct RainAlert: Equatable { let prob: Int; let hour: Date }

    @Published var city: String {
        didSet { UserDefaults.standard.set(city, forKey: "weather.city"); coords = nil; Task { await fetch() } }
    }
    @Published private(set) var temp: Double?
    @Published private(set) var feels: Double?
    @Published private(set) var humidity: Int?
    @Published private(set) var wind: Double?
    @Published private(set) var code = 0
    @Published private(set) var isDay = true
    @Published private(set) var high: Double?
    @Published private(set) var low: Double?
    @Published private(set) var hours: [Hour] = []
    @Published private(set) var tomorrowRain: Int?
    @Published private(set) var error: String?
    @Published private(set) var rainAlert: RainAlert?

    private var coords: (Double, Double)?
    private var lastFetch: Date?
    private var timer: Timer?

    init() {
        city = UserDefaults.standard.string(forKey: "weather.city")
            ?? UserDefaults.standard.string(forKey: "prayer.city") ?? "İstanbul"
        if Preferences.shared.isEnabled(.hava) { Task { await fetch() } }
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard Preferences.shared.isEnabled(.hava) else { return }
                self?.lastFetch = nil; self?.refreshIfNeeded()
            }
        }
    }

    func refreshIfNeeded() {
        if let lastFetch, Date().timeIntervalSince(lastFetch) < 900 { return }
        Task { await fetch() }
    }

    func fetch() async {
        lastFetch = Date()
        if coords == nil { coords = await geocode(city) }
        guard let (lat, lon) = coords else { error = "Şehir bulunamadı"; lastFetch = nil; return }
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)"
            + "&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m,relative_humidity_2m,is_day"
            + "&hourly=temperature_2m,precipitation_probability,precipitation,weather_code"
            + "&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max"
            + "&timezone=auto&forecast_days=2")!
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cur = j["current"] as? [String: Any], let h = j["hourly"] as? [String: Any] else {
            error = "Hava durumu alınamadı"; lastFetch = nil; return
        }
        func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        temp = num(cur["temperature_2m"]); feels = num(cur["apparent_temperature"])
        humidity = (cur["relative_humidity_2m"] as? NSNumber)?.intValue
        wind = num(cur["wind_speed_10m"]); code = (cur["weather_code"] as? NSNumber)?.intValue ?? 0
        isDay = (cur["is_day"] as? NSNumber)?.intValue != 0

        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd'T'HH:mm"; fmt.locale = Locale(identifier: "en_US_POSIX")
        if let tz = j["timezone"] as? String { fmt.timeZone = TimeZone(identifier: tz) }
        let times = h["time"] as? [String] ?? []
        let temps = h["temperature_2m"] as? [NSNumber] ?? [], probs = h["precipitation_probability"] as? [NSNumber] ?? []
        let mm = h["precipitation"] as? [NSNumber] ?? [], codes = h["weather_code"] as? [NSNumber] ?? []
        let now = Date().addingTimeInterval(-3600)
        hours = times.indices.compactMap { i -> Hour? in
            guard let d = fmt.date(from: times[i]), d >= now, i < temps.count else { return nil }
            return Hour(date: d, temp: temps[i].doubleValue, rain: i < probs.count ? probs[i].intValue : 0,
                        precip: i < mm.count ? mm[i].doubleValue : 0, code: i < codes.count ? codes[i].intValue : 0)
        }
        if let d = j["daily"] as? [String: Any] {
            high = (d["temperature_2m_max"] as? [NSNumber])?.first?.doubleValue
            low = (d["temperature_2m_min"] as? [NSNumber])?.first?.doubleValue
            tomorrowRain = (d["precipitation_probability_max"] as? [NSNumber]).flatMap { $0.count > 1 ? $0[1].intValue : nil }
        }
        error = nil
        updateAlert()
    }

    private func geocode(_ name: String) async -> (Double, Double)? {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "1"),
                        .init(name: "language", value: "tr"), .init(name: "countryCode", value: "TR")]
        guard let (data, _) = try? await URLSession.shared.data(from: c.url!),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = (j["results"] as? [[String: Any]])?.first,
              let lat = (r["latitude"] as? NSNumber)?.doubleValue, let lon = (r["longitude"] as? NSNumber)?.doubleValue else { return nil }
        return (lat, lon)
    }

    // MARK: Şemsiye kararı

    private static func isRainy(_ h: Hour) -> Bool { h.rain >= 50 || h.precip >= 0.3 }
    private static func isSnow(_ code: Int) -> Bool { (71...77).contains(code) || code == 85 || code == 86 }

    /// Önümüzdeki 12 saate bakarak şemsiye önerisi
    var advice: Advice? {
        let next = Array(hours.prefix(12))
        guard !next.isEmpty else { return nil }
        let tr = Locale(identifier: "tr_TR")
        func hh(_ d: Date) -> String { d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(tr)) }
        let maxProb = next.map(\.rain).max() ?? 0
        var tail = ""
        if Calendar.current.component(.hour, from: Date()) >= 18, let t = tomorrowRain, t >= 60 { tail = " · Yarın %\(t) yağmur" }

        if let first = next.first(where: Self.isRainy) {
            let peak = next.filter(Self.isRainy).map(\.rain).max() ?? first.rain
            if Self.isSnow(first.code) {
                return Advice(level: .snow, title: "Kar bekleniyor, sıkı giyin ❄️", detail: "Saat \(hh(first.date)) civarı kar yağışı (%\(peak))" + tail)
            }
            let when = first.date <= Date() ? "Şu an yağıyor" : "Saat \(hh(first.date)) civarı yağmur bekleniyor"
            return Advice(level: .take, title: "Şemsiyeni al ☂️", detail: "\(when) (%\(peak))" + tail)
        }
        if maxProb >= 30 {
            return Advice(level: .maybe, title: "Yanına al, belki lazım olur", detail: "Önümüzdeki 12 saatte %\(maxProb)'e varan yağmur ihtimali" + tail)
        }
        return Advice(level: .none, title: "Şemsiye gerekmez", detail: "Önümüzdeki 12 saat kuru görünüyor" + tail)
    }

    private func updateAlert() {
        let soon = hours.prefix(3).first { Self.isRainy($0) && $0.rain >= 60 && $0.date.timeIntervalSinceNow < 2 * 3600 }
        let new = soon.map { RainAlert(prob: $0.rain, hour: $0.date) }
        if new != rainAlert { rainAlert = new }
    }

    /// Ekran görüntüsü modu: kullanıcının şehrini değiştirmeden başka şehirle yükle
    func loadDemo(city demo: String) async {
        let saved = UserDefaults.standard.string(forKey: "weather.city")
        coords = await geocode(demo)
        await fetch()
        if let saved { UserDefaults.standard.set(saved, forKey: "weather.city") } else { UserDefaults.standard.removeObject(forKey: "weather.city") }
        demoCity = demo
    }
    @Published var demoCity: String?

    // MARK: WMO kodları

    static func describe(_ c: Int) -> String {
        switch c {
        case 0: return "Açık"
        case 1: return "Az bulutlu"
        case 2: return "Parçalı bulutlu"
        case 3: return "Kapalı"
        case 45, 48: return "Sisli"
        case 51, 53, 55: return "Çisenti"
        case 56, 57: return "Dondurucu çisenti"
        case 61: return "Hafif yağmurlu"
        case 63: return "Yağmurlu"
        case 65: return "Kuvvetli yağmur"
        case 66, 67: return "Dondurucu yağmur"
        case 71: return "Hafif kar"
        case 73: return "Kar yağışlı"
        case 75: return "Yoğun kar"
        case 77: return "Kar taneleri"
        case 80, 81: return "Sağanak"
        case 82: return "Şiddetli sağanak"
        case 85, 86: return "Kar sağanağı"
        case 95: return "Gök gürültülü"
        case 96, 99: return "Dolu ve fırtına"
        default: return "—"
        }
    }

    static func symbol(_ c: Int, day: Bool = true) -> String {
        switch c {
        case 0: return day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}

// MARK: - Görünümler

private let tr = Locale(identifier: "tr_TR")

struct WeatherWidget: View {
    @ObservedObject var weather: WeatherStore
    var nativeControls = true

    var body: some View {
        if weather.temp == nil {
            Text(weather.error ?? "Yükleniyor…").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 14) {
                    now
                    Spacer(minLength: 0)
                    if let a = weather.advice { adviceCard(a) }
                }
                hourly
            }
        }
    }

    private var now: some View {
        HStack(spacing: 10) {
            Image(systemName: WeatherStore.symbol(weather.code, day: weather.isDay))
                .symbolRenderingMode(.multicolor).font(.system(size: 30))
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(Int((weather.temp ?? 0).rounded()))°").font(.system(size: 26, weight: .semibold).monospacedDigit())
                    Text(WeatherStore.describe(weather.code)).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                }
                Text(detailLine).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                cityLabel
            }
        }
    }

    private var detailLine: String {
        var parts: [String] = []
        if let f = weather.feels { parts.append("Hissedilen \(Int(f.rounded()))°") }
        if let h = weather.high, let l = weather.low { parts.append("↑\(Int(h.rounded()))° ↓\(Int(l.rounded()))°") }
        if let w = weather.wind { parts.append("Rüzgâr \(Int(w.rounded())) km/s") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var cityLabel: some View {
        if nativeControls {
            Menu {
                ForEach(PrayerStore.cities, id: \.self) { c in Button(c) { weather.city = c } }
            } label: {
                Label(weather.city, systemImage: "mappin.and.ellipse").font(.system(size: 10, weight: .medium))
            }
            .menuStyle(.borderlessButton).fixedSize()
        } else {
            Label(weather.demoCity ?? weather.city, systemImage: "mappin.and.ellipse")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.6))
        }
    }

    private func adviceCard(_ a: WeatherStore.Advice) -> some View {
        let color: Color = switch a.level {
        case .take: Color(red: 0.35, green: 0.6, blue: 1)
        case .snow: Color(red: 0.7, green: 0.85, blue: 1)
        case .maybe: Color(red: 1, green: 0.78, blue: 0.35)
        case .none: Color(red: 0.4, green: 0.85, blue: 0.5)
        }
        return HStack(spacing: 10) {
            Image(systemName: a.level == .none ? "checkmark.circle.fill" : a.level == .snow ? "snowflake" : "umbrella.fill")
                .font(.system(size: 22, weight: .semibold)).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).font(.system(size: 13, weight: .bold))
                Text(a.detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.65)).lineLimit(2)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(width: 290, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(0.45)))
    }

    private var hourly: some View {
        HStack(spacing: 6) {
            ForEach(weather.hours.dropFirst().prefix(8)) { h in
                VStack(spacing: 2) {
                    Text(h.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).locale(tr)))
                        .font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                    Image(systemName: WeatherStore.symbol(h.code, day: (7...18).contains(Calendar.current.component(.hour, from: h.date))))
                        .symbolRenderingMode(.multicolor).font(.system(size: 13))
                    Text("\(Int(h.temp.rounded()))°").font(.system(size: 11, weight: .semibold).monospacedDigit())
                    Text(h.rain > 0 ? "%\(h.rain)" : " ")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(h.rain >= 50 ? Color(red: 0.45, green: 0.7, blue: 1) : .white.opacity(0.4))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(h.rain >= 50 ? 0.1 : 0.05)))
            }
        }
    }
}

/// Kapalı çentikte: yağmur yaklaşıyor
struct RainAlertView: View {
    let alert: WeatherStore.RainAlert
    let height: CGFloat
    var body: some View {
        HStack {
            Image(systemName: "umbrella.fill").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(red: 0.45, green: 0.7, blue: 1))
            Spacer()
            Text("%\(alert.prob)").font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color(red: 0.45, green: 0.7, blue: 1))
        }
        .frame(height: height)
        .help("Yakında yağmur bekleniyor, şemsiyeni al")
    }
}
