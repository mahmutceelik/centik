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

            if nativeControls && prefs.favoriteTeam != nil { MatchKeyView() }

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
    @Published var page = 0
}

struct OnboardingView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var model = OnboardingModel()
    var onDone: () -> Void = {}

    var body: some View {
        if model.page == 0 {
            sections
        } else {
            TeamPickerView(prefs: prefs) {
                prefs.onboarded = true
                onDone()
            }
        }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Çentik'e hoş geldin 👋").font(.system(size: 22, weight: .bold))
                Text("Çentikte hangi bölümleri görmek istersin? İstediğin zaman Ayarlar'dan değiştirebilirsin.")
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
                Text("Fareyi ekranın üstündeki çentiğe götürünce açılır.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Devam") {
                    if prefs.teamAsked { prefs.onboarded = true; onDone() }
                    else { model.page = 1; resizeKeyWindow() }
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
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
        guard !Preferences.shared.onboarded else { return }
        let w = makeWindow(title: "Çentik", view: OnboardingView(prefs: .shared) { OnboardingWindow.close() })
        window = w
        present(w)
    }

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
enum MatchKeyWindow {
    private static var window: NSWindow?

    static func show() {
        window?.close()
        let w = makeWindow(title: "Maç verisi", view: MatchKeyView { MatchKeyWindow.close() }.padding(24).frame(width: 420))
        window = w
        present(w)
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

/// Sayfa değişince pencereyi içeriğe göre yeniden boyutlandır
@MainActor
func resizeKeyWindow() {
    DispatchQueue.main.async {
        guard let w = NSApp.keyWindow, let v = w.contentView else { return }
        let size = v.fittingSize
        var f = w.frame
        f.origin.y += f.height - (size.height + (f.height - v.frame.height))
        f.size = NSSize(width: size.width, height: size.height + (f.height - v.frame.height))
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
    w.center()
    return w
}

@MainActor
private func present(_ w: NSWindow) {
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
}
