import SwiftUI

/// 简洁面板：选目标 → 选时长 → 播放。所有细节参数都在“研究面板”里。
struct SimpleView: View {
    @EnvironmentObject var state: AppState

    static var info: [String: (icon: String, blurb: String)] { [
        "alpha": ("leaf.fill", L("放下紧绷，安静下来")),
        "theta": ("sparkles", L("向内，进入冥想")),
        "deep": ("water.waves", L("半梦半醒的深层放松")),
        "sleep": ("moon.stars.fill", L("睡前，慢慢沉下去")),
        "gamma": ("bolt.fill", L("提神，40 Hz 声光")),
        "focus": ("scope", L("工作学习时保持专注")),
        "breath": ("wind", L("跟着光慢呼吸")),
        "sigh": ("lungs.fill", L("5 分钟快速减压")),
        "angel": ("tuningfork", L("高频音叉，清亮延音")),
        "fractal": ("circle.hexagongrid.fill", L("看着图案放空")),
        "bilateral": ("arrow.left.arrow.right", L("眼睛跟随光点左右移动")),
        "bowl": ("bell.fill", L("颂钵泛音")),
        "schumann": ("globe.asia.australia.fill", L("7.83 Hz 的安静引导")),
    ] }

    @State private var showPlaylist = false
    @State private var doomed: Preset?
    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L("程序")).font(.braun(12, .bold)).foregroundStyle(Color.ink)
                    Text(L("今天想要什么？")).font(.braun(11)).foregroundStyle(Color.ink3)
                }
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(Array(state.allPresets.enumerated()), id: \.element.id) { i, p in
                            GoalCard(index: i + 1, preset: p, selected: state.currentPresetID == p.id) { state.apply(p) }
                                .contextMenu { if !p.builtIn { Button(L("删除「\(LS(p.name))」"), role: .destructive) { doomed = p } } }
                        }
                    }
                    .padding(.bottom, 4)
                }
            }
            .frame(width: 400)
            .alert(L("删除「\(doomed.map { LS($0.name) } ?? "")」？"), isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } })) {
                Button(L("删除"), role: .destructive) { if let p = doomed { state.deleteUserPreset(p) }; doomed = nil }
                Button(L("取消"), role: .cancel) { doomed = nil }
            } message: { Text(L("它带来的曲子也会从本机删掉。原来的 healing 文件不受影响，以后可以重新装载。")) }

            VStack(spacing: 12) {
                stage.overlay { if CommandLine.arguments.contains("--show-playlist") { playlistSheet.fixedSize() } }   // 只给界面截图自测用
                controls
            }
        }
    }

    // MARK: 舞台（显示窗）

    private var stage: some View {
        ZStack {
            LightPreview(model: state.lightModel)
            if !(state.isPlaying && state.light.on) {
                Color.display
                Grille(color: (Skin.current.glow > 0 ? Color.sel : Color.white).opacity(Skin.current.glow > 0 ? 0.16 : 0.07)).padding(24)
            }
            VStack(spacing: 14) {
                Spacer()
                if !state.isPlaying {
                    Text(state.currentPreset.map { LS($0.name) } ?? L("自定义")).font(.braun(34, .light)).foregroundStyle(Color.onDisplay)
                    Text(subtitle).font(.braun(12)).foregroundStyle(Color.ink3)
                }
                Button { state.toggle() } label: {
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.22), lineWidth: 1.5)
                        Circle().trim(from: 0, to: progress).rotation(.degrees(-90))
                            .stroke(Color.onDisplay, style: StrokeStyle(lineWidth: 1.5, lineCap: .butt))
                        Circle().fill(Color.sound).padding(9).glow(Color.sound, 16)
                        Image(systemName: state.isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 26, weight: .bold)).foregroundStyle(Color.onAccent)
                            .offset(x: state.isPlaying ? 0 : 2)
                    }
                    .frame(width: 104, height: 104)
                }
                .buttonStyle(.plain)
                Text(timeText).font(.braun(15, .medium)).foregroundStyle(Color.onDisplay)
                if state.activeSession != nil, state.sessionSteps.indices.contains(state.stepIndex) {
                    HStack(spacing: 12) {
                        Button { state.goStep(state.stepIndex - 1) } label: { Image(systemName: "backward.end.fill").font(.system(size: 10)) }
                            .buttonStyle(.plain).disabled(state.stepIndex == 0)
                        Text("\(state.stepIndex + 1) / \(state.sessionSteps.count)  \(state.sessionSteps[state.stepIndex].name)")
                            .font(.braun(12))
                        Button { state.goStep(state.stepIndex + 1) } label: { Image(systemName: "forward.end.fill").font(.system(size: 10)) }
                            .buttonStyle(.plain).disabled(state.stepIndex + 1 >= state.sessionSteps.count)
                    }
                    .foregroundStyle(Color.onDisplay.opacity(0.85))
                }
                if state.isPlaying, state.musicActive, let t = state.currentTrack, t.file != nil {
                    Text(LS(t.name)).font(.braun(11)).foregroundStyle(Color.onDisplay.opacity(0.6))
                } else if state.isPlaying, !state.section.isEmpty, let t = state.currentTrack {
                    Text("\(LS(t.name)) · \(LS(t.style)) · \(LS(state.section))").font(.braun(11)).foregroundStyle(Color.onDisplay.opacity(0.6))
                }
                Spacer()
            }
            .shadow(color: .black.opacity(state.isPlaying && state.light.on ? 0.5 : 0), radius: 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Skin.current.glass ? Color.line : Color.clear, lineWidth: 1))
    }

    private var subtitle: String {
        if state.activeSession != nil { return L("\(state.sessionSteps.count) 个阶段 · \(state.sessionSongCount) 首 · \(Int(state.totalSeconds / 60)) 分钟") }
        guard let p = state.currentPreset else { return L("你在研究面板里调整过参数") }
        return SimpleView.info[p.id]?.blurb ?? p.tag
    }
    private var progress: Double {
        guard state.isPlaying, state.totalSeconds > 0 else { return 0 }
        return min(1, state.totalElapsed / state.totalSeconds)
    }
    private var timeText: String {
        func c(_ s: Double) -> String { String(format: "%02d:%02d", Int(s) / 60, Int(s) % 60) }
        return c(state.totalElapsed) + " / " + (state.totalSeconds > 0 ? c(state.totalSeconds) : "∞")
    }

    // MARK: 控制台

    private func rowLabel(_ t: String) -> some View {
        Text(LS(t)).font(.braun(11)).foregroundStyle(Color.ink2).frame(width: 52, alignment: .leading).lineLimit(1).minimumScaleFactor(0.8)
    }
    private var rule: some View { Rectangle().fill(Color.line).frame(height: 1) }
    private func vrule() -> some View { Rectangle().fill(Color.line).frame(width: 1, height: 18) }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.activeSession != nil {
                HStack(spacing: 8) {
                    rowLabel(L("阶段"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(state.sessionSteps.enumerated()), id: \.offset) { i, s in
                                Chip(label: "\(i + 1)  \(LS(s.name))", detail: i == state.stepIndex ? L("\(LS(s.tag)) · \(Int(s.minutes)) 分") : L("\(Int(s.minutes)) 分"), selected: i == state.stepIndex) { state.goStep(i) }
                            }
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    rowLabel(L("时长"))
                    ForEach([5, 10, 15, 20, 30, 45, 60], id: \.self) { m in
                        Chip(label: L("\(m) 分"), selected: Int(state.minutes.rounded()) == m) { state.minutes = Double(m) }
                    }
                    Spacer(minLength: 0)
                }
            }
            rule
            HStack(spacing: 8) {
                rowLabel(L("歌单"))
                // 这一行只显示正在放的那首；点开是完整歌单
                let cur = state.currentTrack
                Chip(label: state.music.on ? (cur.map { LS($0.name) } ?? L("曲子缺失")) : L("无音乐"),
                     detail: state.music.on ? cur.map { LS($0.style) } : nil, selected: state.music.on, icon: "music.note") { showPlaylist = true }
                    .popover(isPresented: $showPlaylist, arrowEdge: .top) { playlistSheet }
                Chip(label: L("歌单 · \(state.activeSession != nil ? state.sessionSongCount : (state.music.playlist ?? []).count) 首"),
                     selected: false, icon: "list.bullet") { showPlaylist = true }
                if state.musicPinned && state.activeSession == nil {
                    Text(L("你自己选了曲子，换程序不会被替换。")).font(.braun(10.5)).foregroundStyle(Color.ink3)
                    Button(L("恢复程序的歌单")) { state.followRecommended() }.buttonStyle(.plain)
                        .font(.braun(10.5, .medium)).foregroundStyle(Color.ink).underline()
                }
                Spacer(minLength: 0)
            }
            rule
            HStack(spacing: 22) {
                slider(L("音量"), $state.master)
                slider(L("能量"), $state.music.intensity).disabled(!state.music.on).opacity(state.music.on ? 1 : 0.4)
                    .help(L("能量越高，鼓和主奏出现得越多；调低就只剩铺垫。"))
            }
            rule
            HStack(spacing: 6) {
                rowLabel(L("光"))
                Chip(label: state.light.on ? L("开") : L("关"), selected: state.light.on, dot: .lightAccent) { state.setLightOn(!state.light.on) }
                Chip(label: L("全屏"), selected: false, icon: "arrow.up.left.and.arrow.down.right") { state.enterFullscreen() }
                Spacer()
                if state.sound.binauralOn && state.sound.beatMode == 0 && state.speakerOutput {
                    Label(L("现在是扬声器，双耳节拍听不到"), systemImage: "exclamationmark.triangle").font(.braun(11)).foregroundStyle(Color.warn)
                    Chip(label: L("改用单耳节拍"), selected: false) { state.sound.beatMode = 1 }
                } else if state.sound.binauralOn && state.sound.beatMode == 0 {
                    Label(L("请戴耳机"), systemImage: "headphones").font(.braun(11)).foregroundStyle(Color.ink2)
                }
            }
            // 用 healing 文件时显示当前阶段自己的说明（这一段做什么），否则显示预设的说明
            if let note = (state.activeSession != nil && state.sessionSteps.indices.contains(state.stepIndex)
                           ? state.sessionSteps[state.stepIndex].note : state.currentPreset?.note) {
                rule
                Text(LS(note)).font(.braun(11.5)).foregroundStyle(Color.ink2).lineSpacing(3)
                    .lineLimit(4).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.surface))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.line, lineWidth: 1))
    }

    /// 完整歌单。healing 文件：每个阶段一组；内置程序：这个程序的歌单一组，其余曲子一组
    private var playlistGroups: [(stage: Int?, title: String, detail: String, songs: [String])] {
        if state.activeSession != nil {
            return state.sessionSteps.enumerated().map { k, st in
                (k, "\(k + 1)  \(LS(st.name))", L("\(LS(st.tag)) · \(Int(st.minutes)) 分"), st.music?.playlist ?? [])
            }
        }
        let own = state.music.playlist ?? []
        let rest = state.tracks.map { $0.id }.filter { !own.contains($0) }
        var g: [(Int?, String, String, [String])] = []
        if !own.isEmpty { g.append((nil, L("这个程序的歌单"), L("按顺序播放，平分时长"), own)) }
        g.append((nil, L("其他曲子"), L("点一首就固定用它"), rest))
        return g
    }

    private var playlistSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(playlistGroups.enumerated()), id: \.offset) { _, grp in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(grp.title).font(.braun(12, .bold)).foregroundStyle(Color.ink)
                            Text(grp.detail).font(.braun(11)).foregroundStyle(Color.ink3)
                        }
                        Rectangle().fill(Color.line).frame(height: 1)
                        ForEach(Array(grp.songs.enumerated()), id: \.offset) { n, id in
                            let on = (grp.stage == nil || grp.stage == state.stepIndex) && state.music.on && state.music.track == id
                            if let t = state.tracks.first(where: { $0.id == id }) {
                                Button {
                                    if let k = grp.stage { state.playSong(id, stage: k) }
                                    else if (state.music.playlist ?? []).contains(id) { state.playSong(id) }
                                    else { var m = state.music; m.track = id; m.on = true; m.playlist = nil; state.music = m }
                                } label: {
                                    HStack(spacing: 10) {
                                        Circle().fill(on ? Color.sound : Color.clear).frame(width: 6, height: 6).glow(on ? Color.sound : .clear, 4)
                                        Text("\(n + 1)").font(.braun(11)).foregroundStyle(Color.ink3).frame(width: 18, alignment: .leading)
                                        Text(LS(t.name)).font(.braun(13, on ? .bold : .medium)).foregroundStyle(Color.ink)
                                        Spacer(minLength: 16)
                                        Text(t.file != nil ? L("我的曲子") : "\(LS(t.style)) · \(Int(t.bpm)) BPM · \(t.key) \(t.scale)").font(.braun(11)).foregroundStyle(Color.ink3)
                                    }
                                    .padding(.vertical, 6).padding(.horizontal, 6)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(on ? Color.key : Color.clear))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .contextMenu { if t.file != nil || t.dir != nil { Button(L("移除这首曲子")) { state.removeTrack(t) } } }
                            } else {
                                Text(L("曲子缺失")).font(.braun(11)).foregroundStyle(Color.warn).padding(.vertical, 6).padding(.leading, 22)
                                    .help(L("这首曲子不在本机上，请重新装载这个 healing 文件"))
                            }
                        }
                    }
                }
                HStack(spacing: 18) {
                    Button { state.music.on.toggle() } label: {
                        Text(state.music.on ? L("关掉音乐") : L("打开音乐")).font(.braun(11, .medium)).foregroundStyle(Color.ink).underline()
                    }
                    .buttonStyle(.plain)
                    if state.activeSession == nil {
                        Button { showPlaylist = false; state.importTrackPanel() } label: {
                            Text(L("导入曲子…")).font(.braun(11, .medium)).foregroundStyle(Color.ink).underline()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(18)
        }
        .frame(width: 480).frame(maxHeight: 560)
        .background(Color.surface)
    }

    private func slider(_ title: String, _ value: Binding<Double>) -> some View {
        HStack(spacing: 8) {
            rowLabel(title)
            BraunSlider(value: value)
            Text(String(format: "%.0f", value.wrappedValue * 100)).font(.braun(12, .medium))
                .foregroundStyle(Color.ink).frame(width: 30, alignment: .trailing)
        }
    }
}

