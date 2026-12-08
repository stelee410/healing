import SwiftUI

struct ContentView: View {
    @EnvironmentObject var state: AppState
    @AppStorage("simpleMode") private var simple = true
    @AppStorage("skin") private var skinID = "braun"
    @AppStorage("lang") private var langID = Lang.source
    /// 只给界面截图自测用：强制显示某个面板
    var force: Bool? = nil

    var body: some View {
        VStack(spacing: 12) {
            HeaderBar(simple: $simple)
            if force ?? simple {
                SimpleView()
            } else {
                research
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 16).padding(.top, 8)
        .background(
            ZStack { WindowGlass(on: Skin.current.glass); Color.desk }.ignoresSafeArea()
        )
        .overlay {
            if let m = state.busyMessage {
                ZStack {
                    Color.desk.opacity(0.8).ignoresSafeArea()
                    VStack(spacing: 12) { ProgressView().controlSize(.large); Text(m).font(.braun(13)).foregroundStyle(Color.ink) }
                        .padding(24).background(RoundedRectangle(cornerRadius: 6).fill(Color.key))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.line, lineWidth: 1))
                }
            }
        }
        .alert(L("提示"), isPresented: Binding(get: { state.alertMessage != nil }, set: { if !$0 { state.alertMessage = nil } })) {
            Button(L("好")) { state.alertMessage = nil }
        } message: { Text(state.alertMessage ?? "") }
        .sheet(isPresented: $state.showSafety) { SafetySheet() }
        .sheet(isPresented: $state.showInfo) { InfoSheet() }
        .sheet(isPresented: $state.showHistory) { HistorySheet() }
        .sheet(isPresented: $state.showPre) {
            RatingSheet(title: L("开始前"), prompt: L("此刻的紧张或不适程度？"), allowDisable: true) { state.begin(pre: $0) }
        }
        .sheet(isPresented: $state.showPost) {
            RatingSheet(title: L("结束了"), prompt: L("现在的紧张或不适程度？"), allowDisable: false) { state.finish(post: $0) }
        }
        .id(skinID + langID)                                    // 换皮肤：整棵界面按新皮肤重建
        .preferredColorScheme(Skin.current.dark ? .dark : .light)

    }

    @ViewBuilder private var research: some View {
        PresetStrip()
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    CarrierPanel().frame(width: 230)
                    HarmonicsPanel()
                }
                .frame(height: 274)
                HStack(spacing: 12) {
                    BinauralPanel()
                    LFOPanel().frame(width: 230)
                    NoisePanel().frame(width: 170)
                }
                .frame(height: 252)
            }
            LightPanel().frame(width: 390)
        }
        HStack(spacing: 12) {
            TransportPanel().frame(width: 670)
            MusicPanel()
        }
        .frame(height: 150)
    }
}

// MARK: - 顶栏与预设

private struct HeaderBar: View {
    @EnvironmentObject var state: AppState
    @Binding var simple: Bool
    var body: some View {
        HStack(spacing: 10) {
            Spacer().frame(width: 64) // 红绿灯按钮留白
            Text(L("声光疗愈")).font(.braun(15, .bold)).foregroundStyle(Color.ink)
            Text(L("疗愈工作台")).font(.braun(11)).foregroundStyle(Color.ink3)
            Spacer()
            HStack(spacing: 0) {
                modeButton(L("简洁"), on: simple) { simple = true }
                modeButton(L("研究面板"), on: !simple) { simple = false }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.edge, lineWidth: 1))
            Spacer()
            Menu {
                Button(L("装载会话包…")) { state.importSessionPanel() }
                Button(L("导出当前会话…")) { state.exportSessionPanel() }
                Button(L("导出我的全部预设…")) { state.exportAllPanel() }
                Divider()
                Button(L("导入曲子…")) { state.importTrackPanel() }
            } label: {
                Label(L("会话包"), systemImage: "shippingbox").font(.braun(11))
            }
            .menuStyle(.borderlessButton).fixedSize()
            Menu {
                ForEach(Lang.all(), id: \.id) { l in
                    Button((l.id == Lang.current ? "✓ " : "    ") + l.name) { Lang.current = l.id; UserDefaults.standard.set(l.id, forKey: "lang") }
                }
                Divider()
                Button(L("打开语言文件夹")) { NSWorkspace.shared.open(Lang.userFolder) }
            } label: {
                Label(Lang.all().first { $0.id == Lang.current }?.name ?? "中文", systemImage: "globe").font(.braun(11))
            }
            .menuStyle(.borderlessButton).fixedSize()
            Menu {
                ForEach(Skin.all()) { s in
                    Button((s.id == Skin.current.id ? "✓ " : "    ") + LS(s.name)) { Skin.current = s; UserDefaults.standard.set(s.id, forKey: "skin") }
                }
                Divider()
                Button(L("以当前皮肤为模板，新建我的皮肤…")) { NSWorkspace.shared.activateFileViewerSelecting([Skin.writeTemplate(from: Skin.current)]) }
                Button(L("打开皮肤文件夹")) { NSWorkspace.shared.open(Skin.folder) }
            } label: {
                Label(L("皮肤"), systemImage: "paintpalette").font(.braun(11))
            }
            .menuStyle(.borderlessButton).fixedSize()
            Button { state.showHistory = true } label: {
                Label(L("会话记录"), systemImage: "chart.line.uptrend.xyaxis").font(.braun(11, .medium))
            }
            .buttonStyle(.plain).foregroundStyle(Color.ink).padding(.trailing, 10)
            Button { state.showInfo = true } label: {
                Label(L("研究依据与安全"), systemImage: "book.closed").font(.braun(11, .medium))
            }
            .buttonStyle(.plain).foregroundStyle(Color.ink)
        }
        .frame(height: 28)
    }

    private func modeButton(_ t: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(LS(t)).font(.braun(11, on ? .bold : .regular))
                .foregroundStyle(on ? Color.onSel : Color.ink)
                .padding(.horizontal, 14).padding(.vertical, 5)
                .background(on ? Color.sel : Color.key)
        }
        .buttonStyle(.plain)
    }
}

