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

    private init() {
        var order = (d.stringArray(forKey: "prefs.tabOrder") ?? []).compactMap(NotchTab.init(rawValue:))
        order += NotchTab.allCases.filter { !order.contains($0) } // yeni eklenen bölümler sona
        tabOrder = order
        if let e = d.stringArray(forKey: "prefs.enabled") {
            enabled = Set(e.compactMap(NotchTab.init(rawValue:)))
        } else {
            enabled = [.muzik, .raf, .kur, .takvim]
        }
        backgroundHex = d.string(forKey: "prefs.bg") ?? "000000"
        onboarded = d.bool(forKey: "prefs.onboarded")
        showQuote = d.object(forKey: "prefs.quote") as? Bool ?? true
    }

    var visibleTabs: [NotchTab] { tabOrder.filter(enabled.contains) }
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
        .frame(width: 460)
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

struct OnboardingView: View {
    @ObservedObject var prefs: Preferences
    var onDone: () -> Void = {}

    var body: some View {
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
                Button("Başla") {
                    prefs.onboarded = true
                    onDone()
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
