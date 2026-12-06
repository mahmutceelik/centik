import AVFoundation
import Foundation

/// Tanıtım videosu için özgün, kodla üretilmiş ses efektleri (telifsiz). Her biri mono 44,1 kHz WAV.
enum PromoSounds {
    static let sr: Double = 44_100

    // MARK: Temel parçalar

    private struct Biquad {
        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0, x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        static func lowpass(_ f: Double, q: Double = 0.707) -> Biquad { make(f, q, kind: 0) }
        static func highpass(_ f: Double, q: Double = 0.707) -> Biquad { make(f, q, kind: 1) }
        static func bandpass(_ f: Double, q: Double = 1) -> Biquad { make(f, q, kind: 2) }
        static func make(_ f: Double, _ q: Double, kind: Int) -> Biquad {
            let w = 2 * Double.pi * min(f, sr * 0.45) / sr, a = sin(w) / (2 * q), c = cos(w), a0 = 1 + a
            var b = Biquad()
            switch kind {
            case 0: b.b0 = (1 - c) / 2 / a0; b.b1 = (1 - c) / a0; b.b2 = (1 - c) / 2 / a0
            case 1: b.b0 = (1 + c) / 2 / a0; b.b1 = -(1 + c) / a0; b.b2 = (1 + c) / 2 / a0
            default: b.b0 = a / a0; b.b1 = 0; b.b2 = -a / a0
            }
            b.a1 = -2 * c / a0; b.a2 = (1 - a) / a0
            return b
        }
        mutating func run(_ x: Double) -> Double {
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }

    private static func buffer(_ seconds: Double) -> [Double] { Array(repeating: 0, count: Int(seconds * sr)) }
    private static func noise() -> Double { Double.random(in: -1...1) }
    private static func saw(_ phase: Double) -> Double { 2 * (phase - floor(phase + 0.5)) }

    /// Kısa, sönümlü bir ton (harmoniklerle)
    private static func tone(_ out: inout [Double], at t0: Double, freq: Double, dur: Double, amp: Double,
                             partials: [(Double, Double)] = [(1, 1), (2, 0.3), (3, 0.1)], decay: Double = 3, attack: Double = 0.004) {
        let start = Int(t0 * sr), n = Int(dur * sr)
        for i in 0..<n where start + i < out.count {
            let t = Double(i) / sr
            let env = min(1, t / attack) * exp(-decay * t)
            var v = 0.0
            for (m, a) in partials { v += a * sin(2 * .pi * freq * m * t) }
            out[start + i] += amp * env * v
        }
    }

    /// Basit yankı (uzay hissi)
    private static func echo(_ x: inout [Double], delay: Double, feedback: Double, mix: Double) {
        let d = Int(delay * sr)
        guard d > 0, d < x.count else { return }
        var y = x
        for i in d..<x.count { y[i] += feedback * y[i - d] }
        for i in 0..<x.count { x[i] = x[i] * (1 - mix) + y[i] * mix }
    }

    private static func normalize(_ x: inout [Double], peak: Double = 0.85) {
        let m = x.map(abs).max() ?? 1
        guard m > 0 else { return }
        for i in x.indices { x[i] *= peak / m }
        // uçlarda tık olmasın
        let f = min(400, x.count / 4)
        for i in 0..<f { x[x.count - 1 - i] *= Double(i) / Double(f) }
    }

    // MARK: Sesler

    /// Müzik: yumuşak arpej melodi + bas
    static func melody() -> [Double] {
        var o = buffer(3.2)
        let chords: [[Double]] = [[261.6, 329.6, 392.0, 493.9], [220.0, 261.6, 329.6, 392.0], [174.6, 220.0, 261.6, 329.6], [196.0, 246.9, 293.7, 392.0]]
        for (ci, ch) in chords.enumerated() {
            let base = Double(ci) * 0.75
            tone(&o, at: base, freq: ch[0] / 2, dur: 0.9, amp: 0.35, partials: [(1, 1), (2, 0.2)], decay: 2.2)
            for (k, f) in (ch + [ch[1] * 2]).enumerated() {
                tone(&o, at: base + Double(k) * 0.125, freq: f * 2, dur: 0.6, amp: 0.22, decay: 5)
            }
        }
        echo(&o, delay: 0.19, feedback: 0.35, mix: 0.35)
        normalize(&o); return o
    }