private struct PresetStrip: View {
    @EnvironmentObject var state: AppState
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(state.allPresets) { p in
                        PresetChip(preset: p, selected: state.currentPresetID == p.id) { state.apply(p) }
                            .contextMenu {
                                if !p.builtIn { Button(L("删除预设"), role: .destructive) { state.deleteUserPreset(p) } }
                            }
                    }
                }
                .padding(.vertical, 2)
            }
            Button { name = ""; naming = true } label: {
                VStack(spacing: 2) {
                    Image(systemName: "plus").font(.braun(13, .bold))
                    Text(L("存为预设")).font(.braun(9, .medium))
                }
                .foregroundStyle(Color.etched)
                .frame(width: 62, height: 44)
                .background(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.edge, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            }
            .buttonStyle(.plain)
            .alert(L("保存当前设置为预设"), isPresented: $naming) {
                TextField(L("预设名称"), text: $name)
                Button(L("保存")) { state.saveUserPreset(name: name) }
                Button(L("取消"), role: .cancel) {}
            }
        }
    }
}

private struct PresetChip: View {
    var preset: Preset
    var selected: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Circle().fill(selected ? Color.sound : Color.edge).frame(width: 6, height: 6)
                    Text(LS(preset.name)).font(.braun(12, .medium))
                        .foregroundStyle(selected ? Color.onSel : Color.ink)
                }
                Text(LS(preset.tag)).font(.braun(10))
                    .foregroundStyle(selected ? Color.onSel.opacity(0.65) : Color.ink3)
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 4).fill(selected ? Color.sel : Color.key))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.edge.opacity(selected ? 0 : 1), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 声音

private struct CarrierPanel: View {
    @EnvironmentObject var state: AppState
    private var advice: CarrierGuide.Advice { state.carrierAdvice }
    private var inRange: Bool { advice.range.contains(state.sound.carrier) }
    var body: some View {
        Panel(title: L("基础频率"), subtitle: "CARRIER") {
            VStack(spacing: 7) {
                Knob(value: $state.sound.carrier, range: 40...5000, isLog: true, label: L("载波频率"), unit: " Hz",
                     decimals: 2, size: 84, reset: 200)
                    .frame(maxWidth: .infinity)
                HStack(spacing: 6) {
                    Menu {
                        Section(L("研究常用")) {
                            ForEach(Library.researchPicks) { p in Button(LS(p.name)) { state.sound.carrier = p.hz } }
                        }
                        Section(L("音叉")) {
                            ForEach(Library.forkPicks) { p in Button(LS(p.name)) { state.sound.carrier = p.hz } }
                        }
                        Section(L("传统频率体系（证据有限）")) {
                            ForEach(Library.traditionPicks) { p in Button(LS(p.name)) { state.sound.carrier = p.hz } }
                        }
                    } label: {
                        Label(L("目的频率"), systemImage: "tuningfork").font(.braun(11, .medium))
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 96)
                    LEDToggle(isOn: inRange, label: L("按目的")) { state.sound.carrier = advice.pick }
                        .help(L("把载波设为当前目的的推荐值。亮起表示已在推荐范围内。"))
                }
                if abs(state.effectiveCarrier - state.sound.carrier) > 0.01 {
                    Text(String(format: L("随曲子定调 → %.1f Hz"), state.effectiveCarrier))
                        .font(.braun(10)).foregroundStyle(Color.ink)
                } else if state.sound.binauralOn && state.sound.beatMode == 0 && state.sound.carrier > 1000 {
                    Label(L("载波高于 1000 Hz，双耳节拍不成立"), systemImage: "exclamationmark.triangle")
                        .font(.braun(10)).foregroundStyle(Color.warn)
                } else if state.sound.carrier > 1000 {
                    Text(L("高频音高 · 适合 Pluck 敲击")).font(.braun(10)).foregroundStyle(Color.dim)
                } else if state.sound.binauralOn && CarrierGuide.tooWide(beat: state.sound.beat, carrier: state.sound.carrier) {
                    Label(L("节拍相对载波过宽，可能听成两个音"), systemImage: "exclamationmark.triangle")
                        .font(.braun(10)).foregroundStyle(Color.warn)
                } else {
                    Text(String(format: L("%@ · 推荐 %.0f–%.0f Hz"), LS(advice.label), advice.range.lowerBound, advice.range.upperBound))
                        .font(.braun(10))
                        .foregroundStyle(inRange ? Color.ink : Color.dim)
                }
            }
        }
    }
}

