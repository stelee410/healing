import SwiftUI
import AppKit

// MARK: - 旋钮

struct Knob: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var isLog = false
    var label: String
    var unit = ""
    var decimals = 1
    var size: CGFloat = 58
    var accent: Color = .sound
    var reset: Double? = nil
    var display: ((Double) -> String)? = nil

    @State private var startNorm: Double?
    @State private var editing = false
    @State private var text = ""
    @Environment(\.isEnabled) private var enabled

    private var norm: Double {
        let v = min(max(value, range.lowerBound), range.upperBound)
        if isLog { return Foundation.log(v / range.lowerBound) / Foundation.log(range.upperBound / range.lowerBound) }
        return (v - range.lowerBound) / (range.upperBound - range.lowerBound)
    }

    private func set(norm n: Double) {
        let c = min(max(n, 0), 1)
        value = isLog ? range.lowerBound * pow(range.upperBound / range.lowerBound, c)
                      : range.lowerBound + c * (range.upperBound - range.lowerBound)
    }

    private var valueText: String {
        if let display { return display(value) }
        return String(format: "%.\(decimals)f", value) + unit
    }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                KnobTicks().frame(width: size + 18, height: size + 18)
                Circle().fill(Color.key)
                    .frame(width: size, height: size)
                    .shadow(color: .black.opacity(0.16), radius: 3, x: 0, y: 2)
                    .overlay(Circle().stroke(Color.edge, lineWidth: 1))
                // 指示点
                Circle().fill(accent).glow(accent, 4)
                    .frame(width: max(5, size * 0.1), height: max(5, size * 0.1))
                    .offset(y: -size * 0.34)
                    .rotationEffect(.degrees(-135 + 270 * norm))
            }
            .contentShape(Circle())
            .onTapGesture(count: 2) { if let reset { value = reset } }
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { g in
                    if startNorm == nil { startNorm = norm }
                    let fine = NSEvent.modifierFlags.contains(.shift)
                    set(norm: (startNorm ?? 0) + Double(-g.translation.height) / (fine ? 900 : 170))
                }
                .onEnded { _ in startNorm = nil })
            .help(L("上下拖动调节 · 按住 Shift 微调 · 双击复位 · 点击数值可直接输入"))

            Text(valueText)
                .font(.braun(12, .medium))
                .foregroundStyle(Color.ink)
                .onTapGesture { text = String(format: "%.2f", value); editing = true }
                .popover(isPresented: $editing) {
                    TextField("", text: $text)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                        .onSubmit {
                            if let v = Double(text) { value = min(max(v, range.lowerBound), range.upperBound) }
                            editing = false
                        }
                        .padding(8)
                }
            Text(LS(label))
                .font(.braun(10))
                .foregroundStyle(Color.ink2)
        }
        .opacity(enabled ? 1 : 0.4)
    }
}

private struct KnobTicks: View {
    var body: some View {
        Canvas { ctx, sz in
            let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
            let r = sz.width / 2
            for i in 0...10 {
                let a = (135.0 + 27.0 * Double(i)) * .pi / 180
                let major = i % 5 == 0
                var p = Path()
                p.move(to: CGPoint(x: c.x + cos(a) * (r - (major ? 5 : 3)), y: c.y + sin(a) * (r - (major ? 5 : 3))))
                p.addLine(to: CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r))
                ctx.stroke(p, with: .color(Color.ink.opacity(major ? 0.55 : 0.28)), lineWidth: 1)
            }
        }
    }
}

// MARK: - 拉杆

struct Fader: View {
    @Binding var value: Double
    var label: String
    var height: CGFloat = 118
    var accent: Color = .sound
    private let capH: CGFloat = 14

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Canvas { ctx, sz in
                    for i in 0...10 {
                        let y = capH / 2 + (sz.height - capH) * CGFloat(i) / 10
                        let w: CGFloat = i % 5 == 0 ? 6 : 3
                        var p = Path()
                        p.move(to: CGPoint(x: sz.width / 2 - 7 - w, y: y)); p.addLine(to: CGPoint(x: sz.width / 2 - 7, y: y))
                        ctx.stroke(p, with: .color(Color.ink.opacity(i % 5 == 0 ? 0.5 : 0.25)), lineWidth: 1)
                    }
                }
                Capsule().fill(Color.edge).frame(width: 3, height: height - capH + 4)
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Capsule().fill(accent).frame(width: 3, height: max(0, (height - capH) * value)).glow(accent, 4)
                }
                .frame(height: height - capH)
                RoundedRectangle(cornerRadius: 2).fill(Color.key)
                    .frame(width: 24, height: capH)
                    .overlay(Rectangle().fill(Color.ink).frame(height: 1.5))
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.edge, lineWidth: 1))
                    .shadow(color: .black.opacity(0.18), radius: 2, x: 0, y: 1.5)
                    .offset(y: (0.5 - value) * (height - capH))
            }
            .frame(width: 36, height: height)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { value = 0 }
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                value = min(max(1 - (g.location.y - capH / 2) / (height - capH), 0), 1)
            })
            Text(LS(label)).font(.braun(10)).foregroundStyle(Color.ink2)
        }
    }
}

