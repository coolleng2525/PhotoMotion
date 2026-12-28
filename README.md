# PhotoMotion — 照片动态显示

原生 macOS（Swift 6 / SwiftUI）照片动态显示 app，结构参考 [Perglasses](https://github.com/coolleng2525/perglasses)：
单个 SwiftPM 可执行 target，`scripts/build.sh` 打成签名 `.app`。

它能做三件事：**在窗口里动态播放照片**（淡入淡出 + Ken Burns 推拉动效）、
**把照片变成会动的桌面壁纸**、**按主题从网上搜图并离线缓存播放**。
播放前还会用感知指纹 + 本机 AI 图像特征分辨并去掉过于相似的图片。

## 功能一览

| 区域 | 能力 |
|---|---|
| 显示模式 | 窗口播放（含最大化/还原、悬浮置顶小窗） / **纯图片模式（只显示图片、隐藏全部控件）** / 动态壁纸（桌面层动画窗口） / 系统壁纸（定时更换真实桌面图片），共享同一个播放引擎，切换不中断 |
| 照片来源 | 本地文件夹拖拽导入、网上主题搜图、任意关键词搜图、内置演示照片 |
| 主题搜图 | 9 个预置主题（可编辑/新建/删除），Openverse · Wikimedia Commons · Picsum 免密钥搜索源；Pixabay / Google / Unsplash 可选（填自己的密钥，Pixabay 填了后自动模式优先用它） |
| 本地缓存 | 搜过的图下载到 `~/Library/Caches/PhotoMotionImages`；先显缓存再联网更新，断网可看，上限自动淘汰（100 MB / 500 MB / 1 GB / 不限） |
| 后台自动更新 | 关窗后 app 继续在后台运行；主题图库每 15 分钟~每周（默认 30 分钟）后台轮换关键词与搜索页码找没见过的新图（Google 源填 Key 后轮换结果页），插到当前照片之后直接播放；本地文件夹监听新增/删除自动更新；可设登录项开机自启 |
| 播放中选主题/搜图 | 窗口模式下主题栏常驻，播放中也能选主题、输关键词搜图；纯图片模式下鼠标移动时顶部浮现主题选择与搜索框（输入时自动隐藏不触发） |
| 输入不误触播放 | 搜索框编辑时空格/方向键只用于输入和光标移动，不会暂停或切图；载入文件夹/主题/搜索结果即自动恢复播放；关键词搜图结果会被记住，重启后从本地缓存恢复 |
| 相似图分辨 | dHash 感知指纹、Apple Vision 本机 AI 特征指纹、或混合判断；指纹存入本地 SQLite 数据库，重启不重算；同一照片的不同版本只保留画质最高的一张 |
| 播放控制 | 播放/暂停、上下张、随机、间隔 2–30 秒、6 种动效、铺满/完整显示、缩略图列表点击跳转、键盘快捷键 |

## 三种显示模式（底部控制栏或「显示模式」菜单切换）

| 模式 | 说明 |
|---|---|
| **窗口** | 在主窗口里轮播：淡入淡出过渡 + Ken Burns 动效（推近/拉远/左右平移）。支持最大化/还原（绿色按钮为缩放、非全屏）、悬浮置顶小窗、空格播放/暂停、←/→切换 |
| **纯图片** | 只显示图片：标题/主题条/播放列表/控制栏全部隐藏（连图说也没有），光标自动隐藏；鼠标移动会浮出底部小控制条（2.5 秒后自动隐藏）。点控制栏的 👁 按钮、双击图片、「显示模式」菜单（⇧⌘P）进入，Esc 或双击图片退出 |
| **动态壁纸** | 每块屏幕一张无边框窗口在桌面图标之下播放（真·Ken Burns 动图，层级在静态桌面图之上）；开启时主窗口自动收进程序坞、桌面立刻可见，切回窗口模式自动恢复；关闭 app 即恢复静态桌面图 |
| **系统壁纸** | 把当前照片设为真实桌面图片（`NSWorkspace.setDesktopImageURL`），按间隔自动换下一张 |

## 照片来源

### 本地文件夹

- 把照片文件或**文件夹**直接拖到窗口上（有虚线提示）
- 「选择文件夹…」(⌘O) / 「添加照片…」按钮
- 首次启动可点「使用演示照片」：6 张代码生成的渐变风景图，立刻能看动效
- 支持 JPG / PNG / HEIC / GIF / WebP / TIFF / BMP / AVIF；可选包含子文件夹；解码时自动降采样到显示尺寸，大图不卡内存

### 主题搜图（网上搜索 + 本地缓存）

- 窗口顶部有一排**主题 chips**（自然风光/海洋日落/城市夜景/萌宠/美食等 9 个预置），点一下就按主题关键词去网上搜图；也可以在旁边的搜索框里输任意关键词回车直接搜
- 顶部菜单也有「主题」菜单；设置窗口按 ⌘, 或点主窗口右上齿轮打开
- 搜索源（设置 → 搜索源）：**自动**优先尝试 Pixabay（填了 Key 才启用，精选高清图），再 Openverse → Wikimedia Commons → Picsum 兜底图库；单个主题也可指定来源
- **Google 图片搜索**是支持的：设置 → 搜索源里填入 Google Programmable Search Engine 的 API Key + cx 后选 Google；Unsplash 同理填 Access Key。不填密钥时不会选它们
- **API 密钥也可用文件填**：编辑 `~/Library/Application Support/PhotoMotion/conf/photomotion.conf`（模板见仓库 `conf/photomotion.conf.example`），填 `PIXABAY_API_KEY=` / `GOOGLE_API_KEY=` + `GOOGLE_CX=` / `UNSPLASH_ACCESS_KEY=`；文件里的值优先于设置页，保存后下一次搜图即生效（真实 conf 已 gitignore，不会误提交）
- 下载的图片落到本地缓存 `~/Library/Caches/PhotoMotionImages`（含署名/来源索引，窗口左下角会显示作者）：**先显示缓存里的老照片，再联网补新图**；断网时搜过的主题直接用缓存；超过上限自动淘汰最旧的
- 上次的文件夹/主题、间隔、动效、随机、模式都会记住，下次自动恢复

## 后台自动更新图库

设置 → 本地缓存 →「后台自动更新」里配置（主菜单「主题 → 立即更新图库」可手动立刻执行一次）：

- **关窗后台运行**：关闭主窗口后 app 不退出，留在后台持续更新；从程序坞点图标重新打开窗口（⌘Q 才是真退出）。关掉此开关则关窗即退出。
- **主题图库定时刷新**：当前是主题模式时，每隔所设间隔（默认 30 分钟，可选 15 分钟/每小时/6 小时/每天/每周）联网找新图——每轮轮换一个关键词、轮换搜索结果页（Openverse/Wikimedia 免密钥；Google/Unsplash 填 Key 后同样轮换起始页），保证拿到的是没看过的新照片而不是同一批第一页；新图下载进本地缓存后**插到当前照片的下一张**直接播放，新增张数报在状态栏，图库超过 240 张自动淘汰最旧的（当前照片不会被挤掉）；失败时 15 分钟后自动重试并换下一页继续。
- **本地文件夹监听**：文件夹模式下每 30 秒扫描一次，新增/删除照片自动更新播放列表（重扫后保留当前照片所在位置，并复用指纹数据库无需重算）。
- **登录项**：设置里可开「登录时自动启动」，重启后也会在后台保持图库更新（需从 /Applications 启动）。

## 相似图片分辨

判断“过于相似”的有两种信号（设置 → 搜索源 →「判断方式」选其一，默认混合）：

| 判断方式 | 原理 | 特点 |
|---|---|---|
| 感知指纹 | dHash：9×8 灰度差分哈希，比汉明距离（阈值 4/8/12） | 快；对缩放/重压缩敏感，对裁剪不敏感 |
| Apple Vision AI | `VNGenerateImageFeaturePrintRequest` 本机神经网络的 768 维图像特征，比欧式距离（阈值 0.5/0.65/0.8） | **不下载模型、不要密钥、完全本地**；同图裁剪也能认出 |
| 混合（推荐） | 任一信号判定相似即去重 | 两种副本都抓得住 |

指纹（dHash + 768 维 Vision 向量）会存进本机 SQLite 数据库
（`~/Library/Application Support/PhotoMotion/fingerprints.sqlite`，键为解析路径+大小+修改时间），
启动直接查表，不再每次重算；设置 → 本地缓存可清空重建。

阈值由灵敏度控制（关闭/宽松/标准/严格，在设置里调，主窗口控制栏和「主题」菜单有快捷开关）：
同一照片的不同版本、连拍里几乎一样的画面，只保留画质最高的一张（像素数多者优先，再比文件大小），
原文件不删除，只是不进播放列表；去掉的张数会写在状态栏。

Vision 距离阈值是按真实照片实测校准的：缩放副本 ≈ 0.40、中心裁剪 50% ≈ 0.60、无关照片 ≈ 0.95+；
“严格”档（0.8）会把两张同类但不同的照片（如两张不同的猫）也合并，“标准”档（0.65）不会。

> 开源模型的路线：CLIP / SigLIP / DINOv2 这类开源视觉嵌入（CoreML）可插拔在
> `ImageFingerprintComputer` 上作为第四种判断方式，接口与阈值都已抽象好；
> 当前 Vision 方案的模型权重随 macOS 系统内置（非开源权重），换取零下载、零密钥。

## iOS 版（iPhone / iPad 通用）

同一份 Swift 代码另有 Xcode 工程 `PhotoMotion.xcodeproj`（单个 iOS app target，iOS 17+），在 Xcode 里打开选 iPhone 或 iPad 直接 Run（全屏幻灯、Ken Burns、纯图片模式、搜图缓存、相似分辨、后台图库刷新与 macOS 共用同一引擎）。

- **与 macOS 的差异**：没有动态壁纸 / 系统壁纸（iOS 不允许第三方设置壁纸）、没有常驻后台（iOS 会挂起后台，改为 BGAppRefreshTask 尽力刷新）；本地照片走系统文件选择器（书签持久化，重启可恢复）和照片库导入；登录项等 macOS 专属项不存在。
- **真机签名**：Xcode 打开工程 → Signing & Capabilities 选你的 Apple ID 团队 → 连上 iPhone/iPad 点 Run。免费账号证书 7 天过期，到期在 Xcode 里重新 Run 一次即可。
- 命令行验证编译（免签名）：`xcodebuild -project PhotoMotion.xcodeproj -scheme PhotoMotion -sdk iphoneos -derivedDataPath /tmp/pm-ios CODE_SIGNING_ALLOWED=NO build`

## 构建与运行

要求：macOS 14+、Xcode / Swift 6.2 工具链。

```bash
git clone https://github.com/coolleng2525/PhotoMotion.git
cd PhotoMotion

swift test                    # 58 个单元测试（扫描、Ken Burns、主题/搜索源解析、Pixabay 与 conf 解析、本地缓存、相似图分辨含 Vision AI 与指纹数据库、壁纸窗口生命周期回归、后台更新规划）
bash scripts/build.sh         # 生成 build.noindex/PhotoMotion.app（ad-hoc 签名）
open build.noindex/PhotoMotion.app
bash scripts/smoke-test.sh    # 启动烟测：启动→去重→重复打开（单实例）→优雅退出→无新崩溃报告
```

签名身份：默认 ad-hoc；有开发者证书时可用 `SIGN_ID="Developer ID Application: …" bash scripts/build.sh`
（或把身份写在一行 `.sign-id` 文件里，参照 Perglasses 的做法，该文件已 gitignore）。

图标生成：`swift scripts/make-icon.swift && iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns`

## 结构（对照 Perglasses）

```text
Sources/PhotoMotionApp/
├── App/PhotoMotionApp.swift                 # @main，窗口组 + 主题/显示模式菜单 + 设置场景
├── App/PhotoMotionIOSApp.swift            # iOS 入口 + BGAppRefreshTask（#if os(iOS)）
├── Model/SlideshowModel.swift               # 播放状态机 + 持久化 + 单一定时器 + 主题状态
├── Model/PhotoLoader.swift                  # CGImageSource 降采样解码 + 内存缓存
├── Model/Platform.swift                   # 平台图片类型适配（macOS NSImage / iOS UIImage）
├── Model/FolderScanner.swift                # 纯逻辑扫描/去重（可测）
├── Model/KenBurns.swift                     # 动效规格（纯逻辑）
├── Model/PerceptualDedup.swift              # dHash 感知指纹 + 相似去重（保留高清代表）
├── Model/VisionFingerprint.swift            # Apple Vision AI 特征指纹 + 判断引擎（指纹/AI/混合）
├── Model/PhotoItem.swift                    # 照片条目（含远程来源/署名）
├── Model/PhotoTheme.swift                   # 主题、搜索设置（含后台更新）、预置主题
├── Model/APIKeysConf.swift                # conf/photomotion.conf 密钥文件读取
├── Model/GalleryUpdatePlanner.swift         # 后台更新规划（合并/文件夹差异/刷新时机）
├── Views/ContentView.swift                  # 主窗口 UI：拖拽、主题条、播放列表、控制栏
├── Views/ContentViewIOS.swift             # iOS 触控版界面（#if os(iOS)）
├── Views/SlideshowView.swift                # 画布：交叉淡化 + Ken Burns
├── Networking/PhotoSearchProvider.swift     # Openverse/Wikimedia/Picsum/Google/Unsplash 搜索源
├── Networking/ImageCacheStore.swift         # 本地图片缓存（SHA256 文件名 + index.json，可裁剪）
├── Networking/ThemeService.swift            # 主题搜图 → 下载入缓存 → 分辨相似 → 播放列表
├── Settings/SettingsView.swift              # 设置：主题关键词 / 搜索源与密钥 / 相似分辨 / 本地缓存 / 后台更新与登录项
├── Wallpaper/DesktopWallpaperController.swift  # 桌面层动画窗口
├── Wallpaper/SystemWallpaper.swift          # 系统壁纸设置
└── Demo/DemoPhotos.swift                    # 代码生成演示照片
```

## 已知边界（v1）

- 动态壁纸需要 app 保持运行（关窗不退模式下没问题，⌘Q 退出即恢复静态桌面图）；登录自启在设置里开启。另注意 ⌘H 隐藏 app 会把动态壁纸窗口一起隐藏，想看桌面请用最小化主窗口。
- 照片图库（Photos.app）尚未接入；当前来源是本地文件夹 + 按主题网上搜图。
- Google/Unsplash 密钥只存在本机 UserDefaults，不上传任何服务器；Openverse 等免密钥源无需配置。
- 指纹数据库行数随去重过的照片累积（每行约数 KB）；如需清理可在设置 → 本地缓存清空，或删除 Application Support/PhotoMotion 目录。

## License

MIT License. See [LICENSE](LICENSE).