private struct HarmonicsPanel: View {
    @EnvironmentObject var state: AppState
    private var pluckSummary: String {
        let s = state.sound
        let f = s.pluckFreqs.map { String(format: "%.0f", $0) }.joined(separator: " / ")
        let gap = s.pluckIntervalSec - s.pluckDecaySec
        return String(format: L("敲 %@ Hz · 每 %.1f 秒一次 · 余韵 %.1f 秒 · "), f, s.pluckIntervalSec, s.pluckDecaySec)
            + (gap > 0 ? String(format: L("静默 %.1f 秒"), gap) : L("余韵相互重叠"))
    }
    var body: some View {
        Panel(title: L("谐波 · 泛音"), subtitle: "HARMONICS / OVERTONES") {
            HStack(alignment: .top, spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    Fader(value: $state.sound.harmonics[i], label: "H\(i + 2)")
                }
                Rectangle().fill(Color.line).frame(width: 1, height: 130).padding(.horizontal, 6)
                Fader(value: $state.sound.shimmer, label: L("颂钵"), accent: .lightAccent)
                Fader(value: $state.sound.toneLevel, label: L("音量"))
                if state.sound.playMode != 0 {
                    Rectangle().fill(Color.line).frame(width: 1, height: 130).padding(.horizontal, 6)
                    Fader(value: $state.sound.chordLevel, label: state.sound.playMode == 1 ? L("和声") : L("敲击"), accent: .lightAccent)
                    if state.sound.playMode == 2 {
                        Fader(value: $state.sound.pluckGap, label: L("间隔"), accent: .lightAccent)
                        Fader(value: $state.sound.pluckDecay, label: L("余韵"), accent: .lightAccent)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("音色")).font(.braun(10, .medium)).foregroundStyle(Color.etched)
                    ForEach(Array(Library.timbres.enumerated()), id: \.offset) { _, t in
                        LEDToggle(isOn: state.sound.harmonics == t.1 && state.sound.shimmer == t.2, label: t.0) {
                            state.sound.harmonics = t.1
                            state.sound.shimmer = t.2
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                Text(L("演奏")).font(.braun(10)).foregroundStyle(Color.etched)
                SegSwitch(selection: $state.sound.playMode, options: [L("持续 Drone"), L("铺垫 Pad"), L("敲击 Pluck")])
                if state.sound.playMode == 2 {
                    Rectangle().fill(Color.line).frame(width: 1, height: 18).padding(.horizontal, 2)
                    SegSwitch(selection: $state.sound.pluckSet, options: [L("单支"), L("三支组")], accent: .lightAccent)
                        .help(L("单支：只敲载波这一个音高。三支组：再加上载波 × 65/64 和 × (65/64)² 两支，依次敲响（载波 4096 Hz 时即 4096 / 4160 / 4225 Hz）。"))
                } else {
                    Text([L("持续的单音"), L("根音 + 缓慢起伏的和声")][min(state.sound.playMode, 1)])
                        .font(.braun(10)).foregroundStyle(Color.dim).lineLimit(1)
                }
            }
            .help(L("H2–H8 为整数倍谐波；「颂钵」为 2.76× / 5.28× / 8.2× 非整数泛音。音高始终由载波决定；载波低于 1000 Hz 时三种模式都携带双耳节拍。"))
            if state.sound.playMode == 2 {
                Text(pluckSummary).font(.braun(10)).foregroundStyle(Color.dim).lineLimit(1)
            }
        }
    }
}

private struct BandStrip: View {
    var hz: Double
    var body: some View {
        let idx = Band.index(hz)
        HStack(spacing: 4) {
            ForEach(0..<5, id: \.self) { i in
                Text(Band.names[i])
                    .font(.braun(12, .bold))
                    .foregroundStyle(i == idx ? Color.onSel : Color.ink3)
                    .frame(width: 24, height: 20)
                    .background(RoundedRectangle(cornerRadius: 3).fill(i == idx ? Color.sel : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.edge.opacity(i == idx ? 0 : 1), lineWidth: 1))
            }
            Text(LS(Band.hints[idx])).font(.braun(10, .medium)).foregroundStyle(Color.ink)
                .padding(.leading, 4)
        }
    }
}

private struct BinauralPanel: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        Panel(title: L("脑波节拍"), subtitle: "BEAT") {
            HStack(spacing: 6) {
                LEDToggle(isOn: state.sound.binauralOn, label: L("启用")) { state.sound.binauralOn.toggle() }
                LEDToggle(isOn: state.sound.rampOn, label: L("渐进")) { state.sound.rampOn.toggle() }
                Rectangle().fill(Color.line).frame(width: 1, height: 18)
                SegSwitch(selection: $state.sound.beatMode, options: [L("双耳"), L("单耳"), L("等时")])
                    .help(L("双耳：左右耳各一个音，节拍由大脑合成，必须戴耳机。单耳：两个音混合后送入双耳，拍频是真实的声音起伏，皮层反应更强，可用扬声器。等时：单音按节拍频率脉冲，可用扬声器。"))
                Spacer(minLength: 0)
                Label(state.sound.beatMode == 0 ? L("需耳机") : L("可外放"), systemImage: state.sound.beatMode == 0 ? "headphones" : "hifispeaker")
                    .font(.braun(10)).foregroundStyle(Color.dim)
            }
            HStack(alignment: .top, spacing: 18) {
                Knob(value: $state.sound.beat, range: 0.5...45, isLog: true, label: L("目标节拍"), unit: " Hz",
                     decimals: 2, size: 72, reset: 10)
                Knob(value: $state.sound.rampStartBeat, range: 0.5...45, isLog: true, label: L("起始节拍"), unit: " Hz",
                     decimals: 1, reset: 12)
                    .disabled(!state.sound.rampOn)
                Knob(value: $state.sound.rampMinutes, range: 1...30, label: L("引导时长"), unit: L(" 分"), decimals: 0, reset: 5)
                    .disabled(!state.sound.rampOn)
                Spacer(minLength: 0)
            }
            .disabled(!state.sound.binauralOn)
            HStack {
                BandStrip(hz: state.effectiveBeat)
                Spacer()
                if state.sound.beatMode == 0 && state.speakerOutput {
                    Label(L("当前是扬声器输出，双耳节拍无效，请戴耳机或改用单耳/等时"), systemImage: "exclamationmark.triangle")
                        .font(.braun(10)).foregroundStyle(Color.warn).lineLimit(1)
                } else if state.sound.beatMode == 2 {
                    Text(String(format: L("%.1f Hz 单音脉冲"), state.sound.carrier))
                        .font(.braun(10)).foregroundStyle(Color.dim)
                } else {
                    Text(String(format: state.sound.beatMode == 0 ? "L %.1f  R %.1f Hz" : L("%.1f + %.1f Hz 混合"),
                                state.sound.carrier - state.effectiveBeat / 2, state.sound.carrier + state.effectiveBeat / 2))
                        .font(.braun(10)).foregroundStyle(Color.dim)
                }
            }
            .opacity(state.sound.binauralOn ? 1 : 0.4)
        }
    }
}

