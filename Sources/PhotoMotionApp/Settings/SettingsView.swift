#if os(macOS)
import ServiceManagement
#endif
import SwiftUI

/// Settings window (⌘,): theme keywords, search providers/keys, local cache.
/// Reached from the app menu, the 主题 menu, and the gear button in the
/// main window header.
struct SettingsView: View {
    @EnvironmentObject private var model: SlideshowModel
    #if os(macOS)
    @State private var loginItemEnabled: Bool = false
    @State private var loginItemNote: String?
    #endif

    var body: some View {
        TabView {
            themesTab
                .tabItem { Label("主题关键词", systemImage: "tag") }
            sourcesTab
                .tabItem { Label("搜索源", systemImage: "magnifyingglass") }
            cacheTab
                .tabItem { Label("本地缓存", systemImage: "internaldrive") }
        }
        #if os(macOS)
        .frame(width: 660, height: 480)
        #endif
    }

    // MARK: - 主题关键词

    private var themesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("每个主题用一逗号分隔的关键词在网上搜图（英文关键词结果更好，也可以混中文）。改完即生效，下次点主题就会按新关键词搜。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            List($model.themes) { $theme in
                HStack(spacing: 8) {
                    TextField("主题名", text: $theme.name)
                        .frame(width: 112)
                    TextField("关键词，用逗号分隔（如 ocean, sunset）", text: $theme.keywordsText)
                    Stepper(value: $theme.imageCount, in: 3...60) {
                        Text("\(theme.imageCount) 张")
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 52, alignment: .trailing)
                    }
                    .frame(width: 150)
                    Picker("", selection: providerBinding(for: $theme)) {
                        ForEach(SearchProviderID.allCases) { provider in
                            Text(provider.label).tag(provider.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                    Button(role: .destructive) {
                        model.removeTheme(id: theme.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    #if os(macOS)
                    .help("删除这个主题（本地缓存里的照片不受影响）")
                    #endif
                }
                .padding(.vertical, 2)
            }
            .listStyle(.inset)
            .frame(minHeight: 220)

            HStack {
                Button {
                    model.addTheme()
                } label: {
                    Label("新建主题", systemImage: "plus")
                }
                Button {
                    model.restorePresetThemes()
                } label: {
                    Label("恢复预置主题", systemImage: "arrow.counterclockwise")
                }
                Spacer()
                Text("主菜单「主题」里也能直接切换这些主题")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
    }

    private func providerBinding(for theme: Binding<PhotoTheme>) -> Binding<String> {
        Binding(
            get: { theme.wrappedValue.providerID.rawValue },
            set: { theme.wrappedValue.providerRaw = $0 == SearchProviderID.auto.rawValue ? nil : $0 }
        )
    }

    // MARK: - 搜索源

    private var sourcesTab: some View {
        Form {
            Section("默认搜索源") {
                Picker("搜索源", selection: $model.searchSettings.defaultProviderRaw) {
                    ForEach(SearchProviderID.allCases) { provider in
                        Text(provider.label).tag(provider.rawValue)
                    }
                }
                Text("「自动」依次尝试 Openverse → Wikimedia Commons → Picsum 兜底图库，全部免密钥。选定某主题时，可在主题行里单独给它指定来源。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Google 图片搜索（可选）") {
                SecureField("API Key", text: $model.searchSettings.googleAPIKey)
                TextField("搜索引擎 ID (cx)", text: $model.searchSettings.googleCX)
                Text("到 Google Programmable Search Engine 创建搜索引擎，开启「图片搜索」，把 API Key 和 cx 填到这里。没有这两项时请勿选 Google。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("相似图片分辨（去重）") {
                Picker("相似度灵敏度", selection: $model.searchSettings.similarityDedupRaw) {
                    ForEach(SimilarityDedup.allCases) { level in
                        Text(level.label).tag(level.rawValue)
                    }
                }
                Picker("判断方式", selection: $model.searchSettings.imageJudgeRaw) {
                    ForEach(ImageJudgeEngine.allCases) { engine in
                        Text(engine.label).tag(engine.rawValue)
                    }
                }
                Text("感知指纹只看像素布局；Apple Vision AI 是 macOS 本机神经网络看图像内容（同图裁剪/重构图也能认出是同一张），混合模式两者任一判定相似就去重。同一照片的裁剪/缩放/重压缩版、连拍里几乎一样的画面，只保留画质最高的一张。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Unsplash（可选）") {
                SecureField("Access Key", text: $model.searchSettings.unsplashAccessKey)
                Text("在 unsplash.com/developers 创建应用拿到 Access Key 后填这里；不填就不要选 Unsplash。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Pixabay（可选，自动模式优先）") {
                SecureField("API Key", text: $model.searchSettings.pixabayAPIKey)
                Text("在 pixabay.com 免费注册账号，在个人设置里拿到 API Key 后填这里。填了时「自动」搜索会优先用 Pixabay（精选高清图）；不填则跳过、继续用 Openverse 等免费源。也可以直接写到配置文件 ~/Library/Application Support/PhotoMotion/conf/photomotion.conf 的 PIXABAY_API_KEY（Google/Unsplash 的 Key 同理），文件里的值优先。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    // MARK: - 本地缓存

    private var cacheTab: some View {
        Form {
            Section("网上图片的本地缓存") {
                LabeledContent("已下载照片数", value: "\(model.cachePhotoCount) 张")
                LabeledContent("缓存占用", value: Self.byteText(model.cacheByteCount))
                Picker("缓存上限", selection: $model.searchSettings.cacheMaxMB) {
                    Text("不限").tag(0)
                    Text("100 MB").tag(100)
                    Text("500 MB").tag(500)
                    Text("1 GB").tag(1024)
                }
                Text("超过上限时自动删除最久没下载的缓存照片。缓存存在本机缓存目录，搜过的主题断网也能看。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("立即清理最旧缓存", role: .destructive) {
                        model.pruneImageCache()
                    }
                    Button("清空全部缓存", role: .destructive) {
                        model.clearImageCache()
                    }
                }
            }
            Section("指纹数据库") {
                Text("每张照片的感知指纹（dHash + Vision 向量）存在本机 SQLite 数据库（~/Library/Application Support/PhotoMotion/fingerprints.sqlite），重启不用重算。文件变化后会自动换新行。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("清空指纹数据库", role: .destructive) {
                    model.clearFingerprintDatabase()
                }
            }
            Section("后台自动更新") {
                Toggle("关闭窗口后在后台继续运行并更新", isOn: $model.searchSettings.backgroundUpdateEnabled)
                Picker("主题图库自动更新间隔", selection: $model.searchSettings.autoRefreshIntervalMinutes) {
                    Text("关闭").tag(0)
                    Text("每 15 分钟").tag(15)
                    Text("每 30 分钟").tag(30)
                    Text("每小时").tag(60)
                    Text("每 6 小时").tag(360)
                    Text("每天").tag(1440)
                    Text("每周").tag(10080)
                }
                Toggle("监听本地文件夹变化（新增/删除照片自动更新）", isOn: $model.searchSettings.watchFolderEnabled)
                #if os(macOS)
                Toggle("登录时自动启动（后台更新的前提）", isOn: loginItemBinding)
                if let loginItemNote {
                    Text(loginItemNote)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                #endif
                Text("使用方法：「立即更新图库」在主菜单「主题」里。每轮后台更新会轮换关键词和搜索页码找没看过的新图（Google 源需在设置里填 Key），并把新图插到当前照片之后。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("本地文件夹照片") {
                Text("你拖入文件夹的照片不会被复制进缓存、也不会被清理；缓存只针对网上搜图下载的图片。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .padding(8)
        .onAppear {
            model.refreshCacheStats()
            #if os(macOS)
            refreshLoginItemState()
            #endif
        }
    }

    #if os(macOS)
    private var loginItemBinding: Binding<Bool> {
        Binding(
            get: { loginItemEnabled },
            set: { enabled in
                do {
                    if enabled {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                    refreshLoginItemState()
                } catch {
                    loginItemNote = "登录项设置失败：\(error.localizedDescription)"
                    refreshLoginItemState()
                }
            }
        )
    }

    private func refreshLoginItemState() {
        switch SMAppService.mainApp.status {
        case .enabled:
            loginItemEnabled = true
            loginItemNote = nil
        case .notRegistered:
            loginItemEnabled = false
            loginItemNote = nil
        case .requiresApproval:
            loginItemEnabled = false
            loginItemNote = "需要在「系统设置 > 通用 > 登录项」里允许 PhotoMotion 后生效。"
        case .notFound:
            loginItemEnabled = false
            loginItemNote = "未找到已安装的 PhotoMotion（请从 /Applications 启动后再设置登录项）。"
        @unknown default:
            loginItemEnabled = false
        }
    }

    #endif

    static func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
