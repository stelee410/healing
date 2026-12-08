import Foundation

/// 多语言。源码里的句子是中文，也就是查表用的键；每种语言是一个 JSON 表（键 → 译文）。
/// 内置的表在应用的 Resources/Lang/，用户自己的放在 ~/Library/Application Support/SoundLightHealing/Lang/。
/// 表里没有的句子原样显示（healing 文件自带的阶段名和说明就是这样：它们用文件作者的语言）。
enum Lang {
    static let source = "zh"
    static var current: String = UserDefaults.standard.string(forKey: "lang") ?? source { didSet { table = load(current) } }
    private static var table: [String: String] = load(current)

    static var userFolder: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SoundLightHealing/Lang")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private static var folders: [URL] {
        [Bundle.main.resourceURL?.appendingPathComponent("Lang"), userFolder].compactMap { $0 }
    }
    private static let names = ["zh": "中文", "en": "English", "ja": "日本語", "ko": "한국어", "de": "Deutsch", "fr": "Français", "es": "Español"]

    /// 可选的语言：中文 + 找得到表的语言
    static func all() -> [(id: String, name: String)] {
        var ids = [source]
        for f in folders {
            for u in (try? FileManager.default.contentsOfDirectory(at: f, includingPropertiesForKeys: nil)) ?? []
            where u.pathExtension == "json" && u.lastPathComponent != "keys.json" {
                let id = u.deletingPathExtension().lastPathComponent
                if !ids.contains(id) { ids.append(id) }
            }
        }
        return ids.map { ($0, names[$0] ?? $0) }
    }

    private static func load(_ id: String) -> [String: String] {
        var t: [String: String] = [:]
        guard id != source else { return t }
        for f in folders {      // 用户的表后读，可以覆盖内置的译文
            if let d = try? Data(contentsOf: f.appendingPathComponent("\(id).json")),
               let m = try? JSONDecoder().decode([String: String].self, from: d) { t.merge(m) { _, b in b } }
        }
        return t
    }

    static func lookup(_ key: String) -> String { table[key] ?? key }
}

/// 一句带插值的界面文字：记下句型（插值处是 {1} {2} …）和各个值，查表后再把值填回去
struct LKey: ExpressibleByStringInterpolation {
    var pattern: String
    var args: [String]
    init(stringLiteral v: String) { pattern = v; args = [] }
    init(stringInterpolation s: StringInterpolation) { pattern = s.pattern; args = s.args }
    struct StringInterpolation: StringInterpolationProtocol {
        var pattern = ""
        var args: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ l: String) { pattern += l }
        mutating func appendInterpolation<T>(_ v: T) { args.append("\(v)"); pattern += "{\(args.count)}" }
    }
}

/// 界面上的字面量句子：L("…")
func L(_ k: LKey) -> String {
    var s = Lang.lookup(k.pattern)
    for (i, a) in k.args.enumerated() { s = s.replacingOccurrences(of: "{\(i + 1)}", with: a) }
    return s
}

/// 数据里的句子（预设名、说明、曲名…）：LS(变量)
func LS(_ s: String) -> String { Lang.lookup(s) }