private struct GoalCard: View {
    var index: Int
    var preset: Preset
    var selected: Bool
    var action: () -> Void
    var body: some View {
        let info = SimpleView.info[preset.id]
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(String(format: "%02d", index)).font(.braun(10, .medium)).foregroundStyle(selected ? Color.onSel.opacity(0.6) : Color.ink3)
                    Spacer()
                    Circle().fill(selected ? Color.sound : (preset.steps != nil ? Color.ink : Color.clear)).frame(width: 6, height: 6)
                }
                Spacer(minLength: 0)
                Text(LS(preset.name)).font(.braun(14, .medium)).foregroundStyle(selected ? Color.onSel : Color.ink)
                Text(preset.steps.map { L("\($0.count) 个阶段 · \(Set($0.flatMap { $0.music?.playlist ?? [] }).count) 首 · \(Int($0.reduce(0) { $0 + $1.minutes })) 分钟") } ?? info?.blurb ?? LS(preset.tag))
                    .font(.braun(11)).foregroundStyle(selected ? Color.onSel.opacity(0.7) : Color.ink2).lineLimit(2).multilineTextAlignment(.leading)
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 5).fill(selected ? Color.sel : Color.key).glow(selected ? Color.sel : .clear, 8))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.edge.opacity(selected ? 0 : 1), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// 小按键：选中 = 黑底白字
private struct Chip: View {
    var label: String
    var detail: String? = nil
    var selected: Bool
    var icon: String? = nil
    var dot: Color? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let dot { Circle().fill(selected ? dot : Color.edge).frame(width: 6, height: 6) }
                if let icon { Image(systemName: icon).font(.system(size: 9, weight: .medium)) }
                Text(LS(label)).font(.braun(12, .medium))
                if let detail { Text(LS(detail)).font(.braun(11)).foregroundStyle(selected ? Color.onSel.opacity(0.65) : Color.ink3) }
            }
            .foregroundStyle(selected ? Color.onSel : Color.ink)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 4).fill(selected ? Color.sel : Color.key).glow(selected ? Color.sel : .clear, 6))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.edge.opacity(selected ? 0 : 1), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// 研究面板里的音乐面板
