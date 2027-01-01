import SwiftUI
import UniformTypeIdentifiers

/// Üst köşeleri dışa doğru kıvrılan (ekran çerçevesine kaynayan) çentik şekli.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let t = topRadius, b = bottomRadius
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b), control: CGPoint(x: r.maxX - t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct NotchView: View {
    @EnvironmentObject var state: NotchState

    var body: some View {
        // Tanıtım videosu kare kare çizerken ara değerler için openProgress kullanılır (0 kapalı, 1 açık)
        let p = state.openProgress ?? (state.isOpen ? 1 : 0)
        let open = p >= 0.5
        let closed = state.closedSize, full = state.openSize
        let size = CGSize(width: closed.width + (full.width - closed.width) * p,
                          height: closed.height + (full.height - closed.height) * p)
        let topR: CGFloat = 6 + 8 * min(1, max(0, p))
        let contentAlpha = state.openProgress == nil ? 1 : max(0, min(1, (p - 0.55) / 0.4))

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                NotchShape(topRadius: topR, bottomRadius: 10 + 16 * min(1, max(0, p)))
                    .fill(open ? state.prefs.background : Color.black) // kapalıyken donanım çentiğiyle kaynaşsın
                    .shadow(color: .black.opacity(0.45 * min(1, max(0, p))), radius: 12, y: 4)

                if !open, let c = state.closedActivity {
                    closedView(c)
                        .padding(.horizontal, topR + 10)
                        .transition(.opacity)
                }

                if open {
                    content
                        .padding(.horizontal, topR + 18)
                        .padding(.top, state.notchSize.height + 4)
                        .padding(.bottom, 16)
                        .opacity(contentAlpha)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
            .frame(width: size.width + topR * 2, height: size.height)
            .overlay {
                if state.dropTargeted {
                    NotchShape(topRadius: topR, bottomRadius: 26)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                }
            }
            .modifier(FileDrop(enabled: !state.snapshotMode, targeted: dropBinding) { providers in
                state.tab = .raf
                state.shelf.add(providers: providers)
            })
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func closedView(_ c: NotchState.Closed) -> some View {
        let h = state.notchSize.height
        switch c {
        case .volume: VolumeFlashView(volume: state.volume, height: h)
        case .agentAttention(let s), .agentWorking(let s): AgentActivityView(session: s, height: h, animated: !state.snapshotMode)
        case .prayer(let p): PrayerActivityView(alert: p, height: h)
        case .match(let m): LiveMatchView(match: m, height: h, useLogo: !state.snapshotMode)
        case .focus: FocusActivityView(focus: state.focus, height: h)
        case .move: MoveActivityView(move: state.move, height: h, time: Waveform.frameTime)
        case .rain(let r): RainAlertView(alert: r, height: h)
        case .music: LiveActivityView(music: state.music, height: h, animated: !state.snapshotMode)
        }
    }

    private var dropBinding: Binding<Bool> {
        Binding(get: { state.dropTargeted }, set: { state.dropTargeted = $0 })
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Group {
                switch state.tab {
                case .muzik:
                    VStack(spacing: 8) {
                        MusicWidget(music: state.music)
                        VolumeSlider(volume: state.volume, nativeControls: !state.snapshotMode)
                    }
                case .ai: AgentsWidget(store: state.agents)
                case .odak:
                    VStack(spacing: 6) {
                        FocusWidget(focus: state.focus)
                        MoveRow(move: state.move)
                    }
                case .raf: ShelfWidget(shelf: state.shelf, scrolls: !state.snapshotMode)
                case .vakit: PrayerWidget(prayer: state.prayer, nativeControls: !state.snapshotMode)
                case .hava: WeatherWidget(weather: state.weather, nativeControls: !state.snapshotMode)
                case .yol: PlacesWidget(store: state.places)
                case .kur: MarketWidget(market: state.market, scrolls: !state.snapshotMode)
                case .takvim: CalendarWidget(agenda: state.agenda, scrolls: !state.snapshotMode)
                case .animsatici: RemindersWidget(agenda: state.agenda, scrolls: !state.snapshotMode)
                case .futbol: MatchesWidget(store: state.matches)
                case .pano: ClipboardWidget(store: state.clipboard, scrolls: !state.snapshotMode)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            if state.prefs.showQuote {
                Divider().overlay(Color.white.opacity(0.08))
                QuoteLine(quotes: state.quotes, background: state.prefs.background)
            }
        }
        .foregroundStyle(.white)
    }

    private var header: some View {
        HStack(spacing: 4) {
            ForEach(state.prefs.visibleTabs) { tab in
                let selected = state.tab == tab
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { state.tab = tab }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.icon)
                        if selected { Text(tab.title).lineLimit(1).fixedSize() } // seçili olmayanlar yalnızca simge
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, selected ? 10 : 8).padding(.vertical, 5)
                    .background(Capsule().fill(selected ? Color.white.opacity(0.16) : .clear))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(selected ? .white : .white.opacity(0.55))
                .help(tab.title)
            }
            Spacer()
            UpdateBadge()
            Text(Date.now.formatted(.dateTime.day().month(.abbreviated).weekday(.abbreviated).locale(Lang.locale)))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.trailing, 4)
            Button { SettingsWindow.show() } label: {
                Image(systemName: "gearshape").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.45))
            .help(L("Ayarlar", "Settings"))
        }
    }
}