private struct LFOPanel: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        Panel(title: L("LFO 调制"), subtitle: "40 Hz GAMMA") {
            HStack {
                LEDToggle(isOn: state.sound.lfoOn, label: L("启用")) { state.sound.lfoOn.toggle() }
                Spacer()
                LEDToggle(isOn: abs(state.sound.lfoRate - 40) < 0.01, label: "40 Hz") {
                    state.sound.lfoRate = 40
                    state.sound.lfoOn = true
                }
            }
            HStack(alignment: .top, spacing: 16) {
                Knob(value: $state.sound.lfoRate, range: 1...80, isLog: true, label: L("速率"), unit: " Hz", decimals: 1, size: 72, reset: 40)
                Knob(value: $state.sound.lfoDepth, range: 0...1, label: L("深度"), reset: 0.7,
                     display: { String(format: "%.0f%%", $0 * 100) })
            }
            .frame(maxWidth: .infinity)
            .disabled(!state.sound.lfoOn)
            SegSwitch(selection: $state.sound.lfoShape, options: [L("正弦"), L("方波")])
        }
    }
}

private struct NoisePanel: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        Panel(title: L("噪声铺底"), subtitle: "NOISE") {
            VStack(alignment: .leading, spacing: 4) {
                SegSwitch(selection: $state.sound.noiseType, options: [L("关"), L("粉"), L("棕")])
            }
            Knob(value: $state.sound.noiseLevel, range: 0...1, label: L("电平"), size: 72, reset: 0.25,
                 display: { String(format: "%.0f%%", $0 * 100) })
                .frame(maxWidth: .infinity)
                .disabled(state.sound.noiseType == 0)
            Text(L("粉噪助眠 · 棕噪更沉")).font(.braun(10)).foregroundStyle(Color.dim)
        }
    }
}

// MARK: - 光

private struct LightPanel: View {
    @EnvironmentObject var state: AppState
    private let swatches: [(String, (Double, Double, Double))] = [
        (L("琥珀"), Library.amber), (L("暖白"), Library.warmWhite), (L("白"), Library.white),
        (L("绿"), Library.green), (L("青蓝"), Library.cyan), (L("余烬"), Library.ember),
    ]