struct MusicPanel: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        Panel(title: L("音乐"), subtitle: "MUSIC · HOUSE / TECHNO") {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        LEDToggle(isOn: state.music.on, label: L("启用")) { state.music.on.toggle() }
                        Menu {
                            ForEach(state.tracks) { t in
                                Button(t.file != nil ? L("\(LS(t.name)) · 我的曲子") : "\(LS(t.name)) · \(LS(t.style)) · \(Int(t.bpm)) BPM · \(t.key) \(t.scale)") { state.music.track = t.id }
                            }
                            Divider()
                            Button(L("导入曲子…")) { state.importTrackPanel() }
                        } label: {
                            Text(state.currentTrack.map { "\(LS($0.name)) · \(LS($0.style))" } ?? L("未找到曲目")).font(.braun(11, .medium))
                        }
                        .menuStyle(.borderlessButton).frame(width: 150)
                    }
                    LEDToggle(isOn: state.music.tuneCarrier, label: L("纯音随曲子定调")) { state.music.tuneCarrier.toggle() }
                        .help(L("开启后，纯音层的音高取曲子主音的某个八度，避免与音乐不协和。"))
                    Text(status).font(.braun(10)).foregroundStyle(Color.ink2).lineLimit(2)
                }
                Knob(value: $state.music.level, range: 0...1, label: L("音乐音量"), size: 50, reset: 0.7, display: { String(format: "%.0f%%", $0 * 100) })
                Knob(value: $state.music.intensity, range: 0...1, label: L("能量"), size: 50, reset: 0.6, display: { String(format: "%.0f%%", $0 * 100) })
                Knob(value: $state.music.amDepth, range: 0...0.8, label: L("节拍调制"), size: 50, reset: 0.3, display: { String(format: "%.0f%%", $0 * 100) })
                Spacer(minLength: 0)
            }
            .disabled(state.tracks.isEmpty)
        }
    }

    private var status: String {
        guard state.music.on, let t = state.currentTrack else { return L("音乐关闭：只有纯音与节拍") }
        if t.file != nil { return L("导入的曲子：整首循环播放\n不分轨，能量旋钮不起作用") }
        let (g, _) = state.arrangement(t)
        let on = zip(MusicArranger.names, g).filter { $0.1 > 0 }.map { LS($0.0) }.joined(separator: " ")
        let sec = state.isPlaying ? LS(state.section) : L("未播放")
        return "\(Int(t.bpm)) BPM · \(sec)\n\(on)"
    }
}