    /// Pano: kâğıt hışırtısı
    static func paper() -> [Double] {
        var o = buffer(0.8)
        var bp = Biquad.bandpass(3200, q: 0.6), hp = Biquad.highpass(1500)
        let bursts: [(Double, Double)] = [(0.0, 0.18), (0.22, 0.25), (0.5, 0.2)]
        for i in o.indices {
            let t = Double(i) / sr
            var env = 0.0
            for (s, d) in bursts where t >= s && t < s + d { env = max(env, sin(.pi * (t - s) / d)) }
            let crackle = Double.random(in: 0...1) < 0.012 ? noise() * 3 : 0
            o[i] = hp.run(bp.run(noise() * env * (0.6 + 0.4 * noise()) + crackle * env))
        }
        normalize(&o, peak: 0.7); return o
    }

    /// Raf: vakum emişi + "tup"
    static func vacuum() -> [Double] {
        var o = buffer(1.0)
        var lp = Biquad.lowpass(300)
        for i in o.indices {
            let t = Double(i) / sr
            if t < 0.62 {
                let k = t / 0.62
                if i % 64 == 0 { lp = { var b = Biquad.lowpass(250 + 4500 * k * k, q: 1.2); b.x1 = lp.x1; b.x2 = lp.x2; b.y1 = lp.y1; b.y2 = lp.y2; return b }() }
                o[i] = lp.run(noise()) * (0.2 + 0.8 * k)
            }
        }
        // tup: düşen perdeli kısa bas
        let s = Int(0.62 * sr)
        for i in 0..<Int(0.22 * sr) where s + i < o.count {
            let t = Double(i) / sr
            let f = 150 - 90 * min(1, t / 0.12)
            o[s + i] += 1.6 * exp(-22 * t) * sin(2 * .pi * f * t)
        }
        normalize(&o); return o
    }

    /// Vakit: koro tınısında huzurlu akor (testere dalga + "aa" formantları)
    static func choir() -> [Double] {
        var o = buffer(2.8)
        let notes = [146.8, 185.0, 220.0, 293.7, 370.0]   // Re majör
        var f1 = Biquad.bandpass(800, q: 4), f2 = Biquad.bandpass(1150, q: 5), f3 = Biquad.bandpass(2900, q: 6)
        var phases = Array(repeating: 0.0, count: notes.count * 3)
        for i in o.indices {
            let t = Double(i) / sr
            let env = min(1, t / 0.7) * (t > 2.0 ? max(0, 1 - (t - 2.0) / 0.8) : 1)
            var v = 0.0
            for (n, f) in notes.enumerated() {
                for (d, det) in [0.997, 1.0, 1.004].enumerated() {
                    let vib = 1 + 0.004 * sin(2 * .pi * 5.2 * t + Double(n))
                    phases[n * 3 + d] += f * det * vib / sr
                    v += saw(phases[n * 3 + d].truncatingRemainder(dividingBy: 1))
                }
            }
            v /= Double(notes.count * 3)
            o[i] = env * (f1.run(v) * 1.0 + f2.run(v) * 0.6 + f3.run(v) * 0.25)
        }
        echo(&o, delay: 0.23, feedback: 0.45, mix: 0.4)
        normalize(&o, peak: 0.8); return o
    }

    /// Piyasa: parlak "trink"
    static func trink() -> [Double] {
        var o = buffer(1.0)
        let partials: [(Double, Double)] = [(1, 1), (1.5, 0.6), (2.0, 0.5), (2.52, 0.3), (3.0, 0.2)]
        tone(&o, at: 0, freq: 2093, dur: 0.6, amp: 0.5, partials: partials, decay: 9, attack: 0.001)
        tone(&o, at: 0.11, freq: 2637, dur: 0.8, amp: 0.55, partials: partials, decay: 6, attack: 0.001)
        echo(&o, delay: 0.09, feedback: 0.25, mix: 0.25)
        normalize(&o, peak: 0.75); return o
    }

