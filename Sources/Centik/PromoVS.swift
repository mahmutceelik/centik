import AppKit
import SwiftUI

/// `--promo <çıktı.mp4> --once-sonra`: "Önce / Sonra" bölünmüş ekran TikTok videosu (1080×1920, ~19 sn).
/// Üst yarı: Çentik'ten önce (gri, boş çentik, pencere kalabalığı, tık sayacı).
/// Alt yarı: Çentik'le (aynı iş, çentikte tek bakışta).
@MainActor
enum PromoVS {
    static let beat = PromoTT.beat
    static let hookEnd = beat * 4
    static let sceneDur = beat * 6

    struct Scene {
        let tab: NotchTab
        let before: String          // eski yol
        let windows: [String]       // üstte açılan pencereler
        let clicks: Int
        let after: String           // Çentik'le
        var closedFor: Double = 0.55
        var sound: String? = nil
        var soundAt: Double = 0.7
        var volume: Float = 0.4
    }

    static let scenes: [Scene] = [
        .init(tab: .muzik, before: "Şarkıyı geçmek için\nSpotify'ı bul, aç, geç", windows: ["Safari", "Mail", "Spotify"], clicks: 3,
              after: "Çentikten geç 🎧"),
        .init(tab: .futbol, before: "Maç ne zaman?\nTelefonu aç, uygulamayı aç", windows: ["📱 Telefon", "Maç uygulaması"], clicks: 4,
              after: "Fikstür zaten çentikte ⚽️", closedFor: 0, sound: "crowd", soundAt: 0.55, volume: 0.35),
        .init(tab: .ai, before: "Claude bitti mi?\nTerminale bak, bak, bak", windows: ["Terminal", "Terminal", "Terminal"], clicks: 6,
              after: "Bitince çentik söyler 🤖", closedFor: 0.9, sound: "bell", soundAt: 1.0, volume: 0.45),
        .init(tab: .hava, before: "Hava sitesine gir,\nreklamları kapat", windows: ["hava-durumu.com", "Reklam ✕", "Reklam ✕"], clicks: 5,
              after: "Şemsiye lazımsa söyler ☔️", sound: "rain", soundAt: 0.55, volume: 0.3),
        .init(tab: .kur, before: "Dolar kaç?\nGoogle'la, ara, bul", windows: ["Google", "dolar kaç", "Sonuçlar"], clicks: 4,
              after: "Dolar, altın tek bakışta 💸", closedFor: 0, sound: "trink", soundAt: 0.5),
    ]

    static var scenesEnd: Double { hookEnd + Double(scenes.count) * sceneDur }
    static var duration: Double { scenesEnd + beat * 8 }
    static func start(_ i: Int) -> Double { hookEnd + Double(i) * sceneDur }
    static func index(_ t: Double) -> Int? {
        guard t >= hookEnd, t < scenesEnd else { return nil }
        return min(scenes.count - 1, Int((t - hookEnd) / sceneDur))
    }

    static var sounds: [(Double, String, Float)] {
        var c: [(Double, String, Float)] = [(0, "kick", 0.55)]
        for k in 0..<8 { c.append((Double(k) * beat / 2, "hat", k % 2 == 0 ? 0.22 : 0.12)) }
        c.append((hookEnd - 0.3, "whoosh", 0.5))
        c += PromoTT.music(from: hookEnd, duration: duration)
        for (i, s) in scenes.enumerated() {
            if i > 0 { c.append((start(i) - 0.22, "whoosh", 0.25)) }
            // "önce" tarafında tık sesleri
            for k in 0..<min(s.clicks, 4) { c.append((start(i) + 0.15 + Double(k) * 0.22, "click", 0.35)) }
            if let snd = s.sound { c.append((start(i) + s.soundAt, snd, s.volume)) }
        }
        c.append((scenesEnd - 0.25, "whoosh", 0.4))
        c.append((scenesEnd, "swell", 0.4))
        return c
    }

    static func openProgress(_ t: Double) -> Double {
        if let i = index(t) {
            let l = t - start(i), cf = scenes[i].closedFor
            if cf == 0 { return Promo.spring(l, response: 0.36, damping: 0.74) }
            return l < cf ? 0 : Promo.spring(l - cf, response: 0.36, damping: 0.74)
        }
        return 0
    }

