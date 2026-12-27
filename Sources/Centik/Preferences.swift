import AppKit
import SwiftUI

/// Kullanıcı tercihleri: bölümler (sıra + açık/kapalı), arka plan rengi, ilk kurulum.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let d = UserDefaults.standard

    static let presets: [(name: String, hex: String)] = [
        ("Siyah", "000000"), ("Antrasit", "1E1F22"), ("Gece Mavisi", "0B1A33"), ("Lacivert", "16224A"),
        ("Petrol", "0D3440"), ("Zümrüt", "0B3B2E"), ("Mor", "2A1440"), ("Bordo", "3E0E19"),
        ("Kahve", "2F2016"), ("Gün Batımı", "4A1E0E"),
    ]

    @Published var tabOrder: [NotchTab] { didSet { d.set(tabOrder.map(\.rawValue), forKey: "prefs.tabOrder") } }
    @Published var enabled: Set<NotchTab> { didSet { d.set(enabled.map(\.rawValue), forKey: "prefs.enabled") } }
    @Published var backgroundHex: String { didSet { d.set(backgroundHex, forKey: "prefs.bg") } }
    @Published var onboarded: Bool { didSet { d.set(onboarded, forKey: "prefs.onboarded") } }
    @Published var showQuote: Bool { didSet { d.set(showQuote, forKey: "prefs.quote") } }
    /// Tuttuğu takım (nil: tutmuyor/ilgilenmiyor)
    @Published private(set) var favoriteTeam: Team?
    /// Takım sorusu soruldu mu (yanıt "tutmuyorum" olsa da)
    @Published private(set) var teamAsked: Bool
    /// Piyasa listesi ("fx:USD", "crypto:bitcoin", "stock:THYAO.IS"…), kullanıcının sırasıyla
    @Published var marketItems: [String] {
        didSet {
            d.set(marketItems, forKey: "prefs.market")
            NotificationCenter.default.post(name: .marketChanged, object: nil)
        }
    }

    private init() {
        var order = (d.stringArray(forKey: "prefs.tabOrder") ?? []).compactMap(NotchTab.init(rawValue:))
        order += NotchTab.allCases.filter { !order.contains($0) } // yeni eklenen bölümler sona
        tabOrder = order
        if let e = d.stringArray(forKey: "prefs.enabled") {
            enabled = Set(e.compactMap(NotchTab.init(rawValue:)))
        } else {
            enabled = [.muzik, .odak, .raf, .hava, .kur, .takvim]
        }
        backgroundHex = d.string(forKey: "prefs.bg") ?? "000000"
        onboarded = d.bool(forKey: "prefs.onboarded")
        showQuote = d.object(forKey: "prefs.quote") as? Bool ?? true
        favoriteTeam = d.data(forKey: "prefs.team").flatMap { try? JSONDecoder().decode(Team.self, from: $0) }
        teamAsked = d.bool(forKey: "prefs.teamAsked")
        marketItems = d.stringArray(forKey: "prefs.market") ?? Catalog.defaults
        // v0.9: mevcut kullanıcılar için Hava bölümünü bir kez aç
        if !d.bool(forKey: "prefs.migrated.hava") {
            enabled.insert(.hava)
            d.set(true, forKey: "prefs.migrated.hava")
        }
        if !d.bool(forKey: "prefs.migrated.v010") {
            enabled.formUnion([.ai, .odak])
            d.set(true, forKey: "prefs.migrated.v010")
        }
        if !d.bool(forKey: "prefs.migrated.yol") {
            enabled.insert(.yol)
            d.set(true, forKey: "prefs.migrated.yol")
        }
    }

    var visibleTabs: [NotchTab] { tabOrder.filter(enabled.contains) }

    /// Takım seç (nil: tutmuyorum). Seçilince Maçlar bölümü açılır, seçilmezse kapanır.
    func chooseTeam(_ t: Team?) {
        favoriteTeam = t
        teamAsked = true
        d.set(try? JSONEncoder().encode(t), forKey: "prefs.team")
        if t == nil { d.removeObject(forKey: "prefs.team") }
        d.set(true, forKey: "prefs.teamAsked")
        if t != nil { enabled.insert(.futbol) } else if enabled.count > 1 { enabled.remove(.futbol) }
        NotificationCenter.default.post(name: .teamChanged, object: nil)
    }
    func isEnabled(_ t: NotchTab) -> Bool { enabled.contains(t) }

    func toggle(_ t: NotchTab) {
        if enabled.contains(t) {
            guard enabled.count > 1 else { return } // en az bir bölüm kalsın
            enabled.remove(t)
        } else {
            enabled.insert(t)
        }
    }

    func move(_ t: NotchTab, by delta: Int) {
        guard let i = tabOrder.firstIndex(of: t) else { return }
        let j = i + delta
        guard tabOrder.indices.contains(j) else { return }
        tabOrder.swapAt(i, j)
    }

    var background: Color { Color(hex: backgroundHex) }

    /// Özel renk: yazılar okunaklı kalsın diye parlaklık sınırlanır.
    var backgroundBinding: Binding<Color> {
        Binding(get: { self.background }, set: { c in
            let ns = NSColor(c).usingColorSpace(.sRGB) ?? .black
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
            ns.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
            let capped = NSColor(hue: h, saturation: s, brightness: min(b, 0.42), alpha: 1)
            self.backgroundHex = capped.hexString
        })
    }
}

