import AVFoundation
import os
import CoreAudio

struct RenderParams {
    var carrier: Float = 200
    var beat: Float = 0
    var h: (Float, Float, Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0, 0, 0)
    var shimmer: Float = 0
    var lfoDepth: Float = 0
    var lfoRate: Float = 40
    var lfoShape: Int32 = 0
    var noiseType: Int32 = 0
    var noiseLevel: Float = 0
    var toneLevel: Float = 0.7
    var master: Float = 0.2
    var gate: Float = 0
    var mode: Int32 = 0           // 0 drone 1 pad 2 pluck
    var chord: Float = 0.6
    var pluckInterval: Float = 2  // 秒
    var pluckDecay: Float = 3     // 秒
    var beatMode: Int32 = 0       // 0 双耳 1 单耳 2 等时
    var breath = BreathTiming()
    var breathCue: Float = 0      // 声音随呼吸起伏的深度
    var sweepHz: Float = 1
    var bilateral: Float = 0      // 声音左右交替的深度
    var musicLevel: Float = 0     // 音乐总线电平（0 = 关）
    var musicAM: Float = 0        // 节拍/LFO 对音乐里有音高的分轨做调幅的深度
    var stem: (Float, Float, Float, Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0, 0, 0, 0)   // 编排：各分轨开关
    var pluckSet: Int32 = 0       // 0 单支 1 三支组（载波 × 1, 65/64, (65/64)²）
}

/// 一首曲子的素材，由主线程载入后交给声音线程只读使用。
/// 自带的曲子：若干段落 × 8 条单声道分轨，等长、可无缝循环；导入的曲子：一整首，左右声道各当一条“分轨”。
final class MusicBank {
    static let stemPan: [Float] = [0, 0.25, -0.15, 0, -0.3, 0, 0.3, 0]          // kick hats clap bass chords pad lead tex
    static let stemTonal: [Bool] = [false, false, false, true, true, true, true, true]   // 有音高的分轨接受节拍调幅；鼓不调
    let id: String
    let frames: Int, sections: Int, stems: Int
    var rate: Double
    let arranged: Bool                       // 是否按曲式编排分轨
    let level: Float
    let data: UnsafeMutablePointer<Int16>    // [段][分轨][采样]
    let pan = UnsafeMutablePointer<Float>.allocate(capacity: 8)
    let tonal = UnsafeMutablePointer<Bool>.allocate(capacity: 8)
    let form: UnsafeMutablePointer<Int32>
    let formLen: Int, introLen: Int

    init(id: String, frames: Int, sections: Int, stems: Int, rate: Double, arranged: Bool, level: Float, form f: [Int32], introLen: Int) {
        self.id = id; self.frames = frames; self.sections = sections; self.stems = stems
        self.rate = rate; self.arranged = arranged; self.level = level
        let n = sections * stems * frames
        data = .allocate(capacity: n); data.initialize(repeating: 0, count: n)
        pan.initialize(repeating: 0, count: 8); tonal.initialize(repeating: true, count: 8)
        formLen = max(1, f.count); self.introLen = min(introLen, formLen - 1)
        form = .allocate(capacity: formLen); form.initialize(repeating: 0, count: formLen)
        for (i, v) in f.enumerated() { form[i] = v }
    }
    deinit { data.deallocate(); pan.deallocate(); tonal.deallocate(); form.deallocate() }

    /// 第 loop 遍该播哪一段（引子只走一次，之后循环）
    @inline(__always) func section(_ loop: Int) -> Int {
        let i = loop < introLen ? loop : introLen + (loop - introLen) % (formLen - introLen)
        return Int(form[i]) % sections
    }

