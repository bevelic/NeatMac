# NeatMac

[![CI](https://github.com/lvshp/NeatMac/actions/workflows/ci.yml/badge.svg)](https://github.com/lvshp/NeatMac/actions/workflows/ci.yml)
[![Release](https://github.com/lvshp/NeatMac/actions/workflows/release.yml/badge.svg)](https://github.com/lvshp/NeatMac/releases)

原生 macOS 清理与卸载工具（SwiftUI + AppKit），轻量、快速、安全。

## 核心功能

- **应用干净卸载**：扫描 `/Applications` 与 `~/Applications`，支持搜索与按大小/名称排序；自动定位 `~/Library`（`Application Support`、`Caches`、`Preferences`、`Containers`、`Group Containers`、`Saved Application State`、`Logs`、`LaunchAgents`、`HTTPStorages`、`WebKit`、`Application Scripts`）、厂商嵌套子目录（如 JetBrains / Adobe / Google）、每用户 Darwin 缓存及 `/Library` 系统级关联文件；卸载前自动检测运行状态，支持一键退出并卸载。
- **拖拽卸载**：将任意 `.app` 直接拖入窗口或拖拽区域，立即解析 Bundle ID 并列出全部关联文件供确认卸载。
- **应用废纸篓监控**：常驻菜单栏监听应用移入废纸篓行为，自动弹出右上角原生毛玻璃提醒浮窗，一键清理遗留关联文件。
- **残留文件清理**：对照全部已安装应用（含内嵌 PlugIns / Helpers / XPCServices / LoginItems）与内置白名单，识别已卸载应用的孤儿残留文件并按来源分组清理。
- **系统垃圾清理**：分类扫描用户缓存、应用与用户日志、废纸篓及开发垃圾（Xcode `DerivedData`、`CoreSimulator/Caches`、`SwiftPM` / `CocoaPods` / `Carthage` 缓存）。
- **大文件清理**：优先通过 macOS Spotlight 索引秒级定位个人目录或外接磁盘中除系统与 `.app` 之外的超大文件（支持未索引磁盘的多核并发回退扫描），按视频/压缩包/文档/图片/音频分类筛选。
- **安全边界与排除列表**：
  - 默认「移到废纸篓」（可恢复），切换「永久删除」需二次确认；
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
