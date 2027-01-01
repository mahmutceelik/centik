import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics
import CoreMediaIO
import SwiftUI

/// Hareket hatırlatıcı (Apple Watch'taki "kalk" gibi): Mac'i ara vermeden ne kadar süredir kullandığını izler.
/// Yalnızca "klavye/fareye en son ne zaman dokunuldu" süresine bakar; izin gerektirmez, girdileri okumaz.
@MainActor
final class MoveStore: ObservableObject {
    static let shared = MoveStore()
    /// Test için: false ise istatistikleri diske yazmaz
    var persist = true
    enum Phase: Equatable { case idle, remind, praise }

    @Published var enabled: Bool { didSet { d.set(enabled, forKey: "move.enabled"); if !enabled { phase = .idle } } }
    @Published var minutes: Int { didSet { d.set(minutes, forKey: "move.minutes") } }
    @Published var quietNights: Bool { didSet { d.set(quietNights, forKey: "move.quiet") } }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var sittingMinutes = 0
    @Published private(set) var stoodToday: Int
    @Published private(set) var longestToday: Int

    /// Bu kadar saniye dokunulmazsa "kalktı" sayılır
    static let breakSeconds: Double = 180
    private let d = UserDefaults.standard
    private var sittingSince: Date?
    private var snoozedUntil: Date?
    private var timer: Timer?
    /// Odak sürerken hatırlatma ertelenir (NotchState tarafından verilir)
    var isFocusing: () -> Bool = { false }

    init() {
        enabled = d.object(forKey: "move.enabled") as? Bool ?? true
        minutes = d.object(forKey: "move.minutes") as? Int ?? 50
        quietNights = d.object(forKey: "move.quiet") as? Bool ?? true
        let today = Self.dayKey()
        stoodToday = d.string(forKey: "move.day") == today ? d.integer(forKey: "move.stood") : 0
        longestToday = d.string(forKey: "move.day") == today ? d.integer(forKey: "move.longest") : 0
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer?.tolerance = 3
        tick()
    }

    /// Son klavye/fare/izleme dörtgeni hareketinden bu yana geçen süre (izin gerekmez)
    nonisolated static func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    func tick(idle: Double = MoveStore.idleSeconds(), now: Date = Date()) {
        rollDay()
        // @Published aynı değer yazılınca da görünümü yeniler; yalnızca değişince yaz
        func setSitting(_ m: Int) { if sittingMinutes != m { sittingMinutes = m } }
        guard enabled else { sittingSince = nil; setSitting(0); return }

        if idle >= Self.breakSeconds {
            // Uzaklaştı: oturma oturumunu kapat
            if let s = sittingSince {
                let sat = Int(now.addingTimeInterval(-idle).timeIntervalSince(s) / 60)
                if sat >= 5 { recordStand(sat: sat) }
                if phase == .remind { phase = .praise; praiseShown = false }
            }
            sittingSince = nil
            setSitting(0)
            snoozedUntil = nil
            return
        }

        // Kullanıyor
        if sittingSince == nil { sittingSince = now.addingTimeInterval(-idle) }
        setSitting(Int(now.timeIntervalSince(sittingSince!) / 60))
        if sittingMinutes > longestToday { longestToday = sittingMinutes; if persist { d.set(longestToday, forKey: "move.longest") } }

        if phase == .praise {
            // Döndüğünde birkaç saniye "Aferin" göster
            if !praiseShown {
                praiseShown = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                    withAnimation { if self?.phase == .praise { self?.phase = .idle } }
                }
            }
            return
        }

        let due = sittingMinutes >= minutes
        let snoozed = (snoozedUntil ?? .distantPast) > now
        let shouldRemind = due && !snoozed && !isFocusing() && !Self.inMeeting() && !isQuietHour(now)
        let newPhase: Phase = shouldRemind ? .remind : .idle
        if newPhase != phase {
            if newPhase == .remind { NSSound(named: "Purr")?.play() }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { phase = newPhase }
        }
    }
    private var praiseShown = false

    func snooze(_ m: Int = 10) {
        snoozedUntil = Date().addingTimeInterval(TimeInterval(m * 60))
        withAnimation { phase = .idle }
    }

    private func recordStand(sat: Int) {
        stoodToday += 1
        if persist { d.set(stoodToday, forKey: "move.stood") }
    }

    private func isQuietHour(_ now: Date) -> Bool {
        guard quietNights else { return false }
        let h = Calendar.current.component(.hour, from: now)
        return h >= 22 || h < 8
    }

    private func rollDay() {
        guard persist else { return }
        let today = Self.dayKey()
        if d.string(forKey: "move.day") != today {
            d.set(today, forKey: "move.day"); stoodToday = 0; longestToday = 0
            d.set(0, forKey: "move.stood"); d.set(0, forKey: "move.longest")
        }
    }

    private static func dayKey() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }

    // MARK: Toplantıda mı? (mikrofon ya da kamera başka bir uygulamada açık)

    nonisolated static func inMeeting() -> Bool { micInUse() || cameraInUse() }

    nonisolated static func micInUse() -> Bool {
        var dev = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &dev) == noErr else { return false }
        var running = UInt32(0), rs = UInt32(MemoryLayout<UInt32>.size)
        var r = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(dev, &r, 0, nil, &rs, &running) == noErr && running != 0
    }

    nonisolated static func cameraInUse() -> Bool {
        var a = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                          mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                          mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, &size) == noErr, size > 0 else { return false }
        let n = Int(size) / MemoryLayout<CMIOObjectID>.size
        var ids = [CMIOObjectID](repeating: 0, count: n), used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, size, &used, &ids) == noErr else { return false }
        for id in ids {
            var r = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                              mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                                              mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var on: UInt32 = 0, got: UInt32 = 0
            if CMIOObjectGetPropertyData(id, &r, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &on) == noErr, on != 0 { return true }
        }
        return false
    }

    /// Ekran görüntüsü/video modu
    func setDemo(phase p: Phase, sitting: Int, stood: Int) { phase = p; sittingMinutes = sitting; stoodToday = stood }
}

