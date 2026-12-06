import AppKit
import SwiftUI

/// `--promo <çıktı.mp4> --manifest`: "Manifest çalıyor, çentiğin de sahnede" trend videosu (1080×1920, ~15 sn).
/// Şarkının kendisi videoya konmaz (telif): paylaşırken TikTok'un ses kitaplığından Manifest şarkısı eklenir.
/// Bu yüzden videonun kendi sesi yalnızca hafif efektlerden oluşur; görüntü 124 BPM'lik genel bir pop ritmine oturur.
@MainActor
enum PromoMF {
    static let bpm = 124.0
    static var beat: Double { 60 / bpm }
    static let hookEnd = 2.0
    static let duration = 15.5

    /// Sahneler: (başlangıç, bitiş, yazı)
    static let captions: [(Double, Double, String)] = [
        (2.1, 5.0, "Şarkıyı geçmek için\nSpotify'ı açmıyorum bile 🎧"),
        (5.1, 8.2, "Ses dalgası bile\nritme uyuyor 🎶"),
        (8.3, 11.0, "Sesi aç, çentik göstersin 🔊"),
    ]
    static let endStart = 11.2

    static var sounds: [(Double, String, Float)] {
        [(0, "whoosh", 0.25), (hookEnd - 0.2, "whoosh", 0.3), (5.0, "whoosh", 0.2), (8.2, "whoosh", 0.2), (endStart, "swell", 0.3)]
    }

    static func openProgress(_ t: Double) -> Double {
        // 2,3 sn'de açılır, 5 sn'de kapanır
        if t >= 2.3 && t < 5.0 { return Promo.spring(t - 2.3, response: 0.36, damping: 0.74) }
        if t >= 5.0 && t < 5.6 { return max(0, 1 - Promo.spring(t - 5.0, response: 0.3, damping: 0.95)) }
        return 0
    }

    static func configure(_ s: NotchState, at t: Double) {
        Waveform.frameTime = t
        if s.music.now?.artist != "Manifest" {
            s.music.now = NowPlaying(appName: "Spotify", bundleID: "com.spotify.client", title: "Çalma listem",
                                     artist: "Manifest", isPlaying: true)
            s.music.setArtwork(NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
                NSGradient(colors: [.systemPink, .magenta, .systemPurple])?.draw(in: r, angle: -60); return true
            })
        }
        let p = openProgress(t)
        s.openProgress = CGFloat(p)
        s.isOpen = p >= 0.5
        s.tab = .muzik
        s.rainAlert = nil; s.prayerAlert = nil
        s.agents.setDemo([]); s.focus.stop()
        s.nowPlaying = s.music.now
        // 8,3–11 sn: ses göstergesi (her vuruşta seviye değişir)
        if t >= 8.3 && t < 11 {
            let k = Int((t - 8.3) / (beat * 2))
            s.volume.setDemo(level: [0.45, 0.6, 0.75, 0.9, 1.0, 0.9][min(5, k)], flash: true)
        } else {
            s.volume.setDemo(level: 0.6, flash: false)
        }
    }
}

// MARK: - Kare

struct MFFrame: View {
    let t: Double
    @ObservedObject var state: NotchState
    let icon: NSImage

    private let W = CGFloat(Promo.W), H = CGFloat(Promo.H)
    private static let pink = Color(red: 1, green: 0.2, blue: 0.55)
    private static let cyan = Color(red: 0.2, green: 0.9, blue: 1)
    private let screenTop: CGFloat = 400
    private let captionY: CGFloat = 1080

