import AppKit
import SwiftUI

/// `--promo <çıktı.mp4> --gun`: "Bir yazılımcının günü, çentiğinden" — dikey TikTok videosu (1080×1920, ~25 sn).
/// Saat ileri sarılır, ekranın ışığı sabahtan geceye döner; her saatte çentik kendiliğinden bir şey söyler.
@MainActor
enum PromoDay {
    static let beat = PromoTT.beat
    static let hookEnd = beat * 4
    static let sceneDur = beat * 6
    static let rollDur = 0.4          // saat ileri sarma süresi

    struct Scene {
        let minutes: Int              // günün dakikası (ör. 8*60+47)
        let tab: NotchTab
        let caption: String
        var closedFor: Double = 2.5 * 60 / 128   // 2,5 vuruş
        var sound: String? = nil
        var soundAt: Double = 0.5 * 60 / 128     // yarım vuruş
        var volume: Float = 0.4
    }

    static let scenes: [Scene] = [
        .init(minutes: 8 * 60 + 47, tab: .muzik, caption: "Güne müzikle başla 🎧"),
        .init(minutes: 10 * 60 + 15, tab: .ai, caption: "Claude kodu yazıyor,\nben kahvemi içiyorum ☕️",
              sound: "bell", soundAt: beat * 2.6, volume: 0.45),
        .init(minutes: 12 * 60 + 40, tab: .hava, caption: "Öğle yemeği mi?\nŞemsiyeni al ☔️", sound: "rain", soundAt: 0, volume: 0.3),
        .init(minutes: 14 * 60 + 5, tab: .odak, caption: "25 dakika odak,\nbildirim yok 🎯", sound: "bowl", volume: 0.35),
        .init(minutes: 16 * 60 + 25, tab: .vakit, caption: "Ezan vaktini\nkaçırma 🕌", sound: "choir", soundAt: 0.1, volume: 0.35),
        .init(minutes: 18 * 60 + 10, tab: .yol, caption: "Eve kaç dakika?\n38, trafik dahil 🚗", closedFor: beat * 0.6,
              sound: "horn", soundAt: beat * 1.5, volume: 0.3),
        .init(minutes: 20 * 60 + 30, tab: .futbol, caption: "Sıradaki maç ne zaman?\nÇentikte ⚽️", closedFor: beat * 0.6,
              sound: "crowd", soundAt: 0, volume: 0.35),
    ]

    static var scenesEnd: Double { hookEnd + Double(scenes.count) * sceneDur }
    static var duration: Double { scenesEnd + beat * 8 }
    static func start(_ i: Int) -> Double { hookEnd + Double(i) * sceneDur }
    static func index(_ t: Double) -> Int? {
        guard t >= hookEnd, t < scenesEnd else { return nil }
        return min(scenes.count - 1, Int((t - hookEnd) / sceneDur))
    }

    /// Ekranda görünen saat (dakika, kesirli): sahne başında bir öncekinden ileri sarar
    static func clock(_ t: Double) -> Double {
        let first = Double(scenes[0].minutes), last = Double(scenes[scenes.count - 1].minutes)
        guard t >= hookEnd else { return first - 60 + 60 * Promo.ease(t / hookEnd) }   // 07:47 → 08:47
        guard let i = index(t) else { return min(23 * 60 + 30, last + (23 * 60 + 30 - last) * Promo.ease((t - scenesEnd) / 0.6)) }
        let prev = i == 0 ? first : Double(scenes[i - 1].minutes), cur = Double(scenes[i].minutes)
        return prev + (cur - prev) * Promo.ease((t - start(i)) / rollDur)
    }

    static var sounds: [(Double, String, Float)] {
        var c: [(Double, String, Float)] = []
        c.append((0, "ticktock", 0.35))
        for k in 0..<8 { c.append((Double(k) * beat / 2, "hat", k % 2 == 0 ? 0.22 : 0.12)) }
        c.append((hookEnd - 0.3, "whoosh", 0.5))
        c += PromoTT.music(from: hookEnd, duration: duration)
        for (i, s) in scenes.enumerated() {
            if i > 0 { c.append((start(i) - 0.25, "whoosh", 0.28)) }
            if let snd = s.sound { c.append((start(i) + s.soundAt, snd, s.volume)) }
        }
        c.append((scenesEnd - 0.25, "whoosh", 0.4))
        c.append((scenesEnd, "swell", 0.4))
        return c
    }

