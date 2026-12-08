import Foundation

struct SoundSettings: Codable, Equatable {
    var carrier: Double = 200
    /// H2…H8 的电平 (0…1)
    var harmonics: [Double] = Array(repeating: 0, count: 7)
    /// 颂钵式非整数泛音
    var shimmer: Double = 0
    var binauralOn = true         // 节拍总开关
    var beatMode = 0              // 0 双耳 1 单耳（两音混合后送双耳） 2 等时（整体按节拍脉冲）
    var beat: Double = 10
    var rampOn = false
    var rampStartBeat: Double = 12
    var rampMinutes: Double = 5
    var lfoOn = false
    var lfoRate: Double = 40
    var lfoDepth: Double = 0.7
    var lfoShape = 0          // 0 正弦 1 方波
    var noiseType = 0         // 0 关 1 粉噪 2 棕噪
    var noiseLevel: Double = 0.1
    var toneLevel: Double = 0.7
    var playMode = 0              // 0 持续音 Drone 1 铺垫 Pad 2 拨弦 Pluck
    var chordLevel: Double = 0.6  // Pad 和声 / Pluck 敲击的电平
    var pluckGap: Double = 0.7    // 0…1 → 两次敲击间隔 1…20 秒
    var pluckDecay: Double = 0.6  // 0…1 → 余韵（衰减到静默）1…25 秒
    var pluckSet = 0              // 0 单支 1 三支组：载波 × 1、65/64、(65/64)²

    var pluckIntervalSec: Double { pow(20, pluckGap) }
    var pluckDecaySec: Double { pow(25, pluckDecay) }
    var pluckFreqs: [Double] { pluckSet == 1 ? [carrier, carrier * 65 / 64, carrier * 65 / 64 * 65 / 64] : [carrier] }
}

extension SoundSettings {
    /// 兼容旧版本保存的预设
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SoundSettings()
        carrier = try c.decodeIfPresent(Double.self, forKey: .carrier) ?? d.carrier
        harmonics = try c.decodeIfPresent([Double].self, forKey: .harmonics) ?? d.harmonics
        shimmer = try c.decodeIfPresent(Double.self, forKey: .shimmer) ?? d.shimmer
        binauralOn = try c.decodeIfPresent(Bool.self, forKey: .binauralOn) ?? d.binauralOn
        beat = try c.decodeIfPresent(Double.self, forKey: .beat) ?? d.beat
        beatMode = try c.decodeIfPresent(Int.self, forKey: .beatMode) ?? d.beatMode
        rampOn = try c.decodeIfPresent(Bool.self, forKey: .rampOn) ?? d.rampOn
        rampStartBeat = try c.decodeIfPresent(Double.self, forKey: .rampStartBeat) ?? d.rampStartBeat
        rampMinutes = try c.decodeIfPresent(Double.self, forKey: .rampMinutes) ?? d.rampMinutes
        lfoOn = try c.decodeIfPresent(Bool.self, forKey: .lfoOn) ?? d.lfoOn
        lfoRate = try c.decodeIfPresent(Double.self, forKey: .lfoRate) ?? d.lfoRate
        lfoDepth = try c.decodeIfPresent(Double.self, forKey: .lfoDepth) ?? d.lfoDepth
        lfoShape = try c.decodeIfPresent(Int.self, forKey: .lfoShape) ?? d.lfoShape
        noiseType = try c.decodeIfPresent(Int.self, forKey: .noiseType) ?? d.noiseType
        noiseLevel = try c.decodeIfPresent(Double.self, forKey: .noiseLevel) ?? d.noiseLevel
        toneLevel = try c.decodeIfPresent(Double.self, forKey: .toneLevel) ?? d.toneLevel
        playMode = try c.decodeIfPresent(Int.self, forKey: .playMode) ?? d.playMode
        chordLevel = try c.decodeIfPresent(Double.self, forKey: .chordLevel) ?? d.chordLevel
        pluckGap = try c.decodeIfPresent(Double.self, forKey: .pluckGap) ?? d.pluckGap
        pluckDecay = try c.decodeIfPresent(Double.self, forKey: .pluckDecay) ?? d.pluckDecay
        pluckSet = try c.decodeIfPresent(Int.self, forKey: .pluckSet) ?? d.pluckSet
    }
}