    static func configure(_ s: NotchState, at t: Double) {
        Waveform.frameTime = t
        let p = openProgress(t)
        s.openProgress = CGFloat(p)
        s.isOpen = p >= 0.5
        s.nowPlaying = nil; s.rainAlert = nil; s.prayerAlert = nil
        s.matches.setDemo(past: Promo.demoPast, upcoming: Promo.demoUpcoming)
        s.agents.setDemo([])
        s.focus.stop()
        guard let i = index(t) else {
            if t >= scenesEnd { s.nowPlaying = s.music.now }
            return
        }
        let sc = scenes[i]
        s.tab = sc.tab
        Promo.apply(s, tab: sc.tab, local: t - start(i), aiDoneAt: 1.0)
    }
}

// MARK: - Kare

struct VSFrame: View {
    let t: Double
    @ObservedObject var state: NotchState
    let icon: NSImage

    private let W = CGFloat(Promo.W), H = CGFloat(Promo.H)
    private static let pink = Color(red: 1, green: 0.27, blue: 0.47)
    private static let green = Color(red: 0.2, green: 0.85, blue: 0.5)
    private var half: CGFloat { H / 2 }

    private var idx: Int? { PromoVS.index(t) }
    private var local: Double { idx.map { t - PromoVS.start($0) } ?? (t >= PromoVS.scenesEnd ? t - PromoVS.scenesEnd : t) }
    private var splitOn: Double {
        let inn = Promo.ease((t - (PromoVS.hookEnd - 0.25)) / 0.3)
        let out = Promo.ease((t - (PromoVS.scenesEnd + 0.2)) / 0.3)
        return inn * (1 - out)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            before.frame(width: W, height: half).clipped()
            after.frame(width: W, height: half).clipped().offset(y: half)
            divider
            hook
            ending
            flash
        }
        .frame(width: W, height: H)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    private var flash: some View {
        let cut = idx != nil || (t >= PromoVS.scenesEnd && t < PromoVS.scenesEnd + 0.3)
        return Color.white.opacity(cut ? 0.2 * exp(-local * 22) : 0)
    }

    // MARK: Ayraç ve etiketler

    private var divider: some View {
        ZStack {
            Rectangle().fill(.white).frame(width: W, height: 6).position(x: W / 2, y: half)
            label("ÖNCE 😐", bg: Color(white: 0.35)).position(x: 150, y: 210)
            label("ÇENTİK'LE 😎", bg: Self.pink).position(x: 190, y: half + 60)
        }
        .frame(width: W, height: H)
        .opacity(splitOn)
    }

    private func label(_ s: String, bg: Color) -> some View {
        Text(s).font(.system(size: 40, weight: .black, design: .rounded)).foregroundStyle(.white)
            .padding(.horizontal, 22).padding(.vertical, 8)
            .background(Capsule().fill(bg))
    }

    // MARK: Üst yarı: önce