extension Notification.Name {
    static let teamChanged = Notification.Name("centik.teamChanged")
    /// Panel açıldı (açılış turundaki "şimdi dene" adımı için)
    static let notchOpened = Notification.Name("centik.notchOpened")
    static let marketChanged = Notification.Name("centik.marketChanged")
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

extension NSColor {
    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? .black
        return String(format: "%02X%02X%02X", Int(round(c.redComponent * 255)),
                      Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}

// MARK: - Ortak parçalar

struct CheckMark: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 16))
            .foregroundStyle(on ? Color.accentColor : .secondary)
    }
}

struct ColorSwatches: View {
    @ObservedObject var prefs: Preferences
    var showCustom = true

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Preferences.presets, id: \.hex) { p in
                Button { prefs.backgroundHex = p.hex } label: {
                    Circle().fill(Color(hex: p.hex))
                        .frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1))
                        .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 2.5).padding(-4)
                            .opacity(prefs.backgroundHex == p.hex ? 1 : 0))
                }
                .buttonStyle(.plain)
                .help(p.name)
            }
            if showCustom {
                ColorPicker("", selection: prefs.backgroundBinding, supportsOpacity: false)
                    .labelsHidden()
                    .help("Özel renk")
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Ayarlar

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    var nativeControls = true

    var body: some View {
        if nativeControls {
            ScrollView { content }.frame(width: 480, height: min(720, (NSScreen.main?.visibleFrame.height ?? 800) - 80))
        } else { content }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Bölümler").font(.headline)
                Text("Açmak/kapatmak için işaretle, sırayı oklarla değiştir.")
                    .font(.caption).foregroundStyle(.secondary)
                VStack(spacing: 0) {
                    ForEach(Array(prefs.tabOrder.enumerated()), id: \.element) { i, tab in
                        row(tab, index: i)
                        if i < prefs.tabOrder.count - 1 { Divider() }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            }

            if nativeControls { UpdateSettings() }

            VStack(alignment: .leading, spacing: 8) {
                Text("Takımım").font(.headline)
                HStack(spacing: 10) {
                    if let t = prefs.favoriteTeam {
                        TeamLogo(id: t.id, size: 22)
                        Text(t.name).font(.system(size: 13, weight: .medium))
                    } else {
                        Text("Takım seçilmedi").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(prefs.favoriteTeam == nil ? "Takım seç" : "Değiştir") { TeamPickerWindow.show() }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Piyasa listem").font(.headline)
                HStack {
                    Text(prefs.marketItems.compactMap(Asset.parse).map(\.name).joined(separator: ", "))
                        .foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    Button("Düzenle") { MarketPickerWindow.show() }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Yerlerim").font(.headline)
                HStack {
                    Text("Ev, İş gibi yerlerine araçla kaç dakika olduğunu gösterir.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Düzenle") { PlacesWindow.show() }
                }
            }

            AgentSettings()

            MoveSettings(move: .shared)

            GoogleCalendarSettings(google: .shared)

            VStack(alignment: .leading, spacing: 8) {
                Text("Günün sözü").font(.headline)
                Button { prefs.showQuote.toggle() } label: {
                    HStack(spacing: 10) {
                        CheckMark(on: prefs.showQuote)
                        Text("Panelin altında her gün yeni bir söz göster")
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Arka plan rengi").font(.headline)
                ColorSwatches(prefs: prefs, showCustom: nativeControls)
                Text("Çentik kapalıyken siyah kalır, böylece ekrandaki gerçek çentikle kaynaşır.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            FeedbackSettings()
        }
        .padding(22)
        .frame(width: 480)
    }

    private func row(_ tab: NotchTab, index: Int) -> some View {
        let on = prefs.isEnabled(tab)
        return HStack(spacing: 10) {
            Button { prefs.toggle(tab) } label: {
                HStack(spacing: 10) {
                    CheckMark(on: on)
                    Image(systemName: tab.icon).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tab.title).font(.system(size: 13, weight: .medium))
                        Text(tab.blurb).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(on ? 1 : 0.6)

            Button { prefs.move(tab, by: -1) } label: { Image(systemName: "chevron.up") }
                .buttonStyle(.borderless).disabled(index == 0)
            Button { prefs.move(tab, by: 1) } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.borderless).disabled(index == prefs.tabOrder.count - 1)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}

// MARK: - İlk kurulum

@MainActor
final class OnboardingModel: ObservableObject {
    enum Page: Int { case welcome, sections, permissions, team }
    @Published var page: Page
    /// Kullanıcı turdayken çentiği açmayı denedi mi
    @Published var tried = false
    private var observer: NSObjectProtocol?

    init(page: Page = .welcome) {
        self.page = page
        observer = NotificationCenter.default.addObserver(forName: .notchOpened, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.page == .welcome { self?.tried = true } }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
}

struct OnboardingView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var model = OnboardingModel()
    var onDone: () -> Void = {}

    var body: some View {
        switch model.page {
        case .welcome: welcome
        case .sections: sections
        case .permissions: permissions
        case .team: TeamPickerView(prefs: prefs) { finish() }
        }
    }

    private func finish() { prefs.onboarded = true; onDone() }
    private func go(_ p: OnboardingModel.Page) { model.page = p; OnboardingWindow.resize() }

    // 1. Çentik nasıl açılır
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Çentik'e hoş geldin 👋").font(.system(size: 22, weight: .bold))
                Text("Ekranının üstündeki çentik artık işe yarıyor.").foregroundStyle(.secondary)
            }
            NotchIllustration()
            VStack(alignment: .leading, spacing: 12) {
                step("cursorarrow.motionlines", "Fareyi çentiğe götür", "Ekranın en üstünde, ortada. Panel açılır; uzaklaşınca kapanır.")
                step("square.grid.2x2", "Simgelerle bölümler arasında gez", "Müzik, takvim, hava ve diğerleri panelin üstünde.")
                step("gearshape", "Sağ üstteki dişliden ayarla", "Bölümleri, sırayı ve rengi istediğin zaman değiştir.")
            }
            HStack {
                Label(model.tried ? "Harika, oldu!" : "Şimdi dene: fareyi çentiğe götür.",
                      systemImage: model.tried ? "checkmark.circle.fill" : "hand.point.up.left")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(model.tried ? Color.green : .secondary)
                Spacer()
                nextButton("Devam") { go(.sections) }
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    // 3. İzinler ne işe yarar, Çentik nereden kapatılır
    private var permissions: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("İzinler sende 🔒").font(.system(size: 22, weight: .bold))
                Text("macOS yalnızca kullandığın bölüm için izin sorar. İstemediğine izin vermeyebilirsin; diğerleri çalışmaya devam eder.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                if prefs.isEnabled(.takvim) { step("calendar", "Takvim", "Bugünkü ve yarınki etkinliklerini göstermek için.") }
                if prefs.isEnabled(.animsatici) { step("checklist", "Anımsatıcılar", "Yapılacaklarını göstermek ve tamamlamak için.") }
                if prefs.isEnabled(.yol) { step("location", "Konum", "Eve kaç dakika olduğunu hesaplamak için; yalnızca Apple Haritalar'a gönderilir.") }
                if prefs.isEnabled(.muzik) { step("music.note", "Spotify ve Müzik", "Çalan şarkıyı göstermek ve durdurmak için sorulabilir.") }
            }
            Divider()
            step("menubar.rectangle", "Çentik menü çubuğunda da var",
                 "Güncelleme, girişte başlatma ve “Çentik'ten Çık” oradaki simgede.")
            HStack {
                Button("Geri") { go(.sections) }.controlSize(.large)
                Spacer()
                nextButton(prefs.teamAsked ? "Başla" : "Devam") { if prefs.teamAsked { finish() } else { go(.team) } }
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func step(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 17)).frame(width: 26).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func nextButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action).keyboardShortcut(.defaultAction).controlSize(.large)
    }

    // 2. Bölümler

    private var sections: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Neleri görmek istersin?").font(.system(size: 22, weight: .bold))
                Text("Bölümleri işaretle; istediğin zaman Ayarlar'dan değiştirebilirsin.")
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(NotchTab.allCases) { tab in card(tab) }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Arka plan rengi").font(.headline)
                ColorSwatches(prefs: prefs, showCustom: false)
            }
            HStack {
                Button("Geri") { go(.welcome) }.controlSize(.large)
                Spacer()
                nextButton("Devam") { go(.permissions) }
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func card(_ tab: NotchTab) -> some View {
        let on = prefs.isEnabled(tab)
        return Button { prefs.toggle(tab) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: tab.icon).font(.system(size: 18)).frame(width: 24)
                    .foregroundStyle(on ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tab.title).font(.system(size: 13, weight: .semibold))
                    Text(tab.blurb).font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                CheckMark(on: on)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 64, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12).fill(on ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Color.accentColor.opacity(0.6) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Kapalı çentikten açık panele geçişi anlatan küçük çizim
private struct NotchIllustration: View {
    var body: some View {
        HStack(spacing: 14) {
            screen { UnevenRoundedRectangle(bottomLeadingRadius: 5, bottomTrailingRadius: 5).fill(.black).frame(width: 50, height: 12) }
            Image(systemName: "arrow.right").font(.system(size: 16, weight: .semibold)).foregroundStyle(.secondary)
            screen {
                UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12).fill(.black).frame(width: 150, height: 58)
                    .overlay {
                        HStack(spacing: 14) {
                            ForEach(["music.note", "calendar", "cloud.sun", "timer"], id: \.self) { Image(systemName: $0) }
                        }
                        .font(.system(size: 14)).foregroundStyle(.white)
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func screen(@ViewBuilder _ notch: () -> some View) -> some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(LinearGradient(colors: [.indigo.opacity(0.55), .teal.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 204, height: 100)
            .overlay(alignment: .top) { notch() }
    }
}

// MARK: - Pencereler

@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            window = makeWindow(title: "Çentik Ayarları", view: SettingsView(prefs: .shared))
        }
        present(window!)
    }
}

@MainActor
enum OnboardingWindow {
    private static var window: NSWindow?

    static func showIfNeeded() {
        if !Preferences.shared.onboarded { show() }
    }

    /// Menüden yeniden de açılabilir
    static func show() {
        window?.close()
        let w = makeWindow(title: "Çentik", view: OnboardingView(prefs: .shared) { OnboardingWindow.close() })
        window = w
        present(w)
    }

    /// Tur sırasında çentik paneli etkin pencere olabilir; bu yüzden tur penceresini açıkça boyutlandır
    static func resize() { resizeToFit(window) }

    static func close() { window?.close(); window = nil }
}

@MainActor
enum TeamPickerWindow {
    private static var window: NSWindow?

    static func show() {
        window?.close()
        let w = makeWindow(title: "Takımını seç", view: TeamPickerView(prefs: .shared) { TeamPickerWindow.close() })
        window = w
        present(w)
    }

    /// Kurulumu daha önce tamamlamış ama takım sorusu sorulmamış kullanıcılar için
    static func showIfNeeded() {
        let p = Preferences.shared
        if p.onboarded && !p.teamAsked { show() }
    }

    static func close() { window?.close(); window = nil }
}

@MainActor
enum PlacesWindow {
    private static var window: NSWindow?
    /// NotchState içindeki mağazaya erişim için AppDelegate tarafından atanır
    static var store: PlacesStore?
    static func show() {
        guard let store else { return }
        if window == nil { window = makeWindow(title: "Yerlerim", view: PlacesEditor(store: store)) }
        present(window!)
    }
}

@MainActor
enum MarketPickerWindow {
    private static var window: NSWindow?
    static func show() {
        if window == nil { window = makeWindow(title: "Piyasa listem", view: MarketPickerView(prefs: .shared)) }
        present(window!)
    }
}

private func centered(_ size: NSSize, in area: NSRect) -> NSPoint {
    NSPoint(x: area.midX - size.width / 2, y: max(area.minY, area.midY - size.height / 2))
}

/// Çentiğin olduğu ekran; çentiksiz Mac'te menü çubuğunun olduğu ekran
@MainActor private var notchArea: NSRect? {
    (NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first)?.visibleFrame
}

/// Sayfa değişince pencereyi içeriğe göre yeniden boyutlandır
@MainActor
private func resizeToFit(_ window: NSWindow?) {
    DispatchQueue.main.async {
        guard let w = window, let v = w.contentView else { return }
        v.layoutSubtreeIfNeeded()   // yeni sayfa yerleşmeden ölçülürse eski sayfanın boyu gelir
        let size = v.fittingSize
        let old = w.frame
        var f = w.frame
        f.size = NSSize(width: size.width, height: size.height + (f.height - v.frame.height))
        // Üst kenar ve yatay orta yerinde kalsın; yalnızca ekrandan taşarsa içeri al
        f.origin = NSPoint(x: old.midX - f.width / 2, y: old.maxY - f.height)
        if let s = w.screen?.visibleFrame ?? notchArea {
            f.origin.x = max(s.minX, min(f.origin.x, s.maxX - f.width))
            f.origin.y = min(max(f.origin.y, s.minY), s.maxY - f.height)
        }
        w.setFrame(f, display: true, animate: true)
    }
}

@MainActor
private func makeWindow(title: String, view: some View) -> NSWindow {
    let host = NSHostingView(rootView: view)
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                     styleMask: [.titled, .closable], backing: .buffered, defer: false)
    w.title = title
    w.contentView = host
    w.isReleasedWhenClosed = false
    // Çentiğin olduğu ekranda aç: harici ekranda açılırsa turdaki "fareyi çentiğe götür" orada çalışmaz
    if let s = notchArea { w.setFrameOrigin(centered(w.frame.size, in: s)) }
    return w
}

@MainActor
private func present(_ w: NSWindow) {
    // Kullanıcının bıraktığı yer korunur; pencerenin durduğu ekran artık yoksa geri getir
    if !NSScreen.screens.contains(where: { $0.frame.intersects(w.frame) }), let s = notchArea {
        w.setFrameOrigin(centered(w.frame.size, in: s))
    }
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
}