/// 横向滑杆：细线、白色圆钮
struct BraunSlider: View {
    @Binding var value: Double
    var accent: Color = .sound
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        GeometryReader { g in
            let w = g.size.width - 16
            ZStack(alignment: .leading) {
                Capsule().fill(Color.edge).frame(height: 2).padding(.horizontal, 8)
                Capsule().fill(enabled ? accent : Color.ink3).frame(width: max(0, w * value), height: 2).glow(accent, 4).padding(.leading, 8)
                Circle().fill(Color.key).frame(width: 16, height: 16)
                    .overlay(Circle().stroke(Color.edge, lineWidth: 1))
                    .shadow(color: .black.opacity(0.18), radius: 2, x: 0, y: 1.5)
                    .offset(x: w * value)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in value = min(max((d.location.x - 8) / w, 0), 1) })
        }
        .frame(height: 20)
    }
}

// MARK: - 开关 / 选择

/// 按键：按下 = 黑底白字，左侧一个信号点
struct LEDToggle: View {
    var isOn: Bool
    var label: String
    var accent: Color = .sound
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(isOn ? accent : Color.edge).frame(width: 6, height: 6).glow(isOn ? accent : .clear, 4)
                Text(LS(label)).font(.braun(11, .medium)).foregroundStyle(isOn ? Color.onSel : Color.ink)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 4).fill(isOn ? Color.sel : Color.key))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.edge.opacity(isOn ? 0 : 1), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct SegSwitch: View {
    @Binding var selection: Int
    var options: [String]
    var accent: Color = .sound

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, name in
                Button { selection = i } label: {
                    Text(LS(name)).font(.braun(11, .medium)).foregroundStyle(selection == i ? Color.onSel : Color.ink)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(selection == i ? Color.sel : Color.key)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if i < options.count - 1 { Rectangle().fill(Color.edge).frame(width: 1, height: 24) }
            }
        }
        .fixedSize()
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.edge, lineWidth: 1))
    }
}

// MARK: - 面板

struct Panel<Content: View>: View {
    var title: String
    var subtitle: String = ""
    var accent: Color = .sound
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Circle().fill(accent).frame(width: 6, height: 6).glow(accent, 4)
                Text(LS(title)).font(.braun(12, .bold)).foregroundStyle(Color.ink)
                Text(subtitle.lowercased()).font(.braun(10)).foregroundStyle(Color.ink3)
                Spacer(minLength: 0)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.surface))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.line, lineWidth: 1))
    }
}

/// 扬声器网孔：同心圆点阵
struct Grille: View {
    var color: Color = .white
    var body: some View {
        Canvas { ctx, sz in
            let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
            let R = min(sz.width, sz.height) / 2
            let step: CGFloat = 11
            var ring = 0
            var r: CGFloat = 0
            while r <= R {
                let n = ring == 0 ? 1 : ring * 6
                for i in 0..<n {
                    let a = 2 * .pi * Double(i) / Double(n)
                    let pt = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 1.6, y: pt.y - 1.6, width: 3.2, height: 3.2)), with: .color(color))
                }
                ring += 1; r += step
            }
        }
    }
}

// MARK: - 示波器

struct Scope: View {
    let engine: ToneEngine
    var playing: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing)) { _ in
            Canvas { ctx, sz in
                // 网格
                var grid = Path()
                for i in 1..<8 { let x = sz.width * CGFloat(i) / 8; grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: sz.height)) }
                for i in 1..<4 { let y = sz.height * CGFloat(i) / 4; grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: sz.width, y: y)) }
                ctx.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 1)

                let n = 1600
                let (l, r) = engine.snapshot(n * 2)
                // 上升过零触发，稳定波形
                var start = 0
                for i in 1..<n where l[i - 1] + r[i - 1] <= 0 && l[i] + r[i] > 0 { start = i; break }
                var peak: Float = 0.05
                for i in 0..<(n * 2) { peak = max(peak, abs(l[i]), abs(r[i])) }
                let gain = CGFloat(0.42 / peak) * sz.height
                func trace(_ a: [Float]) -> Path {
                    var p = Path()
                    for i in stride(from: 0, to: n, by: 2) {
                        let pt = CGPoint(x: sz.width * CGFloat(i) / CGFloat(n), y: sz.height / 2 - CGFloat(a[start + i]) * gain)
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                    return p
                }
                ctx.stroke(trace(l), with: .color(Color.sound.opacity(0.9)), lineWidth: 1.3)
                ctx.stroke(trace(r), with: .color(Color.onDisplay.opacity(0.85)), lineWidth: 1.3)
            }
        }
        .background(Color.display)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(alignment: .topLeading) {
            HStack(spacing: 8) {
                Text("L").foregroundStyle(Color.sound)
                Text("R").foregroundStyle(Color.onDisplay)
            }
            .font(.braun(9, .bold)).padding(6)
        }
    }
}
