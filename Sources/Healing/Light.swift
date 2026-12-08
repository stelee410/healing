import AppKit
import SwiftUI
import QuartzCore

/// 光渲染参数（主线程读写）
final class LightModel {
    var active = false
    var mode = 0
    var freq = 10.0
    var depth = 0.6
    var brightness = 0.7
    var duty = 0.5
    var shape = 0
    var bpm = 5.5
    var sweepHz = 1.0
    var fractalD = 1.4
    var softStart = 1.0
    var sync = 0
    var breath = BreathTiming()
    var clock: (() -> SyncClock)?
    var r = 1.0, g = 0.72, b = 0.36
}

enum LightMath {
    /// 应用主窗口所在的屏幕（不是键盘焦点所在的屏幕）
    static var appScreen: NSScreen? {
        (NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain })?.screen ?? NSScreen.main
    }
    static var screenFPS: Double { Double(appScreen?.maximumFramesPerSecond ?? 60) }
    /// 屏幕实际能呈现的频率：方波按整数帧对齐，正弦受奈奎斯特限制
    static func actual(_ f: Double, shape: Int, fps: Double) -> Double {
        if shape == 1 {
            let n = max(2, (fps / max(f, 0.1)).rounded())
            return fps / n
        }
        return min(f, fps / 2)
    }
}

/// 以显示器垂直同步驱动的亮度调制视图
final class FlickerNSView: NSView {
    let model: LightModel
    var forceActive = false
    private var link: CADisplayLink?
    private var phase = 0.0
    private var lastT = 0.0
    private var frameCount = 0
    private let orb = CALayer()
    private let fractal = CALayer()
    private var fractalKey = ""
    private var drift = 0.0
    private var localT = 0.0
    private var pendingKey = "", pendingSince = 0.0
    private let label = CATextLayer()
    private var shownStage = -1

    init(model: LightModel) {
        self.model = model
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        fractal.isHidden = true
        fractal.contentsGravity = .resizeAspectFill
        layer?.addSublayer(fractal)
        orb.isHidden = true
        layer?.addSublayer(orb)
        label.isHidden = true
        label.alignmentMode = .center
        label.foregroundColor = CGColor(gray: 0, alpha: 0.45)
        layer?.addSublayer(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate(); link = nil
        guard let window else { return }
        let l = displayLink(target: self, selector: #selector(tick(_:)))
        let fps = Float(window.screen?.maximumFramesPerSecond ?? 60)
        l.preferredFrameRateRange = CAFrameRateRange(minimum: fps, maximum: fps, preferred: fps)
        l.add(to: .main, forMode: .common)
        link = l
    }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        fractal.bounds = bounds
        fractal.position = CGPoint(x: bounds.midX, y: bounds.midY)
        let fs = max(12, min(bounds.width, bounds.height) * 0.07)
        label.fontSize = fs
        label.bounds = CGRect(x: 0, y: 0, width: fs * 3, height: fs * 1.3)
        label.position = CGPoint(x: bounds.midX, y: bounds.midY)
        label.contentsScale = window?.backingScaleFactor ?? 2
        CATransaction.commit()
    }

    @objc private func tick(_ l: CADisplayLink) {
        let t = l.targetTimestamp
        let dt = lastT > 0 ? min(0.1, max(0, t - lastT)) : 0
        lastT = t
        let period = l.targetTimestamp - l.timestamp
        let fps = period > 0 ? (1 / period).rounded() : 60
        let m = model
        var lum = 0.0, orbLum = 0.0, scale = 1.0
        var showOrb = false, showFractal = false
        var stage = -1
        // 声音在播放且快照新鲜时才用它；否则各自计时
        var clock: SyncClock? = nil
        if let c = m.clock?(), c.running, abs(t - c.host) < 0.5 { clock = c }
        var orbD = min(bounds.width, bounds.height) * 0.8
        var orbX = bounds.midX

        if m.active || forceActive {
            switch m.mode {
            case 0:
                var w: Double
                let depth = m.depth * m.softStart   // 对比度在开始的 20 秒内渐入
                // 与声音相位锁定：按声音线程发布的时钟外推到这一帧的显示时刻
                var locked: Double? = nil
                var peakAtZero = false
                if let c = clock {
                    if m.sync == 2, c.lfoRate <= fps / 2 {
                        locked = c.lfoPhase + c.lfoRate * (t - c.host)
                    } else if m.sync == 1, c.beatRate > 0.05, c.beatRate <= fps / 2 {
                        locked = c.beatPhase + c.beatRate * (t - c.host); peakAtZero = true
                    }
                }
                if var ph = locked {
                    ph -= floor(ph)
                    if m.shape == 1 {
                        var q = peakAtZero ? ph + m.duty / 2 : ph
                        q -= floor(q)
                        w = q < m.duty ? 1 : 0
                    } else {
                        w = peakAtZero ? 0.5 + 0.5 * cos(2 * .pi * ph) : 0.5 + 0.5 * sin(2 * .pi * ph)
                    }
                } else if m.shape == 1 {
                    let n = max(2, Int((fps / max(m.freq, 0.1)).rounded()))
                    let onN = min(n - 1, max(1, Int((Double(n) * m.duty).rounded())))
                    w = (frameCount % n) < onN ? 1 : 0
                    frameCount += 1
                } else {
                    phase += min(m.freq, fps / 2) * dt
                    phase -= floor(phase)
                    w = 0.5 - 0.5 * cos(2 * .pi * phase)
                }
                lum = m.brightness * (1 - depth * (1 - w))
            case 1:
                localT += dt
                let bt = clock.map { $0.breathT + (t - $0.host) } ?? localT
                let (w, st) = BreathMath.level(bt, m.breath)
                stage = st
                orbLum = m.brightness * (1 - m.depth * 0.6 * (1 - w))
                lum = orbLum * 0.4
                scale = 0.3 + 0.7 * w
                showOrb = true
            case 3:
                // 双侧眼动：光点水平往返
                if let c = clock {
                    phase = c.sweepPhase + c.sweepHz * (t - c.host)   // 与左右交替的声音同相
                } else {
                    phase += m.sweepHz * dt
                }
                phase -= floor(phase)
                orbD = max(10, min(bounds.width, bounds.height) * 0.09)
                orbX = bounds.midX + sin(2 * .pi * phase) * (bounds.width / 2 - orbD)
                orbLum = m.brightness
                showOrb = true
            case 4:
                // 分形：缓慢漂移，不闪烁
                let key = String(format: "%.2f-%.2f-%.2f-%.2f", m.fractalD, m.r, m.g, m.b)
                if key != pendingKey { pendingKey = key; pendingSince = t }
                // 旋钮停下 0.25 秒后才重新生成，避免拖动时卡顿
                if key != fractalKey && (fractal.contents == nil || t - pendingSince > 0.25) {
                    fractalKey = key
                    fractal.contents = FractalImage.make(d: m.fractalD, r: m.r, g: m.g, b: m.b)
                }
                drift += dt
                showFractal = true
            default:
                lum = m.brightness
            }
        }

        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer?.backgroundColor = CGColor(srgbRed: m.r * lum, green: m.g * lum, blue: m.b * lum, alpha: 1)
        fractal.isHidden = !showFractal
        if showFractal {
            fractal.opacity = Float(m.brightness)
            var t = CATransform3DMakeTranslation(bounds.width * 0.13 * sin(drift / 23), bounds.height * 0.13 * sin(drift / 37), 0)
            t = CATransform3DScale(t, 1.32 + 0.04 * sin(drift / 17), 1.32 + 0.04 * sin(drift / 17), 1)
            fractal.transform = t
        }
        label.isHidden = true      // 光画面里不放文字（软件要支持多语言）：吸与呼由光圈的变大、变小表示
        shownStage = stage
        orb.isHidden = !showOrb
        if showOrb {
            orb.bounds = CGRect(x: 0, y: 0, width: orbD, height: orbD)
            orb.position = CGPoint(x: orbX, y: bounds.midY)
            orb.cornerRadius = orbD / 2
            orb.backgroundColor = CGColor(srgbRed: m.r * orbLum, green: m.g * orbLum, blue: m.b * orbLum, alpha: 1)
            orb.transform = CATransform3DMakeScale(scale, scale, 1)
        }
        CATransaction.commit()
    }

    deinit { link?.invalidate() }
}

struct LightPreview: NSViewRepresentable {
    let model: LightModel
    func makeNSView(context: Context) -> FlickerNSView { FlickerNSView(model: model) }
    func updateNSView(_ nsView: FlickerNSView, context: Context) {}
}

private final class LightWindow: NSWindow {
    var onExit: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) { onExit?() }
    override func mouseDown(with event: NSEvent) { onExit?() }
}