    var body: some View {
        Panel(title: L("光"), subtitle: "LIGHT", accent: .lightAccent) {
            LightPreview(model: state.lightModel)
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay {
                    if !(state.isPlaying && state.light.on) {
                        Text(state.light.on ? L("开始播放后亮起") : L("光已关闭"))
                            .font(.braun(11)).foregroundStyle(Color.dim)
                    }
                }
            HStack {
                LEDToggle(isOn: state.light.on, label: L("启用"), accent: .lightAccent) { state.setLightOn(!state.light.on) }
                Spacer()
                Text([L("闭眼使用"), L("睁眼或闭眼"), L("睁眼或闭眼"), L("睁眼 · 头不动眼跟随"), L("睁眼 · 放松注视")][min(state.light.mode, 4)])
                    .font(.braun(10)).foregroundStyle(Color.dim)
            }
            SegSwitch(selection: $state.light.mode, options: [L("频闪"), L("呼吸"), L("常亮"), L("双侧"), L("分形")], accent: .lightAccent)
            knobs
            if state.light.mode == 1 {
                SegSwitch(selection: $state.light.breathPattern, options: BreathMath.names, accent: .lightAccent)
                LEDToggle(isOn: state.light.breathAudio, label: L("声音随呼吸起伏（可闭眼）"), accent: .lightAccent) {
                    state.light.breathAudio.toggle()
                }
            }
            if state.light.mode == 3 {
                LEDToggle(isOn: state.light.bilateralAudio, label: L("声音同步左右交替（需耳机）"), accent: .lightAccent) {
                    state.light.bilateralAudio.toggle()
                }
            }
            if state.light.mode == 0 {
                HStack(spacing: 6) {
                    Text(L("波形")).font(.braun(10)).foregroundStyle(Color.etched)
                    SegSwitch(selection: $state.light.shape, options: [L("柔和正弦"), L("方波")], accent: .lightAccent)
                }
                HStack(spacing: 6) {
                    Text(L("同步")).font(.braun(10)).foregroundStyle(Color.etched)
                    SegSwitch(selection: $state.light.sync, options: [L("手动"), L("随节拍"), L("随 LFO")], accent: .lightAccent)
                }
            }
            HStack(spacing: 8) {
                ForEach(swatches, id: \.0) { s in
                    let c = s.1
                    let sel = abs(state.light.r - c.0) + abs(state.light.g - c.1) + abs(state.light.b - c.2) < 0.01
                    Button {
                        state.light.r = c.0; state.light.g = c.1; state.light.b = c.2
                    } label: {
                        Circle().fill(Color(.sRGB, red: c.0, green: c.1, blue: c.2, opacity: 1))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().stroke(Color.edge, lineWidth: 1))
                            .overlay(Circle().stroke(sel ? Color.ink : Color.clear, lineWidth: 1.5).padding(-4))
                    }
                    .buttonStyle(.plain).help(s.0)
                }
                Spacer()
                Button { state.enterFullscreen() } label: {
                    Label(L("全屏"), systemImage: "arrow.up.left.and.arrow.down.right").font(.braun(11, .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.key))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.edge, lineWidth: 1))
                        .foregroundStyle(Color.ink)
                }
                .buttonStyle(.plain).help(L("全屏光疗（⌘L）· 任意键或点击退出"))
            }
            status
            Spacer(minLength: 0)
        }
    }

    private var breathSummary: String {
        let b = state.light.breathTiming
        var parts = [String(format: L("吸 %.1f"), b.inhale)]
        if b.hold1 > 0 { parts.append(String(format: L("停 %.0f"), b.hold1)) }
        parts.append(String(format: L("呼 %.1f"), b.exhale))
        if b.hold2 > 0 { parts.append(String(format: L("停 %.0f"), b.hold2)) }
        let tips = [L("共振呼吸：证据最充分，提高心率变异性"), L("等长呼吸"), L("叹息式：吸—再补吸—长呼；随机试验中优于正念冥想"),
                    L("箱式呼吸：吸-停-呼-停各 4 秒"), L("4-7-8：证据有限，屏息不适请停止")]
        return parts.joined(separator: " · ") + String(format: L(" 秒（每分钟 %.1f 次）\n"), 60 / b.total) + tips[min(state.light.breathPattern, 4)]
    }

    @ViewBuilder private var knobs: some View {
        HStack(alignment: .top, spacing: 14) {
            switch state.light.mode {
            case 0:
                if state.light.sync == 0 {
                    Knob(value: $state.light.freq, range: 1...60, isLog: true, label: L("频率"), unit: " Hz", decimals: 1,
                         size: 72, accent: .lightAccent, reset: 10)
                } else {
                    Knob(value: .constant(state.lightFreq), range: 1...60, isLog: true, label: L("频率（同步）"), unit: " Hz",
                         decimals: 1, size: 72, accent: .lightAccent)
                        .disabled(true)
                }
                Knob(value: $state.light.depth, range: 0...1, label: L("对比度"), accent: .lightAccent, reset: 0.6,
                     display: { String(format: "%.0f%%", $0 * 100) })
                if state.light.shape == 1 {
                    Knob(value: $state.light.duty, range: 0.1...0.9, label: L("占空比"), accent: .lightAccent, reset: 0.5,
                         display: { String(format: "%.0f%%", $0 * 100) })
                }
            case 1:
                Knob(value: $state.light.breathsPerMin, range: 3...12, label: L("呼吸/分钟"), decimals: 1, size: 72,
                     accent: .lightAccent, reset: 5.5)
                    .disabled(state.light.breathPattern >= 2)
                Knob(value: $state.light.depth, range: 0...1, label: L("起伏"), accent: .lightAccent, reset: 0.75,
                     display: { String(format: "%.0f%%", $0 * 100) })
            case 3:
                Knob(value: $state.light.sweepHz, range: 0.3...2, label: L("往返/秒"), unit: " Hz", decimals: 2, size: 72,
                     accent: .lightAccent, reset: 1.0)
            case 4:
                Knob(value: $state.light.fractalD, range: 1.1...1.9, label: L("分形维数 D"), decimals: 2, size: 72,
                     accent: .lightAccent, reset: 1.4)
            default:
                EmptyView()
            }
            Knob(value: $state.light.brightness, range: 0.05...1, label: L("亮度"), accent: .lightAccent, reset: 0.7,
                 display: { String(format: "%.0f%%", $0 * 100) })
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var status: some View {
        let fps = LightMath.screenFPS
        VStack(alignment: .leading, spacing: 3) {
            if state.light.mode == 0 {
                let f = state.lightFreq
                let actual = LightMath.actual(f, shape: state.light.shape, fps: fps)
                Text(String(format: L("显示器 %.0f Hz · 实际呈现 %.2f Hz"), fps, actual))
                    .font(.braun(10)).foregroundStyle(Color.dim)
                if abs(actual - f) / f > 0.03 {
                    Label(String(format: L("此显示器无法精确呈现 %.1f Hz（上限 %.0f Hz）"), f, fps / 2), systemImage: "exclamationmark.triangle")
                        .font(.braun(10)).foregroundStyle(Color.warn)
                }
                if state.light.sync != 0 && abs(actual - f) / f <= 0.03 {
                    Text(L("与声音相位锁定 · 开始 20 秒内对比度渐入")).font(.braun(10)).foregroundStyle(Color.ink)
                } else {
                    Text(L("开始 20 秒内对比度渐入")).font(.braun(10)).foregroundStyle(Color.dim)
                }
                if actual >= 15 && actual <= 25 {
                    Label(L("15–25 Hz 是光敏性癫痫风险最高的频段"), systemImage: "exclamationmark.triangle.fill")
                        .font(.braun(10)).foregroundStyle(Color.warn)
                }
            } else if state.light.mode == 1 {
                Text(breathSummary).font(.braun(10)).foregroundStyle(Color.dim)
            } else if state.light.mode == 3 {
                Text(L("EMDR 式双侧眼动，建议全屏。约 30 秒一组，中间闭眼休息。\n若勾起强烈情绪请停止；创伤处理请找持证治疗师。"))
                    .font(.braun(10)).foregroundStyle(Color.dim)
            } else if state.light.mode == 4 {
                let d = state.light.fractalD
                Text(d >= 1.3 && d <= 1.5 ? L("D 1.3–1.5：实验中减压效果最好的中等复杂度")
                                           : (d < 1.3 ? L("D < 1.3：图案偏简单平滑") : L("D > 1.5：图案偏繁复，放松效果下降")))
                    .font(.braun(10)).foregroundStyle(d >= 1.3 && d <= 1.5 ? Color.ink : Color.dim)
            }
        }
    }
}

// MARK: - 走带

private struct TransportPanel: View {
    @EnvironmentObject var state: AppState
    @State private var showNote = false

    private func clock(_ s: Double) -> String { String(format: "%02d:%02d", Int(s) / 60, Int(s) % 60) }

    var body: some View {
        Panel(title: L("会话"), subtitle: "SESSION") {
            HStack(alignment: .center, spacing: 14) {
                Button { state.toggle() } label: {
                    ZStack {
                        Circle().fill(Color.sound)
                            .shadow(color: .black.opacity(0.18), radius: 3, x: 0, y: 2)
                        Image(systemName: state.isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Color.onAccent)
                            .offset(x: state.isPlaying ? 0 : 2)
                    }
                    .frame(width: 74, height: 74)
                }
                .buttonStyle(.plain).help(L("开始 / 停止（⌘↩）"))

                VStack(alignment: .leading, spacing: 4) {
                    Text(clock(state.elapsed) + (state.minutes > 0 ? " / " + clock(state.minutes * 60) : " / ∞"))
                        .font(.braun(20, .semibold))
                        .foregroundStyle(Color.onDisplay)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.display))
                        .fixedSize()
                    HStack(spacing: 8) {
                        if state.sound.binauralOn {
                            Text(String(format: L("节拍 %.2f Hz"), state.effectiveBeat))
                                .font(.braun(10)).foregroundStyle(Color.dim)
                        }
                        Button { showNote = true } label: {
                            Label(L("设计依据"), systemImage: "info.circle").font(.braun(10))
                        }
                        .buttonStyle(.plain).foregroundStyle(Color.etched)
                        .popover(isPresented: $showNote) {
                            Text(state.currentPreset.map { LS($0.note) } ?? L("你已手动调整参数。可点右上方「存为预设」保存。"))
                                .font(.braun(12)).lineSpacing(3).padding(14).frame(width: 380)
                        }
                    }
                }
                .frame(width: 178, alignment: .leading)

                Knob(value: $state.minutes, range: 0...90, label: L("时长"), size: 50, reset: 15,
                     display: { $0 < 0.5 ? "∞" : String(format: L("%.0f 分"), $0) })
                Knob(value: $state.master, range: 0...1, label: L("主音量"), size: 50, reset: 0.45,
                     display: { String(format: "%.0f%%", $0 * 100) })

                Scope(engine: state.engine, playing: state.isPlaying)
                    .frame(width: 176, height: 92)
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - 说明页

private struct SafetySheet: View {
    static let safetyText = """
    **频闪光可能诱发癫痫发作。** 如果你或直系亲属有癫痫、光敏性癫痫、不明原因的抽搐或晕厥史，请不要启用光的频闪功能。

    • 使用中出现头晕、恶心、视物异常、肌肉抽动或任何不适，请立即闭眼并移开视线，按任意键退出。
    • 偏头痛患者、孕期、正在服用降低癫痫阈值的药物者，请先咨询医生。
    • 双耳节拍需佩戴耳机，音量保持在舒适的低水平。
    • 请勿在驾驶或操作机械时使用。

    本软件用于放松与冥想体验，**不是医疗器械**，不能诊断、治疗或预防任何疾病。
    """
    @EnvironmentObject var state: AppState
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L("使用前请阅读"), systemImage: "exclamationmark.triangle.fill")
                .font(.braun(17, .bold)).foregroundStyle(Color.warn)
            Text(.init(LS(Self.safetyText)))
            .font(.braun(12.5)).lineSpacing(3)
            HStack {
                Button(L("只使用声音")) { state.showSafety = false }
                Spacer()
                Button(L("我已了解，启用光")) { state.acceptSafety() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(26).frame(width: 520)
    }
}

private struct InfoSheet: View {
    @EnvironmentObject var state: AppState
    private let items: [(String, String)] = [
        (L("40 Hz 伽马刺激（GENUS）"),
         L("MIT 的研究显示 40 Hz 的声 + 光同步刺激可在小鼠诱发伽马振荡并促进清除（Iaccarino 2016；Martorell 2019；Murdock 2024）。人体方面，2026 年 11 月公布的 III 期 HOPE 试验（673 人，12 个月）未达主要终点，仅轻度患者亚组有探索性获益，且癫痫发作率 0.9% 对假刺激组 0.3%。因此本软件把 40 Hz 作为提神体验提供：LFO 对载波做 40 Hz 调幅，光可锁定同一频率。")),
        (L("双耳节拍"),
         L("左右耳频率差由脑干合成为节拍。系统综述显示对焦虑、睡眠、注意的效应量约 SMD 0.3–0.6，但研究设计差异大；脑电「夹带」证据不一致。载波与节拍没有数学关系，按目的选：低于约 1000 Hz 才有节拍感，较低载波的皮层反应更强（250 Hz > 1000 Hz，Pratt 2009/2010），节拍越快载波需越高才能融合，音越低越沉静；据此深睡用 100–150 Hz、放松约 200 Hz、伽马 340–440 Hz。谐波在双耳保持一致以免干扰节拍，并提供从清醒频段平滑下行到目标频段的渐进引导。")),
        (L("频闪光"),
         L("闭眼频闪研究中，10 Hz（α）规律频闪产生最强的沉浸、几何视像与放松感（Bartossek 2021；Amaya 2023；Montgomery 2024）。默认使用柔和正弦调制与中等对比度；方波按显示器帧数对齐以保证频率精确。不提供 15–25 Hz 的预设。")),
        (L("图案：分形与双侧眼动"),
         L("分形：维数 D≈1.3–1.5 的图案在实验中降低皮肤电等应激指标并增强 α 脑波（Taylor 2006；Hagerhall 2008/2015），属实验室证据。双侧眼动：取自 EMDR，该疗法被 WHO 与 NICE 推荐用于创伤后应激，眼动成分有中等附加效应（Lee & Cuijpers 2013）；临床证据来自治疗师主导的完整疗程，自助使用不能等同。两种图案都不闪烁，没有光敏风险。")),
        (L("呼吸模式"),
         L("共振呼吸：每分钟约 5.5–6 次、吸 4 : 呼 6 的慢呼吸能最大化心率变异性，是这里证据最充分的放松手段。叹息式：随机对照试验（Balban 2023）中每天 5 分钟，改善情绪的效果优于正念冥想和箱式呼吸。4-7-8 证据有限。光圈和声音起伏用同一个时钟，可以闭眼只听声音跟随。")),
        (L("节拍方式：双耳 / 单耳 / 等时"),
         L("脑电研究（Orozco Perez 2020）显示单耳节拍对皮层的夹带强于双耳节拍，且不需要耳机。等时脉冲在成熟软件中很常见，但缺少与前两者的直接脑电对比。检测到扬声器输出时，界面会提示双耳节拍无效。")),
        (L("声光相位锁定与软启动"),
         L("40 Hz 临床方案中声与光是同步给出的，剂量为每天 1 小时。光选择“随 LFO”或“随节拍”时，会按声音时钟外推相位，与声音锁定。频闪的对比度在开始 20 秒内渐入，避免突然的强刺激。")),
        (L("音乐与节拍调制"),
         L("十首原创曲（house / techno / ambient），每首有主题、副题、间奏、高潮四个内容不同的段落，各 8 条分轨；按曲式接起来，一轮约 6 分钟才重复。也可以导入自己的音频文件。音乐是独立于目标的选择：★ 只是推荐（推荐的依据是唤醒度匹配——睡眠与呼吸类配慢而无鼓的曲子，专注与提神配快的；这是通行做法，我没有找到针对电子音乐的对照研究）。节拍频率会对音乐中有音高的分轨做调幅。依据：Woods 等 2024（Communications Biology）发现给音乐加上快速调幅能改善注意力有困难者的持续注意，β 频段效果最好；该研究约 40 人，作者与 Brain.fm 有关联，其他频段和用途没有同等证据。纯音层的音高会跟随曲子的调，以免不协和。音乐用 a-music 项目的引擎渲染。")),
        (L("会话记录"),
         L("开始前和结束后各记录一次 0–10 的主观紧张度（SUDS，临床放松训练和 EMDR 的常用量表），用来观察哪种方案对你有效。记录只保存在本机，可导出 CSV。")),
        (L("噪声与传统频率"),
         L("粉噪在睡眠研究中用得最多。Solfeggio（528 Hz 等）、432 Hz、舒曼 7.83 Hz 属传统或流行体系，特定功效缺乏严格证据，在界面中已单独标注。")),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("研究依据与安全")).font(.braun(17, .bold))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(items, id: \.0) { it in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(it.0).font(.braun(13, .semibold)).foregroundStyle(Color.ink)
                            Text(it.1).font(.braun(12)).lineSpacing(3).foregroundStyle(.secondary)
                        }
                    }
                    Text(L("本软件不是医疗器械。有癫痫或光敏史者请勿使用频闪。"))
                        .font(.braun(12, .semibold)).foregroundStyle(Color.warn)
                }
            }
            HStack {
                Button(L("重新查看安全须知")) { state.showInfo = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { state.showSafety = true } }
                Spacer()
                Button(L("关闭")) { state.showInfo = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 600, height: 560)
    }
}