    /// Takvim: saat tik takı
    static func ticktock() -> [Double] {
        var o = buffer(2.0)
        for k in 0..<4 {
            let t0 = Double(k) * 0.48
            tone(&o, at: t0, freq: k % 2 == 0 ? 3100 : 2500, dur: 0.05, amp: 0.6, partials: [(1, 1), (1.7, 0.4)], decay: 120, attack: 0.0005)
            var bp = Biquad.bandpass(4500, q: 2)
            let s = Int(t0 * sr)
            for i in 0..<Int(0.008 * sr) where s + i < o.count { o[s + i] += bp.run(noise()) * (1 - Double(i) / (0.008 * sr)) * 0.8 }
        }
        normalize(&o, peak: 0.7); return o
    }

    /// Anımsatıcı: tatlı "ding"
    static func ding() -> [Double] {
        var o = buffer(1.2)
        tone(&o, at: 0, freq: 1318.5, dur: 0.6, amp: 0.5, partials: [(1, 1), (2, 0.25), (3, 0.1)], decay: 7)
        tone(&o, at: 0.13, freq: 1975.5, dur: 1.0, amp: 0.55, partials: [(1, 1), (2, 0.25), (3, 0.08)], decay: 4)
        normalize(&o, peak: 0.7); return o
    }

    /// Maçlar: hakem düdüğü + stadyum coşkusu
    static func crowd() -> [Double] {
        var o = buffer(2.8)
        // düdük (trilli)
        for i in 0..<Int(0.4 * sr) {
            let t = Double(i) / sr
            let trill = 1 + 0.5 * (sin(2 * .pi * 28 * t) > 0 ? 1 : 0)
            o[i] += 0.35 * trill * min(1, t / 0.01) * sin(2 * .pi * 3150 * t)
        }
        // kalabalık: farklı frekanslarda, her biri kendi dalgalanmasıyla bant geçiren gürültüler
        let voices: [(Double, Double, Double)] = [(380, 3.1, 0.0), (560, 4.3, 1.1), (820, 5.7, 2.3), (1150, 6.9, 0.7), (1650, 4.9, 1.9), (2300, 7.7, 2.9)]
        var filters = voices.map { Biquad.bandpass($0.0, q: 1.4) }
        var lp = Biquad.lowpass(3500)
        for i in o.indices {
            let t = Double(i) / sr
            guard t > 0.25 else { continue }
            let tt = t - 0.25
            let swell = min(1, tt / 0.45) * (tt > 1.7 ? max(0, 1 - (tt - 1.7) / 0.85) : 1)
            var v = 0.0
            for (k, (_, rate, ph)) in voices.enumerated() {
                let lfo = 0.65 + 0.35 * sin(2 * .pi * rate * t + ph)
                v += filters[k].run(noise()) * lfo
            }
            o[i] += lp.run(v) * swell * 1.4
        }
        normalize(&o, peak: 0.85); return o
    }

    /// Yol: iki kez araba kornası
    static func horn() -> [Double] {
        var o = buffer(1.2)
        var lp = Biquad.lowpass(2400)
        var p1 = 0.0, p2 = 0.0
        for i in o.indices {
            let t = Double(i) / sr
            let on = (t < 0.28) || (t > 0.42 && t < 0.95)
            let local = t < 0.35 ? t : t - 0.42
            let env = on ? min(1, local / 0.012) : 0
            p1 += 415 / sr; p2 += 523 / sr
            let v = tanh(2.2 * (saw(p1.truncatingRemainder(dividingBy: 1)) + saw(p2.truncatingRemainder(dividingBy: 1))))
            o[i] = lp.run(v * env)
        }
        normalize(&o, peak: 0.6); return o
    }

    /// Hava: hafif yağmur
    static func rain() -> [Double] {
        var o = buffer(2.4)
        var hp = Biquad.highpass(1200), lp = Biquad.lowpass(7000)
        for i in o.indices {
            let t = Double(i) / sr
            let env = min(1, t / 0.4) * (t > 1.8 ? max(0, 1 - (t - 1.8) / 0.6) : 1)
            o[i] = lp.run(hp.run(noise())) * 0.12 * env
        }
        // damlalar
        var drops = 0.0
        while drops < 2.3 {
            drops += Double.random(in: 0.004...0.03)
            let s = Int(drops * sr), f = Double.random(in: 2500...7000), a = Double.random(in: 0.1...0.5)
            var bp = Biquad.bandpass(f, q: 3)
            let env = min(1, drops / 0.4) * (drops > 1.8 ? max(0, 1 - (drops - 1.8) / 0.6) : 1)
            for k in 0..<Int(0.006 * sr) where s + k < o.count {
                o[s + k] += bp.run(noise()) * a * env * exp(-Double(k) / (0.0015 * sr))
            }
        }
        normalize(&o, peak: 0.7); return o
    }

