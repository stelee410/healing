import Foundation
// 用法：make_anxiety <曲谱目录（anxiety_songs.py 的输出）> <输出目录>
let build = URL(fileURLWithPath: CommandLine.arguments[1])
let out = URL(fileURLWithPath: CommandLine.arguments[2])
let songs = try! JSONDecoder().decode([SongManifest].self, from: Data(contentsOf: build.appendingPathComponent("songs.json")))
try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let tracks = try! JSONDecoder().decode([MusicTrack].self, from: Data(contentsOf: URL(fileURLWithPath: "Music/tracks.json")   // 从项目根目录运行))
func base(_ id: String) -> Preset { Library.presets.first { $0.id == id }! }
func music(_ t: String, _ e: Double, _ am: Double, level: Double = 0.6) -> MusicSettings {
    MusicSettings(on: true, track: t, level: level, intensity: e, amDepth: am, tuneCarrier: true)
}
var set: [(String, Preset)] = []
func add(_ file: String, _ from: String, name: String, tag: String, minutes: Double, note: String, _ edit: (inout Preset) -> Void) {
    var p = base(from)
    p.id = "pkg-anx-" + file.prefix(2); p.name = String(file.prefix(2)) + " " + name.replacingOccurrences(of: "焦虑 · ", with: ""); p.tag = tag; p.minutes = minutes; p.note = note; p.builtIn = false
    edit(&p)
    set.append((file, p))
}

add("01 急性平复 · 叹息呼吸 5 分钟", "sigh", name: "焦虑 · 急性平复", tag: "叹息呼吸 · 5 分钟", minutes: 5,
    note: "心慌、紧绷的当下用。跟着光圈和声音：鼻吸一口，再补吸一小口，然后用嘴慢慢长呼。依据：Balban 2023 随机试验（111 人，每天 5 分钟）中三种呼吸练习都降低了焦虑，循环叹息对正向情绪的提升最大；但 2024 年一项加了非呼吸对照组的初步重复研究只看到生理指标变化、没看到情绪和焦虑变化，所以证据并不牢固。3 秒吸 / 6 秒呼是本软件设定的节奏。没有节拍。音乐：无鼓的慢速铺垫（我的选择）。") { p in
    p.music = music("ambient", 0.15, 0)
}
add("02 共振呼吸 · 10 分钟", "breath", name: "焦虑 · 共振呼吸", tag: "5.5 次/分 · 10 分钟", minutes: 10,
    note: "每天的基础练习。每分钟 5.5 次慢呼吸，吸 4 : 呼 6，光圈扩张时吸、收缩时呼。依据：这是整套里证据最好的一项——心率变异性生物反馈（以这种慢呼吸为核心）对压力和焦虑的 Meta 分析为大效应（Goessl 2017，24 项研究，g≈0.8）；之后更严格的综述（Lehrer 2020）给出的是小到中等效应，且与有效对照相比效应更小。本软件没有心率反馈，只提供呼吸节律；5.5 次/分是常用的平均值，个人的共振频率在 4.5–7 次/分之间。光色改为暖白（我的选择）。") { p in
    let w = base("sigh").light
    p.light.r = w.r; p.light.g = w.g; p.light.b = w.b
    p.music = music("ambient", 0.2, 0)
}
add("03 α 平静 · 15 分钟", "fractal", name: "焦虑 · α 平静", tag: "α 10 Hz · 分形", minutes: 15,
    note: "白天焦虑、静不下来时用，需要耳机。10 Hz α 双耳节拍 + 睁眼看缓慢漂移的分形图案。依据：双耳节拍的 Meta 分析（Garcia-Argibay 2019，22 项研究）总体效应中等（g≈0.45，这是认知、焦虑、疼痛合并的数字），研究间差异大；分形（D≈1.3–1.5）降低应激指标属实验室证据（Taylor 2006；Hagerhall 2008）。视觉特意不用频闪：闪光对正在焦虑的人可能是额外刺激（这是我的判断，没有引用研究）。音乐取慢而没有底鼓的编排（我的选择）；听音乐本身对焦虑的 Meta 分析为中等效应（g≈0.4）。") { p in
    p.music = music("ambient-house", 0.32, 0.2)
}
add("04 θ 沉静 · 20 分钟", "theta", name: "焦虑 · θ 沉静", tag: "α→θ 6 Hz · 20 分钟", minutes: 20,
    note: "想从反复的念头里退出来时用，躺或靠坐，需要耳机。节拍用 6 分钟从 10 Hz 平滑降到 6 Hz（θ）。依据：有综述报告 θ / δ 段双耳节拍降低自评焦虑和生理应激指标，但研究少、样本小，不算定论。光不用频闪，改为昏暗琥珀色的慢呼吸光（5.5 次/分），可以闭眼（我的选择）。音乐：dub techno 去掉底鼓和主奏的低能量编排（我的选择）。") { p in
    let s = base("sleep").light
    p.light = s; p.light.brightness = 0.4; p.light.depth = 0.7
    let a = base("alpha").light
    p.light.r = a.r; p.light.g = a.g; p.light.b = a.b
    p.music = music("dub-techno", 0.32, 0.25)
}
add("05 双侧安抚 · 8 分钟", "bilateral", name: "焦虑 · 双侧安抚", tag: "眼动 1 Hz · 8 分钟", minutes: 8,
    note: "被某个具体的担忧缠住时用，需要耳机。头不动，眼睛跟着光点左右移动，声音同步左右交替。依据：这是 EMDR 疗法里的双侧刺激成分；EMDR 的证据针对创伤后应激且由治疗师带领，Meta 分析显示眼动成分有中等附加效应（Lee & Cuijpers 2013）。单独拿出来用于日常焦虑没有直接的临床证据。如果过程中情绪变得更强烈，请停下；处理创伤记忆请找持证治疗师。") { p in
    p.music = music("ambient", 0.15, 0)
}
add("06 睡前放下 · 30 分钟", "sleep", name: "焦虑 · 睡前放下", tag: "θ→δ 2 Hz · 30 分钟", minutes: 30,
    note: "睡前焦虑、脑子停不下来时用，需要耳机，躺着。节拍 10 分钟内从 6 Hz 降到 2 Hz，昏暗的暖色慢呼吸光，很轻的粉噪。依据同 θ 沉静：θ / δ 段节拍对焦虑的证据有限。光很暗、偏红，避免睡前的蓝光和强刺激。音乐只留铺垫和质感，60 BPM（我的选择）。结束时声音自动淡出。") { p in
    p.music = music("ambient", 0.12, 0.15, level: 0.5)
}

let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
/// 一个阶段：沿用上面某个单项的频率与光，换上这一阶段自己的歌单（随包曲谱）
func stage(_ k: Int, _ name: String, _ tag: String, _ minutes: Double, _ list: [String], energy: Double, am: Double, level: Double = 0.6,
           _ edit: (inout Preset) -> Void = { _ in }) -> Preset {
    var p = set[k].1
    p.id = UUID().uuidString; p.name = name; p.tag = tag; p.minutes = minutes
    p.music = MusicSettings(on: true, track: list[0], level: level, intensity: energy, amDepth: am, tuneCarrier: true, playlist: list)
    edit(&p)
    return p
}
func session(_ id: String, _ name: String, _ tag: String, _ note: String, _ steps: [Preset]) -> Preset {
    var p = steps[0]
    p.id = id; p.name = name; p.tag = tag; p.note = note; p.steps = steps
    p.minutes = steps.reduce(0) { $0 + $1.minutes }
    return p
}
func write(_ file: String, _ preset: Preset) {
    let ids = Set((preset.steps ?? []).flatMap { $0.music?.playlist ?? [] })
    let pkg = SessionPackage(name: preset.name, preset: preset, songs: songs.filter { ids.contains($0.id) })
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try! fm.createDirectory(at: tmp.appendingPathComponent("songs"), withIntermediateDirectories: true)
    try! enc.encode(pkg).write(to: tmp.appendingPathComponent("session.json"))
    for id in ids { try! fm.copyItem(at: build.appendingPathComponent("songs/\(id)"), to: tmp.appendingPathComponent("songs/\(id)")) }
    let dst = out.appendingPathComponent(file)
    try? fm.removeItem(at: dst)
    let z = Process(); z.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    z.arguments = ["-r", "-q", "-X", dst.path, "."]; z.currentDirectoryURL = tmp
    try! z.run(); z.waitUntilExit()
    let back = try! JSONDecoder().decode(SessionPackage.self, from: Data(contentsOf: tmp.appendingPathComponent("session.json")))
    print(file, "| 读回一致", back.preset == pkg.preset, "| 曲谱", pkg.songs!.map { $0.name }.joined(separator: " "))
    try? fm.removeItem(at: tmp)
}

let day = session("pkg-anx-day", "焦虑缓解 · 日间", "4 个频率阶段 · 9 首 · 35 分钟",
    "一个完整的 healing：四个频率阶段依次进行，每个阶段有自己的歌单，曲子都随文件带来、由内置合成器渲染。① 叹息呼吸（无节拍）5 分钟 → ② 共振呼吸 5.5 次/分 8 分钟 → ③ α 10 Hz + 分形 10 分钟 → ④ α→θ 6 Hz 12 分钟。后两个阶段需要耳机。全程不用频闪。先呼吸、后节拍的顺序是我自己的编排，没有研究比较过顺序；各阶段的依据见各自说明，其中共振呼吸证据最好。这是自助放松工具，不能替代焦虑障碍的诊疗。", [
    stage(0, "叹息呼吸", "无节拍 · 吸-再吸-长呼", 5, ["anx-xi", "anx-di"], energy: 0.2, am: 0),
    stage(1, "共振呼吸", "5.5 次/分", 8, ["anx-an", "anx-gui"], energy: 0.3, am: 0),
    stage(2, "α 平静", "α 10 Hz", 10, ["anx-huan", "anx-cheng"], energy: 0.45, am: 0.2),
    stage(3, "θ 沉静", "α→θ 6 Hz", 12, ["anx-chen", "anx-yehang", "anx-mianchao"], energy: 0.4, am: 0.25),
])
let night = session("pkg-anx-night", "焦虑缓解 · 睡前", "3 个频率阶段 · 7 首 · 30 分钟",
    "睡前用的完整 healing，躺着，后两个阶段需要耳机：① 共振呼吸 8 分钟 → ② α→θ 6 Hz 10 分钟 → ③ θ→δ 2 Hz 12 分钟。光全程是昏暗的暖色慢呼吸光，可以闭眼；曲子随文件带来，没有鼓。θ / δ 段节拍对焦虑的证据有限；顺序是我自己的编排。结束时声音自动淡出。", [
    stage(1, "共振呼吸", "5.5 次/分", 8, ["anx-gui", "anx-an"], energy: 0.2, am: 0) { p in p.light = set[5].1.light; p.light.breathAudio = true },
    stage(3, "θ 沉静", "α→θ 6 Hz", 10, ["anx-chen", "anx-yehang"], energy: 0.25, am: 0.2, level: 0.55) { p in p.sound.rampMinutes = 5; p.light = set[5].1.light },
    stage(5, "δ 放下", "θ→δ 2 Hz", 12, ["anx-xi", "anx-mianchao", "anx-di"], energy: 0.12, am: 0.15, level: 0.5) { p in p.sound.rampMinutes = 8 },
])
write("焦虑缓解 · 日间 35 分钟.healing", day)
write("焦虑缓解 · 睡前 30 分钟.healing", night)

// ---- 为未来担心、害怕找不到工作的时候 ----
let future = session("pkg-future", "为明天担心的时候", "5 个阶段 · 10 首 · 31 分钟",
    "给“害怕未来、怕找不到工作、很迷茫”的时刻。它不解决工作的事，它做的是把身体从警报状态里带出来，让那个可怕的画面不再那么逼人，最后把你带回到此刻。五个阶段：落地 → 稳住 → 看着那个画面 → 松开 → 回来。第 3、4、5 阶段需要耳机。全程不用频闪。阶段的顺序和每段的话是我自己的编排；各段依据见每段说明。如果这种恐惧持续几周、影响睡眠和吃饭，请找一位心理咨询师或医生聊聊，这个文件代替不了他们。", [
    stage(0, "落地", "叹息呼吸 · 无节拍", 4, ["anx-xi", "anx-di"], energy: 0.2, am: 0) { p in
        p.note = "先什么都不用想。鼻子吸一口，再补一小口把肺充满，然后用嘴慢慢、长长地呼出去。跟着光圈做就行。恐惧让呼吸变浅变快，长呼气是身体自己的刹车。（依据：Balban 2023 随机试验里循环叹息降低了焦虑；一项初步重复研究没有重现情绪上的效果，所以证据不算牢。）" },
    stage(1, "稳住", "共振呼吸 · 5.5 次/分", 8, ["anx-an", "anx-gui"], energy: 0.3, am: 0) { p in
        p.note = "光圈变大时吸气（约 4 秒），变小时呼气（约 6 秒）。走神了没关系，回到光圈上就好。你不需要现在想明白未来，这八分钟只需要呼吸。（依据：这是这套里证据最好的一段。以这种慢呼吸为核心的心率变异性训练对焦虑和压力有小到大的效应：Goessl 2017；Lehrer 2020。）" },
    stage(4, "看着那个画面", "双侧眼动 · 1 Hz", 6, ["anx-chen", "anx-yehang"], energy: 0.3, am: 0) { p in
        p.note = "现在让那个最怕的画面浮上来——比如“一直找不到工作”的那一幕。不用推开它，也不用分析它，只是让它在那儿，同时头不动、眼睛跟着光点左右走。画面变淡、变远是正常的。如果情绪反而越来越强，停下来，回到上一段的呼吸。（依据：对“害怕的未来画面”做眼动，会降低画面的鲜明度和情绪强度：Engelhard 2010、2011，非临床样本；2015 年的研究里心率也下降了。这是实验室结果，不是治疗。）" },
    stage(2, "松开", "α 10 Hz · 分形", 8, ["anx-huan", "anx-haizai"], energy: 0.4, am: 0.2) { p in
        p.note = "眼睛放松，看着缓慢漂移的图案，不用盯住任何一点。让音乐和节拍托着你。这一刻你是安全的：未来还没有发生，它也不是只有你想象的那一种。（依据：10 Hz 双耳节拍的 Meta 分析总体为中等效应，研究间差异大；分形降低应激指标属实验室证据。最后那句话是我写给你的，不是研究结论。）" },
    stage(2, "回来", "α 10 Hz · 暖光", 5, ["anx-cheng", "anx-mingtian"], energy: 0.5, am: 0.2) { p in
        p.light.mode = 2; p.light.brightness = 0.6
        let w = set[0].1.light; p.light.r = w.r; p.light.g = w.g; p.light.b = w.b
        p.note = "音乐亮一点了，有了一点轻轻的节奏。动动手指和肩膀，感觉一下椅子和地面。结束前想一件今天之内能做的小事——只要一件，比如改一行简历、给一个人发条消息。迷茫的时候，下一步比远方有用。（这一段的设计是我自己的选择：收尾时把唤醒度稍微带回来，免得结束后昏沉。）" },
])
write("为明天担心的时候 · 31 分钟.healing", future)