    /// Vuruş nabzı: her vuruşta 1'e sıçrar, hızla söner
    private var pulse: Double {
        let b = PromoMF.beat
        let x = t.truncatingRemainder(dividingBy: b)
        return exp(-x * 9)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            stage
            screen
            hook
            caption
            ending
        }
        .frame(width: W, height: H)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    /// Konser ışıkları: dönen renkli spotlar, vuruşta parlar
    private var stage: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.12, green: 0.02, blue: 0.2), .black], startPoint: .top, endPoint: .bottom)
            ForEach(0..<4, id: \.self) { k in
                let ang = t * (0.6 + 0.15 * Double(k)) + Double(k) * 1.6
                let c: Color = [Self.pink, Self.cyan, Color.purple, Color.orange][k]
                Circle()
                    .fill(RadialGradient(colors: [c.opacity(0.55 + 0.35 * pulse), .clear], center: .center, startRadius: 10, endRadius: 420))
                    .frame(width: 840, height: 840)
                    .position(x: W / 2 + CGFloat(cos(ang)) * 380, y: 1150 + CGFloat(sin(ang * 1.3)) * 420)
                    .blendMode(.screen)
            }
        }
        .frame(width: W, height: H)
    }

    private var screen: some View {
        let p = min(1, max(0, PromoMF.openProgress(t)))
        let closed = 1.85 + 0.08 * pulse                                  // kapalıyken çentik vuruşta "zıplar"
        let open = 1.08 + 0.015 * pulse
        let out = Promo.ease((t - PromoMF.endStart) / 0.35)
        let tilt = sin(t * .pi * 2 / (PromoMF.beat * 4)) * 1.2         // hafif sallanma
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 60, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.95, green: 0.25, blue: 0.6), Color(red: 0.45, green: 0.1, blue: 0.65),
                                              Color(red: 0.1, green: 0.05, blue: 0.25)], startPoint: .top, endPoint: .bottom))
                .frame(width: W * 1.4, height: 1100)
                .opacity(0.9)
            NotchView().environmentObject(state)
                .frame(width: 700, height: 300)
                .scaleEffect(1.5, anchor: .top)
                .frame(width: W, height: 450, alignment: .top)
        }
        .frame(width: W, height: H, alignment: .top)
        .scaleEffect((closed + (open - closed) * p) * (1 - 0.15 * out), anchor: .top)
        .rotationEffect(.degrees(tilt * (1 - p)), anchor: .top)
        .offset(y: screenTop)
        .opacity(1 - out)
        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.75)))
    }

    private var hook: some View {
        let a = Promo.spring(t, response: 0.3, damping: 0.6)
        let gone = Promo.ease((t - (PromoMF.hookEnd - 0.15)) / 0.15)
        return VStack(spacing: 26) {
            TTBox(text: "Manifest açtım,\nçentiğim sahneye çıktı 💃", size: 64)
                .scaleEffect((0.85 + 0.15 * a) * (1 + 0.03 * pulse))
        }
        .opacity(1 - gone)
        .position(x: W / 2, y: captionY)
    }

    private var caption: some View {
        ZStack {
            ForEach(Array(PromoMF.captions.enumerated()), id: \.offset) { _, c in
                if t >= c.0 && t < c.1 + 0.1 {
                    let s = Promo.spring(t - c.0, response: 0.3, damping: 0.62)
                    let gone = Promo.ease((t - c.1) / 0.1)
                    TTBox(text: c.2, size: 58)
                        .scaleEffect((0.75 + 0.25 * s) * (1 + 0.025 * pulse))
                        .opacity(min(1, s * 1.6) * (1 - gone))
                        .position(x: W / 2, y: captionY)
                }
            }
        }
        .frame(width: W, height: H)
    }

    private var ending: some View {
        let t0 = PromoMF.endStart + 0.3
        let s = Promo.spring(t - t0, response: 0.5, damping: 0.65)
        let a = Promo.ease((t - t0) / 0.3)
        let b = Promo.spring(t - t0 - 0.6, response: 0.32, damping: 0.6)
        let c = Promo.spring(t - t0 - 1.2, response: 0.32, damping: 0.6)
        return VStack(spacing: 28) {
            TTBox(text: "En sevdiğin\nManifest şarkısı hangisi? 👇", size: 56)
                .scaleEffect((0.8 + 0.2 * s) * (1 + 0.02 * pulse))
            Image(nsImage: icon).resizable().frame(width: 200, height: 200)
                .scaleEffect(0.5 + 0.5 * s)
                .shadow(color: Self.pink.opacity(0.6), radius: 50)
                .padding(.top, 20)
            Text("Çentik").font(.system(size: 96, weight: .black)).foregroundStyle(.white)
            Text("MacBook'un çentiği için · Ücretsiz").font(.system(size: 38, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                .opacity(min(1, b * 1.5))
            TTBox(text: "Link profilde 🔗", size: 50, fg: .white, bg: Self.pink)
                .scaleEffect(0.7 + 0.3 * c).opacity(min(1, c * 1.5))
                .padding(.top, 10)
        }
        .opacity(a)
        .position(x: W / 2, y: 860)
    }
}