    /// Yapay zekâ: çan
    static func bell() -> [Double] {
        var o = buffer(2.4)
        let partials: [(Double, Double)] = [(0.5, 0.6), (1, 1), (1.19, 0.5), (1.56, 0.4), (2.0, 0.35), (2.66, 0.2), (3.01, 0.15)]
        tone(&o, at: 0, freq: 784, dur: 2.4, amp: 0.6, partials: partials, decay: 1.9, attack: 0.002)
        echo(&o, delay: 0.2, feedback: 0.3, mix: 0.25)
        normalize(&o, peak: 0.8); return o
    }

    /// Odak: Tibet çanağı tınısı (hafif dalgalanan)
    static func bowl() -> [Double] {
        var o = buffer(2.6)
        for i in o.indices {
            let t = Double(i) / sr
            let env = min(1, t / 0.05) * exp(-1.1 * t)
            o[i] = env * (sin(2 * .pi * 432 * t) * 0.6 + sin(2 * .pi * 434.6 * t) * 0.6 + sin(2 * .pi * 1188 * t) * 0.25 + sin(2 * .pi * 2290 * t) * 0.08)
        }
        normalize(&o, peak: 0.7); return o
    }

    /// Kapanış: yumuşak yükselen ses
    static func swell() -> [Double] {
        var o = buffer(2.6)
        let notes = [261.6, 392.0, 523.3, 659.3, 784.0]
        for (k, f) in notes.enumerated() { tone(&o, at: Double(k) * 0.06, freq: f, dur: 2.4, amp: 0.3, decay: 1.4, attack: 0.02) }
        echo(&o, delay: 0.21, feedback: 0.4, mix: 0.35)
        normalize(&o, peak: 0.75); return o
    }

    // MARK: Ritim (TikTok sürümü)

    /// Davul: inen sinüs + tık
    static func kick() -> [Double] {
        var o = buffer(0.45); var ph = 0.0
        for i in o.indices {
            let t = Double(i) / sr
            let f = 45 + 110 * exp(-t * 28)
            ph += f / sr
            o[i] = sin(2 * .pi * ph) * exp(-t * 7) + (t < 0.004 ? noise() * 0.4 : 0)
        }
        normalize(&o, peak: 0.95); return o
    }

    /// Hi-hat: kısa, tiz gürültü
    static func hat() -> [Double] {
        var o = buffer(0.08); var hp = Biquad.highpass(7000)
        for i in o.indices { let t = Double(i) / sr; o[i] = hp.run(noise()) * exp(-t * 60) }
        normalize(&o, peak: 0.5); return o
    }

    /// El çırpma
    static func clap() -> [Double] {
        var o = buffer(0.25); var bp = Biquad.bandpass(1500, q: 0.9)
        for i in o.indices {
            let t = Double(i) / sr
            let env = t < 0.03 ? (0.6 + 0.4 * sin(t * 700)) * exp(-t * 30) : exp(-t * 18) * 0.7
            o[i] = bp.run(noise()) * env
        }
        normalize(&o, peak: 0.7); return o
    }

    /// Geçiş "vuuş"u: yükselen süzgeçli gürültü
    static func whoosh() -> [Double] {
        let d = 0.32; var o = buffer(d); var y = 0.0
        for i in o.indices {
            let t = Double(i) / sr, k = t / d
            let a = 1 - exp(-2 * .pi * (300 + 6000 * k * k) / sr)   // kesim frekansı yükselir
            y += a * (noise() - y)
            o[i] = y * sin(.pi * k) * sin(.pi * k)
        }
        var hp = Biquad.highpass(250)
        for i in o.indices { o[i] = hp.run(o[i]) }
        normalize(&o, peak: 0.6); return o
    }

    /// Fare tıkı
    static func click() -> [Double] {
        var o = buffer(0.05); var bp = Biquad.bandpass(3200, q: 2)
        for i in o.indices { let t = Double(i) / sr; o[i] = bp.run(noise()) * exp(-t * 160) + sin(2 * .pi * 1800 * t) * exp(-t * 220) * 0.4 }
        normalize(&o, peak: 0.7); return o
    }

