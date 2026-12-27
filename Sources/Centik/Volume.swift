import AudioToolbox
import CoreAudio
import SwiftUI

/// Sistem ses seviyesi: varsayılan çıkış aygıtını izler, ayarlar ve değişince çentikte kısa gösterge verir.
@MainActor
final class VolumeStore: ObservableObject {
    @Published private(set) var level: Float = 0.5   // 0…1
    @Published private(set) var muted = false
    /// Ses değişince birkaç saniye görünür (kapalı çentik göstergesi)
    @Published private(set) var flash = false
    @Published private(set) var deviceName = ""

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var hideWork: DispatchWorkItem?
    private var settingFromApp = false
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.attach() }
        }
        attach()
    }

    private static func addr(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func attach() {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = Self.addr(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr else { return }
        device = id

        var nameRef: CFString = "" as CFString
        var ns = UInt32(MemoryLayout<CFString>.size)
        var na = Self.addr(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
        if AudioObjectGetPropertyData(id, &na, 0, nil, &ns, &nameRef) == noErr { deviceName = nameRef as String }

        for sel in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var la = Self.addr(sel)
            AudioObjectAddPropertyListenerBlock(id, &la, .main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.read(changed: true) }
            }
        }
        read(changed: false)
    }

    private func read(changed: Bool) {
        var v = Float32(0), s = UInt32(MemoryLayout<Float32>.size)
        var a = Self.addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        if AudioObjectGetPropertyData(device, &a, 0, nil, &s, &v) == noErr { level = v }
        var m = UInt32(0), ms = UInt32(MemoryLayout<UInt32>.size)
        var ma = Self.addr(kAudioDevicePropertyMute)
        if AudioObjectGetPropertyData(device, &ma, 0, nil, &ms, &m) == noErr { muted = m != 0 }
        if changed && !settingFromApp { showFlash() }
    }

    private func showFlash() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { flash = true }
        hideWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { withAnimation(.easeOut(duration: 0.3)) { self?.flash = false } }
        }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: w)
    }

    func set(_ v: Float) {
        var value = Float32(max(0, min(1, v)))
        var a = Self.addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        settingFromApp = true
        AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        if muted && value > 0 { setMuted(false) }
        level = value
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.settingFromApp = false }
    }

    func setMuted(_ m: Bool) {
        var value = UInt32(m ? 1 : 0)
        var a = Self.addr(kAudioDevicePropertyMute)
        AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        muted = m
    }

    var binding: Binding<Double> {
        Binding(get: { Double(self.level) }, set: { self.set(Float($0)) })
    }

    var icon: String {
        if muted || level == 0 { return "speaker.slash.fill" }
        return level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    /// Ekran görüntüsü modu
    func setDemo(level: Float, flash f: Bool = true) { self.level = level; muted = false; flash = f }
}

/// Kapalı çentik: ses değişince hoparlör + çubuk
struct VolumeFlashView: View {
    @ObservedObject var volume: VolumeStore
    let height: CGFloat
    var body: some View {
        HStack {
            Image(systemName: volume.icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 18)
            Spacer()
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2))
                    Capsule().fill(Color.white).frame(width: g.size.width * CGFloat(volume.muted ? 0 : volume.level))
                }
            }
            .frame(width: 34, height: 5)
        }
        .frame(height: height)
    }
}

/// Paneldeki ses ayarı (Müzik sekmesinde)
struct VolumeSlider: View {
    @ObservedObject var volume: VolumeStore
    var nativeControls = true
    var body: some View {
        HStack(spacing: 8) {
            Button { volume.setMuted(!volume.muted) } label: {
                Image(systemName: volume.icon).font(.system(size: 11, weight: .semibold)).frame(width: 18)
            }
            .buttonStyle(.plain).foregroundStyle(.white.opacity(0.7))
            .help(volume.muted ? L("Sesi aç", "Unmute") : L("Sessize al", "Mute"))
            if nativeControls {
                Slider(value: volume.binding, in: 0...1).controlSize(.mini).tint(.white)
            } else {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.2)).frame(height: 4)
                        Capsule().fill(Color.white).frame(width: g.size.width * CGFloat(volume.level), height: 4)
                    }.frame(maxHeight: .infinity)
                }.frame(height: 12)
            }
            Text(L("%\(Int((volume.muted ? 0 : volume.level) * 100))", "\(Int((volume.muted ? 0 : volume.level) * 100))%"))
                .font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(.white.opacity(0.5))
                .frame(width: 34, alignment: .trailing)
        }
    }
}
