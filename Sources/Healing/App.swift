import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // 自测：--snapshot <png> [--research] [--preset 名称] 把界面画成一张图后退出，用来检查界面
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            if let k = CommandLine.arguments.firstIndex(of: "--lang"), k + 1 < CommandLine.arguments.count { Lang.current = CommandLine.arguments[k + 1] }
            if let k = CommandLine.arguments.firstIndex(of: "--skin"), k + 1 < CommandLine.arguments.count { Skin.current = Skin.load(CommandLine.arguments[k + 1]) }
            let st = AppState()
            if let k = CommandLine.arguments.firstIndex(of: "--preset"), k + 1 < CommandLine.arguments.count,
               let p = st.allPresets.first(where: { $0.name == CommandLine.arguments[k + 1] }) { st.apply(p) }
            let root = ContentView(force: !CommandLine.arguments.contains("--research")).environmentObject(st)
                .frame(width: 1320, height: 880)
            let host = NSHostingView(rootView: root)
            host.frame = NSRect(x: 0, y: 0, width: 1320, height: 880)
            let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: Skin.current.dark ? .darkAqua : .aqua)
            if Skin.current.glass { w.backgroundColor = NSColor(srgbRed: 0.16, green: 0.2, blue: 0.34, alpha: 1) }   // 离屏没有桌面可透，垫一个颜色代替
            w.contentView = host
            w.setFrameOrigin(NSPoint(x: -4000, y: -4000)); w.orderFront(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            }
            exit(0)
        }
    }
}

@main
struct HealingApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup(L("声光疗愈")) {
            ContentView()
                .environmentObject(state)
                .frame(minWidth: 1320, minHeight: 880)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu(L("播放")) {
                Button(state.isPlaying ? L("停止") : L("开始")) { state.toggle() }
                    .keyboardShortcut(.return, modifiers: [.command])
                Button(L("停止")) { state.stop() }
                    .keyboardShortcut(".", modifiers: [.command])
                Button(L("全屏光疗")) { state.enterFullscreen() }
                    .keyboardShortcut("l", modifiers: [.command])
            }
        }
    }
}
