import AppKit
import SwiftUI

/// `--promo <çıktı.mp4> --tiktok`: TikTok'a özgü dikey sürüm (1080×1920, ~19 sn).
/// İlk saniyede soru ("kanca"), 128 BPM ritme oturan sert kesmeler, kutulu yazılar,
/// "1/7" sayacı ve "kaydet / link profilde" kapanışı.
@MainActor
enum PromoTT {
    static let beat = 60.0 / 128
    static let hookEnd = beat * 4
    static let itemDur = beat * 4

    struct Item {
        let tab: NotchTab
        let caption: String
        var closedFor: Double = 0   // açılmadan önce kapalı çentikte (canlı etkinlikle) geçen süre
        var sound: String? = nil
        var soundAt: Double = 0
        var volume: Float = 0.5
    }

    static let items: [Item] = [
        .init(tab: .ai, caption: "Claude kod yazarken\nsen çayını iç ☕️", closedFor: beat * 1.6, sound: "bell", soundAt: beat * 1.7, volume: 0.45),
        .init(tab: .muzik, caption: "Spotify'ı açmadan\nşarkıyı geç 🎧", closedFor: beat * 1.5),
        .init(tab: .futbol, caption: "Maç skoru hep\ngözünün önünde ⚽️", closedFor: beat * 1.5, sound: "crowd", volume: 0.35),
        .init(tab: .hava, caption: "Yağmur yağacaksa\nönceden söyler ☔️", closedFor: beat * 1.5, sound: "rain", volume: 0.35),
        .init(tab: .kur, caption: "Dolar, altın, Bitcoin\ntek bakışta 💸", sound: "trink", soundAt: beat, volume: 0.4),
        .init(tab: .raf, caption: "Dosyayı çentiğe at,\nsonra geri al 📂", sound: "vacuum", soundAt: beat * 1.4, volume: 0.4),
        .init(tab: .pano, caption: "Kopyaladığın hiçbir şey\nkaybolmaz 📋", sound: "paper", soundAt: beat, volume: 0.45),
    ]

    static var itemsEnd: Double { hookEnd + Double(items.count) * itemDur }
    static var duration: Double { itemsEnd + beat * 8 }
    static func itemStart(_ i: Int) -> Double { hookEnd + Double(i) * itemDur }
    static func itemIndex(_ t: Double) -> Int? {
        guard t >= hookEnd, t < itemsEnd else { return nil }
        return min(items.count - 1, Int((t - hookEnd) / itemDur))
    }

    // MARK: Ses: ritim + bas + akor + sahne sesleri

    static var sounds: [(Double, String, Float)] {
        var c: [(Double, String, Float)] = []
        // Kanca: yalnızca hi-hat (gerilim), sonra "vuuş" ve düşüş
        for k in 0..<8 { c.append((Double(k) * beat / 2, "hat", k % 2 == 0 ? 0.25 : 0.15)) }
        c.append((hookEnd - 0.3, "whoosh", 0.5))
        c += music(from: hookEnd, duration: duration)
        // Kesmelerde vuuş, sahnelerin kendi sesleri
        for (i, it) in items.enumerated() {
            if i > 0 { c.append((itemStart(i) - 0.22, "whoosh", 0.25)) }
            if let s = it.sound { c.append((itemStart(i) + it.soundAt, s, it.volume)) }
        }
        c.append((itemsEnd - 0.25, "whoosh", 0.4))
        c.append((itemsEnd, "swell", 0.4))
        return c
    }