struct LightSettings: Codable, Equatable {
    var on = false
    var mode = 0              // 0 频闪 1 呼吸 2 常亮 3 双侧眼动 4 分形
    var freq: Double = 10
    var depth: Double = 0.6
    var brightness: Double = 0.7
    var duty: Double = 0.5
    var shape = 0             // 0 正弦 1 方波
    var sync = 0              // 0 手动 1 跟随双耳拍 2 跟随 LFO
    var breathsPerMin: Double = 5.5
    var r: Double = 1.0
    var g: Double = 0.72
    var b: Double = 0.36
    var sweepHz: Double = 1.0     // 双侧眼动：每秒往返次数
    var fractalD: Double = 1.4    // 分形维数
    var breathPattern = 0         // 见 BreathMath.names
    var breathAudio = false       // 声音随呼吸起伏（可闭眼跟随）
    var bilateralAudio = false    // 双侧模式下声音同步左右交替

    var breathTiming: BreathTiming { BreathMath.timing(pattern: breathPattern, bpm: breathsPerMin) }
}

struct BreathTiming {
    var inhale = 4.0, hold1 = 0.0, exhale = 6.0, hold2 = 0.0
    var sigh = false
    var total: Double { inhale + hold1 + exhale + hold2 }
}

/// 呼吸节律。声音线程和显示线程共用，保证两边一致。
enum BreathMath {
    static let names = ["共振", "等长", "叹息", "箱式", "4-7-8"]
    static let stages = ["吸", "停", "呼", "停"]

    static func timing(pattern: Int, bpm: Double) -> BreathTiming {
        let cycle = 60 / max(bpm, 1)
        switch pattern {
        case 1: return BreathTiming(inhale: cycle * 0.5, exhale: cycle * 0.5)
        case 2: return BreathTiming(inhale: 3, exhale: 6, sigh: true)          // 吸—再吸—长呼
        case 3: return BreathTiming(inhale: 4, hold1: 4, exhale: 4, hold2: 4)
        case 4: return BreathTiming(inhale: 4, hold1: 7, exhale: 8)
        default: return BreathTiming(inhale: cycle * 0.4, exhale: cycle * 0.6)  // 共振呼吸常用的 4:6
        }
    }

    /// 返回肺内气量 0…1 与阶段（0 吸 1 停 2 呼 3 停）
    static func level(_ time: Double, _ b: BreathTiming) -> (level: Double, stage: Int) {
        let total = b.total
        guard total > 0 else { return (0, 0) }
        var t = time.truncatingRemainder(dividingBy: total)
        if t < 0 { t += total }
        if t < b.inhale {
            let x = t / b.inhale
            if b.sigh {   // 先吸到七成，短暂停顿后再补一口
                if x < 0.6 { return (0.7 * (0.5 - 0.5 * cos(.pi * x / 0.6)), 0) }
                return (0.7 + 0.3 * (0.5 - 0.5 * cos(.pi * (x - 0.6) / 0.4)), 0)
            }
            return (0.5 - 0.5 * cos(.pi * x), 0)
        }
        t -= b.inhale
        if t < b.hold1 { return (1, 1) }
        t -= b.hold1
        if t < b.exhale { return (0.5 + 0.5 * cos(.pi * t / b.exhale), 2) }
        return (0, 3)
    }
}

struct SessionRecord: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var preset: String
    var seconds: Double
    var pre: Int?       // 开始前的紧张程度 0–10
    var post: Int?      // 结束后的紧张程度 0–10
    var flicker: Bool   // 本次是否使用了频闪光
}

extension LightSettings {
    /// 兼容旧版本保存的预设（缺少的字段取默认值）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LightSettings()
        on = try c.decodeIfPresent(Bool.self, forKey: .on) ?? d.on
        mode = try c.decodeIfPresent(Int.self, forKey: .mode) ?? d.mode
        freq = try c.decodeIfPresent(Double.self, forKey: .freq) ?? d.freq
        depth = try c.decodeIfPresent(Double.self, forKey: .depth) ?? d.depth
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? d.brightness
        duty = try c.decodeIfPresent(Double.self, forKey: .duty) ?? d.duty
        shape = try c.decodeIfPresent(Int.self, forKey: .shape) ?? d.shape
        sync = try c.decodeIfPresent(Int.self, forKey: .sync) ?? d.sync
        breathsPerMin = try c.decodeIfPresent(Double.self, forKey: .breathsPerMin) ?? d.breathsPerMin
        r = try c.decodeIfPresent(Double.self, forKey: .r) ?? d.r
        g = try c.decodeIfPresent(Double.self, forKey: .g) ?? d.g
        b = try c.decodeIfPresent(Double.self, forKey: .b) ?? d.b
        sweepHz = try c.decodeIfPresent(Double.self, forKey: .sweepHz) ?? d.sweepHz
        fractalD = try c.decodeIfPresent(Double.self, forKey: .fractalD) ?? d.fractalD
        breathPattern = try c.decodeIfPresent(Int.self, forKey: .breathPattern) ?? d.breathPattern
        breathAudio = try c.decodeIfPresent(Bool.self, forKey: .breathAudio) ?? d.breathAudio
        bilateralAudio = try c.decodeIfPresent(Bool.self, forKey: .bilateralAudio) ?? d.bilateralAudio
    }
}

