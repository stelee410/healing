import SwiftUI
import Combine
import AVFoundation
import UniformTypeIdentifiers

final class AppState: ObservableObject {
    @Published var sound = SoundSettings() { didSet { changed() } }
    @Published var light = LightSettings() { didSet { changed() } }
    @Published var music = MusicSettings() { didSet { musicChanged(old: oldValue) } }
    @Published var tracks: [MusicTrack] = []
    @Published var section = ""
    /// 用户自己选过曲子/能量后，换目标不再替换音乐设置
    /// 内置程序有了自己的歌单以后，以前“固定的曲子”清掉一次，否则看不到新歌单
    private static let pinReset: Void = {
        if !UserDefaults.standard.bool(forKey: "playlistsV1") {
            UserDefaults.standard.set(false, forKey: "musicPinned"); UserDefaults.standard.set(true, forKey: "playlistsV1")
        }
    }()
    @Published var musicPinned: Bool = { _ = AppState.pinReset; return UserDefaults.standard.bool(forKey: "musicPinned") }() {
        didSet { UserDefaults.standard.set(musicPinned, forKey: "musicPinned") }
    }
    @Published var alertMessage: String?
    @Published var busyMessage: String?
    /// 正在用的歌单式会话，以及播到第几段
    @Published var activeSession: Preset?
    @Published var stepIndex = 0
    private var doneSeconds = 0.0
    var sessionSteps: [Preset] { activeSession?.steps ?? [] }
    var totalElapsed: Double { doneSeconds + elapsed }
    var totalSeconds: Double { activeSession != nil ? sessionSteps.reduce(0) { $0 + $1.minutes } * 60 : minutes * 60 }
    @Published var master: Double = 0.45 { didSet { push() } }
    @Published var minutes: Double = 15
    @Published var isPlaying = false
    @Published var elapsed: Double = 0
    @Published var currentPresetID: String?
    @Published var userPresets: [Preset] = []
    @Published var safetyAccepted: Bool = UserDefaults.standard.bool(forKey: "safetyAccepted")
    @Published var showSafety = false
    @Published var showInfo = false
    @Published var showPre = false
    @Published var showPost = false
    @Published var showHistory = false
    @Published var sessions: [SessionRecord] = []
    @Published var trackRatings: Bool = (UserDefaults.standard.object(forKey: "trackRatings") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(trackRatings, forKey: "trackRatings") }
    }
    /// 当前输出确定是扬声器（双耳节拍无效）
    @Published var speakerOutput = false
    private var preRating: Int?
    private var pendingRecord: SessionRecord?
    private var tickCount = 0

    let engine = ToneEngine()
    let lightModel = LightModel()
    let fullscreen = FullscreenLight()
    private var timer: Timer?
    private var lastTick = Date()
    private var applying = false
    private var activity: NSObjectProtocol?

    init() {
        if let d = UserDefaults.standard.data(forKey: "userPresets"),
           let p = try? JSONDecoder().decode([Preset].self, from: d) { userPresets = p }
        if let d = UserDefaults.standard.data(forKey: "sessions"),
           let r = try? JSONDecoder().decode([SessionRecord].self, from: d) { sessions = r }
        lightModel.clock = { [engine] in engine.clock() }
        if let u = musicDir?.appendingPathComponent("tracks.json"), let d = try? Data(contentsOf: u),
           let t = try? JSONDecoder().decode([MusicTrack].self, from: d) { tracks = t }
        if let d = UserDefaults.standard.data(forKey: "importedTracks"),
           let t = try? JSONDecoder().decode([MusicTrack].self, from: d) {
            tracks += t.filter { t in
                if let f = t.file { return FileManager.default.fileExists(atPath: userMusicDir.appendingPathComponent(f).path) }
                if let d = t.dir { return FileManager.default.fileExists(atPath: userSongsDir.appendingPathComponent(d).appendingPathComponent("render").path) }
                return false
            }
        }
        if musicPinned, let d = UserDefaults.standard.data(forKey: "pinnedMusic"),
           let m = try? JSONDecoder().decode(MusicSettings.self, from: d) { applying = true; music = m; applying = false }
        speakerOutput = AudioRoute.isSpeaker()
        apply(Library.presets[0])
        // 窗口移到另一块屏幕时刷新“显示器刷新率”读数
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeScreenNotification, object: nil, queue: .main) { [weak self] _ in
            self?.objectWillChange.send()
        }
        if !safetyAccepted { showSafety = true }
        // 自测：--import-package <路径> 装载一个包，打印装进来的会话后退出（不留下预设）
        if let i = CommandLine.arguments.firstIndex(of: "--import-package"), i + 1 < CommandLine.arguments.count {
            let keep = userPresets, pinned = musicPinned
            let had = Set(tracks.map { $0.id })        // 自测前就在的曲子（用户自己装载的）不能删
            let install = CommandLine.arguments.contains("--keep")      // --keep：真的装进去，不清理
            importSession(from: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            while busyMessage != nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            for p in userPresets where !keep.contains(p) {
                print("  \(p.name) · \(p.tag) · \(Int(p.minutes)) 分 · 音乐 \(p.music.map { $0.on ? $0.track : "关" } ?? "无")")
                for s in p.steps ?? [] { print("     ▸ \(s.name) · \(Int(s.minutes)) 分 · \(s.music.map { $0.on ? ($0.playlist ?? [$0.track]).joined(separator: " → ") : "关" } ?? "无")") }
                for t in tracks where t.dir != nil { print("     ♪ 随包曲谱 \(t.name)：\(t.stems.count) 轨 × \(t.sections?.count ?? 0) 段，每段 \(String(format: "%.1f", Double(t.frames) / 48000)) 秒，角色 \(t.roles ?? [])")
                    let b = MusicBank.load(dir: userSongsDir.appendingPathComponent(t.dir!), track: t)
                    print("       载入 \(b != nil ? "成功" : "失败")") }
                for (k, st) in (p.steps ?? []).enumerated() {      // 逐个阶段切过去，等曲子载入，核对声音线程拿到的确实是这一阶段的曲子
                    goStep(k)
                    let until = Date().addingTimeInterval(3)
                    while engine.bankID != music.track && Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
                    let g = currentTrack.map { arrangement($0).0 } ?? []
                    let on = zip(MusicArranger.names, g).filter { $0.1 > 0 }.map { $0.0 }.joined(separator: " ")
                    print("     切到阶段 \(k + 1)「\(st.name)」→ 应播 \(music.track) · 声音线程里是 \(engine.bankID ?? "无") · 能量 \(music.intensity) 下出声的角色：\(on)")
                }
                if p.steps != nil {       // 走一遍歌单：跳到最后一段，核对参数确实换了
                    goStep((p.steps!.count) - 1)
                    print("     跳到最后一段 → 曲 \(music.track) · 节拍 \(sound.beat) Hz · 光模式 \(light.mode) · 已过 \(Int(totalElapsed / 60)) / 共 \(Int(totalSeconds / 60)) 分")
                }
            }
            print("当前：\(currentPreset?.name ?? "?") · 提示：\(alertMessage ?? "无")")
            if install { persist(); exit(0) }
            for t in tracks where t.dir != nil && !had.contains(t.id) { removeTrack(t) }
            userPresets = keep; persist(); musicPinned = pinned
            exit(0)
        }
        // 自测：--package-selftest <路径> 导出当前会话再装载回来，打印结果后退出（不留下预设）
        if let i = CommandLine.arguments.firstIndex(of: "--package-selftest"), i + 1 < CommandLine.arguments.count {
            let u = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            let pinned = musicPinned, kept = userPresets
            var mine: MusicTrack?
            if i + 2 < CommandLine.arguments.count {        // 带上一首“自己的曲子”
                mine = importTrack(from: URL(fileURLWithPath: CommandLine.arguments[i + 2]))
                if let mine { music.track = mine.id; music.on = true }
            }
            let before = (sound, light, music, minutes)
            let ok = exportSession(to: u)
            if let mine { removeTrack(mine); music = before.2 }   // 模拟另一台没有这首曲子的机器
            let n = userPresets.count
            sound.carrier = 333; light.mode = 2; music.on = false; minutes = 1
            importSession(from: u)
            while busyMessage != nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            let same = sound == before.0 && light == before.1 && music == before.2 && minutes == before.3
            print("导出 \(ok) · 预设 \(n)→\(userPresets.count) · 装载后与导出前一致 \(same) · 提示 \(alertMessage ?? "无")")
            if let mine { print("曲子随包带回：\(tracks.contains { $0.id == mine.id })"); removeTrack(mine) }
            musicPinned = pinned
            userPresets = kept; persist()
            exit(0)
        }
    }

    private var musicDir: URL? { Bundle.main.resourceURL?.appendingPathComponent("Music") }
    private var loadedTrack: String?
    var currentTrack: MusicTrack? { tracks.first { $0.id == music.track } }
    var musicActive: Bool { music.on && currentTrack != nil }

    /// 送给合成器的载波：开着音乐且允许定调时，取曲子主音的某个八度（最接近设定的载波）
    var effectiveCarrier: Double {
        guard musicActive, music.tuneCarrier, let t = currentTrack, t.rootHz > 0, sound.carrier < 1000 else { return sound.carrier }
        return t.rootHz * pow(2, (log2(sound.carrier / t.rootHz)).rounded())
    }

    private func musicChanged(old: MusicSettings) {
        // 只有换到“程序歌单之外的曲子”才算自己固定了音乐；调音量、能量或在歌单里换歌都不算
        let outside = music.track != old.track && !(old.playlist ?? []).contains(music.track)
        if !applying && activeSession == nil && (outside || musicPinned) {
            if !musicPinned { musicPinned = true }
            if let d = try? JSONEncoder().encode(music) { UserDefaults.standard.set(d, forKey: "pinnedMusic") }
        }
        loadMusicIfNeeded()
        push()
    }

    private func loadMusicIfNeeded() {
        guard music.on, let t = currentTrack else { return }
        let dir = musicDir ?? URL(fileURLWithPath: "/")
        guard loadedTrack != t.id else { return }
        loadedTrack = t.id
        let url = dir.appendingPathComponent(t.id)
        let userDir = userMusicDir, songsDir = userSongsDir
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let bank: MusicBank?
            if let f = t.file { bank = MusicBank.loadFile(url: userDir.appendingPathComponent(f), id: t.id) }
            else if let d = t.dir { bank = MusicBank.load(dir: songsDir.appendingPathComponent(d), track: t) }
            else { bank = MusicBank.load(dir: url, track: t) }
            DispatchQueue.main.async {
                guard let self, self.loadedTrack == t.id else { return }
                self.engine.setBank(bank)
            }
        }
    }

    var allPresets: [Preset] { Library.presets + userPresets }
    var currentPreset: Preset? { allPresets.first { $0.id == currentPresetID } }

    /// 当前实际节拍频率（考虑渐变下行）
    var effectiveBeat: Double {
        guard sound.rampOn, sound.rampMinutes > 0 else { return sound.beat }
        let t = min(1, elapsed / (sound.rampMinutes * 60))
        return sound.rampStartBeat * pow(sound.beat / sound.rampStartBeat, t)
    }

    var lightFreq: Double {
        switch light.sync {
        case 1: return effectiveBeat
        case 2: return sound.lfoRate
        default: return light.freq
        }
    }

    var carrierAdvice: CarrierGuide.Advice {
        CarrierGuide.advice(beat: sound.binauralOn ? sound.beat : nil, lfo: sound.lfoOn ? sound.lfoRate : nil)
    }

    private var fade: Double {
        guard minutes > 0 else { return 1 }
        return max(0, min(1, (minutes * 60 - elapsed) / 12))
    }

    private func changed() {
        if !applying { currentPresetID = nil }
        push()
    }

    func push() {
        var p = RenderParams()
        p.carrier = Float(effectiveCarrier)
        if musicActive, let t = currentTrack {
            var (g, name) = arrangement(t)
            if let roles = t.roles {            // 曲谱自带的音轨：按角色对应到编排的八个位置
                let c = g
                for j in 0..<8 { g[j] = j < roles.count ? c[MusicArranger.roleIndex(roles[j])] : 0 }
            }
            p.stem = (g[0], g[1], g[2], g[3], g[4], g[5], g[6], g[7])
            p.musicLevel = Float(music.level)
            p.musicAM = Float(music.amDepth)
            let s = isPlaying ? name : ""
            if s != section { section = s }
        } else if !section.isEmpty { section = "" }
        p.beat = sound.binauralOn ? Float(effectiveBeat) : 0
        let h = sound.harmonics.map { Float($0) } + [Float](repeating: 0, count: 7)
        p.h = (h[0], h[1], h[2], h[3], h[4], h[5], h[6])
        p.shimmer = Float(sound.shimmer)
        p.lfoDepth = sound.lfoOn ? Float(sound.lfoDepth) : 0
        p.lfoRate = Float(sound.lfoRate)
        p.lfoShape = Int32(sound.lfoShape)
        p.noiseType = Int32(sound.noiseType)
        p.noiseLevel = Float(sound.noiseLevel)
        p.toneLevel = Float(sound.toneLevel * (musicActive ? 0.15 : 1))   // 有音乐时纯音层退到背景
        p.mode = Int32(sound.playMode)
        p.chord = Float(sound.chordLevel)
        p.pluckInterval = Float(sound.pluckIntervalSec)
        p.pluckDecay = Float(sound.pluckDecaySec)
        p.pluckSet = Int32(sound.pluckSet)
        p.beatMode = Int32(sound.beatMode)
        p.breath = light.breathTiming
        p.breathCue = (light.mode == 1 && light.breathAudio) ? 0.85 : 0
        p.sweepHz = Float(light.sweepHz)
        p.bilateral = (light.mode == 3 && light.bilateralAudio) ? 0.9 : 0
        p.master = Float(master * master)
        p.gate = isPlaying ? Float(fade) : 0
        engine.set(p)

        let m = lightModel
        m.active = isPlaying && light.on && safetyAccepted
        m.mode = light.mode
        m.freq = lightFreq
        m.depth = light.depth
        m.brightness = light.brightness * (isPlaying ? fade : 1)
        m.duty = light.duty
        m.shape = light.shape
        m.bpm = light.breathsPerMin
        m.sweepHz = light.sweepHz
        m.softStart = isPlaying ? min(1, elapsed / 20) : 1
        m.sync = light.sync
        m.breath = light.breathTiming
        m.fractalD = light.fractalD
        m.r = light.r; m.g = light.g; m.b = light.b
    }

    func apply(_ p: Preset) {
        if let st = p.steps, !st.isEmpty {
            activeSession = p
            goStep(0)
            return
        }
        activeSession = nil
        applying = true
        sound = p.sound
        var l = p.light
        if !safetyAccepted { l.on = false }
        light = l
        minutes = p.minutes
        if !(p.builtIn && musicPinned) { music = p.music ?? MusicSettings(on: false) }
        applying = false
        currentPresetID = p.id
        if isPlaying { elapsed = 0 }
        push()
    }

    /// 跳到歌单的第 i 段
    func goStep(_ i: Int) {
        guard let ses = activeSession, let st = ses.steps, st.indices.contains(i) else { return }
        stepIndex = i
        doneSeconds = st[..<i].reduce(0) { $0 + $1.minutes } * 60
        let s = st[i]
        applying = true
        sound = s.sound
        var l = s.light
        if !safetyAccepted { l.on = false }
        light = l
        minutes = s.minutes
        var m = s.music ?? MusicSettings(on: false)
        if let first = m.playlist?.first { m.track = first }
        music = m
        applying = false
        currentPresetID = ses.id
        elapsed = 0
        push()
    }

    func toggle() { isPlaying ? stop() : requestPlay() }

    // MARK: 音乐

    /// 当前这一刻的编排：各分轨开关 + 段落名
    func arrangement(_ t: MusicTrack) -> ([Float], String) {
        guard t.file == nil else { return ([Float](repeating: 1, count: 8), "") }
        let blockSec = Double(t.frames) / 96000
        var remaining = minutes > 0 ? minutes * 60 - elapsed : .infinity
        if let slot = songSlot { remaining = min(remaining, slot.end - elapsed) }     // 歌单里每首歌收尾后再换下一首
        return MusicArranger.stems(block: isPlaying ? engine.clock().musicBlock : 0, remaining: remaining,
                                   blockSec: blockSec, intensity: music.intensity, thresholds: t.thresholds, calm: t.calm == true)
    }

    /// 这一阶段的歌单里现在该播第几首，以及它在本阶段内的结束时刻
    var songSlot: (index: Int, end: Double)? {
        guard let list = music.playlist, list.count > 1, minutes > 0 else { return nil }
        let each = minutes * 60 / Double(list.count)
        let i = min(list.count - 1, Int(elapsed / each))
        return (i, Double(i + 1) * each)
    }

    /// 歌单推进：到点换下一首
    private func advancePlaylist() {
        guard let slot = songSlot, let list = music.playlist, music.on else { return }
        let want = list[slot.index]
        if music.track != want, tracks.contains(where: { $0.id == want }) {
            applying = true; music.track = want; applying = false
        }
    }

    /// 整个 healing 里不重复的曲子数
    var sessionSongCount: Int { Set(sessionSteps.flatMap { $0.music?.playlist ?? [] }).count }

    func playSong(_ id: String, stage: Int? = nil) {
        if let k = stage, k != stepIndex { goStep(k) }
        applying = true
        music.track = id; music.on = true
        if let list = music.playlist, let i = list.firstIndex(of: id), minutes > 0, isPlaying {
            elapsed = Double(i) * minutes * 60 / Double(list.count)      // 跳到歌单里这首歌的位置
        }
        applying = false
        push()
    }

    /// 当前目标推荐的曲子
    var recommendedTrack: String? { currentPreset?.music.flatMap { $0.on ? $0.track : nil } }

    func followRecommended() {
        musicPinned = false
        applying = true
        music = currentPreset?.music ?? MusicSettings(on: false)
        applying = false
        push()
    }

    var userMusicDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("SoundLightHealing/Music")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func persistImported() {
        if let d = try? JSONEncoder().encode(tracks.filter { $0.file != nil || $0.dir != nil }) { UserDefaults.standard.set(d, forKey: "importedTracks") }
    }

    func importTrackPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        panel.message = L("选择要加入的曲子（wav / m4a / mp3 / aiff / flac）")
        guard panel.runModal() == .OK else { return }
        var last: MusicTrack?
        for u in panel.urls { last = importTrack(from: u) ?? last }
        if let last { music.track = last.id; music.on = true }
    }

    @discardableResult
    func importTrack(from url: URL, id: String? = nil, name: String? = nil) -> MusicTrack? {
        guard (try? AVAudioFile(forReading: url)) != nil else { alertMessage = L("读不了这个音频文件：\(url.lastPathComponent)"); return nil }
        let id = id ?? "user-" + UUID().uuidString.prefix(8).lowercased()
        let file = id + "." + (url.pathExtension.isEmpty ? "m4a" : url.pathExtension)
        let dst = userMusicDir.appendingPathComponent(file)
        try? FileManager.default.removeItem(at: dst)
        do { try FileManager.default.copyItem(at: url, to: dst) } catch { alertMessage = L("复制失败：\(error.localizedDescription)"); return nil }
        let t = MusicTrack(id: id, name: name ?? url.deletingPathExtension().lastPathComponent, style: L("我的曲子"), bpm: 0, key: "", scale: "",
                           rootHz: 0, bars: 0, frames: 0, stems: [], file: file)
        tracks.removeAll { $0.id == id }
        tracks.append(t)
        if loadedTrack == id { loadedTrack = nil }
        persistImported()
        return t
    }

    func removeTrack(_ t: MusicTrack) {
        guard t.file != nil || t.dir != nil else { return }
        if music.track == t.id { music.on = false }
        tracks.removeAll { $0.id == t.id }
        if let f = t.file { try? FileManager.default.removeItem(at: userMusicDir.appendingPathComponent(f)) }
        if let d = t.dir { try? FileManager.default.removeItem(at: userSongsDir.appendingPathComponent(d)) }
        if loadedTrack == t.id { loadedTrack = nil }
        persistImported()
    }

    // MARK: 曲谱（内置合成器引擎）

    var userSongsDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("SoundLightHealing/Songs")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 内置的合成器引擎（a-music 的 agb）
    var synthEngine: URL? {
        guard let u = Bundle.main.resourceURL?.appendingPathComponent("agb"), FileManager.default.isExecutableFile(atPath: u.path) else { return nil }
        return u
    }

    private func runCapture(_ tool: URL, _ args: [String]) -> (Int32, Data) {
        let p = Process(), pipe = Pipe()
        p.executableURL = tool; p.arguments = args
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, Data()) }
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, d)
    }

    /// 把 healing 文件里的一首曲谱渲染出来：复制曲谱 → 引擎逐段渲染成分轨。不改动应用状态，可以在后台线程跑。
    func renderSong(_ m: SongManifest, from src: URL, notes: inout [String]) -> MusicTrack? {
        guard let agb = synthEngine else { notes.append(L("应用里没有合成器引擎，曲谱「\(m.name)」没法渲染。")); return nil }
        let fm = FileManager.default
        let safe = m.id.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
        guard !safe.isEmpty, !m.sections.isEmpty, fm.fileExists(atPath: src.path) else { notes.append(L("曲谱「\(m.name)」不完整。")); return nil }
        let dir = userSongsDir.appendingPathComponent(safe)
        try? fm.removeItem(at: dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        guard (try? fm.copyItem(at: src, to: dir.appendingPathComponent("src"))) != nil else { notes.append(L("曲谱「\(m.name)」复制失败。")); return nil }
        if let d = try? JSONEncoder().encode(m) { try? d.write(to: dir.appendingPathComponent("manifest.json")) }
        var ids: [String] = [], roles: [String] = [], pans: [Double?] = [], frames = Int.max
        var skipped = Set<String>()
        for sec in m.sections {
            let s = dir.appendingPathComponent("src").appendingPathComponent((sec as NSString).lastPathComponent)
            let out = dir.appendingPathComponent("render").appendingPathComponent((sec as NSString).lastPathComponent)
            var (code, data) = runCapture(agb, ["song", "render", s.path, "--out-dir", out.path, "--stems", "--loop"])
            if code != 0 { (code, data) = runCapture(agb, ["song", "render", s.path, "--out-dir", out.path, "--stems", "--tail-ms", "0"]) }
            guard code == 0, let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                notes.append(L("曲谱「\(m.name)」的「\(sec)」段渲染失败。")); try? fm.removeItem(at: dir); return nil
            }
            for k in (info["skipped"] as? [[String: Any]]) ?? [] {
                guard let msg = k["message"] as? String, (k["code"] as? String) != "PAN" else { continue }   // 声像由应用自己摆
                skipped.insert(msg.replacingOccurrences(of: #"^\d+ "#, with: "", options: .regularExpression))
            }
            if ids.isEmpty, let d = try? Data(contentsOf: s.appendingPathComponent("song.json")),
               let song = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let ts = song["tracks"] as? [[String: Any]] {
                for t in ts.prefix(8) {
                    guard let id = t["id"] as? String else { continue }
                    ids.append(id); roles.append((t["role"] as? String) ?? id); pans.append(t["pan"] as? Double)
                }
            }
            for id in ids {
                guard let f = try? AVAudioFile(forReading: out.appendingPathComponent("stems/\(id).wav")) else {
                    notes.append(L("曲谱「\(m.name)」的「\(sec)」段缺少音轨 \(id)。")); try? fm.removeItem(at: dir); return nil
                }
                frames = min(frames, Int(f.length))
            }
        }
        guard !ids.isEmpty, frames > 0, frames < Int.max else { notes.append(L("曲谱「\(m.name)」里没有音轨。")); return nil }
        if !skipped.isEmpty { notes.append(L("「\(m.name)」里有引擎没渲染的内容：") + skipped.sorted().prefix(4).joined(separator: "；")) }
        let t = MusicTrack(id: m.id, name: m.name, style: m.style.isEmpty ? L("随包曲谱") : m.style, bpm: m.bpm, key: m.key, scale: m.scale, rootHz: m.rootHz,
                           bars: 0, frames: frames, stems: ids, sections: m.sections, dir: safe, roles: roles, pans: pans, levelDb: m.gainDb,
                           thresholds: m.thresholds.map { th in
                               ["kick", "hats", "clap", "bass", "chords", "pad", "lead", "tex"].enumerated().map { th[$0.element] ?? MusicArranger.threshold[$0.offset] }
                           }, calm: m.calm)
        return t
    }

    private func register(_ t: MusicTrack) {
        tracks.removeAll { $0.id == t.id }
        tracks.append(t)
        if loadedTrack == t.id { loadedTrack = nil }
        persistImported()
    }

    /// 把用到的随包曲谱（原始曲谱，不是渲染结果）放进要导出的包
    private func packSongs(_ ts: [MusicTrack], into tmp: URL) -> [SongManifest] {
        let fm = FileManager.default
        var out: [SongManifest] = []
        for t in ts { guard let d = t.dir else { continue }
            let dir = userSongsDir.appendingPathComponent(d)
            guard let md = try? Data(contentsOf: dir.appendingPathComponent("manifest.json")),
                  let m = try? JSONDecoder().decode(SongManifest.self, from: md) else { continue }
            try? fm.createDirectory(at: tmp.appendingPathComponent("songs"), withIntermediateDirectories: true)
            if (try? fm.copyItem(at: dir.appendingPathComponent("src"), to: tmp.appendingPathComponent("songs").appendingPathComponent(d))) != nil { out.append(m) }
        }
        return out
    }

    // MARK: 会话包（.healing）

    private func run(_ tool: String, _ args: [String], cwd: URL? = nil) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = args; p.currentDirectoryURL = cwd
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    private func scratch() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("healing-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func exportSessionPanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (currentPreset?.name ?? L("我的会话")) + ".healing"
        panel.message = L("把当前的频率、光和音乐打成一个会话包")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !exportSession(to: url) { alertMessage = L("导出失败。") }
    }

    func exportSession(to url: URL) -> Bool {
        let fm = FileManager.default
        let tmp = scratch()
        defer { try? fm.removeItem(at: tmp) }
        let name = currentPreset?.name ?? url.deletingPathExtension().lastPathComponent
        let tag = sound.binauralOn ? String(format: "%.1f Hz", sound.beat) : String(format: "%.0f Hz", sound.carrier)
        let preset = Preset(id: "pkg-" + UUID().uuidString.prefix(8).lowercased(), name: name, tag: tag,
                            note: currentPreset?.note ?? L("从会话包装载。"), sound: sound, light: light, minutes: minutes, builtIn: false, music: music)
        var pkg = SessionPackage(preset: preset)
        if let ses = activeSession {             // 歌单：整张带走，连同每一段用到的自己导入的曲子
            pkg.preset = ses
            let used = Set(sessionSteps.flatMap { s in s.music.map { $0.on ? [$0.track] + ($0.playlist ?? []) : [] } ?? [] })
            let ts = tracks.filter { used.contains($0.id) }
            pkg.tracks = ts.filter { $0.dir == nil }
            pkg.songs = packSongs(ts, into: tmp)
            for t in ts { if let f = t.file {
                let m = tmp.appendingPathComponent("music")
                try? fm.createDirectory(at: m, withIntermediateDirectories: true)
                try? fm.copyItem(at: userMusicDir.appendingPathComponent(f), to: m.appendingPathComponent(f))
            } }
        } else if music.on, let t = currentTrack, t.dir != nil {
            pkg.songs = packSongs(tracks.filter { $0.id == t.id || (music.playlist ?? []).contains($0.id) }, into: tmp)
        } else if music.on, let t = currentTrack {
            pkg.track = t
            if let f = t.file {                 // 自己导入的曲子随包带走；自带曲目只记名字
                let m = tmp.appendingPathComponent("music")
                try? fm.createDirectory(at: m, withIntermediateDirectories: true)
                guard (try? fm.copyItem(at: userMusicDir.appendingPathComponent(f), to: m.appendingPathComponent(f))) != nil else { return false }
            }
        }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let d = try? enc.encode(pkg), (try? d.write(to: tmp.appendingPathComponent("session.json"))) != nil else { return false }
        try? fm.removeItem(at: url)
        return run("/usr/bin/zip", ["-r", "-q", "-X", url.path, "."], cwd: tmp)
    }

    func importSessionPanel() {
        let panel = NSOpenPanel()
        panel.allowsOtherFileTypes = true
        panel.message = L("选择会话包（.healing 或 .zip）")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importSession(from: url)
    }

    func importSession(from url: URL) {
        guard busyMessage == nil else { return }
        busyMessage = L("正在装载「\(url.deletingPathExtension().lastPathComponent)」…")
        let tmp = scratch()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let fm = FileManager.default
            func fail(_ m: String) { DispatchQueue.main.async { self.busyMessage = nil; self.alertMessage = m; try? fm.removeItem(at: tmp) } }
            guard run("/usr/bin/unzip", ["-q", "-o", url.path, "-d", tmp.path]) else { return fail(L("这不是一个能解开的会话包。")) }
            var root = tmp
            if !fm.fileExists(atPath: root.appendingPathComponent("session.json").path),      // 包里多套了一层文件夹
               let sub = (try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil))?
                   .first(where: { fm.fileExists(atPath: $0.appendingPathComponent("session.json").path) }) { root = sub }
            guard let d = try? Data(contentsOf: root.appendingPathComponent("session.json")),
                  let pkg = try? JSONDecoder().decode(SessionPackage.self, from: d), pkg.format == "healing-session" else {
                return fail(L("包里没有可用的 session.json。"))
            }
            // 曲谱：用内置引擎渲染（每首几秒）
            var notes: [String] = [], rendered: [MusicTrack] = []
            let songs = pkg.songs ?? []
            for (k, m) in songs.enumerated() {
                DispatchQueue.main.async { self.busyMessage = L("正在用内置引擎渲染曲谱 \(k + 1) / \(songs.count)：\(m.name)") }
                if let t = renderSong(m, from: root.appendingPathComponent("songs").appendingPathComponent((m.id as NSString).lastPathComponent), notes: &notes) { rendered.append(t) }
            }
            DispatchQueue.main.async {
                self.finishImport(pkg, root: root, url: url, rendered: rendered, notes: notes)
                self.busyMessage = nil
                try? fm.removeItem(at: tmp)
            }
        }
    }

    private func finishImport(_ pkg: SessionPackage, root: URL, url: URL, rendered: [MusicTrack], notes: [String]) {
        let fm = FileManager.default
        rendered.forEach(register)
        // 曲子：包里带了音频文件的都装进来
        var missing: [String] = []
        for t in (pkg.tracks ?? []) + (pkg.track.map { [$0] } ?? []) {
            guard let f = t.file else { continue }
            let src = root.appendingPathComponent("music").appendingPathComponent((f as NSString).lastPathComponent)
            if !fm.fileExists(atPath: src.path) || importTrack(from: src, id: t.id, name: t.name) == nil { missing.append(t.name) }
        }
        // 会话：一个或多个
        var presets = (pkg.sessions ?? []) + (pkg.preset.map { [$0] } ?? [])
        guard !presets.isEmpty else { alertMessage = L("包里没有会话。"); return }
        func check(_ m: inout MusicSettings?) {
            guard var x = m, x.on else { return }
            if let list = x.playlist {
                for id in list where !tracks.contains(where: { $0.id == id }) && !missing.contains(id) { missing.append(id) }
                x.playlist = list.filter { id in tracks.contains { $0.id == id } }
                if let first = x.playlist?.first { x.track = first } else { x.playlist = nil }
            }
            if !tracks.contains(where: { $0.id == x.track }) {
                if !missing.contains(x.track) { missing.append(x.track) }
                x.on = false
            }
            m = x
        }
        for k in presets.indices {
            presets[k].builtIn = false
            check(&presets[k].music)
            for j in (presets[k].steps ?? []).indices { check(&presets[k].steps![j].music) }
            userPresets.removeAll { $0.id == presets[k].id }
            userPresets.append(presets[k])
        }
        persist()
        apply(presets[0])
        var msg = presets.count > 1 ? L("已装载「\(pkg.name ?? url.deletingPathExtension().lastPathComponent)」：\(presets.count) 个会话，在目标列表的末尾。") : nil
        if !missing.isEmpty { msg = (msg.map { $0 + "\n" } ?? "") + L("缺少曲子：\(missing.joined(separator: "、"))，相关部分已关闭音乐。") }
        if !notes.isEmpty { msg = (msg.map { $0 + "\n" } ?? "") + notes.joined(separator: "\n") }
        alertMessage = msg
    }

    /// 把“我的预设”全部打成一个包（连同用到的自己导入的曲子）
    func exportAllPanel() {
        guard !userPresets.isEmpty else { alertMessage = L("还没有自己的预设。先在研究面板里「存为预设」，或装载一个会话包。"); return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = L("我的会话集.healing")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let fm = FileManager.default
        let tmp = scratch()
        defer { try? fm.removeItem(at: tmp) }
        let used = Set(userPresets.compactMap { $0.music.flatMap { $0.on ? $0.track : nil } })
        let ts = tracks.filter { used.contains($0.id) }
        let m = tmp.appendingPathComponent("music")
        for t in ts { if let f = t.file {
            try? fm.createDirectory(at: m, withIntermediateDirectories: true)
            try? fm.copyItem(at: userMusicDir.appendingPathComponent(f), to: m.appendingPathComponent(f))
        } }
        let pkg = SessionPackage(name: url.deletingPathExtension().lastPathComponent, sessions: userPresets, tracks: ts)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? fm.removeItem(at: url)
        guard let d = try? enc.encode(pkg), (try? d.write(to: tmp.appendingPathComponent("session.json"))) != nil,
              run("/usr/bin/zip", ["-r", "-q", "-X", url.path, "."], cwd: tmp) else { alertMessage = L("导出失败。"); return }
    }

    /// 开始前先记录紧张程度（可关闭）
    func requestPlay() {
        if trackRatings { showPre = true } else { preRating = nil; play() }
    }

    func begin(pre: Int?) {
        showPre = false
        preRating = pre
        play()
    }

    func finish(post: Int?) {
        showPost = false
        guard var r = pendingRecord else { return }
        pendingRecord = nil
        r.post = post
        sessions.insert(r, at: 0)
        persistSessions()
    }

    func deleteSession(_ r: SessionRecord) {
        sessions.removeAll { $0.id == r.id }
        persistSessions()
    }

    private func persistSessions() {
        if let d = try? JSONEncoder().encode(sessions) { UserDefaults.standard.set(d, forKey: "sessions") }
    }

    func exportCSV() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = L("声光疗愈记录.csv")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let f = ISO8601DateFormatter()
        var out = L("\u{FEFF}时间,预设,时长(分钟),开始前紧张度,结束后紧张度,使用频闪\n")
        for r in sessions {
            out += "\(f.string(from: r.date)),\(r.preset),\(String(format: "%.1f", r.seconds / 60)),"
                + "\(r.pre.map(String.init) ?? ""),\(r.post.map(String.init) ?? ""),\(r.flicker ? "是" : "否")\n"
        }
        try? out.write(to: url, atomically: true, encoding: .utf8)
    }

    func play() {
        speakerOutput = AudioRoute.isSpeaker()
        if activeSession != nil { goStep(0) }      // 歌单从第一首开始
        elapsed = 0
        isPlaying = true
        engine.start()
        push()
        lastTick = Date()
        timer?.invalidate()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        activity = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated],
                                                         reason: L("声光疗愈进行中"))
    }

    func stop() {
        guard isPlaying else { return }
        if totalElapsed >= 60 {
            let rec = SessionRecord(preset: activeSession?.name ?? currentPreset?.name ?? L("自定义"), seconds: totalElapsed, pre: preRating, post: nil,
                                    flicker: light.on && safetyAccepted && light.mode == 0)
            if trackRatings { pendingRecord = rec; showPost = true }
            else { sessions.insert(rec, at: 0); persistSessions() }
        }
        isPlaying = false
        timer?.invalidate(); timer = nil
        push()
        fullscreen.close()
        if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, !self.isPlaying else { return }
            self.engine.pause()
        }
    }

    private func tick() {
        let now = Date()
        elapsed += now.timeIntervalSince(lastTick)
        lastTick = now
        tickCount += 1
        if tickCount % 8 == 0 {
            let sp = AudioRoute.isSpeaker()
            if sp != speakerOutput { speakerOutput = sp }
        }
        if minutes > 0 && elapsed >= minutes * 60 {
            if activeSession != nil, stepIndex + 1 < sessionSteps.count { goStep(stepIndex + 1) }   // 下一阶段
            else { stop() }
            return
        }
        advancePlaylist()
        push()
    }

    func setLightOn(_ on: Bool) {
        if on && !safetyAccepted { showSafety = true; return }
        light.on = on
    }

    func acceptSafety() {
        safetyAccepted = true
        UserDefaults.standard.set(true, forKey: "safetyAccepted")
        showSafety = false
        if let p = currentPreset { apply(p) } else { push() }
    }

    func enterFullscreen() {
        guard safetyAccepted else { showSafety = true; return }
        if !light.on { light.on = true }
        if !isPlaying { preRating = nil; play() }
        fullscreen.show(model: lightModel)
    }

    func saveUserPreset(name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        let tag = sound.binauralOn ? String(format: "%.1f Hz", sound.beat) : String(format: "%.0f Hz", sound.carrier)
        let p = Preset(id: UUID().uuidString, name: n, tag: tag, note: L("我的自定义预设。"),
                       sound: sound, light: light, minutes: minutes, builtIn: false, music: music)
        userPresets.append(p)
        persist()
        currentPresetID = p.id
    }

    func deleteUserPreset(_ p: Preset) {
        if isPlaying && (currentPresetID == p.id || activeSession?.id == p.id) { stop() }
        // 它带来的曲子：别的预设不再用到的，一起删掉
        func songs(_ q: Preset) -> Set<String> {
            var s = Set((q.steps ?? []).flatMap { ($0.music?.playlist ?? []) + [$0.music?.track ?? ""] })
            s.formUnion(q.music?.playlist ?? []); if let t = q.music?.track { s.insert(t) }
            return s
        }
        userPresets.removeAll { $0.id == p.id }
        let still = userPresets.reduce(into: Set<String>()) { $0.formUnion(songs($1)) }
        for t in tracks where t.dir != nil && songs(p).contains(t.id) && !still.contains(t.id) { removeTrack(t) }
        if activeSession?.id == p.id { activeSession = nil }
        if currentPresetID == p.id, let first = allPresets.first { apply(first) }
        persist()
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(userPresets) { UserDefaults.standard.set(d, forKey: "userPresets") }
    }
}