    /// 128 BPM ritim + Am–F–C–G bas ve akor; son 4 vuruş boş kalır, tek bir son vuruşla biter
    static func music(from start: Double, duration: Double) -> [(Double, String, Float)] {
        var c: [(Double, String, Float)] = []
        let hookEnd = start
        // Ritim: düşüşten kapanışın 4. ölçüsüne kadar
        let beatsOn = Int((duration - hookEnd - beat * 4) / beat)
        for b in 0..<beatsOn {
            let t = hookEnd + Double(b) * beat
            c.append((t, "kick", 0.75))
            if b % 2 == 1 { c.append((t, "clap", 0.35)) }
            c.append((t + beat / 2, "hat", 0.22))
        }
        c.append((hookEnd + Double(beatsOn) * beat, "kick", 0.8))   // son vuruş
        // Bas ve akor: Am – F – C – G, her ölçüde bir
        let bass = [55.0, 43.65, 65.41, 49.0]
        let pads = ["220,261.63,329.63", "174.61,220,261.63", "196,261.63,329.63", "196,246.94,293.66"]
        let bars = Int((duration - hookEnd) / (beat * 4))
        for bar in 0..<bars {
            let t = hookEnd + Double(bar) * beat * 4
            c.append((t, "bass:\(bass[bar % 4])", 0.55))
            c.append((t + beat * 2, "bass:\(bass[bar % 4])", 0.35))
            c.append((t, "pad:\(pads[bar % 4])", 0.22))
        }
        return c
    }

    // MARK: Zaman çizelgesi

    static func openProgress(_ t: Double) -> Double {
        if let i = itemIndex(t) {
            let it = items[i], local = t - itemStart(i)
            if it.closedFor > 0 { return local < it.closedFor ? 0 : Promo.spring(local - it.closedFor, response: 0.36, damping: 0.74) }
            // önceki sahne de açıksa sert kesme: panel açık kalır, yalnızca sekme değişir
            return i > 0 ? 1 : Promo.spring(local)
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
        guard let i = itemIndex(t) else {
            if t >= itemsEnd { s.nowPlaying = s.music.now }
            return
        }
        let it = items[i]
        s.tab = it.tab
        Promo.apply(s, tab: it.tab, local: t - itemStart(i), aiDoneAt: beat * 1.7)
    }
}

// MARK: - Kare

struct TTFrame: View {
    let t: Double
    @ObservedObject var state: NotchState
    let icon: NSImage

    private let W = CGFloat(Promo.W), H = CGFloat(Promo.H)
    private let panelScale: CGFloat = 1.5
    private let screenTop: CGFloat = 400          // TikTok üst çubuğunun altı
    private let captionY: CGFloat = 1030          // panelin altı, alttaki açıklama alanının üstü

    private static let pink = Color(red: 1, green: 0.27, blue: 0.47)

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            screen
            hook
            itemCaption
            ending
            flash
        }
        .frame(width: W, height: H)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    // MARK: Ekran ve kamera

    /// Sahnenin başından beri geçen süre (kesme vurgusu için)
    private var sinceCut: Double {
        if let i = PromoTT.itemIndex(t) { return t - PromoTT.itemStart(i) }
        if t >= PromoTT.itemsEnd { return t - PromoTT.itemsEnd }
        return t
    }