    /// 自带曲目：dir/<段>/<分轨>.m4a；随 healing 文件带来的曲谱：dir/render/<段>/stems/<音轨>.wav
    static func load(dir: URL, track t: MusicTrack) -> MusicBank? {
        let secs = t.sections ?? [""]
        let n = min(8, t.stems.count)
        guard n > 0, t.frames > 0 else { return nil }
        let scored = t.dir != nil
        let bank = MusicBank(id: t.id, frames: t.frames, sections: secs.count, stems: n, rate: 48000, arranged: true,
                             level: 2.2 * Float(pow(10, (t.levelDb ?? 0) / 20)),
                             form: scored || secs.count >= 4 ? MusicArranger.form(calm: t.calm == true) : [0],
                             introLen: scored || secs.count >= 4 ? (t.calm == true ? MusicArranger.calmIntro.count : MusicArranger.intro.count) : 0)
        for j in 0..<n {
            let r = t.roles.map { MusicArranger.roleIndex($0[j]) } ?? j
            bank.pan[j] = Float((t.pans?[j] ?? nil) ?? Double(stemPan[r])); bank.tonal[j] = stemTonal[r]
        }
        var rate = 48000.0
        for (si, sec) in secs.enumerated() {
            let d = scored ? dir.appendingPathComponent("render/\(sec)/stems") : (sec.isEmpty ? dir : dir.appendingPathComponent(sec))
            for j in 0..<n {
                guard let file = try? AVAudioFile(forReading: d.appendingPathComponent("\(t.stems[j]).\(scored ? "wav" : "m4a")")),
                      let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                      (try? file.read(into: buf)) != nil, let ch = buf.floatChannelData else { return nil }
                rate = file.processingFormat.sampleRate
                let g = Float(t.gains.map { $0[j] } ?? 1) * 32767
                let dst = bank.data + (si * n + j) * t.frames
                let src = ch[0]
                for i in 0..<min(t.frames, Int(buf.frameLength)) { dst[i] = Int16(max(-32767, min(32767, src[i] * g))) }
            }
        }
        bank.rate = rate
        return bank
    }

    /// 导入的曲子：任何 Core Audio 能读的音频文件，整首循环
    static func loadFile(url: URL, id: String) -> MusicBank? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let fmt = file.processingFormat
        let total = Int(file.length), chs = min(2, Int(fmt.channelCount))
        guard total > 0, chs > 0, total < Int(fmt.sampleRate) * 3 * 3600,
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 65536) else { return nil }
        let bank = MusicBank(id: id, frames: total, sections: 1, stems: chs, rate: fmt.sampleRate, arranged: false, level: 1,
                             form: [0], introLen: 0)
        if chs == 2 { bank.pan[0] = -1; bank.pan[1] = 1 }
        var pos = 0
        while pos < total {
            buf.frameLength = 0
            guard (try? file.read(into: buf, frameCount: 65536)) != nil, buf.frameLength > 0, let ch = buf.floatChannelData else { break }
            let n = min(Int(buf.frameLength), total - pos)
            for c in 0..<chs {
                let dst = bank.data + c * total + pos, src = ch[c]
                for i in 0..<n { dst[i] = Int16(max(-32767, min(32767, src[i] * 32767))) }
            }
            pos += n
        }
        return bank
    }
}

/// 声音线程发布的时钟快照：光按它外推相位，实现声光相位锁定
struct SyncClock {
    var host = 0.0          // 本缓冲区首个采样到达输出的主机时间（秒，与 CACurrentMediaTime 同基准）
    var running = false
    var lfoPhase = 0.0, lfoRate = 0.0
    var beatPhase = 0.0, beatRate = 0.0   // 相位 0 = 节拍最响的时刻
    var breathT = 0.0                      // 呼吸时间线（秒）
    var sweepPhase = 0.0, sweepHz = 0.0
    var musicBlock = 0                     // 音乐已播了几个“半段”（编排以它为准）
}

/// 实时合成器。render() 在音频线程运行：不分配内存、不阻塞。
final class Renderer {
    static let scopeSize = 8192
    var sr: Double = 48000
    let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
    var pending = RenderParams()
    private var cur = RenderParams()
    var clock = SyncClock()       // 与 pending 共用同一把锁
    private var pBeat = 0.0, breathT = 0.0, pSweep = 0.0, sweepHz = 1.0
    private var breathCue: Float = 0, bilateral: Float = 0
    // 音乐
    var bank: MusicBank?                 // 主线程在锁内替换
    private var curBank: MusicBank?
    private var musicPos = 0.0
    private var musicLoop = 0, musicSec = 0
    private var musicLevel: Float = 0, musicAM: Float = 0
    private let stemT = UnsafeMutablePointer<Float>.allocate(capacity: 8)
    private let stemG = UnsafeMutablePointer<Float>.allocate(capacity: 8)