/// 全屏光疗窗口：任意键或点击退出
final class FullscreenLight {
    private var window: LightWindow?
    var isShown: Bool { window != nil }

    func show(model: LightModel) {
        guard window == nil, let screen = LightMath.appScreen else { return }
        let w = LightWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        w.backgroundColor = .black
        w.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]
        let v = FlickerNSView(model: model)
        v.forceActive = true
        w.contentView = v
        w.onExit = { [weak self] in self?.close() }
        w.setFrame(screen.frame, display: true)
        w.makeKeyAndOrderFront(nil)
        NSCursor.hide()
        window = w
    }

    func close() {
        guard let w = window else { return }
        window = nil
        w.orderOut(nil)
        w.contentView = nil
        NSCursor.unhide()
    }
}

/// 生成边界分形维数约为 d 的图案（fBm 噪声取等值面，边界维数 = 2 − H）
enum FractalImage {
    private static func hash(_ x: Int, _ y: Int, _ s: Int) -> Double {
        var h = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ s &* 362437)
        h = (h ^ (h >> 13)) &* 1274126177
        h ^= h >> 16
        return Double(h) / Double(UInt32.max)
    }
    private static func noise(_ x: Double, _ y: Double, _ s: Int) -> Double {
        let xi = Int(floor(x)), yi = Int(floor(y))
        var fx = x - floor(x), fy = y - floor(y)
        fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy)
        let a = hash(xi, yi, s), b = hash(xi + 1, yi, s), c = hash(xi, yi + 1, s), d = hash(xi + 1, yi + 1, s)
        return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy
    }
    private static func smooth(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(max((x - e0) / (e1 - e0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    static func make(d: Double, r: Double, g: Double, b: Double, size: Int = 1024) -> CGImage? {
        let gain = pow(2, -(2 - min(max(d, 1.05), 1.95)))
        let octaves = 8
        var norm = 0.0, amp = 1.0
        for _ in 0..<octaves { norm += amp; amp *= gain }
        var px = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                var v = 0.0, a = 1.0, f = 3.0 / Double(size)
                for o in 0..<octaves {
                    v += a * noise(Double(x) * f + Double(o) * 17.3, Double(y) * f + Double(o) * 5.1, o)
                    a *= gain; f *= 2
                }
                v /= norm
                let lum = 0.06 + 0.5 * smooth(0.49, 0.51, v) + 0.44 * smooth(0.575, 0.595, v)
                let i = (y * size + x) * 4
                px[i] = UInt8(min(255, r * lum * 255)); px[i + 1] = UInt8(min(255, g * lum * 255)); px[i + 2] = UInt8(min(255, b * lum * 255))
            }
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