// MARK: - 评分与记录

private struct RatingSheet: View {
    @EnvironmentObject var state: AppState
    var title: String
    var prompt: String
    var allowDisable: Bool
    var done: (Int?) -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(title).font(.braun(15, .bold))
            Text(prompt).font(.braun(13))
            HStack(spacing: 6) {
                ForEach(0...10, id: \.self) { n in
                    Button { done(n) } label: {
                        Text("\(n)").font(.braun(14, .semibold))
                            .frame(width: 34, height: 34)
                            .background(RoundedRectangle(cornerRadius: 6).fill(
                                Color(.sRGB, red: 0.25 + 0.06 * Double(n), green: 0.55 - 0.03 * Double(n), blue: 0.35 - 0.015 * Double(n), opacity: 1)))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Text(L("0 完全平静")).font(.braun(10)).foregroundStyle(.secondary)
                Spacer()
                Text(L("10 极度紧张")).font(.braun(10)).foregroundStyle(.secondary)
            }
            HStack {
                if allowDisable {
                    Button(L("不再询问")) { state.trackRatings = false; done(nil) }
                }
                Spacer()
                Button(L("跳过")) { done(nil) }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22).frame(width: 480)
    }
}

private struct HistorySheet: View {
    @EnvironmentObject var state: AppState