    // 平滑后的参数
    private var carrier: Double = 200, beat: Double = 0
    private let hT = UnsafeMutablePointer<Float>.allocate(capacity: 7)
    private let hS = UnsafeMutablePointer<Float>.allocate(capacity: 7)
    private var shimmer: Float = 0, lfoDepth: Float = 0, lfoRate: Double = 40
    private var noiseLevel: Float = 0, toneLevel: Float = 0, master: Float = 0, gate: Float = 0

    // 相位
    private var pC = 0.0, pL = 0.0, pR = 0.0, pLFO = 0.0
    private let pS = UnsafeMutablePointer<Double>.allocate(capacity: 6)

    // Pad：根音之上的和声声部（频率比全是 1/2 的整数倍 → 根音 222 Hz 时落在 111 Hz 的谐波上）
    private static let padN = 5
    private let padRatio: [Double] = [1.5, 2, 2.5, 3, 4]
    private let padAmp: [Float] = [0.5, 0.45, 0.3, 0.25, 0.18]
    private let padDetune: [Double] = [0.3, 0.4, 0.5, 0.6, 0.8]
    private let padSwell: [Double] = [0.031, 0.047, 0.039, 0.058, 0.071]
    private let padP = UnsafeMutablePointer<Double>.allocate(capacity: 15)
    private var padGain: Float = 0, rootGain: Float = 1

    // Pluck：在载波音高上敲一下 → 余韵 → 静默 → 再敲。8 复音
    private static let plN = 8
    private let plF = UnsafeMutablePointer<Double>.allocate(capacity: 8)
    private let plPL = UnsafeMutablePointer<Double>.allocate(capacity: 8)
    private let plPR = UnsafeMutablePointer<Double>.allocate(capacity: 8)
    private let plEnv = UnsafeMutablePointer<Float>.allocate(capacity: 8)
    private let plAtt = UnsafeMutablePointer<Float>.allocate(capacity: 8)
    private let plPan = UnsafeMutablePointer<Float>.allocate(capacity: 8)
    private var plNext = 0
    private var plCountdown = 0.0
    private var burstLeft = 0, burstIdx = 0
    private var burstCountdown = 0.0
    private var pluckGain: Float = 0

    // 噪声状态 [L, R]
    private var rng: UInt32 = 0x9E3779B9
    private let nz = UnsafeMutablePointer<Float>.allocate(capacity: 8)

    let scopeL = UnsafeMutablePointer<Float>.allocate(capacity: Renderer.scopeSize)
    let scopeR = UnsafeMutablePointer<Float>.allocate(capacity: Renderer.scopeSize)
    var scopeIdx = 0

    // 颂钵分音：频率比 / 幅度 / 失谐(Hz)，失谐的一对产生缓慢拍动
    private let ratios: (Double, Double, Double) = (2.76, 5.28, 8.2)
    private let amps: (Float, Float, Float) = (0.5, 0.28, 0.14)
    private let detune: (Double, Double, Double) = (0.35, 0.6, 0.9)

    init() {
        lock.initialize(to: os_unfair_lock())
        hT.initialize(repeating: 0, count: 7)
        hS.initialize(repeating: 0, count: 7)
        pS.initialize(repeating: 0, count: 6)
        nz.initialize(repeating: 0, count: 8)
        stemT.initialize(repeating: 0, count: 8); stemG.initialize(repeating: 0, count: 8)
        padP.initialize(repeating: 0, count: 15)
        for i in 0..<5 { padP[10 + i] = Double(i) * 0.23 }
        plF.initialize(repeating: 0, count: 8); plPL.initialize(repeating: 0, count: 8); plPR.initialize(repeating: 0, count: 8)
        plEnv.initialize(repeating: 0, count: 8); plAtt.initialize(repeating: 0, count: 8); plPan.initialize(repeating: 0.5, count: 8)
        scopeL.initialize(repeating: 0, count: Renderer.scopeSize)
        scopeR.initialize(repeating: 0, count: Renderer.scopeSize)
    }

