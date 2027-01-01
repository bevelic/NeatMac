<div align="center">

<img src="docs/assets/app-icon.png" alt="NeatMac App Icon" width="112" height="112" />

<h1>NeatMac</h1>

<p><strong>原生 macOS 磁盘清理、应用卸载、包更新与照片整理工具</strong></p>

<p>
  SwiftUI + AppKit 原生构建 · 适配 macOS 液态玻璃（Liquid Glass）· 本地优先 · MIT 开源
</p>

<p>
  <strong>简体中文</strong> ·
  <a href="README_EN.md">English</a> ·
  <a href="https://bevelic.com/products/neatmac/">产品官网与交互预览</a> ·
  <a href="https://github.com/bevelic/NeatMac/releases">下载最新版</a> ·
  <a href="https://github.com/bevelic/NeatMac/issues">反馈与建议</a>
</p>

<p>
  <a href="https://github.com/bevelic/NeatMac/actions/workflows/ci.yml"><img src="https://github.com/bevelic/NeatMac/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/bevelic/NeatMac/actions/workflows/release.yml"><img src="https://github.com/bevelic/NeatMac/actions/workflows/release.yml/badge.svg" alt="Release" /></a>
  <a href="https://github.com/bevelic/NeatMac/releases/latest"><img src="https://img.shields.io/github/v/release/bevelic/NeatMac?label=Release&color=4f46e5" alt="Latest Release" /></a>
  <a href="https://github.com/bevelic/NeatMac/releases"><img src="https://img.shields.io/github/downloads/bevelic/NeatMac/total?label=Downloads&color=0891b2" alt="Total Downloads" /></a>
</p>

<p>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20(arm64)-111827?logo=apple&logoColor=white" alt="Apple Silicon" />
  <img src="https://img.shields.io/badge/Swift-6.0%2B-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-10b981" alt="MIT License" /></a>
  <a href="https://github.com/bevelic/NeatMac/stargazers"><img src="https://img.shields.io/github/stars/bevelic/NeatMac?style=social" alt="GitHub Stars" /></a>
</p>

</div>

---

