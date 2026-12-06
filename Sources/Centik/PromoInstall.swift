import AppKit
import SwiftUI

/// `--promo <çıktı.mp4> --kurulum`: "Çentik Mac'ine nasıl kurulur" adım adım dikey TikTok videosu (1080×1920, ~22 sn).
/// Tarayıcı, disk görüntüsü, macOS uyarısı ve Sistem Ayarları sade çizimlerle; ilk kurulum ekranı ve çentik uygulamanın kendisi.
@MainActor
enum PromoInstall {
    static let beat = PromoTT.beat
    static let hookEnd = beat * 4
    static let stepDur = beat * 6

    enum Scene: Int, CaseIterable { case indir, surukle, uyari, guvenlik, kurulum, cent }

    static let captions: [Scene: String] = [
        .indir: "Siteye gir,\n\"İndir\"e bas ⬇️",
        .surukle: "Dosyayı aç, Çentik'i\nUygulamalar'a sürükle 📂",
        .uyari: "Uyarı çıkarsa korkma,\n\"Bitti\"ye bas 🙂",
        .guvenlik: "Ayarlar → Gizlilik ve Güvenlik\n→ \"Yine de Aç\" 🔓",
        .kurulum: "İstediğin bölümleri seç ✅",
        .cent: "Fareyi çentiğe götür 🎉",
    ]

    static var stepsEnd: Double { hookEnd + Double(Scene.allCases.count) * stepDur }
    static var duration: Double { stepsEnd + beat * 8 }
    static func start(_ s: Scene) -> Double { hookEnd + Double(s.rawValue) * stepDur }
    static func scene(_ t: Double) -> Scene? {
        guard t >= hookEnd, t < stepsEnd else { return nil }
        return Scene(rawValue: min(Scene.allCases.count - 1, Int((t - hookEnd) / stepDur)))
    }

    // Tıklama anları (sahne başından itibaren)
    static let clickIndir = beat * 2.5
    static let dropAt = beat * 3.6
    static let clickBitti = beat * 3
    static let clickYine = beat * 3.5
    static let openAt = beat * 2.2

    static var sounds: [(Double, String, Float)] {
        var c: [(Double, String, Float)] = []
        for k in 0..<8 { c.append((Double(k) * beat / 2, "hat", k % 2 == 0 ? 0.25 : 0.15)) }
        c.append((hookEnd - 0.3, "whoosh", 0.5))
        c += PromoTT.music(from: hookEnd, duration: duration)
        for s in Scene.allCases where s.rawValue > 0 { c.append((start(s) - 0.22, "whoosh", 0.25)) }
        c.append((start(.indir) + clickIndir, "click", 0.7))
        c.append((start(.indir) + clickIndir + beat, "ding", 0.3))
        c.append((start(.surukle) + beat, "click", 0.6))
        c.append((start(.surukle) + dropAt, "vacuum", 0.35))
        c.append((start(.uyari) + clickBitti, "click", 0.7))
        c.append((start(.guvenlik) + clickYine, "click", 0.7))
        c.append((start(.kurulum) + beat * 2, "click", 0.5))
        c.append((start(.kurulum) + beat * 3, "click", 0.5))
        c.append((start(.cent) + openAt, "ding", 0.45))
        c.append((stepsEnd - 0.25, "whoosh", 0.4))
        c.append((stepsEnd, "swell", 0.4))
        return c
    }

    static func openProgress(_ t: Double) -> Double {
        if scene(t) == .cent { let l = t - start(.cent); return l < openAt ? 0 : Promo.spring(l - openAt, response: 0.38, damping: 0.74) }
        if t >= stepsEnd { return max(0, 1 - Promo.spring(t - stepsEnd, response: 0.3, damping: 0.95)) }
        return 0
    }

    static func configure(_ s: NotchState, at t: Double) {
        Waveform.frameTime = t
        let p = openProgress(t)
        s.openProgress = CGFloat(p)
        s.isOpen = p >= 0.5
        s.rainAlert = nil; s.prayerAlert = nil
        s.agents.setDemo([]); s.focus.stop()
        s.matches.setDemo(past: Promo.demoPast, upcoming: Promo.demoUpcoming)
        s.tab = .muzik
        s.nowPlaying = (scene(t) == .cent || t >= stepsEnd) ? s.music.now : nil
    }
}

// MARK: - Ortak parçalar