    /// Bas notası (saw + alçak geçiren), ör. "bass:55"
    static func bass(_ f: Double) -> [Double] {
        var o = buffer(0.9); var lp = Biquad.lowpass(380, q: 0.9); var ph = 0.0
        for i in o.indices {
            let t = Double(i) / sr
            ph += f / sr
            let v = saw(ph) * 0.6 + sin(2 * .pi * ph) * 0.6
            o[i] = lp.run(v) * min(1, t / 0.01) * exp(-t * 2.2)
        }
        normalize(&o, peak: 0.8); return o
    }

    /// Akor pedi (üç ton), ör. "pad:220,261.6,329.6"
    static func pad(_ fs: [Double]) -> [Double] {
        var o = buffer(1.9)
        for f in fs {
            for i in o.indices {
                let t = Double(i) / sr
                let env = min(1, t / 0.05) * exp(-t * 1.4)
                o[i] += (sin(2 * .pi * f * t) + 0.3 * sin(2 * .pi * f * 2 * t) + 0.15 * sin(2 * .pi * f * 1.003 * t)) * env
            }
        }
        normalize(&o, peak: 0.5); return o
    }

    // MARK: Dosyaya yaz

    static func write(_ samples: [Double], to url: URL) throws {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(samples.count))!
        buf.frameLength = AVAudioFrameCount(samples.count)
        let ch = buf.floatChannelData![0]
        for i in samples.indices { ch[i] = Float(samples[i]) }
        // .m4a ise AAC, değilse 16 bit PCM (AVFoundation dışa aktarımıyla uyumlu)
        let settings: [String: Any] = url.pathExtension == "m4a"
            ? [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sr, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 192_000]
            : [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sr, AVNumberOfChannelsKey: 1,
               AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buf)
    }

    static func samples(_ name: String) -> [Double]? {
        switch name {
        case "melody": return melody()
        case "paper": return paper()
        case "vacuum": return vacuum()
        case "choir": return choir()
        case "trink": return trink()
        case "ticktock": return ticktock()
        case "ding": return ding()
        case "crowd": return crowd()
        case "horn": return horn()
        case "rain": return rain()
        case "bell": return bell()
        case "bowl": return bowl()
        case "swell": return swell()
        case "kick": return kick()
        case "hat": return hat()
        case "clap": return clap()
        case "whoosh": return whoosh()
        case "click": return click()
        default:
            if name.hasPrefix("bass:"), let f = Double(name.dropFirst(5)) { return bass(f) }
            if name.hasPrefix("pad:") { return pad(name.dropFirst(4).split(separator: ",").compactMap { Double($0) }) }
            return nil
        }
    }

    /// Tüm sesleri zaman çizelgesine göre tek bir kanala karıştır (yumuşak sınırlayıcıyla)
    static func mixdown(duration: Double, cues: [(Double, String, Float)]) -> [Double] {
        var master = Array(repeating: 0.0, count: Int(duration * sr))
        var cache: [String: [Double]] = [:]
        for (time, name, vol) in cues {
            if cache[name] == nil { cache[name] = samples(name) }
            guard let x = cache[name] else { continue }
            let start = Int(time * sr)
            for i in x.indices where start + i < master.count { master[start + i] += x[i] * Double(vol) }
        }
        for i in master.indices { master[i] = tanh(master[i] * 1.1) * 0.95 }
        return master
    }

    /// Hepsini üret, ad → dosya
    static func generateAll(in dir: URL) -> [String: URL] {
        let all: [(String, () -> [Double])] = [
            ("melody", melody), ("paper", paper), ("vacuum", vacuum), ("choir", choir), ("trink", trink),
            ("ticktock", ticktock), ("ding", ding), ("crowd", crowd), ("horn", horn), ("rain", rain),
            ("bell", bell), ("bowl", bowl), ("swell", swell),
        ]
        var out: [String: URL] = [:]
        for (name, make) in all {
            let url = dir.appendingPathComponent("\(name).wav")
            if (try? write(make(), to: url)) != nil { out[name] = url }
        }
        return out
    }
}