> [!TIP]
> 想先在线直观了解 NeatMac 的各个模块与交互体验？访问 **[Bevelic 产品宣传页（支持 7 大模块在线交互演示）](https://bevelic.com/products/neatmac/#nm-mac-showcase)**。
> 如果你同时使用 iPhone，欢迎搭配姊妹项目 **[PhotoCleaner for iOS](https://github.com/lvshp/PhotoCleaner)**（SwiftUI + Apple Vision + PhotoKit）。

## 设计原则

NeatMac 不依赖 Electron，也不常驻后台高权限守护进程：

| 维度 | 实现方式 |
| :--- | :--- |
| **原生性能** | SwiftUI + AppKit 原生构建，冷启动快，多核并发扫描 |
| **系统适配** | 适配 macOS 液态玻璃（Liquid Glass）效果，内置 4 套主题与 4 套通知样式 |
| **安全边界** | 默认移到废纸篓或「最近删除」可逆恢复，硬编码保护 Apple 系统组件与核心用户目录 |
| **隐私优先** | 零遥测上报，AI 密钥以 `0600` 权限存于本机，支持 Ollama / LM Studio 离线运行 |
| **开放可验** | MIT 开源，GitHub Actions 公开构建 arm64 `.dmg` / `.zip` 并附 `SHA-256` 校验 |

---

## 核心功能

### 1. 概览、全盘体检与菜单栏小组件
- 实时查看 **Macintosh HD 磁盘可用空间、内存占用与 CPU 负载**。
- **全盘体检**：并发扫描系统垃圾、应用残留与开发缓存，汇总可释放空间并按需清理。
- **菜单栏小组件**：查看实时指标、累计释放空间与快捷触发体检。

### 2. 应用卸载与废纸篓监控
- 扫描 `/Applications` 与 `~/Applications`，支持按 **体积、名称、安装时间（最新 / 最早）** 排序与即时搜索。
- 解析代码签名 `App Groups` Entitlements，定位 `~/Library`、`Preferences/ByHost`、`ApplicationRecentDocuments`、厂商嵌套子目录（JetBrains / Adobe / Google 等）、Darwin 每用户缓存与 `/Library` 系统级关联项。
- **拖拽卸载**：将 `.app` 拖入主窗口即可解析 Bundle ID 并列出全部关联文件。
- **废纸篓监控**：监听应用移入废纸篓动作，弹出提醒窗口清理关联残留。

### 3. 多生态应用与开发包更新（11 种生态）
统一检查本机已安装的桌面应用与命令行开发包更新，支持按生态筛选、搜索、**批量更新**（可随时停止）与**逐项忽略指定版本**。

<details>
<summary><strong>查看支持的 11 种包管理生态与适配细节</strong></summary>

| 生态 | 覆盖范围 | 适配细节 |
| :--- | :--- | :--- |
| **Homebrew** | macOS Cask 桌面应用 & CLI Formulae | Cask 更新需管理员权限时自动弹出原生密码授权框；支持清理孤儿 Cask 残留记录 |
| **npm / pnpm / Yarn / Bun** | JavaScript / Node.js 全局工具与包 | 自动识别 nvm / Homebrew / 用户目录多版本环境并查询 npm Registry |
| **pip / uv / Poetry / Conda** | Python 全局包、uv Tool 与环境 | 自动兼容 Homebrew Python 的 PEP 668（按需回退 `--break-system-packages`） |
| **Cargo** | Rust 全局 CLI 二进制工具 | 并发查询 crates.io 最新稳定版本 |
| **RubyGems** | Ruby 全局 Gem | 优先查找 Homebrew Ruby / rbenv / asdf / mise / rvm；命中系统 `/usr/bin/gem` 或只读权限时自动回退 `--user-install --no-document` |

</details>

### 4. AI 智能照片清理（Apple Vision + 自定义视觉大模型）
- **双数据源**：同时支持 **Apple 系统照片图库（含 iCloud 照片，按需加载预览图，不强行下载原图）** 与 **本地文件夹**，支持按相册、日期范围、相似度与时间窗口精准筛选。
- **五大独立子页面**：
  - **相似连拍** · **随手截图** · **模糊废片** · **大视频/录屏** · **已忽略（独立子页面，带 `96×96` 原始比例缩略图带，支持展开预览与随时恢复扫描）**。
- **原始比例完整缩略图**：所有网格与列表缩略图均按 `.scaledToFit()` 原始比例完整呈现，绝不裁切人物头部或画面边缘，并清晰标注 `LIVE` / `RAW` / `HDR` 与时长徽章。
- **大屏多图对比（2~4 张田字格）**：
  - 单击照片可选中 **2~4 张**（显示 `对比 #1~#4` 徽章），激活自适应大屏对比窗口；
  - 2 张时左右并排，3~4 张时自动切为 **2×2 田字格**，同时支持**全局同步缩放**与**每张图独立缩放（`-/+`、双击 2.5× 与独立拖动平移）**。
- **全屏预览与原生视频播放**：
  - 双击照片或点击放大镜进入全屏预览，支持 `← / →` 方向键与底部缩略图胶片条快速切图；
  - 「大视频/录屏」内置原生 `AVKit.VideoPlayer`，直接流畅播放本地与 iCloud 视频。
- **右上角「识图模型」快捷切换**：无需进入设置即可在多个已配置的视觉大模型间一键切换，自动挂载对应模型缓存，分析前提供**图片体积与 Token 用量预估**及**低分差（< 5 分）防误删人工确认保护**。

<details>
<summary><strong>点击查看支持的视觉大模型协议与快捷键盘操作</strong></summary>

#### 支持的视觉大模型协议
- **OpenAI 兼容**（OpenAI / 通义千问 / 智谱 GLM / 硅基流动 / OpenRouter / 任意兼容网关）
- **Anthropic Claude 原生**（含 MiniMax Anthropic 兼容端点与思考块解析）
- **Google Gemini 原生**
- **本地离线模型**（Ollama / LM Studio，零网络上传、零 API 费用）
- 支持 **一键拉取模型列表**、**3 档送审分辨率（768px 省流 / 1280px 清晰 / 原图）** 与 **官方思考深度（Thinking Effort）适配**。

#### 照片清理键盘快捷键
| 快捷键 | 作用 |
| :---: | :--- |
| `←` / `→` | 切换上一组 / 下一组相似照片；在全屏预览弹窗内切换上一张 / 下一张 |
| `C` | 打开已选中 2~4 张照片的大屏并排 / 田字格对比 |
| `K` | 保留本组推荐最佳，自动勾选其余待清理 |
| `Esc` | 关闭预览或对比弹窗 |

</details>

### 5. 空间分析（交互式环形饼图）与大文件 / 重复文件查找
- **空间分析（Space Lens）**：默认展示**流畅动画的交互式环形饼状图（Donut Chart）**，支持「饼图 / 列表」双视图切换；悬停或点击饼图任意扇区，右侧目录卡片同步高亮并自动滚动定位，点击文件夹直接逐层下钻。
- **重复文件查找**：采用「大小分桶 → 16 KB 头尾快哈希 → 全量流式 SHA-256」三阶段精确比对，100% 识别完全相同副本，支持一键保留最早/最新文件。
- **大文件清理**：优先调用 macOS Spotlight 索引秒级定位超大个人文件（未索引外接盘自动回退多核并发扫描），按视频/压缩包/文档/图片/音频分类筛选。
- **统一常用目录快捷选择**：重复文件、大文件与空间分析均内置快捷下拉菜单，默认用户主目录（`~`），一键切换 **个人目录、下载、桌面、文稿、图片、影片、音乐、iCloud 云盘、外接磁盘** 或选择电脑上任意路径。

### 6. 系统垃圾、开发清理、残留审计与启动项管理
- **孤儿残留清理**：对照全部已安装应用（含内嵌 PlugIns / Helpers / XPCServices / LoginItems、独立辅助可执行文件与输入法）与共享 SDK 白名单，精准发现已卸载应用的残留目录。
- **开发垃圾清理**：覆盖 Xcode（DerivedData / Archives / 模拟器 / DeviceSupport / Previews）、Homebrew、Node / npm / Yarn / pnpm / Bun、SwiftPM / CocoaPods / Gradle / Maven / Go / Cargo / pip / uv、AI & Docker 缓存，以及带项目配置文件校验的 `node_modules` 与 Rust `target`。
- **启动项与后台驻留管理**：审计 `~/Library/LaunchAgents`、`/Library/LaunchAgents` 与 `/Library/LaunchDaemons`，标记失效孤儿项并支持一键启停或移除非 Apple 第三方用户代理。

### 7. 实用工具：纯净粘贴、保持唤醒与液态玻璃菜单栏
- **纯净粘贴（Pure Paste）**：复制文本时自动清除富文本字体、颜色与背景，支持「纯文本 / 保留干净超链接 / 转为 Markdown 链接」三种模式；内置清除隐藏字符、换行与空格整理、保留代码缩进、还原外链跳转、移除链接追踪参数与自定义查找替换/正则规则，默认保护密码管理器、文件/图片以及表格与设计软件复合对象。
- **保持唤醒（Keep Awake）**：基于 macOS 原生 IOKit 电源断言防止休眠、调暗屏幕或启动屏保，支持快捷时长与自定义滑块、允许屏幕休眠、合盖保持唤醒、插拔电源与低电量自动切换，以及按应用运行自动保持唤醒。
- **液态玻璃菜单栏与一键释放内存**：极简液态玻璃弹窗，顶部集成柔和区分色「刷新 / 退出」图标按钮，内存旁提供纯扫把图标一键无密码释放闲置内存，保持唤醒与纯净粘贴采用单行纯图标快捷控制（支持 0 延迟悬停提示与弹性微交互）。

### 8. 设置中心：四套主题、排除列表与权限体检
- 重构为 **外观与主题 / 通用设置 / 排除列表 / 权限体检 / 清理历史 / NeatMac Pro** 六个标签页，将防误删排除规则统一归入设置管理。
- **4 套精选主题**：**默认暗黑**、**默认亮色**、**极光玻璃**（深海青紫极光）、**晨曦暖玉**（温润象牙暖光），支持自定义界面强调色与液态玻璃效果开关。
- **4 套独立通知风格**：**液态柔光**、**语义微彩**、**高对比悬浮**、**极简轻盈**，支持自由配置 `2s / 3s / 5s / 8s` 静默消失（默认 3 秒，鼠标悬停自动暂停）。
- **权限体检与一键修复**：切回应用自动刷新完全磁盘访问与照片权限状态；支持「修复并开启」一键重置旧记录、直达系统设置「完全磁盘访问权限」子页面、访达定位应用与「立即重启」生效。

---

## 系统架构

NeatMac 采用清晰的 **Swift Package 双目标分层架构**，核心业务与单元测试完全解耦于 UI，保证可维护性与高测试覆盖：

```mermaid
graph TB
    subgraph UI["NeatMac (SwiftUI + AppKit App Target)"]
        App[NeatMacApp & MenuBarExtra]
        Views[15 个功能视图 + 统一原生组件库]
        Theme[NeatTheme · 4 套主题 · Liquid Glass]
        State["AppState (@Observable @MainActor)"]
        App --> Views
        Views <--> State
        Theme -.环境注入.-> Views
    end

    subgraph Core["NeatMacCore (Pure Swift Library Target)"]
        Scanners[扫描引擎层<br/>AppDiscovery / Leftover / SystemJunk / Dev / LargeFile / Duplicate / SpaceExplorer / StartupItems]
        Photo[AI 照片引擎<br/>PhotoSourceService / PhotoSimilarityEngine / PhotoImageLoader / PhotoVisionLLMClient]
        Pkg[多生态更新引擎<br/>PackageUpdateManager · 11 生态]
        Safety[安全、工具与持久化<br/>SafetyPolicy / DeletionEngine / ExclusionStore / PurePaste / KeepAwake / SystemPermissionsService / UpdateChecker]
    end

    State --> Scanners
    State --> Photo
    State --> Pkg
    State --> Safety

    subgraph macOS["macOS Native Frameworks"]
        FW[Vision · PhotoKit · AVKit · IOKit · Spotlight MDQuery · ServiceManagement · AppKit]
    end

    Scanners --> FW
    Photo --> FW
    Safety --> FW
```

<details>
<summary><strong>点击查看代码目录结构</strong></summary>

```text
NeatMac/
├── Package.swift                        # Swift 6 Package 定义（NeatMac + NeatMacCore + Tests）
├── Resources/                           # Info.plist、NeatMac.entitlements、AppIcon.icns
├── scripts/build_app.sh                 # 本地 / CI 一键构建与签名 .app Bundle 脚本
├── .github/
│   ├── workflows/                       # ci.yml（推送/PR 自动测试）与 release.yml（Tag 自动发版）
│   └── release-notes/                   # 各版本结构化更新说明
├── Sources/
│   ├── NeatMac/                         # SwiftUI 表现层、AppState、NeatTheme、SharedViews 与各功能页面
│   └── NeatMacCore/                     # 纯业务核心层（扫描器、安全边界、多生态更新、AI 照片引擎）
└── Tests/NeatMacCoreTests/              # 43 项 Swift Testing 单元测试（5 大测试套件）
```

</details>

---

## 隐私与安全设计

> [!IMPORTANT]
> NeatMac 遵循 **本地优先（Local-First）** 与 **最小权限原则（Least Privilege）**，绝不收集任何用户数据、文件列表或遥测信息。

1. **默认可逆恢复**：文件清理默认「移到废纸篓」，系统照片清理统一移入 Apple 照片「最近删除」（保留 30 天并同步 iCloud）；切换「永久删除」强制弹出二次确认。
2. **硬编码安全红线**：`SafetyPolicy` 在底层严格保护所有 Apple 系统组件（`com.apple.*`、`/System/*`、`/usr/*`）及核心个人目录（桌面、文稿、钥匙串、邮件、Safari 等），并支持自定义路径与 Bundle ID 排除列表。
3. **按需管理员授权**：绝不常驻 Root 守护进程；仅在用户主动清理受保护的系统级残留或更新需权限的 Homebrew Cask 时，按需触发 macOS 原生管理员授权弹窗。
4. **AI 密钥与数据隔离**：大模型 API Key 仅以 `0600` 仅当前用户可读权限保存在本机应用配置中，直接与你配置的模型端点通信，无任何第三方中转服务器；使用 Ollama / LM Studio 时数据 100% 不出本机。
5. **公开构建与校验**：每个正式版本均由 GitHub Actions 在干净的 `macos-15` 环境中自动测试、编译打包，并随 Release 公布 `.dmg`、`.zip` 与 `SHA-256` 校验值。

---

## 性能与工程优化

- **原生 SwiftUI + Swift 6 并发**：无 WebView / Electron 进程开销，重型磁盘扫描与哈希计算全部在后台脱离主线程执行，UI 保持 60/120fps 顺滑响应。
- **Spotlight 加速与并发回退**：大文件清理优先通过 macOS Spotlight 索引快速检索，对未建立索引的外接磁盘自动回退多核并发遍历。
- **三阶段流式 SHA-256 去重**：先按文件大小分桶过滤 99% 非重复项 → 再读取 16 KB 头尾快哈希 → 仅对极少数真正候选文件执行流式全量 SHA-256，极大降低磁盘 I/O 与内存峰值。
- **iCloud 照片防卡顿加载**：采用异步 PhotoKit 请求 + 有界超时取消机制（`withTaskCancellationHandler`）与按需缩略图加载，避免慢速网络或云端占位图拖慢或阻塞扫描。
- **Vision 人脸优先清晰度评估**：结合 Apple Vision 特征向量聚类与人脸 ROI 区域拉普拉斯锐度评估，配合本地结果缓存与断点续传，大幅降低 AI Token 消耗。

---

## 安装与使用

### 方式一：下载预编译版本（推荐）

前往 **[GitHub Releases](https://github.com/bevelic/NeatMac/releases/latest)** 下载最新的 `NeatMac-vX.Y.Z-arm64.dmg`，拖入 `/Applications` 即可使用。应用内置自动检查更新，后续可在软件左下角一键升级。

> [!NOTE]
> 由于开源版本尚未进行 Apple Developer 公证，首次打开时如 macOS 提示“无法验证开发者”或“已损坏”，可在终端运行以下命令移除隔离属性后打开：
> ```bash
> xattr -cr /Applications/NeatMac.app
> ```
> 此外，更新未公证版本后若系统设置中「完全磁盘访问」开关虽显示开启但应用提示未生效，可在 **NeatMac → 设置 → 权限体检** 中点击 **「重置失效记录」** 一键清理旧签名记录并重新勾选即可。

### 方式二：从源码编译运行

**环境要求**：macOS 14.0+（Apple Silicon / arm64）、Swift 6.0+ / Xcode 16+。

```bash
# 克隆仓库
git clone https://github.com/bevelic/NeatMac.git
cd NeatMac

# 运行全部单元测试（32 项）
swift test

# 打包发布版 NeatMac.app（默认 ad-hoc 签名）
./scripts/build_app.sh release

# 可选：使用自己的 Apple 开发者证书签名（更新后完全磁盘访问权限可持久保留）
NEATMAC_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/build_app.sh release

# 启动应用
open build/NeatMac.app
```

也可以直接用 Xcode 打开 `Package.swift` 进行开发和调试。

---

## 项目归属、开发者与相关链接

- **托管组织**：[Bevelic（北纬海狸）](https://github.com/bevelic) · [产品官方网站](https://bevelic.com/products/neatmac/)
- **开发者 / 维护者**：[@lvshp](https://github.com/lvshp)
- **姊妹项目**：[PhotoCleaner for iOS](https://github.com/lvshp/PhotoCleaner)（iPhone 端 AI 相似照片整理应用）

> [!NOTE]
> 本项目现托管于 [bevelic](https://github.com/bevelic) 组织仓库下，开发者 [@lvshp](https://github.com/lvshp) 与托管组织并非同一账号主体。

### 参与贡献

欢迎通过 [Issues](https://github.com/bevelic/NeatMac/issues) 提交 Bug 反馈、功能建议或应用残留规则适配，也欢迎直接发起 [Pull Requests](https://github.com/bevelic/NeatMac/pulls)。提交 PR 前请确保 `swift test` 全部通过。

---

## Star History

<a href="https://www.star-history.com/#bevelic/NeatMac&Date">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=bevelic/NeatMac&type=Date&theme=dark" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=bevelic/NeatMac&type=Date" />
   <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=bevelic/NeatMac&type=Date" />
 </picture>
</a>

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源，你可以自由使用、修改与分发。