/// TikTok tarzı kutulu yazı: her satır kendi kutusunda
struct TTBox: View {
    let text: String
    var size: CGFloat = 60
    var fg: Color = .black
    var bg: Color = .white
    var body: some View {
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
}

/// Basit macOS penceresi: trafik ışıkları + başlık
private struct MacWindow<Content: View>: View {
    var title = ""
    var width: CGFloat = 940
    var height: CGFloat = 620
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 14) {
                    Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
                    Circle().fill(Color(red: 1, green: 0.74, blue: 0.18))
                    Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25))
                    Spacer()
                }
                .frame(height: 24)
                Text(title).font(.system(size: 28, weight: .semibold)).foregroundStyle(.black.opacity(0.75))
            }
            .padding(.horizontal, 28).frame(height: 76)
            .background(Color(white: 0.93))
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: width, height: height)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 50, y: 20)
        .environment(\.colorScheme, .light)
    }
}

// MARK: - Kare

struct InstallFrame: View {
    let t: Double
    @ObservedObject var state: NotchState
    let icon: NSImage
    let prefs: Preferences

    private let W = CGFloat(Promo.W), H = CGFloat(Promo.H)
    private static let pink = Color(red: 1, green: 0.27, blue: 0.47)
    private let windowY: CGFloat = 760       // sahne penceresinin merkezi
    private let captionY: CGFloat = 1300
    private let screenTop: CGFloat = 400

    private var sc: PromoInstall.Scene? { PromoInstall.scene(t) }
    private var local: Double { sc.map { t - PromoInstall.start($0) } ?? (t >= PromoInstall.stepsEnd ? t - PromoInstall.stepsEnd : t) }
    private func at(_ x: Double) -> Double { local - x }

    var body: some View {
        ZStack(alignment: .topLeading) {
            background
            if sc == nil && t < PromoInstall.hookEnd || sc == .cent || t >= PromoInstall.stepsEnd { notchScreen }
            if let sc, sc != .cent { stage(sc) }
            hook
            stepLabel
            ending
            flash
        }
        .frame(width: W, height: H)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    private var background: some View {
        LinearGradient(colors: [Color(red: 0.1, green: 0.06, blue: 0.22), Color(red: 0.02, green: 0.02, blue: 0.06)],
                       startPoint: .top, endPoint: .bottom)
            .overlay(RadialGradient(colors: [Self.pink.opacity(0.28), .clear], center: UnitPoint(x: 0.5, y: 0.38), startRadius: 10, endRadius: 760))
    }

    private var flash: some View {
        let cut = sc != nil || (t >= PromoInstall.stepsEnd && t < PromoInstall.stepsEnd + 0.3)
        return Color.white.opacity(cut ? 0.25 * exp(-local * 22) : 0)
    }

    // MARK: Çentik ekranı (kanca, son adım ve kapanış)

    private var notchScreen: some View {
        let p = min(1, max(0, PromoInstall.openProgress(t)))
        let closed: Double = t < PromoInstall.hookEnd ? 1.75 + 0.2 * Promo.ease(t / PromoInstall.hookEnd) : 1.7
        let punch = 1 + 0.07 * exp(-local * 9)
        let out = Promo.ease((t - (PromoInstall.stepsEnd + 0.35)) / 0.35)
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
            if sc == .cent { notchCursor }
        }
        .frame(width: W, height: H, alignment: .top)
        .scaleEffect((closed + (1.08 - closed) * p) * punch * (1 - 0.15 * out), anchor: .top)
        .offset(y: screenTop)
        .opacity(1 - out)
    }

    private var notchCursor: some View {
        let k = Promo.ease(local / PromoInstall.openAt)
        let from = CGPoint(x: W * 0.72, y: 420), to = CGPoint(x: W / 2 + 4, y: 14)
        return cursor.scaleEffect(1 / 1.7)   // kamera yakınlığını dengele
            .position(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k)
            .opacity(1 - Promo.ease((local - PromoInstall.openAt - 0.1) / 0.2))
    }

    private var cursor: some View {
        Image(systemName: "cursorarrow").font(.system(size: 58)).foregroundStyle(.white)
            .shadow(color: .black.opacity(0.7), radius: 3)
    }

    // MARK: Adım sahneleri

    @ViewBuilder private func stage(_ s: PromoInstall.Scene) -> some View {
        let pop = Promo.spring(local - 0.02, response: 0.32, damping: 0.7)
        ZStack {
            switch s {
            case .indir: browser
            case .surukle: dmg
            case .uyari: alert
            case .guvenlik: settings
            case .kurulum: onboarding
            case .cent: EmptyView()
            }
        }
        .scaleEffect(0.86 + 0.14 * pop)
        .opacity(min(1, pop * 1.6))
        .position(x: W / 2, y: windowY)
        caption(PromoInstall.captions[s] ?? "")
    }