struct MusicTrack: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var style: String
    var bpm: Double
    var key: String
    var scale: String
    var rootHz: Double
    var bars: Int
    var frames: Int
    var stems: [String]
    var sections: [String]? = nil
    var gains: [Double]? = nil
    /// 用户导入的曲子：整首音频文件的文件名（没有分轨，不参与编排）
    var file: String? = nil
    /// 随 healing 文件带来的曲谱：渲染结果所在的文件夹名
    var dir: String? = nil
    /// 曲谱里各音轨的角色（kick / hats / clap / bass / chords / pad / lead / tex…），决定编排、调幅和默认声像
    var roles: [String]? = nil
    var pans: [Double?]? = nil
    var levelDb: Double? = nil
    /// 曲子自己规定的“各角色出现所需的能量”（八个位置），以及是否用舒缓曲式
    var thresholds: [Double]? = nil
    var calm: Bool? = nil
}

/// healing 文件里的一首曲子：songs/<id>/<段>/ 是一份 .agbsong 曲谱（音符、音色、效果器、表情都在里面），装载时由内置引擎渲染
struct SongManifest: Codable, Equatable {
    var id: String
    var name: String
    var style: String = ""
    var bpm: Double = 0
    var key: String = ""
    var scale: String = ""
    var rootHz: Double = 0
    var sections: [String]
    var gainDb: Double? = nil
    /// 各角色（kick / hats / clap / bass / chords / pad / lead / tex）出现所需的最低能量；不写用应用默认值
    var thresholds: [String: Double]? = nil
    /// 舒缓曲式：一开始就有和弦与主奏，没有“进鼓、高潮”的铺排
    var calm: Bool? = nil
}

struct MusicSettings: Codable, Equatable {
    var on = false
    var track = "deep-house"
    var level: Double = 0.7
    /// 能量 0…1：决定哪些分轨会出现（低 = 只有铺垫；高 = 全套鼓和主奏）
    var intensity: Double = 0.6
    /// 节拍对音乐的调幅深度
    var amDepth: Double = 0.3
    /// 纯音层的音高跟随曲子的调
    var tuneCarrier = true
    /// 这一阶段的歌单：按顺序播放的曲目 id，平分这一阶段的时长。没有就只播 track。
    var playlist: [String]? = nil
}

enum MusicArranger {
    /// 分轨顺序：kick hats clap bass chords pad lead tex
    static let names = ["底鼓", "踩镲", "拍手", "贝斯", "和弦", "铺垫", "主奏", "质感"]
    /// 每条分轨出现所需的最低能量
    static let threshold: [Double] = [0.5, 0.35, 0.6, 0.3, 0.15, 0, 0.4, 0]
    private static let K = 0, H = 1, C = 2, B = 3, CH = 4, P = 5, L = 6, T = 7
    /// 曲谱里写的角色 → 编排用的八个位置
    static func roleIndex(_ r: String) -> Int {
        switch r.lowercased() {
        case "kick", "drums", "bd": return 0
        case "hats", "hat", "hihat", "cymbal", "shaker": return 1
        case "clap", "snare", "perc", "rim": return 2
        case "bass", "sub": return 3
        case "chords", "keys", "stab", "arp": return 4
        case "pad", "drone", "strings": return 5
        case "lead", "melody", "bell", "vocal": return 6
        case "tex", "texture", "fx", "noise", "air": return 7
        default: return 4
        }
    }
    private static let all = [0, 1, 2, 3, 4, 5, 6, 7]

