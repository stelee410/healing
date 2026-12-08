import SwiftUI
import AppKit

/// 皮肤：界面的全部颜色、字体和质感都从这里取。内置两套；用户可以在皮肤文件夹里放自己的 JSON。
/// 颜色写成 "#RRGGBB" 或 "#RRGGBBAA"（AA 是不透明度）。
struct Skin: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var dark: Bool              // 系统控件（菜单、弹窗）用深色还是浅色
    var glass: Bool             // 窗口是否透明并模糊后面的桌面
    var font: String            // 字体名；"mono" = 系统等宽，"system" = 系统默认
    var glow: Double            // 信号色的发光强度，0 = 不发光
    var desk: String            // 窗口底色
    var surface: String         // 面板
    var key: String             // 按键、旋钮
    var ink: String             // 主文字
    var ink2: String            // 次要文字
    var ink3: String            // 刻度、注脚
    var line: String            // 分隔线
    var edge: String            // 按键描边、滑槽
    var display: String         // 显示窗
    var onDisplay: String       // 显示窗上的文字
    var warn: String            // 警示文字
    var sound: String           // 信号色：动作与声音
    var light: String           // 信号色：光
    var onAccent: String        // 信号色按键上的图标
    var sel: String             // 选中的按键
    var onSel: String           // 选中按键上的文字

    static let braun = Skin(
        id: "braun", name: L("博朗"), dark: false, glass: false, font: "Helvetica Neue", glow: 0,
        desk: "#E6E4DD", surface: "#F1EFE9", key: "#FAF9F5", ink: "#1C1C1A", ink2: "#66655F", ink3: "#9D9B94",
        line: "#00000021", edge: "#00000029", display: "#151514", onDisplay: "#EDEBE4", warn: "#A8480A",
        sound: "#EA5A0C", light: "#F2B300", onAccent: "#151514", sel: "#1C1C1A", onSel: "#FAF9F5")

    static let cyber = Skin(
        id: "cyber", name: L("玻璃 · 赛博朋克"), dark: true, glass: true, font: "mono", glow: 0.85,
        desk: "#070A1A8C", surface: "#8FD8FF12", key: "#FFFFFF14", ink: "#E6F7FF", ink2: "#9FB6CC", ink3: "#63798F",
        line: "#3FF2FF30", edge: "#3FF2FF55", display: "#00000070", onDisplay: "#EAFBFF", warn: "#FFD23F",
        sound: "#FF2E88", light: "#FCEE0A", onAccent: "#12020A", sel: "#22E6FF", onSel: "#03131A")

    static let builtIn = [braun, cyber]

    /// 用户皮肤文件夹
    static var folder: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SoundLightHealing/Skins")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 内置皮肤 + 文件夹里能读出来的皮肤（读不出来的文件跳过）
    static func all() -> [Skin] {
        var list = builtIn
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for f in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where f.pathExtension == "json" {
            guard let d = try? Data(contentsOf: f), var s = try? JSONDecoder().decode(Skin.self, from: d) else { continue }
            if list.contains(where: { $0.id == s.id }) { s.id = "user-" + f.deletingPathExtension().lastPathComponent }
            list.append(s)
        }
        return list
    }

    /// 现在生效的皮肤。颜色和字体都从它取；换皮肤后整棵界面重建。
    static var current: Skin = load(UserDefaults.standard.string(forKey: "skin") ?? "braun")
    static func load(_ id: String) -> Skin { all().first { $0.id == id } ?? braun }

    /// 把一套皮肤写成文件夹里的 JSON，作为自己改的起点；返回文件位置
    @discardableResult static func writeTemplate(from s: Skin) -> URL {
        var t = s
        t.id = "my-" + s.id; t.name = L("我的皮肤（基于\(s.name)）")
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let url = folder.appendingPathComponent("my-\(s.id).json")
        try? enc.encode(t).write(to: url)
        return url
    }

    static func color(_ hex: String) -> Color {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard let v = UInt64(h, radix: 16), h.count == 6 || h.count == 8 else { return .pink }   // 写错的颜色显眼一点
        let rgb = h.count == 8 ? v >> 8 : v
        let a = h.count == 8 ? Double(v & 0xFF) / 255 : 1
        return Color(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
                     blue: Double(rgb & 0xFF) / 255, opacity: a)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
    static var desk: Color { Skin.color(Skin.current.desk) }
    static var surface: Color { Skin.color(Skin.current.surface) }
    static var key: Color { Skin.color(Skin.current.key) }
    static var ink: Color { Skin.color(Skin.current.ink) }
    static var ink2: Color { Skin.color(Skin.current.ink2) }
    static var ink3: Color { Skin.color(Skin.current.ink3) }
    static var line: Color { Skin.color(Skin.current.line) }
    static var edge: Color { Skin.color(Skin.current.edge) }
    static var display: Color { Skin.color(Skin.current.display) }
    static var onDisplay: Color { Skin.color(Skin.current.onDisplay) }
    static var warn: Color { Skin.color(Skin.current.warn) }
    static var sound: Color { Skin.color(Skin.current.sound) }
    static var lightAccent: Color { Skin.color(Skin.current.light) }
    static var onAccent: Color { Skin.color(Skin.current.onAccent) }
    static var sel: Color { Skin.color(Skin.current.sel) }
    static var onSel: Color { Skin.color(Skin.current.onSel) }
    static var etched: Color { ink2 }
    static var dim: Color { ink3 }
}

extension Font {
    /// 界面字体，由皮肤决定；数字等宽
    static func braun(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        switch Skin.current.font {
        case "mono": return .system(size: size, weight: weight, design: .monospaced)
        case "system": return .system(size: size, weight: weight).monospacedDigit()
        default: return .custom(Skin.current.font, fixedSize: size).weight(weight).monospacedDigit()
        }
    }
}

extension View {
    /// 信号色的发光；皮肤的 glow 为 0 时什么都不加
    func glow(_ c: Color, _ radius: CGFloat = 6) -> some View {
        shadow(color: c.opacity(Skin.current.glow), radius: Skin.current.glow > 0 ? radius : 0)
    }
}

/// 透明玻璃窗：让窗口不再不透明，并在后面放一层系统的背景模糊
struct WindowGlass: NSViewRepresentable {
    var on: Bool
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow; v.material = .hudWindow; v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.isHidden = !on
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            w.isOpaque = !on
            w.backgroundColor = on ? .clear : .windowBackgroundColor
        }
    }
}