    static func openProgress(_ t: Double) -> Double {
        if let i = index(t) {
            let l = t - start(i), cf = scenes[i].closedFor
            return l < cf ? 0 : Promo.spring(l - cf, response: 0.38, damping: 0.74)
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
        Promo.apply(s, tab: sc.tab, local: t - start(i), aiDoneAt: beat * 2.6)
    }
}

// MARK: - Kare

struct DayFrame: View {
    let t: Double
    @ObservedObject var state: NotchState
    let icon: NSImage

    private let W = CGFloat(Promo.W), H = CGFloat(Promo.H)
    private static let pink = Color(red: 1, green: 0.27, blue: 0.47)
    private let screenTop: CGFloat = 400
    private let clockY: CGFloat = 1060
    private let captionY: CGFloat = 1300

    private var idx: Int? { PromoDay.index(t) }
    private var local: Double { idx.map { t - PromoDay.start($0) } ?? (t >= PromoDay.scenesEnd ? t - PromoDay.scenesEnd : t) }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            screen
            hook
            clock
            sceneCaption
            ending
            flash
        }
        .frame(width: W, height: H)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    // MARK: Günün ışığı

    /// Saate göre duvar kâğıdı renkleri (üst, orta, alt)
    private static let sky: [(Double, [(Double, Double, Double)])] = [
        (7.5, [(0.98, 0.72, 0.55), (0.62, 0.55, 0.85), (0.15, 0.15, 0.35)]),   // şafak
        (10, [(0.45, 0.75, 1.0), (0.55, 0.62, 0.95), (0.2, 0.25, 0.5)]),       // sabah
        (13, [(0.3, 0.7, 1.0), (0.3, 0.5, 0.95), (0.12, 0.2, 0.5)]),           // öğle
        (16.5, [(1.0, 0.6, 0.3), (0.9, 0.35, 0.45), (0.3, 0.12, 0.4)]),        // ikindi / gün batımı
        (18.5, [(0.85, 0.3, 0.5), (0.45, 0.15, 0.55), (0.1, 0.06, 0.25)]),     // akşam
        (21, [(0.18, 0.12, 0.42), (0.08, 0.06, 0.25), (0.02, 0.02, 0.08)]),    // gece
        (23.5, [(0.08, 0.06, 0.2), (0.03, 0.03, 0.1), (0.0, 0.0, 0.03)]),
    ]

    private func skyColors(_ hour: Double) -> [Color] {
        let s = Self.sky
        let j = s.lastIndex(where: { $0.0 <= hour }) ?? 0
        let a = s[j], b = s[min(j + 1, s.count - 1)]
        let k = b.0 > a.0 ? max(0, min(1, (hour - a.0) / (b.0 - a.0))) : 0
        return (0..<3).map { n in
            let x = a.1[n], y = b.1[n]
            return Color(red: x.0 + (y.0 - x.0) * k, green: x.1 + (y.1 - x.1) * k, blue: x.2 + (y.2 - x.2) * k)
        }
    }

    private var flash: some View {
        let cut = idx != nil || (t >= PromoDay.scenesEnd && t < PromoDay.scenesEnd + 0.3)
        return Color.white.opacity(cut ? 0.22 * exp(-local * 22) : 0)
    }

