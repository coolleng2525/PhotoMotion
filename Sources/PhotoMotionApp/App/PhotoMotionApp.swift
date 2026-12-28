#if os(macOS)
import SwiftUI

/// PhotoMotion — 照片动态显示 (in the spirit of Perglasses: one native
/// SwiftUI executable, packaged as a bundle by scripts/build.sh).
///
/// Three display modes share one slideshow engine:
///  - `.window`: play in the main window (fullscreen / floating supported)
///  - `.dynamicWallpaper`: animated desktop-level windows behind your icons
///  - `.systemWallpaper`: the real macOS desktop picture, rotated on a timer
///
/// Photo sources: a local folder (drag & drop), built-in demos, or web
/// themes — pick a theme (or type a keyword) and photos are searched online
/// and downloaded into the local cache (`ImageCacheStore`), so previously
/// fetched themes keep working offline. Themes/keywords are configured in
/// Settings (⌘,), reachable from the 主题 menu as well.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// With background updating on, closing the window keeps the app alive
    /// in the background (reopen from the Dock); Cmd+Q still quits.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        let enabled = UserDefaults.standard.object(forKey: "backgroundUpdateEnabled") as? Bool ?? true
        return !enabled
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let myPID = ProcessInfo.processInfo.processIdentifier
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { $0.processIdentifier != myPID }) {
            // Another copy (e.g. from build.noindex) is already running and
            // shares the same defaults/image cache; activate it and exit.
            other.activate()
            NSApp.terminate(nil)
        }
    }
}

@main
struct PhotoMotionApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = SlideshowModel()
    @StateObject private var wallpaper = DesktopWallpaperController()

    var body: some Scene {
        WindowGroup("照片动态显示") {
            ContentView()
                .environmentObject(model)
                .environmentObject(wallpaper)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandMenu("主题") {
                ForEach(model.themes) { theme in
                    Button {
                        Task { await model.applyTheme(theme) }
                    } label: {
                        HStack {
                            Text(theme.name)
                            if model.selectedThemeID == theme.id {
                                Spacer()
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                Divider()
                Button {
                    model.toggleSimilarityDedup()
                } label: {
                    HStack {
                        Text("自动分辨过于相似的图片")
                        if model.searchSettings.similarityDedup != .off {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
                Button("重新联网搜索当前主题") {
                    Task { await model.refreshCurrentTheme() }
                }
                Button("立即更新图库（后台补新图）") {
                    Task { await model.refreshGalleryNow() }
                }
                .disabled(model.currentTheme == nil || model.isSearching)
                Divider()
                SettingsLink {
                    Text("管理主题与搜索关键词…")
                }
            }

            CommandMenu("显示模式") {
                Button {
                    model.isPureImageMode.toggle()
                } label: {
                    HStack {
                        Text("纯图片显示（只看图片）")
                        if model.isPureImageMode {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                Divider()
                ForEach(DisplayMode.allCases) { mode in
                    Button {
                        model.mode = mode
                    } label: {
                        HStack {
                            Label(mode.label, systemImage: mode.icon)
                            if model.mode == mode {
                                Spacer()
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(wallpaper)
        }
    }
}
#endif
