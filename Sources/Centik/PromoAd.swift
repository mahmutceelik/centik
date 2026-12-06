import AppKit
import SwiftUI

/// `--promo <çıktı.mp4> --reklam a|b|c`: TikTok reklamı için kısa (~10 sn) dikey videolar.
/// Reklam kuralları: ilk 2 sn'de soru, 3 hızlı sahne, ürün adı + "Ücretsiz indir" kapanışı.
/// Yazılar TikTok reklam arayüzünün kapatmadığı alanda (üst 130 px, alt ~%25 ve sağ 140 px dışı).
@MainActor
enum PromoAd {
    struct Item {
        let tab: NotchTab
        let caption: String
        var closedFor: Double = 0
        var sound: String? = nil
        var soundAt: Double = 0
        var volume: Float = 0.45
    }
    struct Spec {
        let hook: String
        let sub: String
        let items: [Item]
    }

    static let beat = PromoTT.beat
    static let hookEnd = beat * 4
    static let itemDur = beat * 4

    static let specs: [String: Spec] = [
        // Genel kitle: boş duran çentik
        "a": Spec(hook: "MacBook'un çentiği\nboşa mı duruyor? 😐", sub: "Ücretsiz bir uygulama 👇", items: [
            .init(tab: .muzik, caption: "Çalan şarkı çentikte 🎧", closedFor: 0.7),
            .init(tab: .futbol, caption: "Canlı maç skoru ⚽️", closedFor: 0.7, sound: "crowd", volume: 0.35),
            .init(tab: .hava, caption: "Yağmur uyarısı ☔️", closedFor: 0.7, sound: "rain", volume: 0.3),
        ]),
        // Yazılımcılar: yapay zekâ ajanı
        "b": Spec(hook: "Claude kodu bitirince\nhaber versin mi? 🤖", sub: "Mac'inin çentiğinde 👇", items: [
            .init(tab: .ai, caption: "Ajan çalışıyor, sen rahat ol 👀", closedFor: 1.0, sound: "bell", soundAt: 0.85, volume: 0.45),
            .init(tab: .odak, caption: "25 dk odak, bildirim yok 🎯", sound: "bowl", soundAt: 0.2, volume: 0.35),
            .init(tab: .pano, caption: "Kopyaladığın her şey burada 📋", sound: "paper", soundAt: 0.3, volume: 0.4),
        ]),
        // Türk kullanıcı: maç, piyasa, vakit
        "c": Spec(hook: "Maçı kaçırmadan\nçalışmanın yolu ⚽️", sub: "MacBook'un çentiğinde 👇", items: [
            .init(tab: .futbol, caption: "Skor hep gözünün önünde", closedFor: 0.8, sound: "crowd", volume: 0.4),
            .init(tab: .kur, caption: "Dolar, altın tek bakışta 💸", sound: "trink", soundAt: 0.4, volume: 0.4),
            .init(tab: .vakit, caption: "Ezan vaktini kaçırma 🕌", closedFor: 0.7, sound: "choir", volume: 0.3),
        ]),
    ]
    static var variant = "a"
    static var spec: Spec { specs[variant] ?? specs["a"]! }
    static var items: [Item] { spec.items }

    static var itemsEnd: Double { hookEnd + Double(items.count) * itemDur }
    static var duration: Double { itemsEnd + beat * 6 }
    static func start(_ i: Int) -> Double { hookEnd + Double(i) * itemDur }
    static func index(_ t: Double) -> Int? {
        guard t >= hookEnd, t < itemsEnd else { return nil }
        return min(items.count - 1, Int((t - hookEnd) / itemDur))
    }

    static var sounds: [(Double, String, Float)] {
        var c: [(Double, String, Float)] = [(0, "kick", 0.6)]   // ilk karede vuruş: sesi açık izleyeni yakalar
        for k in 0..<8 { c.append((Double(k) * beat / 2, "hat", k % 2 == 0 ? 0.25 : 0.15)) }
        c.append((hookEnd - 0.3, "whoosh", 0.5))
        c += PromoTT.music(from: hookEnd, duration: duration)
        for (i, it) in items.enumerated() {
            if i > 0 { c.append((start(i) - 0.22, "whoosh", 0.25)) }
            if let s = it.sound { c.append((start(i) + it.soundAt, s, it.volume)) }
        }
        c.append((itemsEnd - 0.25, "whoosh", 0.4))
        c.append((itemsEnd + 0.4, "ding", 0.4))
        return c
    }