    /// 曲式的一格 = 一个段落播一遍。sec：0 主题 1 副题 2 间奏 3 高潮；a / b：前半、后半各有哪些分轨。
    struct Loop { let sec: Int32; let a: [Int]; let b: [Int]; let name: String }
    static let intro: [Loop] = [
        Loop(sec: 0, a: [P, T], b: [P, T, CH], name: "引子"),
        Loop(sec: 0, a: [P, T, CH, H, B], b: [P, T, CH, H, B, K], name: "铺开"),
    ]
    static let cycle: [Loop] = [
        Loop(sec: 0, a: [P, T, CH, H, B, K], b: [P, T, CH, H, B, K, C], name: "主题"),
        Loop(sec: 0, a: all, b: all, name: "主题"),
        Loop(sec: 1, a: [P, T, CH, H, B, K, C], b: all, name: "副题"),
        Loop(sec: 1, a: all, b: all, name: "副题"),
        Loop(sec: 2, a: [P, T, CH, L], b: [P, T, CH, L, H, B], name: "间奏"),
        Loop(sec: 3, a: all, b: all, name: "高潮"),
        Loop(sec: 3, a: all, b: all, name: "高潮"),
        Loop(sec: 1, a: all, b: [P, T, CH, H, B, K, C], name: "副题"),
        Loop(sec: 2, a: [P, T, CH, B], b: [P, T, CH, B, H, L], name: "间奏"),
        Loop(sec: 0, a: all, b: [P, T, CH, H, B, K], name: "再现"),
    ]
    /// 舒缓曲式：第一遍就能听出是哪首曲子，之后四个段落轮换，间奏只是变薄
    static let calmIntro: [Loop] = [Loop(sec: 0, a: [P, T, CH, L], b: all, name: "主题")]
    static let calmCycle: [Loop] = [
        Loop(sec: 0, a: all, b: all, name: "主题"),
        Loop(sec: 1, a: all, b: all, name: "副题"),
        Loop(sec: 2, a: [P, T, CH, L], b: all, name: "间奏"),
        Loop(sec: 3, a: all, b: all, name: "展开"),
        Loop(sec: 1, a: all, b: [P, T, CH, L, B], name: "副题"),
    ]
    /// 交给声音线程的段落顺序（它在循环点上精确换段）
    static func form(calm: Bool) -> [Int32] { ((calm ? calmIntro : intro) + (calm ? calmCycle : cycle)).map { $0.sec } }
    static var form: [Int32] { form(calm: false) }

    /// block：声音线程报告的“已播了几个半段”；返回 8 条分轨的开关和段落名
    static func stems(block: Int, remaining: Double, blockSec: Double, intensity: Double,
                      thresholds: [Double]? = nil, calm: Bool = false) -> ([Float], String) {
        let n = block / 2
        let intro = calm ? calmIntro : self.intro, cycle = calm ? calmCycle : self.cycle
        let threshold = thresholds.flatMap { $0.count == 8 ? $0 : nil } ?? self.threshold
        let loop = n < intro.count ? intro[n] : cycle[(n - intro.count) % cycle.count]
        var active = block % 2 == 0 ? loop.a : loop.b
        var name = loop.name
        if remaining < blockSec { active = [P, T]; name = "尾声" }
        else if remaining < 2 * blockSec { active = calm ? [P, T, CH, L] : [P, T, CH]; name = "尾声" }
        var g = [Float](repeating: 0, count: 8)
        for i in active where intensity >= threshold[i] { g[i] = 1 }
        return (g, name)
    }
}

/// 会话包（.healing，zip）：session.json（一个或多个会话）+ 可选的 music/<音频文件>（可以多首）
struct SessionPackage: Codable {
    var format = "healing-session"
    var version = 1
    /// 包的名字（多个会话时显示）
    var name: String? = nil
    /// 单个会话（旧写法）
    var preset: Preset? = nil
    var track: MusicTrack? = nil
    /// 一包多个会话、多首曲子
    var sessions: [Preset]? = nil
    var tracks: [MusicTrack]? = nil
    /// 包里自带的曲谱
    var songs: [SongManifest]? = nil
}

struct Preset: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var tag: String
    var note: String
    var sound: SoundSettings
    var light: LightSettings
    var minutes: Double
    var builtIn = true
    var music: MusicSettings? = nil
    /// 会话 = 一张歌单：按顺序播放的若干段，每段有自己的曲子、频率、光和时长。有它时，上面的 sound / light 只是占位。
    var steps: [Preset]? = nil
}

struct CarrierPick: Identifiable {
    let id = UUID()
    let hz: Double
    let name: String
}

