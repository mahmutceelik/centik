import AppKit
import SwiftUI

/// Odak: Pomodoro zamanlayıcısı. Çalışırken kapalı çentikte kalan süre ve ilerleme halkası görünür.
@MainActor
final class FocusStore: ObservableObject {
    enum Phase: Equatable { case idle, focus, rest }

    @Published var focusMinutes: Int { didSet { UserDefaults.standard.set(focusMinutes, forKey: "focus.minutes") } }
    @Published var restMinutes: Int { didSet { UserDefaults.standard.set(restMinutes, forKey: "focus.rest") } }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var remaining: TimeInterval = 0
    @Published private(set) var paused = false
    @Published private(set) var completedToday: Int
    @Published private(set) var banner: String?   // "Mola zamanı!" gibi kısa duyuru

    private var endDate: Date?
    private var timer: Timer?
    private var total: TimeInterval = 1

    init() {
        let d = UserDefaults.standard
        focusMinutes = d.object(forKey: "focus.minutes") as? Int ?? 25
        restMinutes = d.object(forKey: "focus.rest") as? Int ?? 5
        let today = Self.dayKey()
        completedToday = d.string(forKey: "focus.day") == today ? d.integer(forKey: "focus.count") : 0
    }

    var running: Bool { phase != .idle && !paused }
    var progress: Double { phase == .idle ? 0 : max(0, min(1, 1 - remaining / total)) }
    var clock: String {
        let s = Int(remaining.rounded(.up))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    func start(_ p: Phase = .focus) {
        guard p != .idle else { return }
        phase = p; paused = false
        total = TimeInterval((p == .focus ? focusMinutes : restMinutes) * 60)
        remaining = total
        endDate = Date().addingTimeInterval(total)
        startTicking()
    }

    func togglePause() {
        guard phase != .idle else { start(); return }
        if paused {
            endDate = Date().addingTimeInterval(remaining); paused = false; startTicking()
        } else {
            paused = true; timer?.invalidate(); timer = nil
        }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        phase = .idle; paused = false; remaining = 0; endDate = nil
    }

    private func startTicking() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard let end = endDate else { return }
        remaining = max(0, end.timeIntervalSinceNow)
        guard remaining <= 0 else { return }
        if phase == .focus {
            bumpCount()
            announce(L("Mola zamanı! ☕️ \(restMinutes) dk", "Break time! ☕️ \(restMinutes) min"))
            start(.rest)
        } else {
            announce(L("Mola bitti, odaklanma zamanı 🎯", "Break's over, time to focus 🎯"))
            stop()
        }
    }

    private func bumpCount() {
        let d = UserDefaults.standard, today = Self.dayKey()
        if d.string(forKey: "focus.day") != today { completedToday = 0; d.set(today, forKey: "focus.day") }
        completedToday += 1
        d.set(completedToday, forKey: "focus.count")
    }

    private func announce(_ text: String) {
        NSSound(named: "Glass")?.play()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { banner = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            withAnimation { self?.banner = nil }
        }
    }

    private static func dayKey() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }

    /// Ekran görüntüsü modu
    func setDemo(remaining r: TimeInterval, total t: TimeInterval, done: Int) {
        phase = .focus; remaining = r; total = t; completedToday = done
    }
}

// MARK: - Görünümler

private let focusColor = Color(red: 1, green: 0.45, blue: 0.4)
private let restColor = Color(red: 0.4, green: 0.85, blue: 0.55)

struct FocusRing: View {
    let progress: Double
    let color: Color
    var line: CGFloat = 3
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.15), lineWidth: line)
            Circle().trim(from: 0, to: progress).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

struct FocusWidget: View {
    @ObservedObject var focus: FocusStore

    var body: some View {
        let color = focus.phase == .rest ? restColor : focusColor
        HStack(spacing: 22) {
            ZStack {
                FocusRing(progress: focus.progress, color: color, line: 7)
                VStack(spacing: 0) {
                    Text(focus.phase == .idle ? String(format: "%02d:00", focus.focusMinutes) : focus.clock)
                        .font(.system(size: 19, weight: .semibold).monospacedDigit())
                    Text(focus.phase == .rest ? L("MOLA", "BREAK") : focus.phase == .focus ? (focus.paused ? L("DURAKLADI", "PAUSED") : L("ODAK", "FOCUS")) : L("HAZIR", "READY"))
                        .font(.system(size: 9, weight: .bold)).foregroundStyle(color)
                }
            }
            .padding(4).frame(width: 90, height: 90)

            VStack(alignment: .leading, spacing: 7) {
                if let b = focus.banner {
                    Text(b).font(.system(size: 15, weight: .semibold))
                } else {
                    Text(focus.phase == .idle ? L("Odaklanmaya hazır mısın?", "Ready to focus?") : focus.phase == .rest ? L("Biraz nefes al", "Take a breather") : L("Odaklan, gerisini çentik bekler", "Focus, the notch will handle the rest"))
                        .font(.system(size: 15, weight: .semibold))
                }
                HStack(spacing: 8) {
                    pill(focus.phase == .idle ? L("Başlat", "Start") : focus.paused ? L("Devam", "Resume") : L("Duraklat", "Pause"),
                         icon: focus.running ? "pause.fill" : "play.fill", primary: true) { focus.togglePause() }
                    if focus.phase != .idle { pill(L("Bitir", "Stop"), icon: "stop.fill") { focus.stop() } }
                    if focus.phase == .idle { pill(L("Mola", "Break"), icon: "cup.and.saucer.fill") { focus.start(.rest) } }
                }
                HStack(spacing: 6) {
                    Text(L("Süre:", "Length:")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    ForEach([15, 25, 50], id: \.self) { m in
                        Button(L("\(m) dk", "\(m) min")) { focus.focusMinutes = m }
                            .buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(focus.focusMinutes == m ? Color.white.opacity(0.18) : .clear))
                            .foregroundStyle(focus.focusMinutes == m ? .white : .white.opacity(0.5))
                            .disabled(focus.phase != .idle)
                    }
                    Spacer()
                    Label(L("Bugün \(focus.completedToday) odak", "\(focus.completedToday) focus sessions today"), systemImage: "flame.fill")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(focusColor.opacity(0.9))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func pill(_ title: String, icon: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(primary ? Color.white : Color.white.opacity(0.14)))
                .foregroundStyle(primary ? .black : .white)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Kapalı çentik: halka + kalan süre
struct FocusActivityView: View {
    @ObservedObject var focus: FocusStore
    let height: CGFloat
    var body: some View {
        let color = focus.phase == .rest ? restColor : focusColor
        HStack {
            FocusRing(progress: focus.progress, color: color, line: 2.5).frame(width: height - 14, height: height - 14)
            Spacer()
            Text(focus.banner != nil ? "✓" : focus.clock)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(color)
        }
        .frame(height: height)
    }
}