    private var screen: some View {
        let hour = PromoDay.clock(t) / 60
        let p = min(1, max(0, PromoDay.openProgress(t)))
        let closed = t < PromoDay.hookEnd ? 1.75 + 0.2 * Promo.ease(t / PromoDay.hookEnd) : 1.7
        let punch = 1 + 0.07 * exp(-local * 9)
        let out = Promo.ease((t - (PromoDay.scenesEnd + 0.35)) / 0.35)
        // güneş/ay: saate göre yay çizer
        let arc = max(0, min(1, (hour - 7) / 11.5))
        let sunX = W * (0.12 + 0.76 * arc), sunY = 760 - 260 * sin(.pi * arc)
        let night = max(0, min(1, (hour - 18.3) / 1.5))
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 60, style: .continuous)
                .fill(LinearGradient(colors: skyColors(hour), startPoint: .top, endPoint: .bottom))
                .frame(width: W * 1.4, height: H * 1.3)
            Circle()
                .fill(RadialGradient(colors: [Color(red: 1, green: 0.95, blue: 0.8), Color(red: 1, green: 0.8, blue: 0.4).opacity(0)],
                                     center: .center, startRadius: 30, endRadius: 140))
                .frame(width: 280, height: 280)
                .position(x: sunX, y: sunY)
                .opacity(1 - night)
            Image(systemName: "moon.stars.fill").font(.system(size: 110)).foregroundStyle(.white.opacity(0.85))
                .position(x: W * 0.78, y: 560)
                .opacity(night)
            NotchView().environmentObject(state)
                .frame(width: 700, height: 300)
                .scaleEffect(1.5, anchor: .top)
                .frame(width: W, height: 450, alignment: .top)
        }
        .frame(width: W, height: H, alignment: .top)
        .scaleEffect((closed + (1.08 - closed) * p) * punch * (1 - 0.15 * out), anchor: .top)
        .offset(y: screenTop)
        .opacity(1 - out)
    }

    // MARK: Saat

    private var clock: some View {
        let m = PromoDay.clock(t)
        let hh = Int(m) / 60, mm = Int(m) % 60
        let rolling = (idx.map { _ in local < PromoDay.rollDur } ?? (t < PromoDay.hookEnd)) && t > 0.05
        let gone = Promo.ease((t - (PromoDay.scenesEnd + 0.3)) / 0.3)
        let show = t < PromoDay.hookEnd ? Promo.ease((t - 0.9) / 0.3) : 1
        return HStack(spacing: 18) {
            Image(systemName: rolling ? "forward.fill" : "clock.fill")
                .font(.system(size: 54, weight: .bold)).foregroundStyle(rolling ? Self.pink : .white.opacity(0.85))
                .frame(width: 70)
            Text(String(format: "%02d:%02d", hh, mm))
                .font(.system(size: 132, weight: .black, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 12)
        }
        .scaleEffect(rolling ? 1.04 : 1)
        .opacity(show * (1 - gone))
        .position(x: W / 2 - 20, y: clockY)
    }

    // MARK: Yazılar

    private var hook: some View {
        let a = Promo.spring(t - 0.05, response: 0.35, damping: 0.6)
        let gone = Promo.ease((t - (PromoDay.hookEnd - 0.12)) / 0.12)
        return TTBox(text: "Bir yazılımcının günü,\nçentiğinden 💻", size: 66)
            .scaleEffect(0.7 + 0.3 * a).opacity(min(1, a * 1.5) * (1 - gone))
            .position(x: W / 2, y: captionY)
    }

    private var sceneCaption: some View {
        ZStack {
            if let i = idx {
                let s = Promo.spring(local - 0.12, response: 0.3, damping: 0.62)
                let gone = Promo.ease((local - (PromoDay.sceneDur - 0.1)) / 0.1)
                TTBox(text: PromoDay.scenes[i].caption, size: 58)
                    .scaleEffect(0.75 + 0.25 * s)
                    .opacity(min(1, s * 1.6) * (1 - gone))
                    .position(x: W / 2, y: captionY)
            }
        }
        .frame(width: W, height: H)
    }

    private var ending: some View {
        let t0 = PromoDay.scenesEnd + 0.45
        let s = Promo.spring(t - t0, response: 0.5, damping: 0.65)
        let a = Promo.ease((t - t0) / 0.3)
        let b = Promo.spring(t - t0 - PromoDay.beat * 2, response: 0.32, damping: 0.6)
        let c = Promo.spring(t - t0 - PromoDay.beat * 4, response: 0.32, damping: 0.6)
        return VStack(spacing: 28) {
            Text("23:30 🌙").font(.system(size: 64, weight: .black, design: .rounded)).foregroundStyle(.white.opacity(0.8))
            Image(nsImage: icon).resizable().frame(width: 240, height: 240)
                .scaleEffect(0.5 + 0.5 * s)
                .shadow(color: Self.pink.opacity(0.5), radius: 50)
            Text("Bütün gün, tek çentik.").font(.system(size: 76, weight: .black)).foregroundStyle(.white)
            Text("Çentik · Ücretsiz · Türkçe").font(.system(size: 40, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
            TTBox(text: "Link profilde 🔗", size: 56, fg: .white, bg: Self.pink)
                .scaleEffect(0.7 + 0.3 * b).opacity(min(1, b * 1.5))
                .padding(.top, 16)
            TTBox(text: "Senin günün nasıl geçiyor? 👇", size: 44)
                .scaleEffect(0.7 + 0.3 * c).opacity(min(1, c * 1.5))
        }
        .opacity(a)
        .position(x: W / 2, y: 900)
    }
}
