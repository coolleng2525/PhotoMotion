#if os(iOS)
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// iPhone/iPad shell: same slideshow engine as macOS, touch-first chrome.
/// Platform limits vs macOS: no dynamic/system wallpaper (iOS has no
/// desktop), no always-on background running — gallery refresh in the
/// background is best-effort via BGAppRefreshTask (see PhotoMotionIOSApp).
struct ContentViewIOS: View {
    @EnvironmentObject private var model: SlideshowModel
    @State private var searchText = ""
    @State private var pureSearchText = ""
    @FocusState private var searchFocused: Bool
    @FocusState private var pureSearchFocused: Bool
    @State private var showSettings = false
    @State private var showFolderImporter = false
    @State private var showImageImporter = false
    @State private var showPhotoPicker = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var pureControlsVisible = false
    @State private var pureHideTask: Task<Void, Never>?

    var body: some View {
        Group {
            if model.isPureImageMode, !model.isEmpty {
                pureView
            } else {
                mainView
            }
        }
        .onAppear { SharedModel.instance = model }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .environmentObject(model)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("完成") { showSettings = false }
                        }
                    }
            }
        }
        .fileImporter(isPresented: $showFolderImporter, allowedContentTypes: [.folder], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                model.loadFolder(url)
            }
        }
        .fileImporter(isPresented: $showImageImporter, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                model.addURLs(copyImported(urls))
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItems, matching: .images)
        .onChange(of: photoItems) { _, items in importPhotoItems(items) }
    }

    // MARK: - Main chrome

    private var mainView: some View {
        VStack(spacing: 0) {
            headerBar
            themeBar
            if model.isEmpty {
                emptyState
            } else {
                SlideshowView(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onTapGesture(count: 2) { enterPure() }
                playlistStrip
            }
            controlBar
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.title3)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text("照片动态显示")
                    .font(.system(size: 16, weight: .semibold))
                Text(model.statusMessage.isEmpty ? "选文件夹或搜主题即可开始轮播" : model.statusMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Menu {
                Button("选择文件夹…") { showFolderImporter = true }
                Button("添加照片（文件）…") { showImageImporter = true }
                Button("照片库导入…") { showPhotoPicker = true }
                if !model.photos.isEmpty {
                    Divider()
                    Button("删除当前照片", role: .destructive) { model.removeCurrent() }
                    Button("清空播放列表", role: .destructive) { model.clearAll() }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var themeBar: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.themes) { theme in
                        let selected = model.selectedThemeID == theme.id
                        Button {
                            Task { await model.applyTheme(theme) }
                        } label: {
                            Text(theme.name)
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selected ? Color.accentColor : Color.secondary.opacity(0.14), in: Capsule())
                                .foregroundStyle(selected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 8) {
                if model.isSearching {
                    ProgressView().controlSize(.small)
                }
                TextField("输入关键词搜图，如：大海 日落", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .focused($searchFocused)
                    .onSubmit { submitSearch() }
                Button("搜索") { submitSearch() }
                    .disabled(searchText.trimmingCharacters(in: .whitespaces).isEmpty || model.isSearching)
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.title3)
                }
                .accessibilityLabel("设置")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(UIColor.secondarySystemBackground))
    }

    private func submitSearch() {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        searchFocused = false
        Task { await model.searchKeyword(keyword) }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [10, 7]))
                .foregroundStyle(.secondary.opacity(0.6))
                .frame(width: 320, height: 200)
                .overlay {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 40, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("选一个文件夹、照片库，或搜个主题")
                            .font(.system(size: 15, weight: .semibold))
                        Text("支持 JPG / PNG / HEIC 等，可包含子文件夹")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            VStack(spacing: 10) {
                Button("选择照片文件夹…") { showFolderImporter = true }
                    .buttonStyle(.borderedProminent)
                HStack(spacing: 10) {
                    Button("添加照片…") { showImageImporter = true }
                    Button("照片库导入…") { showPhotoPicker = true }
                    Button("使用演示照片") { model.useDemoPhotos() }
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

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
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(height: 74)
        .background(Color(UIColor.secondarySystemBackground))
    }

    @ViewBuilder
    private func thumbnail(_ item: PhotoItem) -> some View {
        if let image = PhotoLoader.shared.thumbnail(for: item) {
            Image(platformImage: image)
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

    private var controlBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                HStack(spacing: 4) {
                    Button { model.goPrevious() } label: { Image(systemName: "backward.frame.fill") }
                    Button { model.togglePlaying() } label: {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .frame(width: 18)
                    }
                    Button { model.goNext() } label: { Image(systemName: "forward.frame.fill") }
                }
                .buttonStyle(.borderless)

                Toggle(isOn: $model.shuffle) { Image(systemName: "shuffle") }
                    .toggleStyle(.button)

                Button { model.toggleSimilarityDedup() } label: {
                    Image(systemName: model.searchSettings.similarityDedup == .off ? "doc.on.doc" : "doc.on.doc.fill")
                }
                .buttonStyle(.borderless)

                HStack(spacing: 6) {
                    Image(systemName: "timer").foregroundStyle(.secondary)
                    Slider(value: $model.intervalSeconds, in: 2...30, step: 1)
                        .frame(width: 100)
                    Text("\(Int(model.intervalSeconds)) 秒")
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 42, alignment: .leading)
                        .foregroundStyle(.secondary)
                }

                Picker("动效", selection: $model.effect) {
                    ForEach(KenBurnsEffect.allCases) { effect in
                        Text(effect.label).tag(effect)
                    }
                }
                .frame(width: 118)

                Button { model.fillScreen.toggle() } label: {
                    Image(systemName: model.fillScreen ? "rectangle.fill.and.rectangle.outline" : "rectangle.dashed")
                }
                .buttonStyle(.borderless)

                Button { enterPure() } label: {
                    Image(systemName: "eye")
                }
                .buttonStyle(.borderless)
                .disabled(model.isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
        .background(.ultraThinMaterial)
    }

    // MARK: - Pure image mode (photo only; tap toggles the floating chrome)

    private var pureView: some View {
        ZStack {
            SlideshowView(model: model, inWallpaper: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if pureControlsVisible {
                VStack {
                    pureThemePanel
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                    Spacer()
                    pureControls
                        .padding(.bottom, 16)
                }
                .transition(.opacity)
            }
        }
        .onTapGesture(count: 2) { exitPure() }
        .onTapGesture(count: 1) { showPureControlsTemporarily() }
        .onAppear {
            pureControlsVisible = true
            schedulePureHide(after: 3)
        }
        .onDisappear {
            pureHideTask?.cancel()
            pureHideTask = nil
        }
    }

    private var pureThemePanel: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.themes) { theme in
                        let selected = model.selectedThemeID == theme.id
                        Button {
                            pureSearchFocused = false
                            Task { await model.applyTheme(theme) }
                        } label: {
                            Text(theme.name)
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selected ? Color.accentColor : Color.secondary.opacity(0.14), in: Capsule())
                                .foregroundStyle(selected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 8) {
                if model.isSearching { ProgressView().controlSize(.small) }
                TextField("输入关键词搜图，如：大海 日落", text: $pureSearchText)
                    .textFieldStyle(.roundedBorder)
                    .focused($pureSearchFocused)
                    .onSubmit { submitPureSearch() }
                Button("搜索") { submitPureSearch() }
                    .disabled(pureSearchText.trimmingCharacters(in: .whitespaces).isEmpty || model.isSearching)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.35), radius: 12, x: 0, y: 4)
    }

    private var pureControls: some View {
        HStack(spacing: 16) {
            Button { exitPure() } label: {
                Label("退出纯图片", systemImage: "eye.slash")
            }
            Divider().frame(height: 18)
            Button { model.goPrevious() } label: { Image(systemName: "backward.frame.fill") }
            Button { model.togglePlaying() } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 18)
            }
            Button { model.goNext() } label: { Image(systemName: "forward.frame.fill") }
            if !model.photos.isEmpty {
                Text("\(model.currentIndex + 1) / \(model.photos.count)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 15))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.35), radius: 12, x: 0, y: 4)
    }

    private func enterPure() {
        guard !model.isEmpty else { return }
        model.isPureImageMode = true
    }

    private func exitPure() {
        pureHideTask?.cancel()
        pureHideTask = nil
        pureControlsVisible = false
        pureSearchFocused = false
        model.isPureImageMode = false
    }

    private func submitPureSearch() {
        let keyword = pureSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        pureSearchFocused = false
        Task { await model.searchKeyword(keyword) }
    }

    private func showPureControlsTemporarily() {
        pureControlsVisible = true
        schedulePureHide(after: 2.5)
    }

    private func schedulePureHide(after seconds: Double) {
        pureHideTask?.cancel()
        pureHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if pureSearchFocused {
                schedulePureHide(after: 2.5)
                return
            }
            withAnimation(.easeInOut(duration: 0.35)) {
                pureControlsVisible = false
            }
        }
    }

    // MARK: - Imports

    /// fileImporter URLs are only valid during the import session; copy the
    /// picked files into the app's cache so the playlist can load them later.
    private func copyImported(_ urls: [URL]) -> [URL] {
        let dir = importedDirectory()
        var copied: [URL] = []
        for url in urls {
            let accessing = url.startAccessingSecurityScopedResource()
            defer {
                if accessing { url.stopAccessingSecurityScopedResource() }
            }
            let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
            let dest = dir.appendingPathComponent("\(UUID().uuidString).\(ext)")
            if (try? FileManager.default.copyItem(at: url, to: dest)) != nil {
                copied.append(dest)
            }
        }
        return copied
    }

    private func importPhotoItems(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        Task { @MainActor in
            let dir = importedDirectory()
            var urls: [URL] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                    let dest = dir.appendingPathComponent("\(UUID().uuidString).\(ext)")
                    if (try? data.write(to: dest)) != nil {
                        urls.append(dest)
                    }
                }
            }
            if !urls.isEmpty { model.addURLs(urls) }
            photoItems = []
        }
    }

    private func importedDirectory() -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhotoMotionImported", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
#endif