enum Library {
    static let researchPicks: [CarrierPick] = [
        .init(hz: 110, name: "110 Hz · 低沉，适合睡眠"),
        .init(hz: 200, name: "200 Hz · 双耳节拍常用载波"),
        .init(hz: 250, name: "250 Hz · 双耳节拍常用载波"),
        .init(hz: 400, name: "400 Hz · 双耳拍感知最清晰区间"),
        .init(hz: 440, name: "440 Hz · 标准音 A4"),
    ]
    static let traditionPicks: [CarrierPick] = [
        .init(hz: 136.1, name: "136.1 Hz · OM"),
        .init(hz: 174, name: "174 Hz · 舒缓"),
        .init(hz: 285, name: "285 Hz · 修复"),
        .init(hz: 396, name: "396 Hz · 释放恐惧"),
        .init(hz: 417, name: "417 Hz · 转化"),
        .init(hz: 432, name: "432 Hz · 自然调音"),
        .init(hz: 528, name: "528 Hz · 爱与修复"),
        .init(hz: 639, name: "639 Hz · 关系"),
        .init(hz: 741, name: "741 Hz · 表达"),
        .init(hz: 852, name: "852 Hz · 直觉"),
        .init(hz: 963, name: "963 Hz · 觉知"),
    ]

    static let forkPicks: [CarrierPick] = [
        .init(hz: 4096, name: "4096 Hz · 天使音叉（水晶）"),
        .init(hz: 4160, name: "4160 Hz · 天使音叉"),
        .init(hz: 4225, name: "4225 Hz · 天使音叉"),
        .init(hz: 128, name: "128 Hz · Otto 音叉"),
        .init(hz: 256, name: "256 Hz · C 音叉"),
    ]

    static let timbres: [(String, [Double], Double)] = [
        ("纯音", [0, 0, 0, 0, 0, 0, 0], 0),
        ("温暖", [0.45, 0.2, 0.1, 0.04, 0, 0, 0], 0),
        ("明亮", [0.5, 0.4, 0.3, 0.22, 0.15, 0.1, 0.06], 0.1),
        ("空灵", [0, 0.35, 0, 0.18, 0, 0.08, 0], 0.3),
        ("颂钵", [0.12, 0.05, 0, 0, 0, 0, 0], 0.85),
    ]

    static let amber = (1.0, 0.72, 0.36)
    static let warmWhite = (1.0, 0.88, 0.72)
    static let white = (1.0, 1.0, 1.0)
    static let green = (0.42, 1.0, 0.55)
    static let cyan = (0.5, 0.82, 1.0)
    static let ember = (1.0, 0.45, 0.22)

    private static func light(on: Bool = true, mode: Int, freq: Double = 10, depth: Double = 0.6,
                              brightness: Double = 0.7, duty: Double = 0.5, shape: Int = 0, sync: Int = 0,
                              bpm: Double = 5.5, color: (Double, Double, Double),
                              sweep: Double = 1.0, fractalD: Double = 1.4, pattern: Int = 0,
                              breathAudio: Bool = false, bilateralAudio: Bool = false) -> LightSettings {
        LightSettings(on: on, mode: mode, freq: freq, depth: depth, brightness: brightness, duty: duty,
                      shape: shape, sync: sync, breathsPerMin: bpm, r: color.0, g: color.1, b: color.2,
                      sweepHz: sweep, fractalD: fractalD, breathPattern: pattern, breathAudio: breathAudio,
                      bilateralAudio: bilateralAudio)
    }