    private var week: [SessionRecord] { state.sessions.filter { $0.date > Date().addingTimeInterval(-7 * 86400) } }
    private var flickerToday: Double {
        state.sessions.filter { $0.flicker && Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.seconds } / 60
    }
    /// 每个预设的平均紧张度变化（只统计前后都评分的会话）
    private var byPreset: [(String, Int, Double)] {
        var d: [String: [Double]] = [:]
        for r in state.sessions { if let a = r.pre, let b = r.post { d[r.preset, default: []].append(Double(b - a)) } }
        return d.map { ($0.key, $0.value.count, $0.value.reduce(0, +) / Double($0.value.count)) }.sorted { $0.2 < $1.2 }
    }
    private static var df: DateFormatter { let f = DateFormatter(); f.dateFormat = LS("M月d日 HH:mm"); return f }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("会话记录")).font(.braun(17, .bold))
            HStack(spacing: 18) {
                stat(L("近 7 天"), L("\(week.count) 次"))
                stat(L("近 7 天时长"), String(format: L("%.0f 分钟"), week.reduce(0) { $0 + $1.seconds } / 60))
                stat(L("今日频闪"), String(format: L("%.0f 分钟"), flickerToday))
                Spacer()
                Toggle(L("开始前/结束后询问紧张度"), isOn: $state.trackRatings).font(.braun(11))
            }
            if !byPreset.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("各方案的平均紧张度变化（结束后 − 开始前，负数表示下降）"))
                        .font(.braun(11, .semibold)).foregroundStyle(.secondary)
                    ForEach(byPreset, id: \.0) { p in
                        HStack {
                            Text(LS(p.0)).frame(width: 130, alignment: .leading)
                            Text(String(format: "%+.1f", p.2)).font(.braun(12, .semibold))
                                .foregroundStyle(p.2 < 0 ? Color.green : (p.2 > 0 ? Color.orange : Color.secondary))
                                .frame(width: 50, alignment: .trailing)
                            Text(L("\(p.1) 次")).foregroundStyle(.secondary)
                        }
                        .font(.braun(12))
                    }
                    Text(L("次数少时差异多半是偶然，仅供自我观察，不构成疗效证据。")).font(.braun(10)).foregroundStyle(.secondary)
                }
            }
            Divider()
            if state.sessions.isEmpty {
                Text(L("还没有记录。超过 1 分钟的会话会被记下。")).font(.braun(12)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(state.sessions) { r in
                            HStack {
                                Text(Self.df.string(from: r.date)).frame(width: 110, alignment: .leading).foregroundStyle(.secondary)
                                Text(LS(r.preset)).frame(width: 130, alignment: .leading)
                                Text(String(format: L("%.0f 分钟"), r.seconds / 60)).frame(width: 60, alignment: .trailing)
                                Text("\(r.pre.map(String.init) ?? "–") → \(r.post.map(String.init) ?? "–")")
                                    .font(.braun(12)).frame(width: 70, alignment: .trailing)
                                if r.flicker { Text(L("频闪")).font(.braun(10)).foregroundStyle(Color.warn) }
                                Spacer()
                            }
                            .font(.braun(12)).padding(.vertical, 5)
                            .contextMenu { Button(L("删除这条记录"), role: .destructive) { state.deleteSession(r) } }
                            Divider().opacity(0.3)
                        }
                    }
                }
            }
            HStack {
                Button(L("导出 CSV…")) { state.exportCSV() }.disabled(state.sessions.isEmpty)
                Spacer()
                Button(L("关闭")) { state.showHistory = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 640, height: 540)
    }

    private func stat(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.braun(10)).foregroundStyle(.secondary)
            Text(v).font(.braun(15, .semibold)).foregroundStyle(Color.ink)
        }
    }
}