    private var screen: some View {
        let p = min(1, max(0, PromoTT.openProgress(t)))
        let hookPush = t < PromoTT.hookEnd ? 1.75 + 0.2 * Promo.ease(t / PromoTT.hookEnd) : 1.7
        let camera = hookPush + (1.08 - hookPush) * p
        let punch = 1 + 0.07 * exp(-sinceCut * 9)                 // her kesmede küçük "yumruk" yakınlaşma
        let out = Promo.ease((t - (PromoTT.itemsEnd + 0.35)) / 0.35)
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 60, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 1, green: 0.42, blue: 0.3), Color(red: 0.93, green: 0.2, blue: 0.5),
                                              Color(red: 0.42, green: 0.14, blue: 0.62), Color(red: 0.08, green: 0.05, blue: 0.2)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RadialGradient(colors: [.white.opacity(0.25), .clear], center: UnitPoint(x: 0.5, y: 0), startRadius: 5, endRadius: 520))
                .frame(width: W * 1.4, height: H * 1.3)
            NotchView().environmentObject(state)
                .frame(width: 700, height: 300)
                .scaleEffect(panelScale, anchor: .top)
                .frame(width: W, height: 300 * panelScale, alignment: .top)
        }
        .frame(width: W, height: H, alignment: .top)
        .scaleEffect(camera * punch * (1 - 0.15 * out), anchor: .top)
        .offset(y: screenTop)
        .opacity(1 - out)
    }

    /// Kesmelerde kısa beyaz parlama
    private var flash: some View {
        let cut = PromoTT.itemIndex(t) != nil || (t >= PromoTT.itemsEnd && t < PromoTT.itemsEnd + 0.3)
        return Color.white.opacity(cut ? 0.28 * exp(-sinceCut * 22) : 0)
    }

    // MARK: Yazılar

    /// TikTok tarzı kutulu yazı: her satır kendi kutusunda
    private func boxed(_ text: String, size: CGFloat, fg: Color = .black, bg: Color = .white) -> some View {
        VStack(spacing: -4) {
            ForEach(Array(text.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                Text(String(line))
                    .font(.system(size: size, weight: .heavy))
                    .foregroundStyle(fg)
                    .padding(.horizontal, size * 0.38).padding(.vertical, size * 0.16)
                    .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(bg))
            }
        }
        .fixedSize()
    }

    private var hook: some View {
        let a = Promo.spring(t - 0.05, response: 0.35, damping: 0.6)
        let b = Promo.spring(t - 0.85, response: 0.35, damping: 0.6)
        let gone = Promo.ease((t - (PromoTT.hookEnd - 0.12)) / 0.12)
        return VStack(spacing: 34) {
            boxed("MacBook'unun çentiği\nboşa mı duruyor? 😐", size: 66)
                .scaleEffect(0.7 + 0.3 * a).opacity(min(1, a * 1.5))
            boxed("Yapabildiği 7 şey 👇", size: 54, fg: .white, bg: Self.pink)
                .scaleEffect(0.7 + 0.3 * b).opacity(min(1, b * 1.5))
        }
        .opacity(1 - gone)
        .position(x: W / 2, y: 1000)
    }

    private var itemCaption: some View {
        ZStack {
            if let i = PromoTT.itemIndex(t) {
                let local = t - PromoTT.itemStart(i)
                let s = Promo.spring(local - 0.03, response: 0.3, damping: 0.62)
                let gone = Promo.ease((local - (PromoTT.itemDur - 0.1)) / 0.1)
                VStack(spacing: 26) {
                    Text("\(i + 1)/\(PromoTT.items.count)")
                        .font(.system(size: 40, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24).padding(.vertical, 8)
                        .background(Capsule().fill(Self.pink))
                    boxed(PromoTT.items[i].caption, size: 60)
                        .scaleEffect(0.75 + 0.25 * s)
                }
                .opacity(min(1, s * 1.6) * (1 - gone))
                .position(x: W / 2, y: captionY)
            }
        }
        .frame(width: W, height: H)
    }

    private var ending: some View {
        let t0 = PromoTT.itemsEnd + 0.45
        let s = Promo.spring(t - t0, response: 0.5, damping: 0.65)
        let a = Promo.ease((t - t0) / 0.3)
        let b = Promo.spring(t - t0 - PromoTT.beat * 2, response: 0.32, damping: 0.6)
        let c = Promo.spring(t - t0 - PromoTT.beat * 4, response: 0.32, damping: 0.6)
        return VStack(spacing: 30) {
            Image(nsImage: icon).resizable().frame(width: 260, height: 260)
                .scaleEffect(0.5 + 0.5 * s)
                .shadow(color: Self.pink.opacity(0.5), radius: 50)
            Text("Çentik").font(.system(size: 110, weight: .black)).foregroundStyle(.white)
            Text("Ücretsiz · Türkçe · Açık kaynak").font(.system(size: 40, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
            boxed("Link profilde 🔗", size: 58, fg: .white, bg: Self.pink)
                .scaleEffect(0.7 + 0.3 * b).opacity(min(1, b * 1.5))
                .padding(.top, 20)
            boxed("📌 Kaydet, lazım olur", size: 46)
                .scaleEffect(0.7 + 0.3 * c).opacity(min(1, c * 1.5))
        }
        .opacity(a)
        .position(x: W / 2, y: 900)
    }
}