    static let presets: [Preset] = [
        Preset(id: "alpha", name: "深度放松", tag: "α 10 Hz",
               note: "10 Hz α 双耳节拍 + 10 Hz 柔和正弦频闪。闭眼 10 Hz 频闪在对照研究中产生最强的沉浸与放松体验（Bartossek 2021；Amaya 2023）。双耳节拍对焦虑的效应量约 SMD 0.3–0.6，研究间差异较大。",
               sound: SoundSettings(carrier: 200, harmonics: [0.3, 0.12, 0.05, 0, 0, 0, 0], shimmer: 0.15,
                                    binauralOn: true, beat: 10, noiseType: 0, noiseLevel: 0.1),
               light: light(mode: 0, freq: 10, depth: 0.55, sync: 1, color: amber),
               minutes: 15,
               music: MusicSettings(on: true, track: "dub-techno", intensity: 0.55, amDepth: 0.3, playlist: ["dub-techno", "ambient-techno", "dub-chamber", "deep-house"])),
        Preset(id: "theta", name: "冥想", tag: "θ 6 Hz",
               note: "节拍从 10 Hz 用 6 分钟平滑下行到 6 Hz（θ），逐步引导而非突然切换；光随节拍同步。θ 活动与深度冥想、内在专注相关。",
               sound: SoundSettings(carrier: 170, harmonics: [0.2, 0.1, 0, 0.05, 0, 0, 0], shimmer: 0.4,
                                    binauralOn: true, beat: 6, rampOn: true, rampStartBeat: 10, rampMinutes: 6,
                                    noiseType: 0, noiseLevel: 0.1),
               light: light(mode: 0, depth: 0.5, brightness: 0.6, sync: 1, color: warmWhite),
               minutes: 20,
               music: MusicSettings(on: true, track: "ambient-techno", intensity: 0.45, amDepth: 0.3, playlist: ["ambient-techno", "dub-chamber", "dub-techno"])),
        Preset(id: "deep", name: "潜意识深潜", tag: "θ→δ 4.5 Hz",
               note: "10 分钟从 α 10 Hz 下行到 4.5 Hz 的 θ/δ 交界，对应入睡前意象（hypnagogia）状态。低沉的 144 Hz 载波 + 棕噪降低唤醒度。建议闭眼、佩戴耳机、躺卧使用。",
               sound: SoundSettings(carrier: 144, harmonics: [0.25, 0.1, 0.04, 0, 0, 0, 0], shimmer: 0.3,
                                    binauralOn: true, beat: 4.5, rampOn: true, rampStartBeat: 10, rampMinutes: 10,
                                    noiseType: 0, noiseLevel: 0.1),
               light: light(mode: 0, depth: 0.5, brightness: 0.55, sync: 1, color: amber),
               minutes: 30,
               music: MusicSettings(on: true, track: "ambient-techno", intensity: 0.3, amDepth: 0.3, playlist: ["ambient-techno", "ambient-house", "dub-chamber"])),
        Preset(id: "sleep", name: "深睡", tag: "δ 2 Hz",
               note: "节拍 6→2 Hz 下行，粉噪铺底。光不使用频闪，改为昏暗暖色慢呼吸光：睡前应避免短波长蓝光和强刺激。",
               sound: SoundSettings(carrier: 128, harmonics: [0.3, 0.1, 0, 0, 0, 0, 0], shimmer: 0.1,
                                    binauralOn: true, beat: 2, rampOn: true, rampStartBeat: 6, rampMinutes: 10,
                                    noiseType: 1, noiseLevel: 0.1, toneLevel: 0.55),
               light: light(mode: 1, depth: 0.8, brightness: 0.3, bpm: 5.5, color: ember),
               minutes: 30,
               music: MusicSettings(on: true, track: "ambient", intensity: 0.2, amDepth: 0.2, playlist: ["ambient", "ambient-techno"])),
        Preset(id: "gamma", name: "40Hz 伽马能量", tag: "γ 40 Hz",
               note: "40 Hz 调幅声 + 同频频闪，即 MIT GENUS 方案（Iaccarino 2016；Martorell 2019；Murdock 2024）：视听同步可诱发 40 Hz 伽马振荡。2026 年 11 月 III 期 HOPE 试验未达主要终点，仅轻度患者亚组有探索性获益，故本模式仅作提神体验，不是治疗。光与声音的 40 Hz 相位锁定。屏幕刷新率低于 80 Hz 时无法呈现 40 Hz 光。临床试验的剂量是每天 1 小时。载波取 320 Hz：40 Hz 稳态反应在较低载波下更强。",
               sound: SoundSettings(carrier: 320, harmonics: [0.3, 0.2, 0.1, 0.05, 0, 0, 0], shimmer: 0,
                                    binauralOn: false, beat: 40, lfoOn: true, lfoRate: 40, lfoDepth: 1.0, lfoShape: 1,
                                    noiseType: 0, toneLevel: 0.6),
               light: light(mode: 0, freq: 40, depth: 0.7, brightness: 0.7, duty: 0.5, shape: 1, sync: 2, color: white),
               minutes: 20,
               music: MusicSettings(on: true, track: "peak-techno", intensity: 0.9, amDepth: 0.5, playlist: ["peak-techno", "hypnotic-techno", "detroit-techno", "melodic-techno"])),
        Preset(id: "focus", name: "专注", tag: "β 15 Hz",
               note: "15 Hz β 双耳节拍。Meta 分析显示双耳节拍对注意与记忆有接近中等的效应。使用单耳节拍：脑电研究显示它对皮层的夹带强于双耳节拍（Orozco Perez 2020），且不需要耳机。光为常亮：15–25 Hz 是光敏性癫痫风险最高的频段，因此不提供该频段频闪。",
               sound: SoundSettings(carrier: 240, harmonics: [0.2, 0.1, 0.05, 0, 0, 0, 0], shimmer: 0,
                                    binauralOn: true, beatMode: 1, beat: 15, noiseType: 0, noiseLevel: 0.1),
               light: light(mode: 2, brightness: 0.6, color: cyan),
               minutes: 25,
               music: MusicSettings(on: true, track: "minimal-techno", intensity: 0.7, amDepth: 0.4, playlist: ["minimal-techno", "deep-techno", "hypnotic-techno", "tech-house"])),
        Preset(id: "breath", name: "共振呼吸", tag: "0.1 Hz · 5.5 次/分",
               note: "光圈与声音起伏共同引导每分钟 5.5 次的慢呼吸（约 0.1 Hz 共振频率），吸 4 : 呼 6。这是证据最充分的一项：共振频率呼吸可显著提高心率变异性并降低压力（Lehrer 方案）。光圈扩张、声音渐强时吸气；收缩、渐弱时呼气，闭眼也能跟随。",
               sound: SoundSettings(carrier: 150, harmonics: [0.3, 0.15, 0.05, 0, 0, 0, 0], shimmer: 0.5,
                                    binauralOn: false, noiseType: 0, noiseLevel: 0.1),
               light: light(mode: 1, depth: 0.75, brightness: 0.75, bpm: 5.5, color: cyan, breathAudio: true),
               minutes: 10,
               music: MusicSettings(on: true, track: "ambient", intensity: 0.2, amDepth: 0.0, playlist: ["ambient", "ambient-techno"])),
        Preset(id: "angel", name: "天使音叉", tag: "4096 · 4160 · 4225 Hz",
               note: "载波就是音叉的音高：4096 Hz。Pluck 模式下敲一下、余韵约 9 秒、静默、每 12 秒再敲。“三支组”按 64 : 65 的泛音比派生另外两支（4096 × 65/64 = 4160，再 × 65/64 = 4225 Hz），正是 Angel Tuners 的三个频率，叠在一起产生 64 / 65 Hz 的差拍。1000 Hz 以上双耳节拍不成立，所以本预设关闭节拍。音叉的疗愈功效来自厂商与传统说法，没有科学证据；4 kHz 是人耳最敏感的频段，请保持低音量。",
               sound: SoundSettings(carrier: 4096, harmonics: [0, 0, 0, 0, 0, 0, 0], shimmer: 0,
                                    binauralOn: false, beat: 8, noiseType: 0, toneLevel: 0.65,
                                    playMode: 2, chordLevel: 0.8, pluckGap: 0.83, pluckDecay: 0.68, pluckSet: 1),
               light: light(mode: 1, depth: 0.6, brightness: 0.7, bpm: 5.5, color: warmWhite),
               minutes: 15),
        Preset(id: "fractal", name: "分形凝视", tag: "D 1.4 · α 10 Hz",
               note: "睁眼注视缓慢漂移的分形图案。维数 D≈1.3–1.5 的中等复杂度分形（类似云、海岸线、树冠）在实验中可降低生理应激指标并增强 α 脑波（Taylor 2006；Hagerhall 2008/2015）。属实验室证据，尚无临床试验。叠加 10 Hz α 节拍。",
               sound: SoundSettings(carrier: 200, harmonics: [0.3, 0.12, 0.05, 0, 0, 0, 0], shimmer: 0.25,
                                    binauralOn: true, beat: 10, noiseType: 0, noiseLevel: 0.1),
               light: light(mode: 4, brightness: 0.75, color: green, fractalD: 1.4),
               minutes: 10,
               music: MusicSettings(on: true, track: "melodic-techno", intensity: 0.45, amDepth: 0.3, playlist: ["melodic-techno", "deep-techno", "lofi-house"])),
        Preset(id: "bilateral", name: "双侧安抚", tag: "眼动 1 Hz",
               note: "头不动，只用眼睛跟随左右移动的光点（约每秒往返 1 次）。这是 EMDR 疗法中的双侧眼动成分：EMDR 被 WHO 与 NICE 推荐用于创伤后应激，Meta 分析显示眼动本身有中等附加效应（Lee & Cuijpers 2013），并可降低回忆的鲜明度与情绪强度。光点与左右交替的声音同步（需耳机）。这里仅用于日常安抚；处理创伤记忆请找持证治疗师。",
               sound: SoundSettings(carrier: 128, harmonics: [0.35, 0.15, 0.05, 0, 0, 0, 0], shimmer: 0.3,
                                    binauralOn: false, noiseType: 0, noiseLevel: 0.1),
               light: light(mode: 3, brightness: 0.8, color: warmWhite, sweep: 1.0, bilateralAudio: true),
               minutes: 5,
               music: MusicSettings(on: true, track: "ambient", intensity: 0.2, amDepth: 0.0, playlist: ["ambient", "dub-chamber"])),
        Preset(id: "sigh", name: "叹息呼吸", tag: "5 分钟 · 吸-再吸-长呼",
               note: "循环叹息（cyclic sighing）：鼻吸一口，再补吸一小口把肺充满，然后用嘴缓慢长呼。随机对照试验（Balban 2023，111 人，每天 5 分钟持续一个月）中，它改善情绪和降低呼吸频率的效果优于正念冥想，也优于箱式呼吸。这里的 3 秒吸 / 6 秒呼是本软件设定的节奏，原研究未规定秒数。",
               sound: SoundSettings(carrier: 150, harmonics: [0.3, 0.15, 0.05, 0, 0, 0, 0], shimmer: 0.3,
                                    binauralOn: false, noiseType: 0, noiseLevel: 0.1),
               light: light(mode: 1, depth: 0.75, brightness: 0.75, color: warmWhite, pattern: 2, breathAudio: true),
               minutes: 5,
               music: MusicSettings(on: true, track: "ambient", intensity: 0.2, amDepth: 0.0, playlist: ["ambient", "ambient-techno"])),
        Preset(id: "bowl", name: "颂钵 528", tag: "528 Hz · θ 6 Hz",
               note: "528 Hz 属传统 Solfeggio 频率体系，其特定功效缺乏严格证据；这里主要取其颂钵式泛音的听感，叠加 6 Hz θ 节拍与柔和绿光。",
               sound: SoundSettings(carrier: 528, harmonics: [0.12, 0.05, 0, 0, 0, 0, 0], shimmer: 0.85,
                                    binauralOn: true, beat: 6, noiseType: 0, toneLevel: 0.6),
               light: light(mode: 2, brightness: 0.45, color: green),
               minutes: 15),
        Preset(id: "schumann", name: "舒曼共振", tag: "7.83 Hz",
               note: "7.83 Hz 是地球电离层空腔的基频，落在 θ/α 交界。对人体的特定益处尚无可靠证据，可作为一种安静的 θ-α 引导来体验。",
               sound: SoundSettings(carrier: 180, harmonics: [0.25, 0.1, 0.05, 0, 0, 0, 0], shimmer: 0.25,
                                    binauralOn: true, beat: 7.83, noiseType: 0, noiseLevel: 0.1),
               light: light(mode: 0, depth: 0.5, brightness: 0.6, sync: 1, color: warmWhite),
               minutes: 15,
               music: MusicSettings(on: true, track: "dub-techno", intensity: 0.3, amDepth: 0.3, playlist: ["dub-techno", "ambient-techno", "dub-chamber"])),
    ]
}

