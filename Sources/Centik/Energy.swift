import AppKit
import SwiftUI

/// Enerji kullanımı: hafif mod, Düşük Güç Modu ve ekranın durumu tek yerden izlenir.
@MainActor
final class EnergyMode: ObservableObject {
    static let shared = EnergyMode()
    private let d = UserDefaults.standard

    /// Kullanıcının seçimi (Ayarlar → Hafif mod)
    @Published var userLight: Bool { didSet { d.set(userLight, forKey: "prefs.light") } }
    @Published private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var asleep = false { didSet { update() } }
    private var locked = false { didSet { update() } }
    /// Ekran açık ve kilitsiz
    @Published private(set) var screenOn = true

    var light: Bool { userLight || lowPower }
    /// Sürekli dönen animasyonlar çalışsın mı
    var animates: Bool { !light && !reduceMotion && screenOn }

    private init() {
        userLight = d.bool(forKey: "prefs.light")
        let ws = NSWorkspace.shared.notificationCenter, dist = DistributedNotificationCenter.default()
        on(.default, .NSProcessInfoPowerStateDidChange) { $0.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
        on(ws, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { $0.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        on(ws, NSWorkspace.screensDidSleepNotification) { $0.asleep = true }
        on(ws, NSWorkspace.screensDidWakeNotification) { $0.asleep = false }
        on(dist, .init("com.apple.screenIsLocked")) { $0.locked = true }
        on(dist, .init("com.apple.screenIsUnlocked")) { $0.locked = false }
    }

    private func on(_ c: NotificationCenter, _ n: Notification.Name, _ f: @escaping @MainActor (EnergyMode) -> Void) {
        c.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { f(self) } }
        }
    }

    private func update() {
        let on = !asleep && !locked
        if screenOn != on { screenOn = on }
    }
}

struct EnergySettings: View {
    @ObservedObject var energy: EnergyMode
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Hafif mod", "Light mode")).font(.headline)
            Button { energy.userLight.toggle() } label: {
                HStack(spacing: 10) {
                    CheckMark(on: energy.userLight)
                    Text(L("Çentikteki sürekli animasyonları durdur", "Stop the continuous animations in the notch"))
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text(L("İşlemciyi ve pili daha az kullanır. Düşük Güç Modu açıkken kendiliğinden çalışır.", "Uses less CPU and battery. Turns on by itself in Low Power Mode."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Core Animation ile çizilen animasyonlar
// SwiftUI'nin TimelineView(.animation) görünümü her karede tüm çentiği yeniden yerleştirip ~%12 CPU harcıyordu.
// Burada hareket bir kez tanımlanır, kareleri macOS çizer; uygulama arada hiç uyanmaz.

/// Kareleri en çok 30 fps: küçük hareketler için yeterli
private func lowRate(_ a: CAAnimation) {
    a.repeatCount = .infinity
    a.isRemovedOnCompletion = false
    a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
}

/// Pencereye her girişinde animasyonlarını yeniden kuran katmanlı görünüm
class AnimatedLayerView: NSView {
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.masksToBounds = false }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); rebuild() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); rebuild() }
    override func setFrameSize(_ s: NSSize) { let old = frame.size; super.setFrameSize(s); if old != s { rebuild() } }
    final func rebuild() {
        guard window != nil, bounds.width > 0, bounds.height > 0 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        build(scale: window?.backingScaleFactor ?? 2)
        CATransaction.commit()
    }
    func build(scale: CGFloat) {}
}

/// Müzik çalarken ses dalgası
struct WaveformLayer: NSViewRepresentable {
    let color: Color
    func makeNSView(context: Context) -> WaveformNSView { let v = WaveformNSView(); v.color = NSColor(color); return v }
    func updateNSView(_ v: WaveformNSView, context: Context) { v.color = NSColor(color) }
}

final class WaveformNSView: AnimatedLayerView {
    var color = NSColor.white { didSet { if color != oldValue { paint() } } }
    private var bars: [CALayer] = []
    /// Bütün frekanslar 0,1'in katı olduğundan dalga bu sürede bir kesintisiz başa döner
    private static let period = 20 * Double.pi
    private static let levels: [[Double]] = (0..<Waveform.count).map { i in
        let n = Int(period * 15)
        return (0...n).map { Waveform.level(i, Double($0) / Double(n) * period) }
    }

    override func build(scale: CGFloat) {
        guard let layer else { return }
        if bars.isEmpty {
            bars = (0..<Waveform.count).map { _ in CALayer() }
            bars.forEach(layer.addSublayer)
            layer.shadowOpacity = 0.45; layer.shadowRadius = 3; layer.shadowOffset = .zero
        }
        let w = max(2, bounds.width / CGFloat(Waveform.count * 2 - 1)), h = bounds.height
        for (i, bar) in bars.enumerated() {
            bar.cornerRadius = w / 2
            bar.position = CGPoint(x: w / 2 + CGFloat(i) * w * 2, y: h / 2)
            bar.bounds = CGRect(x: 0, y: 0, width: w, height: max(w, h * Waveform.level(i, 0)))
            let a = CAKeyframeAnimation(keyPath: "bounds.size.height")
            a.values = Self.levels[i].map { max(w, h * $0) }
            a.duration = Self.period
            lowRate(a)
            bar.add(a, forKey: "dalga")
        }
        paint()
    }

    private func paint() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        bars.forEach { $0.backgroundColor = color.cgColor }
        layer?.shadowColor = color.cgColor
        CATransaction.commit()
    }
}

/// Yapay zekâ çalışırken ✨
struct SparklesLayer: NSViewRepresentable {
    let color: Color
    func makeNSView(context: Context) -> SparklesNSView { let v = SparklesNSView(); v.color = NSColor(color); return v }
    func updateNSView(_ v: SparklesNSView, context: Context) { v.color = NSColor(color) }
}

final class SparklesNSView: AnimatedLayerView {
    var color = NSColor.white { didSet { if color != oldValue { rebuild() } } }
    private let icon = CALayer()

    override func build(scale: CGFloat) {
        guard let layer, let img = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold).applying(.init(paletteColors: [color]))) else { return }
        if icon.superlayer == nil { layer.addSublayer(icon) }
        icon.contents = img.layerContents(forContentsScale: scale)
        icon.contentsScale = scale
        icon.bounds = CGRect(origin: .zero, size: img.size)
        icon.position = CGPoint(x: bounds.midX, y: bounds.midY)

        let steps = (0...40).map { Double($0) / 40 }
        let turn = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        turn.values = steps.map { sin($0 * 2 * .pi) * 12 * .pi / 180 }
        turn.duration = .pi
        lowRate(turn)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = steps.map { 0.65 + 0.35 * sin($0 * .pi) }
        fade.duration = .pi / 2.4
        lowRate(fade)
        icon.add(turn, forKey: "don"); icon.add(fade, forKey: "parla")
    }
}