/// Dosya bırakma alanı (ekran görüntüsü modunda kapatılabilir)
struct FileDrop: ViewModifier {
    let enabled: Bool
    let targeted: Binding<Bool>
    let onDrop: ([NSItemProvider]) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.onDrop(of: [.fileURL], isTargeted: targeted) { providers in
                onDrop(providers); return true
            }
        } else {
            content
        }
    }
}

/// Kapalı çentiğin iki yanında: solda mini kapak, sağda ses dalgası.
struct LiveActivityView: View {
    @ObservedObject var music: MusicController
    let height: CGFloat
    var animated = true

    var body: some View {
        let side = height - 12
        HStack {
            ArtworkView(music: music, size: side, corner: 5)
            Spacer()
            Waveform(color: music.tint, animated: animated)
                .frame(width: side + 4, height: side * 0.8)
        }
        .frame(height: height)
    }
}

/// Apple tarzı ses dalgası: ince yuvarlak çubuklar, ortası yüksek,
/// her çubuk iki farklı frekansın karışımıyla yumuşak ve organik hareket eder.
struct Waveform: View {
    /// Tanıtım videosu kare kare çizilirken dalganın zamanı
    nonisolated(unsafe) static var frameTime: Double?
    var color: Color = .white
    var animated = true
    @ObservedObject private var energy = EnergyMode.shared

    nonisolated static let count = 5
    nonisolated private static let envelope: [Double] = [0.55, 0.85, 1.0, 0.8, 0.6]
    nonisolated private static let freqs: [(Double, Double)] = [(3.1, 7.7), (4.3, 6.1), (2.7, 8.9), (3.9, 5.3), (4.9, 7.1)]
    nonisolated private static let phases: [(Double, Double)] = [(0.0, 1.3), (2.1, 0.4), (4.0, 2.9), (1.2, 5.1), (3.3, 3.7)]

    var body: some View {
        if animated && energy.animates {
            WaveformLayer(color: color)
        } else {
            bars(t: Waveform.frameTime ?? 1.15)
        }
    }

    nonisolated static func level(_ i: Int, _ t: Double) -> Double {
        let (f1, f2) = freqs[i], (p1, p2) = phases[i]
        let n = (sin(t * f1 + p1) + 0.6 * sin(t * f2 + p2)) / 1.6 // -1…1
        return envelope[i] * (0.3 + 0.7 * (n + 1) / 2)
    }

    private func bars(t: Double) -> some View {
        GeometryReader { geo in
            let count = Self.count
            let barW = max(2, geo.size.width / CGFloat(count * 2 - 1))
            HStack(alignment: .center, spacing: barW) {
                ForEach(0..<count, id: \.self) { i in
                    Capsule()
                        .fill(color)
                        .frame(width: barW, height: max(barW, geo.size.height * Self.level(i, t)))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .shadow(color: color.opacity(0.45), radius: 3)
    }
}