    static func openProgress(_ t: Double) -> Double {
        if let i = index(t) {
            let it = items[i], l = t - start(i)
            if it.closedFor > 0 { return l < it.closedFor ? 0 : Promo.spring(l - it.closedFor, response: 0.34, damping: 0.74) }
            return i > 0 ? 1 : Promo.spring(l)
        }
        if t >= itemsEnd { return max(0, 1 - Promo.spring(t - itemsEnd, response: 0.3, damping: 0.95)) }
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
        if t < hookEnd { s.nowPlaying = nil; return }
        guard let i = index(t) else { s.nowPlaying = s.music.now; return }
        let it = items[i]
        s.tab = it.tab
        Promo.apply(s, tab: it.tab, local: t - start(i), aiDoneAt: 0.85)
    }
}

// MARK: - Kare

struct AdFrame: View {
    let t: Double
    @ObservedObject var state: NotchState
    let icon: NSImage

    private let W = CGFloat(Promo.W), H = CGFloat(Promo.H)
    private static let pink = Color(red: 1, green: 0.27, blue: 0.47)
    private let screenTop: CGFloat = 330
    private let captionY: CGFloat = 1010

    private var idx: Int? { PromoAd.index(t) }
    private var local: Double { idx.map { t - PromoAd.start($0) } ?? (t >= PromoAd.itemsEnd ? t - PromoAd.itemsEnd : t) }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            screen
            hook
            caption
            ending
            flash
        }
        .frame(width: W, height: H)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    private var flash: some View {
        let cut = idx != nil || (t >= PromoAd.itemsEnd && t < PromoAd.itemsEnd + 0.3)
        return Color.white.opacity(cut ? 0.25 * exp(-local * 22) : 0)
    }

    private var screen: some View {
        let p = min(1, max(0, PromoAd.openProgress(t)))
        let closed: Double = t < PromoAd.hookEnd ? 1.8 + 0.25 * Promo.ease(t / PromoAd.hookEnd) : 1.7
        let punch = 1 + 0.08 * exp(-local * 9)
        let out = Promo.ease((t - (PromoAd.itemsEnd + 0.3)) / 0.3)
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 60, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 1, green: 0.42, blue: 0.3), Color(red: 0.93, green: 0.2, blue: 0.5),
                                              Color(red: 0.42, green: 0.14, blue: 0.62), Color(red: 0.08, green: 0.05, blue: 0.2)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: W * 1.4, height: H * 1.3)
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

    private var hook: some View {
        let a = Promo.spring(t, response: 0.3, damping: 0.6)          // ilk karede görünür
        let b = Promo.spring(t - 0.7, response: 0.32, damping: 0.6)
        let gone = Promo.ease((t - (PromoAd.hookEnd - 0.12)) / 0.12)
        return VStack(spacing: 30) {
            TTBox(text: PromoAd.spec.hook, size: 64)
                .scaleEffect(0.85 + 0.15 * a)
            TTBox(text: PromoAd.spec.sub, size: 50, fg: .white, bg: Self.pink)
                .scaleEffect(0.7 + 0.3 * b).opacity(min(1, b * 1.5))
        }
        .opacity(1 - gone)
        .position(x: W / 2, y: captionY)
    }

    private var caption: some View {
        ZStack {
            if let i = idx {
                let s = Promo.spring(local - 0.03, response: 0.3, damping: 0.62)
                let gone = Promo.ease((local - (PromoAd.itemDur - 0.1)) / 0.1)
                TTBox(text: PromoAd.items[i].caption, size: 56)
                    .scaleEffect(0.75 + 0.25 * s)
                    .opacity(min(1, s * 1.6) * (1 - gone))
                    .position(x: W / 2, y: captionY)
            }
        }
        .frame(width: W, height: H)
    }

    private var ending: some View {
        let t0 = PromoAd.itemsEnd + 0.3
        let s = Promo.spring(t - t0, response: 0.45, damping: 0.65)
        let a = Promo.ease((t - t0) / 0.25)
        let b = Promo.spring(t - t0 - PromoAd.beat * 1.5, response: 0.3, damping: 0.6)
        return VStack(spacing: 26) {
            Image(nsImage: icon).resizable().frame(width: 230, height: 230)
                .scaleEffect(0.5 + 0.5 * s)
                .shadow(color: Self.pink.opacity(0.5), radius: 50)
            Text("Çentik").font(.system(size: 110, weight: .black)).foregroundStyle(.white)
            Text("Ücretsiz · Türkçe · macOS").font(.system(size: 40, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
            TTBox(text: "Ücretsiz indir ⬇️", size: 60, fg: .white, bg: Self.pink)
                .scaleEffect((0.7 + 0.3 * b) * (1 + 0.03 * sin((t - t0) * 9)))
                .opacity(min(1, b * 1.5))
                .padding(.top, 16)
        }
        .opacity(a)
        .position(x: W / 2, y: 820)
    }
}