enum Band {
    static let names = ["δ", "θ", "α", "β", "γ"]
    static let hints = ["深睡", "冥想·潜意识", "放松", "专注", "整合·能量"]
    static func index(_ hz: Double) -> Int {
        switch hz {
        case ..<4: return 0
        case ..<8: return 1
        case ..<13: return 2
        case ..<30: return 3
        default: return 4
        }
    }
}

/// 按目的选载波：载波与节拍没有数学关系，只需满足
/// ① 低于约 1000 Hz 才有双耳节拍；② 节拍越快载波越高，否则两耳听成两个音；③ 音越低越沉静。
enum CarrierGuide {
    struct Advice { let label: String; let range: ClosedRange<Double>; let pick: Double }

    static func advice(beat: Double?, lfo: Double?) -> Advice {
        // 推荐范围只对双耳节拍/调幅有意义；高频音叉等自选音高见 isFreePitch
        if let b = beat {
            switch b {
            case ..<4: return Advice(label: "δ 深睡 · 低沉", range: 100...150, pick: 128)
            case ..<8: return Advice(label: "θ 冥想 · 偏低", range: 130...200, pick: 150)
            case ..<13: return Advice(label: "α 放松 · 中低", range: 180...250, pick: 200)
            case ..<30: return Advice(label: "β 专注 · 中", range: 240...400, pick: 300)
            default: return Advice(label: "γ 能量 · 偏高", range: 340...440, pick: 400)
            }
        }
        if lfo != nil { return Advice(label: "调幅 · 中", range: 250...500, pick: 320) }
        return Advice(label: "铺底 · 按舒适度", range: 100...250, pick: 150)
    }

    /// 节拍相对载波过宽时，两耳的音难以融合成一个节拍
    static func tooWide(beat: Double, carrier: Double) -> Bool { beat / carrier > 0.15 }
}