    private var before: some View {
        let i = idx ?? 0
        let sc = PromoVS.scenes[i]
        return ZStack(alignment: .top) {
            LinearGradient(colors: [Color(white: 0.42), Color(white: 0.22)], startPoint: .top, endPoint: .bottom)
            // boş çentik
            UnevenRoundedRectangle(bottomLeadingRadius: 30, bottomTrailingRadius: 30)
                .fill(.black).frame(width: 330, height: 58)
            // pencere kalabalığı
            ForEach(Array(sc.windows.enumerated()), id: \.offset) { k, title in
                let a = Promo.spring(local - 0.15 - Double(k) * 0.22, response: 0.3, damping: 0.7)
                fakeWindow(title)
                    .scaleEffect(0.7 + 0.3 * a)
                    .opacity(idx == nil ? 0 : min(1, a * 1.5))
                    .position(x: W / 2 - 150 + CGFloat(k) * 120, y: 400 + CGFloat(k) * 46)
            }
            // tık sayacı
            let shown = min(sc.clicks, Int(max(0, (local - 0.15) / 0.18)) + 1)
            Text("🖱 \(idx == nil ? 0 : shown) tık")
                .font(.system(size: 44, weight: .black, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(Capsule().fill(Color.red.opacity(0.85)))
                .position(x: W - 200, y: 210)
                .opacity(idx == nil ? 0 : 1)
            TTBox(text: sc.before, size: 46, fg: .white, bg: Color(white: 0.12))
                .position(x: W / 2, y: half - 150)
                .opacity(idx == nil ? 0 : Promo.ease((local - 0.05) / 0.15))
        }
        .saturation(0.2)
        .opacity(splitOn)
    }

    private func fakeWindow(_ title: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(Color(white: 0.7)).frame(width: 14, height: 14) }
                Spacer()
                Text(title).font(.system(size: 24, weight: .semibold)).foregroundStyle(.black.opacity(0.7))
                Spacer()
            }
            .padding(.horizontal, 16).frame(height: 44).background(Color(white: 0.88))
            VStack(alignment: .leading, spacing: 12) {
                ForEach(0..<3, id: \.self) { r in
                    RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.85)).frame(width: CGFloat(260 - r * 50), height: 16)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(18)
        }
        .frame(width: 420, height: 230)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
    }

    // MARK: Alt yarı: Çentik'le (kanca ve kapanışta tam ekran gibi davranır)

    private var after: some View {
        let p = min(1, max(0, PromoVS.openProgress(t)))
        let closed = 1.6
        let punch = 1 + 0.06 * exp(-local * 9)
        let sc = idx.map { PromoVS.scenes[$0] }
        return ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 1, green: 0.42, blue: 0.3), Color(red: 0.93, green: 0.2, blue: 0.5),
                                    Color(red: 0.42, green: 0.14, blue: 0.62)], startPoint: .top, endPoint: .bottom)
            NotchView().environmentObject(state)
                .frame(width: 700, height: 300)
                .scaleEffect(1.5, anchor: .top)
                .frame(width: W, height: 450, alignment: .top)
                .scaleEffect((closed + (1.08 - closed) * p) * punch, anchor: .top)
            if let sc {
                let s = Promo.spring(local - 0.6, response: 0.3, damping: 0.62)
                VStack(spacing: 16) {
                    Text("🖱 0–1 tık").font(.system(size: 40, weight: .black, design: .rounded)).foregroundStyle(.white)
                        .padding(.horizontal, 20).padding(.vertical, 8)
                        .background(Capsule().fill(Self.green.opacity(0.9)))
                    TTBox(text: sc.after, size: 54)
                }
                .scaleEffect(0.75 + 0.25 * s).opacity(min(1, s * 1.6))
                .position(x: W / 2, y: 520)
            }
        }
        .opacity(splitOn)
    }

    // MARK: Kanca ve kapanış

    private var hook: some View {
        let a = Promo.spring(t, response: 0.3, damping: 0.6)
        let b = Promo.spring(t - 0.75, response: 0.32, damping: 0.6)
        let gone = Promo.ease((t - (PromoVS.hookEnd - 0.2)) / 0.2)
        return VStack(spacing: 30) {
            TTBox(text: "Çentik'ten önce 😐\nÇentik'ten sonra 😎", size: 66)
                .scaleEffect(0.85 + 0.15 * a)
            TTBox(text: "Farkı gör 👇", size: 52, fg: .white, bg: Self.pink)
                .scaleEffect(0.7 + 0.3 * b).opacity(min(1, b * 1.5))
        }
        .opacity(1 - gone)
        .position(x: W / 2, y: 900)
    }

    private var ending: some View {
        let t0 = PromoVS.scenesEnd + 0.45
        let s = Promo.spring(t - t0, response: 0.5, damping: 0.65)
        let a = Promo.ease((t - t0) / 0.3)
        let b = Promo.spring(t - t0 - PromoVS.beat * 2, response: 0.32, damping: 0.6)
        let c = Promo.spring(t - t0 - PromoVS.beat * 4, response: 0.32, damping: 0.6)
        return VStack(spacing: 28) {
            Text("22 tık → 5 tık").font(.system(size: 64, weight: .black, design: .rounded)).foregroundStyle(Self.green)
            Image(nsImage: icon).resizable().frame(width: 230, height: 230)
                .scaleEffect(0.5 + 0.5 * s)
                .shadow(color: Self.pink.opacity(0.5), radius: 50)
            Text("Çentik").font(.system(size: 104, weight: .black)).foregroundStyle(.white)
            Text("Ücretsiz · Türkçe · Açık kaynak").font(.system(size: 40, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
            TTBox(text: "Link profilde 🔗", size: 54, fg: .white, bg: Self.pink)
                .scaleEffect(0.7 + 0.3 * b).opacity(min(1, b * 1.5))
                .padding(.top, 12)
            TTBox(text: "Sen hangisisin: önce mi, sonra mı? 👇", size: 42)
                .scaleEffect(0.7 + 0.3 * c).opacity(min(1, c * 1.5))
        }
        .opacity(a)
        .position(x: W / 2, y: 880)
    }
}
