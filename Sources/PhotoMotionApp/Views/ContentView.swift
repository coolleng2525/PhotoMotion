import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Main window: slideshow canvas (window mode) + playlist strip + control
/// bar. The same file also drives the wallpaper modes through `model.mode`.
struct ContentView: View {
    @EnvironmentObject private var model: SlideshowModel
    @EnvironmentObject private var wallpaper: DesktopWallpaperController
    @State private var isDropTargeted = false
    @State private var searchText: String = ""
    @State private var isWindowZoomed: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            themeBar
            if model.isEmpty {
                emptyState
            } else {
                SlideshowView(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                playlistStrip
            }
            controlBar
        }
        .frame(minWidth: 880, minHeight: 580)
        .background(Color(nsColor: .windowBackgroundColor))
        .background(WindowFullScreenDisabler())
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            model.addURLs(urls)
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color.accentColor.opacity(0.12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    }
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            syncMode()
            prepareMainWindow()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)) { _ in
            isWindowZoomed = NSApp.mainWindow?.isZoomed ?? false
        }
        .onChange(of: model.mode) { _, _ in syncMode() }
        .onChange(of: model.currentIndex) { _, _ in syncSystemWallpaper() }
        .focusable()
        .onKeyPress(.space) {
            model.togglePlaying()
            return .handled
        }
        .onKeyPress(.leftArrow) { model.goPrevious(); return .handled }
        .onKeyPress(.rightArrow) { model.goNext(); return .handled }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text("照片动态显示")
                    .font(.system(size: 15, weight: .semibold))
                Text(model.statusMessage.isEmpty ? "拖入照片文件夹即可开始轮播" : model.statusMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let folder = model.folderURL {
                Text(folder.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 320)
            }
            Button("选择文件夹…") { pickFolder() }
                .keyboardShortcut("o", modifiers: .command)
            Button("添加照片…") { pickFiles() }
            if !model.photos.isEmpty {
                Menu {
                    Button("删除当前照片", systemImage: "trash") { model.removeCurrent() }
                    Button("清空播放列表", systemImage: "xmark.circle") { model.clearAll() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .frame(width: 28)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }


    // MARK: - Theme chips + keyword web search

    private var themeBar: some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.themes) { theme in
                        let selected = model.selectedThemeID == theme.id
                        Button {
                            Task { await model.applyTheme(theme) }
                        } label: {
                            Text(theme.name)
                                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(selected ? Color.accentColor : Color.secondary.opacity(0.14), in: Capsule())
                                .foregroundStyle(selected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                        .help("用「\(theme.keywords.joined(separator: ", "))」在网上搜图（先本地缓存，再联网更新）")
                        .contextMenu {
                            Button("重新联网搜索") { Task { await model.applyTheme(theme) } }
                            SettingsLink { Text("配置这个主题的关键词…") }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 6) {
                if model.isSearching {
                    ProgressView()
                        .controlSize(.small)
                }
                TextField("输入关键词网上搜图，如：大海 日落", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)
                    .onSubmit { submitSearch() }
                Button("搜索") { submitSearch() }
                    .disabled(searchText.trimmingCharacters(in: .whitespaces).isEmpty || model.isSearching)
                SettingsLink {
                    Image(systemName: "gearshape")
                }
                .help("设置：主题关键词 / 搜索源 / 本地缓存")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func submitSearch() {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        Task { await model.searchKeyword(keyword) }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [10, 7]))
                .foregroundStyle(.secondary.opacity(0.6))
                .frame(width: 420, height: 240)
                .overlay {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 44, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("把照片或文件夹拖到这里")
                            .font(.system(size: 17, weight: .semibold))
                        Text("支持 JPG / PNG / HEIC / GIF / WebP 等，可包含子文件夹")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            HStack(spacing: 10) {
                Button("选择照片文件夹…") { pickFolder() }
                    .controlSize(.large)
                Button("添加照片…") { pickFiles() }
                    .controlSize(.large)
                Button("使用演示照片") { model.useDemoPhotos() }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Playlist

    private var playlistStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(Array(model.photos.enumerated()), id: \.element.id) { index, item in
                    Button { model.goTo(index: index) } label: {
                        thumbnail(item)
                            .overlay {
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(
                                        index == model.currentIndex ? Color.accentColor : Color.clear,
                                        lineWidth: 3
                                    )
                            }
                            .opacity(index == model.currentIndex ? 1 : 0.65)
                    }
                    .buttonStyle(.plain)
                    .help(item.title)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(height: 74)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private func thumbnail(_ item: PhotoItem) -> some View {
        if let image = PhotoLoader.shared.thumbnail(for: item) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 88, height: 56)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.2))
                .frame(width: 88, height: 56)
                .overlay { Image(systemName: "photo").foregroundStyle(.secondary) }
        }
    }

    // MARK: - Control bar

    private var controlBar: some View {
        HStack(spacing: 12) {
            // Playback
            HStack(spacing: 4) {
                Button { model.goPrevious() } label: { Image(systemName: "backward.frame.fill") }
                    .help("上一张 (←)")
                Button { model.togglePlaying() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 18)
                }
                .help(model.isPlaying ? "暂停 (空格)" : "播放 (空格)")
                Button { model.goNext() } label: { Image(systemName: "forward.frame.fill") }
                    .help("下一张 (→)")
            }
            .buttonStyle(.borderless)
            .controlSize(.large)
            .font(.system(size: 16))

            Toggle(isOn: $model.shuffle) {
                Image(systemName: "shuffle")
            }
            .toggleStyle(.button)
            .help("随机播放")

            Button { model.toggleSimilarityDedup() } label: {
                Image(systemName: model.searchSettings.similarityDedup == .off ? "doc.on.doc" : "doc.on.doc.fill")
            }
            .help(model.searchSettings.similarityDedup == .off
                  ? "相似图片分辨已关：点此开启（过于相似的照片只保留画质最好的一张）"
                  : "相似图片分辨（\(model.searchSettings.imageJudge.label) · \(model.searchSettings.similarityDedup.label)）：点此关闭，灵敏度在设置里调")

            Divider().frame(height: 22)

            // Display mode: window / dynamic wallpaper / system wallpaper
            Picker("显示模式", selection: $model.mode) {
                ForEach(DisplayMode.allCases) { mode in
                    Label(mode.label, systemImage: mode.icon).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 300)
            .help("窗口 = 在本窗口播放；动态壁纸 = 桌面底层动画（可动）；系统壁纸 = 设为真实桌面图片并定时更换")

            Toggle(isOn: $model.isFloating) {
                Image(systemName: "pin.fill")
            }
            .toggleStyle(.button)
            .help("悬浮置顶小窗（窗口模式）")

            Divider().frame(height: 22)

            // Interval
            HStack(spacing: 6) {
                Image(systemName: "timer").foregroundStyle(.secondary)
                Slider(value: $model.intervalSeconds, in: 2...30, step: 1)
                    .frame(width: 110)
                Text("\(Int(model.intervalSeconds)) 秒")
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 42, alignment: .leading)
                    .foregroundStyle(.secondary)
            }
            .help("每张照片显示时长")

            // Effect
            Picker("动效", selection: $model.effect) {
                ForEach(KenBurnsEffect.allCases) { effect in
                    Text(effect.label).tag(effect)
                }
            }
            .frame(width: 118)
            .help("推拉/平移动效")

            // Fill / fit
            Button {
                model.fillScreen.toggle()
            } label: {
                Image(systemName: model.fillScreen ? "rectangle.fill.and.rectangle.outline" : "rectangle.dashed")
            }
            .help(model.fillScreen ? "已铺满屏幕，点切换为完整显示" : "已完整显示，点切换为铺满")

            Toggle("子文件夹", isOn: $model.includeSubfolders)
                .toggleStyle(.checkbox)
                .help("包含所选文件夹的子文件夹")

            Spacer()

            Button {
                toggleMaximize()
            } label: {
                Image(systemName: isWindowZoomed ? "arrow.down.right.arrow.up.left" : "arrow.up.left.arrow.down.right")
            }
            .help(isWindowZoomed ? "还原窗口大小（窗口模式）" : "最大化窗口（窗口模式；不是全屏）")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial)
    }

    // MARK: - Actions

    private func syncMode() {
        wallpaper.setEnabled(model.mode == .dynamicWallpaper, model: model)
        if model.mode == .systemWallpaper {
            syncSystemWallpaper()
        }
        if model.mode == .dynamicWallpaper, model.isEmpty {
            model.statusMessage = "动态壁纸已开启 — 拖入照片文件夹就会在桌面动起来"
        }
    }

    private func syncSystemWallpaper() {
        guard model.mode == .systemWallpaper, let item = model.current else { return }
        if SystemWallpaper.setCurrentPhoto(of: item) {
            model.statusMessage = "已设为系统壁纸：\(item.title)"
        }
    }

    /// Green-button + in-window maximize: zoom to the screen's visible
    /// frame (or restore the previous size) instead of entering fullscreen.
    private func toggleMaximize() {
        guard let window = NSApp.mainWindow else { return }
        window.zoom(nil)
        isWindowZoomed = window.isZoomed
    }

    private func prepareMainWindow() {
        guard let window = NSApp.mainWindow else { return }
        // Make the green traffic-light button zoom/maximize rather than
        // switching to a fullscreen Space.
        window.styleMask.remove(.fullScreen)
        isWindowZoomed = window.isZoomed
        // Open maximized within the visible screen area on every launch
        // (unless SwiftUI already restored a zoomed frame). The in-window
        // maximize/restore button and the green traffic light both toggle
        // back via NSWindow.zoom, which remembers the pre-zoom frame.
        DispatchQueue.main.async {
            if !window.isZoomed {
                window.zoom(nil)
            }
            // SwiftUI's window-frame restoration can land after the first
            // async pass and undo the zoom; re-check once it has settled.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if !window.isZoomed {
                    window.zoom(nil)
                }
            }
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择照片文件夹"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if let folder = model.folderURL { panel.directoryURL = folder }
        if panel.runModal() == .OK, let url = panel.url {
            model.loadFolder(url)
        }
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.title = "添加照片"
        panel.prompt = "添加"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image, .folder]
        if panel.runModal() == .OK {
            model.addURLs(panel.urls)
        }
    }
}


/// SwiftUI reapplies the window's `.fullScreen` styleMask on view updates,
/// which would turn the green traffic-light button back into a fullscreen
/// button. This zero-size anchor re-removes the bit on every update/layout
/// pass, so the green button stays a zoom (maximize) button.
private struct WindowFullScreenDisabler: NSViewRepresentable {
    final class AnchorView: NSView {
        override func layout() {
            super.layout()
            window?.styleMask.remove(.fullScreen)
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.styleMask.remove(.fullScreen)
        }
    }

    func makeNSView(context: Context) -> AnchorView { AnchorView() }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        nsView.window?.styleMask.remove(.fullScreen)
    }
}