// MARK: - Görünümler

let moveColor = Color(red: 0.55, green: 0.9, blue: 0.45)

/// Kapalı çentik: "kalk" hatırlatması ya da "aferin"
struct MoveActivityView: View {
    @ObservedObject var move: MoveStore
    let height: CGFloat
    var time: Double? = nil   // video modunda nabız için

    var body: some View {
        HStack {
            ZStack {
                let t = time ?? Date().timeIntervalSinceReferenceDate
                Circle().stroke(moveColor.opacity(move.phase == .remind ? 0.25 + 0.25 * abs(sin(t * 2.2)) : 0.3), lineWidth: 2)
                Image(systemName: move.phase == .praise ? "checkmark" : "figure.stand")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(moveColor)
            }
            .frame(width: height - 12, height: height - 12)
            Spacer()
            Text(move.phase == .praise ? L("Aferin", "Nice") : L("Kalk", "Stand"))
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(moveColor)
        }
        .frame(height: height)
        .help(move.phase == .praise ? L("Kısa bir mola verdin, aferin!", "You took a short break, well done!") : L("\(move.sittingMinutes) dakikadır oturuyorsun, biraz hareket et", "You've been sitting for \(move.sittingMinutes) minutes, move around a bit"))
    }
}

/// Odak sekmesindeki satır
struct MoveRow: View {
    @ObservedObject var move: MoveStore
    var body: some View {
        if move.enabled {
            HStack(spacing: 8) {
                Image(systemName: "figure.stand").foregroundStyle(moveColor)
                if move.phase == .remind {
                    Text(L("\(move.sittingMinutes) dk oturdun, biraz hareket et", "You've sat for \(move.sittingMinutes) min, move a bit")).fontWeight(.semibold)
                    Button(L("10 dk ertele", "Snooze 10 min")) { move.snooze() }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.6))
                } else {
                    Text(move.sittingMinutes > 0 ? L("\(move.sittingMinutes) dk'dır oturuyorsun", "Sitting for \(move.sittingMinutes) min") : L("Şu an mola veriyorsun", "You're on a break"))
                }
                Spacer()
                Text(L("Bugün \(move.stoodToday) kez kalktın", "Stood up \(move.stoodToday)× today")).foregroundStyle(.white.opacity(0.55))
            }
            .font(.system(size: 11))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(move.phase == .remind ? moveColor.opacity(0.15) : Color.white.opacity(0.05)))
        }
    }
}

/// Ayarlar bölümü
struct MoveSettings: View {
    @ObservedObject var move: MoveStore
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Hareket hatırlatıcı", "Movement reminder")).font(.headline)
            Button { move.enabled.toggle() } label: {
                HStack(spacing: 10) { CheckMark(on: move.enabled); Text(L("Uzun süre oturunca \"kalk\" hatırlat", "Remind me to stand up after sitting for a while")); Spacer() }
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            HStack(spacing: 6) {
                Text(L("Süre:", "After:")).foregroundStyle(.secondary)
                ForEach([30, 45, 50, 60, 90], id: \.self) { m in
                    Button(L("\(m) dk", "\(m) min")) { move.minutes = m }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(move.minutes == m ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06)))
                }
            }
            .disabled(!move.enabled)
            Button { move.quietNights.toggle() } label: {
                HStack(spacing: 10) { CheckMark(on: move.quietNights); Text(L("Gece sessiz (22:00–08:00)", "Quiet at night (22:00–08:00)")); Spacer() }
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!move.enabled)
            Text(L("Odak sürerken ve mikrofon ya da kamera açıkken (toplantıda) hatırlatmaz. 3 dakika uzaklaşınca mola sayılır.", "No reminders during focus or while the mic or camera is on (in a meeting). Being away for 3 minutes counts as a break."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