    @inline(__always) private func white() -> Float {
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
        return Float(rng) * (2.0 / 4294967295.0) - 1.0
    }

    @inline(__always) private func noise(_ type: Int32, _ ch: Int) -> Float {
        let w = white()
        let o = ch * 4
        if type == 1 {
            nz[o] = 0.99765 * nz[o] + w * 0.0990460
            nz[o + 1] = 0.96300 * nz[o + 1] + w * 0.2965164
            nz[o + 2] = 0.57000 * nz[o + 2] + w * 1.0526913
            return (nz[o] + nz[o + 1] + nz[o + 2] + w * 0.1848) * 0.22
        } else {
            nz[o + 3] = (nz[o + 3] + 0.02 * w) / 1.02
            return nz[o + 3] * 3.5
        }
    }

    func render(_ frames: Int, _ abl: UnsafeMutableAudioBufferListPointer, host: Double = 0) {
        if os_unfair_lock_trylock(lock) {
            cur = pending
            if curBank !== bank { curBank = bank; musicPos = 0; musicLoop = 0; musicSec = 0 }
            let half = Double(curBank?.frames ?? 0) / 2
            clock = SyncClock(host: host, running: gate > 0.001,
                              lfoPhase: pLFO, lfoRate: lfoRate,
                              beatPhase: pBeat, beatRate: beat,
                              breathT: breathT, sweepPhase: pSweep, sweepHz: sweepHz,
                              musicBlock: musicLoop * 2 + (half > 0 && musicPos >= half ? 1 : 0))
            os_unfair_lock_unlock(lock)
        }
        let p = cur
        let iso = p.beatMode == 2, mono = p.beatMode == 1
        stemT[0] = p.stem.0; stemT[1] = p.stem.1; stemT[2] = p.stem.2; stemT[3] = p.stem.3
        stemT[4] = p.stem.4; stemT[5] = p.stem.5; stemT[6] = p.stem.6; stemT[7] = p.stem.7
        let mb = curBank
        let mStep = (mb?.rate ?? sr) / sr
        let kStem = Float(1.0 / (1.2 * sr))          // 分轨进出约 1.2 秒
        hT[0] = p.h.0; hT[1] = p.h.1; hT[2] = p.h.2; hT[3] = p.h.3; hT[4] = p.h.4; hT[5] = p.h.5; hT[6] = p.h.6

        guard abl.count > 0, let d0 = abl[0].mData else { return }
        let outL = d0.assumingMemoryBound(to: Float.self)
        let outR = (abl.count > 1 ? (abl[1].mData ?? d0) : d0).assumingMemoryBound(to: Float.self)

        let k: Float = Float(1.0 / (0.02 * sr))      // ~20 ms 参数平滑
        let kd = Double(k)
        let kg: Float = Float(1.0 / (0.5 * sr))      // ~0.5 s 渐入渐出
        let inv = 1.0 / sr
        let twoPi = 2.0 * Double.pi
        let nyq = sr * 0.45
        let mask = Renderer.scopeSize - 1
        let plDecay = Float(exp(-6.9 / (Double(max(p.pluckDecay, 0.2)) * sr)))   // pluckDecay = 衰减到静默的秒数
        let plAttack = Float(1.0 / (0.004 * sr))

        for i in 0..<frames {
            padGain += ((p.mode == 1 ? p.chord : 0) - padGain) * k
            pluckGain += ((p.mode == 2 ? p.chord : 0) - pluckGain) * k
            rootGain += ((p.mode == 2 ? 0 : 1) - rootGain) * k
            carrier += (Double(p.carrier) - carrier) * kd
            beat += (Double(p.beat) - beat) * kd
            lfoRate += (Double(p.lfoRate) - lfoRate) * kd
            shimmer += (p.shimmer - shimmer) * k
            lfoDepth += (p.lfoDepth - lfoDepth) * k
            noiseLevel += (p.noiseLevel - noiseLevel) * k
            toneLevel += (p.toneLevel - toneLevel) * k
            master += (p.master - master) * k
            gate += (p.gate - gate) * kg

            if gate < 1e-5 && p.gate == 0 {
                // 静音时直接对齐到目标值，下次开始播放不会从旧音高滑过来
                carrier = Double(p.carrier); beat = Double(p.beat); lfoRate = Double(p.lfoRate)
                plCountdown = 0; burstLeft = 0
                breathT = 0; pSweep = 0; pBeat = 0; pL = 0; pR = 0; pLFO = 0   // 每次会话从吸气、相位 0 开始
                musicPos = 0; musicLoop = 0; musicSec = 0
                for j in 0..<8 { stemG[j] = 0 }
                sweepHz = Double(p.sweepHz)
                outL[i] = 0; outR[i] = 0
                scopeL[scopeIdx] = 0; scopeR[scopeIdx] = 0
                scopeIdx = (scopeIdx + 1) & mask
                continue
            }

            // 基频：左右耳相差 beat Hz → 双耳节拍
            pC += carrier * inv; if pC >= 1 { pC -= 1 }
            let half = iso ? 0 : beat * 0.5
            pL += (carrier - half) * inv; if pL >= 1 { pL -= 1 }
            pBeat += beat * inv; if pBeat >= 1 { pBeat -= 1 }
            breathT += inv
            sweepHz += (Double(p.sweepHz) - sweepHz) * kd
            pSweep += sweepHz * inv; if pSweep >= 1 { pSweep -= 1 }
            var l = Float(sin(twoPi * pL))
            var r = iso ? l : Float(sin(twoPi * (pL + pBeat)))   // 右耳 = 左耳相位 + 节拍相位 → 频差恒为 beat
            if mono { let m = 0.5 * (l + r); l = m; r = m }   // 单耳节拍：两音在声学上相加，拍频是真实的包络

            // 整数谐波 H2…H8：用中心相位，双耳一致，不干扰节拍
            var sum: Float = 0
            var hm: Float = 0
            for j in 0..<7 {
                hS[j] += (hT[j] - hS[j]) * k
                let g = hS[j]
                if g > 1e-4 && carrier * Double(j + 2) < nyq {
                    hm += g * Float(sin(twoPi * pC * Double(j + 2)))
                    sum += g
                }
            }
            l += hm; r += hm

            // 颂钵式非整数泛音
            if shimmer > 1e-4 {
                var a: Float = 0, b: Float = 0
                let f0 = carrier * ratios.0, f1 = carrier * ratios.1, f2 = carrier * ratios.2
                if f0 < nyq {
                    pS[0] += (f0 - detune.0) * inv; if pS[0] >= 1 { pS[0] -= 1 }
                    pS[1] += (f0 + detune.0) * inv; if pS[1] >= 1 { pS[1] -= 1 }
                    a += amps.0 * Float(sin(twoPi * pS[0])); b += amps.0 * Float(sin(twoPi * pS[1]))
                }
                if f1 < nyq {
                    pS[2] += (f1 - detune.1) * inv; if pS[2] >= 1 { pS[2] -= 1 }
                    pS[3] += (f1 + detune.1) * inv; if pS[3] >= 1 { pS[3] -= 1 }
                    a += amps.1 * Float(sin(twoPi * pS[2])); b += amps.1 * Float(sin(twoPi * pS[3]))
                }
                if f2 < nyq {
                    pS[4] += (f2 - detune.2) * inv; if pS[4] >= 1 { pS[4] -= 1 }
                    pS[5] += (f2 + detune.2) * inv; if pS[5] >= 1 { pS[5] -= 1 }
                    a += amps.2 * Float(sin(twoPi * pS[4])); b += amps.2 * Float(sin(twoPi * pS[5]))
                }
                l += shimmer * (a + 0.4 * b)
                r += shimmer * (b + 0.4 * a)
                sum += shimmer * 0.9
            }
            l *= rootGain; r *= rootGain
            sum *= rootGain

            // Pad：每个声部是一对微失谐的正弦（合唱感），各自缓慢起伏
            if padGain > 1e-4 {
                var a: Float = 0, b: Float = 0
                for v in 0..<Renderer.padN {
                    let f = carrier * padRatio[v]
                    if f >= nyq { continue }
                    padP[v * 2] += (f - padDetune[v]) * inv; if padP[v * 2] >= 1 { padP[v * 2] -= 1 }
                    padP[v * 2 + 1] += (f + padDetune[v]) * inv; if padP[v * 2 + 1] >= 1 { padP[v * 2 + 1] -= 1 }
                    padP[10 + v] += padSwell[v] * inv; if padP[10 + v] >= 1 { padP[10 + v] -= 1 }
                    let g = padAmp[v] * Float(0.55 + 0.45 * sin(twoPi * padP[10 + v]))
                    a += g * Float(sin(twoPi * padP[v * 2])); b += g * Float(sin(twoPi * padP[v * 2 + 1]))
                }
                l += padGain * 1.6 * (0.7 * a + 0.3 * b)
                r += padGain * 1.6 * (0.3 * a + 0.7 * b)
                sum += padGain
            }

            // Pluck：固定音高（载波）。三支组按 64:65:(65²/64) 的比例错开 0.22 秒依次敲响
            if pluckGain > 1e-4 {
                plCountdown -= 1
                if plCountdown <= 0 {
                    plCountdown = Double(max(p.pluckInterval, 0.3)) * sr
                    burstLeft = p.pluckSet == 1 ? 3 : 1
                    burstIdx = 0; burstCountdown = 0
                }
                if burstLeft > 0 {
                    burstCountdown -= 1
                    if burstCountdown <= 0 {
                        let v = plNext; plNext = (plNext + 1) % Renderer.plN
                        let f = Double(p.carrier) * pow(65.0 / 64.0, Double(burstIdx))   // 用目标音高，不用平滑中的值
                        plF[v] = f; plPL[v] = 0; plPR[v] = 0; plAtt[v] = 0
                        plEnv[v] = Float(min(1, pow(1000 / f, 0.8)))   // 高频更刺耳，按频率压低
                        plPan[v] = p.pluckSet == 1 ? Float(0.3 + 0.2 * Double(burstIdx)) : 0.5
                        burstIdx += 1; burstLeft -= 1
                        burstCountdown = 0.22 * sr
                    }
                }
                var a: Float = 0, b: Float = 0
                let half = (carrier < 1000 && !iso) ? beat * 0.5 : 0   // 1000 Hz 以上双耳节拍不成立
                for v in 0..<Renderer.plN where plEnv[v] > 1e-4 {
                    plEnv[v] *= plDecay
                    if plAtt[v] < 1 { plAtt[v] = min(1, plAtt[v] + plAttack) }
                    let f = plF[v]
                    plPL[v] += (f - half) * inv; if plPL[v] >= 1 { plPL[v] -= 1 }
                    plPR[v] += (f + half) * inv; if plPR[v] >= 1 { plPR[v] -= 1 }
                    let e = Double(plEnv[v])
                    let xl = twoPi * plPL[v], xr = twoPi * plPR[v]
                    var sL = sin(xl), sR = sin(xr)
                    // 谐波拉杆决定音色；泛音比基音衰减得快
                    for j in 0..<7 where hS[j] > 1e-4 && f * Double(j + 2) < nyq {
                        let g = Double(hS[j]) * e
                        sL += g * sin(xl * Double(j + 2)); sR += g * sin(xr * Double(j + 2))
                    }
                    if shimmer > 1e-4 {
                        let g = Double(shimmer) * e
                        if f * 2.76 < nyq { sL += g * 0.5 * sin(xl * 2.76); sR += g * 0.5 * sin(xr * 2.76) }
                        if f * 5.28 < nyq { sL += g * 0.28 * sin(xl * 5.28); sR += g * 0.28 * sin(xr * 5.28) }
                    }
                    if mono { let m = 0.5 * (sL + sR); sL = m; sR = m }
                    let g = plEnv[v] * plAtt[v] * 2
                    a += g * (1 - plPan[v]) * Float(sL)
                    b += g * plPan[v] * Float(sR)
                }
                l += pluckGain * a
                r += pluckGain * b
                sum += pluckGain * 1.3
            }

            let norm = 1.0 / (1.0 + sum * 0.8)
            l *= norm; r *= norm

            // LFO 调幅（默认 40 Hz）
            pLFO += lfoRate * inv; if pLFO >= 1 { pLFO -= 1 }
            // 音乐调幅的调制源：有节拍用节拍（相位 0 最响），否则用 LFO；一律用正弦，避免方波把音乐切碎
            var musicMod: Float = 1
            if musicAM > 1e-4 {
                if beat > 0.05 { musicMod = 1 - musicAM * Float(0.5 - 0.5 * cos(twoPi * pBeat)) }
                else if lfoDepth > 1e-4 { musicMod = 1 - musicAM * Float(0.5 - 0.5 * sin(twoPi * pLFO)) }
            }
            if lfoDepth > 1e-4 {
                var s = Float(sin(twoPi * pLFO))
                if p.lfoShape == 1 { s = max(-1, min(1, s * 5)) }
                let m = 0.5 + 0.5 * s
                let g = 1 - lfoDepth * (1 - m)
                l *= g; r *= g
            }

            // 等时节拍：整体按节拍频率脉冲（相位 0 最响）
            if iso && beat > 0.05 {
                let g = Float(0.5 + 0.5 * max(-1, min(1, cos(twoPi * pBeat) * 3)))
                l *= g; r *= g
            }
            // 呼吸引导：吸气渐强、呼气渐弱
            breathCue += (p.breathCue - breathCue) * k
            if breathCue > 1e-4 {
                let g = 1 - breathCue * Float(1 - BreathMath.level(breathT, p.breath).level)
                l *= g; r *= g
            }
            // 双侧交替：与光点同相，右侧 = sin 为正
            bilateral += (p.bilateral - bilateral) * k
            if bilateral > 1e-4 {
                let sw = Float(sin(twoPi * pSweep))
                l *= 1 - bilateral * (0.5 + 0.5 * sw)
                r *= 1 - bilateral * (0.5 - 0.5 * sw)
            }

            l *= toneLevel; r *= toneLevel
            if p.noiseType != 0 && noiseLevel > 1e-4 {
                l += noise(p.noiseType, 0) * noiseLevel
                r += noise(p.noiseType, 1) * noiseLevel
            }
            // 音乐：八条分轨按编排淡入淡出，循环播放
            musicLevel += (p.musicLevel - musicLevel) * k
            musicAM += (p.musicAM - musicAM) * k
            if let mb, musicLevel > 1e-4 {
                let i0 = Int(musicPos)
                let fr = Float(musicPos - Double(i0))
                let i1 = i0 + 1 < mb.frames ? i0 + 1 : i0
                let secBase = mb.data + musicSec * mb.stems * mb.frames
                var ml: Float = 0, mr: Float = 0
                for j in 0..<mb.stems {
                    stemG[j] += ((mb.arranged ? stemT[j] : 1) - stemG[j]) * kStem
                    let g = stemG[j]
                    if g < 1e-4 { continue }
                    let base = secBase + j * mb.frames
                    let s0 = Float(base[i0]), s1 = Float(base[i1])
                    var v = (s0 + (s1 - s0) * fr) * g * (1 / 32768)
                    if mb.tonal[j] { v *= musicMod }
                    let pan = mb.pan[j]
                    ml += v * min(1, 1 - pan); mr += v * min(1, 1 + pan)
                }
                l += ml * musicLevel * mb.level; r += mr * musicLevel * mb.level
                musicPos += mStep
                if musicPos >= Double(mb.frames) {          // 循环点：精确地换到曲式的下一段
                    musicPos -= Double(mb.frames)
                    musicLoop += 1
                    musicSec = mb.section(musicLoop)
                }
            }

            let a = master * gate
            l *= a; r *= a
            // 软限幅：0.8 以下不变，以上平滑压缩
            if abs(l) > 0.8 { l = (l > 0 ? 1 : -1) * (0.8 + 0.2 * Float(tanh(Double(abs(l) - 0.8) / 0.2))) }
            if abs(r) > 0.8 { r = (r > 0 ? 1 : -1) * (0.8 + 0.2 * Float(tanh(Double(abs(r) - 0.8) / 0.2))) }
            outL[i] = l; outR[i] = r
            scopeL[scopeIdx] = l; scopeR[scopeIdx] = r
            scopeIdx = (scopeIdx + 1) & mask
        }
    }
}

