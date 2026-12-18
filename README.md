# NeatMac

[![CI](https://github.com/lvshp/NeatMac/actions/workflows/ci.yml/badge.svg)](https://github.com/lvshp/NeatMac/actions/workflows/ci.yml)
[![Release](https://github.com/lvshp/NeatMac/actions/workflows/release.yml/badge.svg)](https://github.com/lvshp/NeatMac/releases)

原生 macOS 清理与卸载工具（SwiftUI + AppKit），轻量、快速、安全。

## 核心功能

- **概览与实时性能监测**：实时展示 Macintosh HD 磁盘空间、物理内存占用与 CPU 负载，提供各项清理工具快捷入口。
- **应用干净卸载**：扫描 `/Applications` 与 `~/Applications`，支持搜索与按大小/名称排序；自动读取应用代码签名 `App Groups` Entitlements，定位 `~/Library`、`Preferences/ByHost`、`ApplicationRecentDocuments`、厂商嵌套子目录（如 JetBrains / Adobe / Google）、每用户 Darwin 缓存及 `/Library` 系统级关联文件；卸载前自动检测运行状态，支持一键退出并卸载。
- **拖拽卸载**：将任意 `.app` 直接拖入窗口或拖拽区域，立即解析 Bundle ID 并列出全部关联文件供确认卸载。
- **应用废纸篓监控**：常驻菜单栏监听应用移入废纸篓行为，自动弹出右上角原生毛玻璃提醒浮窗，一键清理遗留关联文件。
- **残留文件清理**：对照全部已安装应用（含内嵌 PlugIns / Helpers / XPCServices / LoginItems、独立辅助可执行文件与输入法）及共享 SDK 白名单，精准识别已卸载应用的孤儿残留并按来源分组清理。
- **系统垃圾清理**：分类扫描用户缓存、应用与崩溃诊断日志、废纸篓等安全可清项。
- **开发垃圾清理**：深度扫描 Xcode（DerivedData / Archives / 模拟器缓存 / DeviceSupport / Previews）、Homebrew、Node / npm / Yarn / pnpm / Bun、SwiftPM / CocoaPods / Gradle / Maven / Go / Cargo / pip / uv、AI / Docker 缓存，以及带项目校验的 Rust `target` 与 Node `node_modules`。
- **大文件清理**：优先通过 macOS Spotlight 索引秒级定位个人目录或外接磁盘中除系统与 `.app` 之外的超大文件（支持未索引磁盘的多核并发回退扫描），按视频/压缩包/文档/图片/音频分类筛选。
- **AI 智能照片清理**：同时支持 **Apple 系统照片图库（含 iCloud 照片，按需加载预览图）** 与 **本地文件夹**；先通过原生 Apple Vision 视觉特征在本地高速聚类相似连拍组，再由自定义接入的多模态视觉大模型（支持 **OpenAI 兼容接口**、**Anthropic Claude 原生**、**Google Gemini 原生** 及 **Ollama / LM Studio 本地离线模型**，API Key 安全存入 macOS 钥匙串）精细对比人物表情、闭眼、清晰度与构图，自动选出最佳照片并附带评分与理由；支持断点续传缓存、高清灯箱放大对比，以及安全移入系统照片「最近删除」（30 天可恢复）或废纸篓。
- **空间分析**：多核并发计算目录体积，支持可视化占比条与面包屑逐层下钻定位空间大户。
- **重复文件查找**：采用「大小分桶 → 16 KB 头尾快哈希 → 全量流式 SHA-256」三阶段精确比对，支持智能勾选副本（每组保留最早/最新文件）。
- **应用内自动更新**：基于 GitHub Releases 自动检查更新，支持应用内实时下载进度条与一键「安装并重启」。
- **安全边界与排除列表**：
  - 默认「移到废纸篓」（可恢复），切换「永久删除」需二次确认，清理过程提供毛玻璃实时进度浮层；
  - 遇到受权限保护的残留或手动勾选的系统级文件时，按需触发 macOS 原生管理员授权弹窗批量清理；
  - 硬编码保护 Apple 系统组件（`com.apple.*`、`/System/*`）与核心用户数据目录（桌面、文稿、钥匙串、邮件、Safari 等），支持自定义路径与 Bundle ID 排除列表。

## 环境要求

- macOS 14.0+ (Apple Silicon / arm64)
- Swift 6.0+ / Xcode 16+

## 编译与运行

```bash
# 运行单元测试
swift test

# 构建并打包 NeatMac.app（默认使用 ad-hoc 签名）
./scripts/build_app.sh release

# 如需使用本地 Apple Development 证书签名：
NEATMAC_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/build_app.sh release

# 启动应用
open build/NeatMac.app
```

也可以直接用 Xcode 打开 `Package.swift` 进行开发和调试。

## 自动化打包与发布（GitHub Actions）

- **CI**：每次推送到 `main` 或发起 Pull Request 时，自动在 `macos-15` 运行 `swift test` 与构建打包验证。
- **自动发布 Release**：推送以 `v` 开头的版本标签（或在 GitHub Actions 页面手动触发 `Release` 工作流）即可自动编译 arm64 版本、生成 `.dmg` / `.zip` 与 `SHA-256` 校验文件并发布到 Releases：

```bash
git tag v1.0.0
git push origin v1.0.0
```

> 首次打开 GitHub Releases 下载的未公证安装包时，如 macOS 提示无法验证开发者，可运行 `xattr -cr /Applications/NeatMac.app` 或在「系统设置 → 隐私与安全性」中允许打开。

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