    private func caption(_ text: String) -> some View {
        let s = Promo.spring(local - 0.08, response: 0.3, damping: 0.62)
        return TTBox(text: text, size: 56)
            .scaleEffect(0.75 + 0.25 * s)
            .opacity(min(1, s * 1.6))
            .position(x: W / 2, y: captionY)
    }

    /// İmleci p1'den p2'ye götür (pencere koordinatlarında), tıklamada hafifçe küçült
    private func movingCursor(from p1: CGPoint, to p2: CGPoint, start: Double, end: Double, click: Double) -> some View {
        let k = Promo.ease((local - start) / (end - start))
        let press = local > click && local < click + 0.12 ? 0.85 : 1
        return cursor.scaleEffect(press)
            .position(x: p1.x + (p2.x - p1.x) * k, y: p1.y + (p2.y - p1.y) * k)
    }

    private var browser: some View {
        let b = PromoInstall.beat
        let clicked = local >= PromoInstall.clickIndir
        let chip = Promo.spring(local - PromoInstall.clickIndir - 0.1, response: 0.35, damping: 0.65)
        return ZStack(alignment: .topLeading) {
            MacWindow(title: "", height: 640) {
                VStack(spacing: 0) {
                    HStack(spacing: 14) {
                        Image(systemName: "lock.fill").font(.system(size: 22)).foregroundStyle(.gray)
                        Text("mahmutceelik.github.io/centik").font(.system(size: 30, weight: .medium)).foregroundStyle(.black.opacity(0.8))
                        Spacer()
                    }
                    .padding(.horizontal, 26).frame(height: 70)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.94)))
                    .padding(22)
                    Spacer()
                    Image(nsImage: icon).resizable().frame(width: 150, height: 150)
                    Text("Çentik").font(.system(size: 64, weight: .black)).foregroundStyle(.black)
                    Text("Çentiğini işe yarar bir panele çevir").font(.system(size: 28)).foregroundStyle(.gray)
                    Text("İndir")
                        .font(.system(size: 40, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 70).padding(.vertical, 20)
                        .background(Capsule().fill(Self.pink))
                        .scaleEffect(clicked && local < PromoInstall.clickIndir + 0.15 ? 0.92 : 1)
                        .padding(.top, 26)
                    Spacer()
                }
            }
            // indirilen dosya
            HStack(spacing: 14) {
                Image(systemName: "arrow.down.circle.fill").font(.system(size: 36)).foregroundStyle(Color.blue)
                Text("Centik.dmg").font(.system(size: 30, weight: .semibold)).foregroundStyle(.black)
                Image(systemName: "checkmark").font(.system(size: 26, weight: .bold)).foregroundStyle(.green)
                    .opacity(local > PromoInstall.clickIndir + b ? 1 : 0)
            }
            .padding(.horizontal, 26).padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 18).fill(.white).shadow(color: .black.opacity(0.3), radius: 16))
            .environment(\.colorScheme, .light)
            .offset(x: 560, y: 110)
            .scaleEffect(0.6 + 0.4 * chip, anchor: .topTrailing)
            .opacity(min(1, chip * 1.5))
            movingCursor(from: CGPoint(x: 820, y: 600), to: CGPoint(x: 500, y: 515), start: 0.15, end: PromoInstall.clickIndir - 0.1,
                         click: PromoInstall.clickIndir)
        }
        .frame(width: 940, height: 640)
    }

    private var dmg: some View {
        let b = PromoInstall.beat
        let k = Promo.ease((local - b) / (PromoInstall.dropAt - b))
        let dropped = local >= PromoInstall.dropAt
        let iconPos = CGPoint(x: 250 + (690 - 250) * k, y: 360)
        let folderPop = dropped ? 1 + 0.12 * exp(-(local - PromoInstall.dropAt) * 8) : 1
        return ZStack(alignment: .topLeading) {
            MacWindow(title: "Çentik 0.13", height: 600) {
                ZStack {
                    Image(systemName: "arrow.right").font(.system(size: 80, weight: .bold)).foregroundStyle(.black.opacity(0.15))
                    VStack(spacing: 12) {
                        Image(systemName: "folder.fill").font(.system(size: 170)).foregroundStyle(Color(red: 0.3, green: 0.62, blue: 0.98))
                            .scaleEffect(folderPop)
                        Text("Uygulamalar").font(.system(size: 30, weight: .medium)).foregroundStyle(.black.opacity(0.8))
                    }
                    .position(x: 690, y: 290)
                    VStack(spacing: 12) {
                        Image(nsImage: icon).resizable().frame(width: 180, height: 180).opacity(0.35)
                        Text("Çentik").font(.system(size: 30, weight: .medium)).foregroundStyle(.black.opacity(0.4))
                    }
                    .position(x: 250, y: 290)
                }
            }
            // sürüklenen simge
            Image(nsImage: icon).resizable().frame(width: 180, height: 180)
                .scaleEffect(dropped ? max(0.01, 1 - (local - PromoInstall.dropAt) * 6) : 1)
                .shadow(color: .black.opacity(0.3), radius: 12, y: 8)
                .position(iconPos)
            cursor.position(x: iconPos.x + 30, y: iconPos.y + 50)
                .opacity(dropped ? 1 - Promo.ease((local - PromoInstall.dropAt) / 0.3) : 1)
        }
        .frame(width: 940, height: 600)
    }

    private var alert: some View {
        let pressed = local >= PromoInstall.clickBitti && local < PromoInstall.clickBitti + 0.15
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 22) {
                Image(nsImage: icon).resizable().frame(width: 130, height: 130)
                Text("\"Çentik\" açılamadı").font(.system(size: 38, weight: .bold)).foregroundStyle(.black)
                Text("Apple, bu uygulamanın kötü amaçlı yazılım\niçermediğini henüz doğrulamadı.")
                    .font(.system(size: 26)).foregroundStyle(.black.opacity(0.7)).multilineTextAlignment(.center)
                VStack(spacing: 14) {
                    Text("Bitti").font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 70)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color.blue.opacity(pressed ? 0.75 : 1)))
                    Text("Çöp Sepetine Taşı").font(.system(size: 30, weight: .medium)).foregroundStyle(.black.opacity(0.75))
                        .frame(maxWidth: .infinity).frame(height: 70)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.9)))
                }
                .padding(.top, 10)
            }
            .padding(46)
            .frame(width: 640)
            .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(Color(white: 0.97)))
            .shadow(color: .black.opacity(0.5), radius: 50, y: 20)
            .environment(\.colorScheme, .light)
            movingCursor(from: CGPoint(x: 560, y: 720), to: CGPoint(x: 350, y: 425), start: 0.15, end: PromoInstall.clickBitti - 0.1,
                         click: PromoInstall.clickBitti)
        }
        .frame(width: 640, height: 690)
    }

    private var settings: some View {
        let pressed = local >= PromoInstall.clickYine && local < PromoInstall.clickYine + 0.15
        let rows: [(String, String, Color)] = [("Genel", "gearshape.fill", .gray), ("Görünüm", "circle.lefthalf.filled", .black),
                                               ("Bildirimler", "bell.badge.fill", .red), ("Gizlilik ve Güvenlik", "hand.raised.fill", .blue),
                                               ("Masaüstü ve Dock", "dock.rectangle", .black)]
        return ZStack(alignment: .topLeading) {
            MacWindow(title: "Sistem Ayarları", height: 640) {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                            HStack(spacing: 12) {
                                Image(systemName: r.1).font(.system(size: 20)).foregroundStyle(i == 3 ? .white : r.2).frame(width: 28)
                                Text(r.0).font(.system(size: 22, weight: i == 3 ? .semibold : .regular))
                                    .foregroundStyle(i == 3 ? .white : .black.opacity(0.8))
                                    .lineLimit(1).fixedSize()
                            }
                            .padding(.horizontal, 14).padding(.vertical, 12)
                            .frame(width: 300, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12).fill(i == 3 ? Color.blue : .clear))
                        }
                        Spacer()
                    }
                    .padding(18)
                    .background(Color(white: 0.95))
                    VStack(alignment: .leading, spacing: 20) {
                        Text("Güvenlik").font(.system(size: 34, weight: .bold)).foregroundStyle(.black)
                        Text("Uygulamalara şuradan izin ver:").font(.system(size: 22)).foregroundStyle(.black.opacity(0.6))
                        VStack(alignment: .leading, spacing: 18) {
                            Text("\"Çentik\" doğrulanmış bir geliştiriciden\ngelmediği için engellendi.")
                                .font(.system(size: 24)).foregroundStyle(.black.opacity(0.85))
                            Text("Yine de Aç").font(.system(size: 26, weight: .semibold)).foregroundStyle(.black)
                                .padding(.horizontal, 26).padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: pressed ? 0.78 : 0.88)))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Self.pink, lineWidth: 4)
                                    .opacity(0.5 + 0.5 * sin(local * 9)))
                        }
                        .padding(24)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.96)))
                        Spacer()
                    }
                    .padding(30)
                }
            }
            movingCursor(from: CGPoint(x: 900, y: 600), to: CGPoint(x: 555, y: 365), start: 0.2, end: PromoInstall.clickYine - 0.1,
                         click: PromoInstall.clickYine)
        }
        .frame(width: 940, height: 640)
    }

    private var onboarding: some View {
        OnboardingView(prefs: prefs)
            .background(Color(white: 0.96))
            .environment(\.colorScheme, .light)
            .frame(width: 520, height: 710)
            .scaleEffect(1.5, anchor: .top)
            .frame(width: 780, height: 720, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .shadow(color: .black.opacity(0.5), radius: 50, y: 20)
    }

    // MARK: Üst yazılar

    private var hook: some View {
        let a = Promo.spring(t - 0.05, response: 0.35, damping: 0.6)
        let b = Promo.spring(t - 0.85, response: 0.35, damping: 0.6)
        let gone = Promo.ease((t - (PromoInstall.hookEnd - 0.12)) / 0.12)
        return VStack(spacing: 34) {
            TTBox(text: "Çentik'i Mac'ine\nnasıl kurarsın? 🤔", size: 68)
                .scaleEffect(0.7 + 0.3 * a).opacity(min(1, a * 1.5))
            TTBox(text: "20 saniyede, adım adım 👇", size: 52, fg: .white, bg: Self.pink)
                .scaleEffect(0.7 + 0.3 * b).opacity(min(1, b * 1.5))
        }
        .opacity(1 - gone)
        .position(x: W / 2, y: 1000)
    }

    /// "ADIM 2/6" + ilerleme noktaları
    private var stepLabel: some View {
        ZStack {
            if let sc {
                let n = PromoInstall.Scene.allCases.count
                VStack(spacing: 16) {
                    Text("ADIM \(sc.rawValue + 1)/\(n)")
                        .font(.system(size: 42, weight: .black, design: .rounded)).foregroundStyle(.white)
                        .padding(.horizontal, 28).padding(.vertical, 10)
                        .background(Capsule().fill(Self.pink))
                    HStack(spacing: 10) {
                        ForEach(0..<n, id: \.self) { i in
                            Capsule().fill(i <= sc.rawValue ? Color.white : Color.white.opacity(0.25))
                                .frame(width: i == sc.rawValue ? 54 : 26, height: 10)
                        }
                    }
                }
                .position(x: W / 2, y: sc == .cent ? 1180 : 330)
                .opacity(sc == .cent ? 0 : 1)
            }
            if sc == .cent { caption(PromoInstall.captions[.cent] ?? "").offset(y: 1000 - captionY) }
        }
        .frame(width: W, height: H)
    }

    private var ending: some View {
        let t0 = PromoInstall.stepsEnd + 0.45
        let s = Promo.spring(t - t0, response: 0.5, damping: 0.65)
        let a = Promo.ease((t - t0) / 0.3)
        let b = Promo.spring(t - t0 - PromoInstall.beat * 2, response: 0.32, damping: 0.6)
        let c = Promo.spring(t - t0 - PromoInstall.beat * 4, response: 0.32, damping: 0.6)
        return VStack(spacing: 30) {
            Image(nsImage: icon).resizable().frame(width: 260, height: 260)
                .scaleEffect(0.5 + 0.5 * s)
                .shadow(color: Self.pink.opacity(0.5), radius: 50)
            Text("Hepsi bu kadar!").font(.system(size: 92, weight: .black)).foregroundStyle(.white)
            Text("Ücretsiz · Türkçe · Açık kaynak").font(.system(size: 40, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
            TTBox(text: "İndirme linki profilde 🔗", size: 54, fg: .white, bg: Self.pink)
                .scaleEffect(0.7 + 0.3 * b).opacity(min(1, b * 1.5))
                .padding(.top, 20)
            TTBox(text: "📌 Kaydet, kurarken lazım olur", size: 44)
                .scaleEffect(0.7 + 0.3 * c).opacity(min(1, c * 1.5))
        }
        .opacity(a)
        .position(x: W / 2, y: 900)
    }
}