final class ToneEngine {
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode!
    let renderer = Renderer()
    private var wantRunning = false

    init() {
        let sr = engine.outputNode.outputFormat(forBus: 0).sampleRate
        renderer.sr = sr > 0 ? sr : 48000
        let fmt = AVAudioFormat(standardFormatWithSampleRate: renderer.sr, channels: 2)!
        let r = renderer
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        let ticksToSec = Double(tb.numer) / Double(tb.denom) / 1e9
        let latency = engine.outputNode.presentationLatency
        node = AVAudioSourceNode(format: fmt) { _, ts, frameCount, abl in
            r.render(Int(frameCount), UnsafeMutableAudioBufferListPointer(abl),
                     host: Double(ts.pointee.mHostTime) * ticksToSec + latency)
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: fmt)
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                               queue: .main) { [weak self] _ in
            guard let self, self.wantRunning else { return }
            try? self.engine.start()   // 插拔耳机后恢复
        }
    }

    func set(_ p: RenderParams) {
        os_unfair_lock_lock(renderer.lock)
        renderer.pending = p
        os_unfair_lock_unlock(renderer.lock)
    }

    private var retired: [MusicBank] = []
    /// 现在交给声音线程的是哪首曲子
    var bankID: String? { renderer.bank?.id }

    /// 换曲。旧素材多留几秒再释放，保证声音线程不会碰到已释放的内存。
    func setBank(_ b: MusicBank?) {
        os_unfair_lock_lock(renderer.lock)
        let old = renderer.bank
        renderer.bank = b
        os_unfair_lock_unlock(renderer.lock)
        if let old {
            retired.append(old)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.retired.removeAll { $0 === old } }
        }
    }

    func clock() -> SyncClock {
        os_unfair_lock_lock(renderer.lock)
        let c = renderer.clock
        os_unfair_lock_unlock(renderer.lock)
        return c
    }

    func start() {
        wantRunning = true
        if !engine.isRunning {
            do { try engine.start() } catch { NSLog("audio start failed: \(error)") }
        }
    }

    func pause() {
        wantRunning = false
        engine.pause()
    }

    /// 最近 count 个采样（供示波器）
    func snapshot(_ count: Int) -> ([Float], [Float]) {
        let mask = Renderer.scopeSize - 1
        let end = renderer.scopeIdx
        var l = [Float](repeating: 0, count: count), r = l
        for i in 0..<count {
            let idx = (end - count + i + Renderer.scopeSize) & mask
            l[i] = renderer.scopeL[idx]; r[i] = renderer.scopeR[idx]
        }
        return (l, r)
    }
}

/// 当前输出是否确定为扬声器（双耳节拍在扬声器上无效）。无法判断时返回 false。
enum AudioRoute {
    static func isSpeaker() -> Bool {
        var dev = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr else { return false }

        var transport = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyTransportType
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &transport) == noErr else { return false }
        if transport == kAudioDeviceTransportTypeHDMI || transport == kAudioDeviceTransportTypeDisplayPort
            || transport == kAudioDeviceTransportTypeAirPlay { return true }
        guard transport == kAudioDeviceTransportTypeBuiltIn else { return false }   // USB / 蓝牙：无法区分耳机与音箱

        var src = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSource,
                                          mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &src) == noErr { return src == 0x6973706B }   // 'ispk'

        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        addr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &name) == noErr, let n = name?.takeRetainedValue() as String? else { return false }
        return n.localizedCaseInsensitiveContains("speaker") || n.contains("扬声器")
    }
}
