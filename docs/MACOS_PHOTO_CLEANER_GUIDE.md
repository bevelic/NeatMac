# NeatMac AI 智能照片清理 — macOS 验证与发布执行手册

> 本文档用于在 macOS 环境下编译、测试、真机验收 `dev` 分支新增的 **AI 智能照片清理** 模块。
> 回到 Mac 后，可直接按本文档逐步执行，或把本文件路径直接交给 AI 助手按步骤自动完成编译修复与测试。

---

## 1. 拉取并切换到 `dev` 分支

```bash
git fetch origin
git checkout -b dev origin/dev || git checkout dev
git pull origin dev
```

确认包含以下核心文件：
- `Resources/Info.plist`（已添加 `NSPhotoLibraryUsageDescription`）
- `Sources/NeatMacCore/PhotoCleaner/`（7 个核心文件）
- `Sources/NeatMac/Views/PhotoCleanerView.swift`
- `Sources/NeatMac/Views/PhotoAISettingsSheet.swift`
- `Tests/NeatMacCoreTests/PhotoCleanerTests.swift`

---

## 2. 编译与运行单元测试

### 2.1 运行全量单元测试
```bash
swift test
```
重点确认 `PhotoCleaner Tests` 套件中的 5 个用例全部通过：
1. `PhotoSimilarityEngine clusters within time window and splits large bursts`
2. `PhotoVisionLLMClient builds requests for OpenAI, Anthropic, Gemini, and Ollama`
3. `PhotoVisionLLMClient extracts text across protocols and parses fenced JSON`
4. `PhotoAnalysisCacheStore persists results by groupID and model`
5. `SimilarPhotoGroup local heuristic prefers favorite then sharpness`

### 2.2 编译 Release / Debug 可执行产物
```bash
swift build
```

> **若遇到 Swift 6 并发或 macOS SDK 签名报错**：
> - 检查 `PhotoImageLoader.swift`、`PhotoSourceService.swift`、`PhotoSimilarityEngine.swift` 中的 `PhotoKit` / `Vision` 类型导入与 `Sendable` 标注。
> - 修复后重新执行 `swift test` 与 `swift build`，确保 **0 error**。

---

## 3. 打包 `.app` 并验证照片图库权限

由于 macOS `PhotoKit` 访问系统照片图库需要读取打包后 `.app` 内的 `Info.plist` 权限描述（`NSPhotoLibraryUsageDescription`），请使用项目自带打包脚本构建 `.app` 后再启动真机验证：

```bash
./scripts/build_app.sh
```

启动构建好的 `NeatMac.app`（位于 `build/` 或脚本输出目录），进入左侧边栏 **空间清理 → 照片清理**。

---

## 4. 真机功能验收清单

### 4.1 本地文件夹模式
- [ ] 切换来源为 **「本地文件夹」**，选择一个含连拍/相似照片的测试目录（可先放 10–30 张照片）。
- [ ] 点击 **「开始扫描」**，确认进度条正常推进并聚出相似照片组。
- [ ] 点击照片卡片放大图标，确认高清灯箱预览能清晰查看表情细节。
- [ ] 勾选 1 张待清理照片并选择 **「移到废纸篓」**，点击 **「清理选中照片」**，确认文件进入废纸篓且界面立即刷新。

### 4.2 系统照片图库（含 iCloud）模式
- [ ] 切换来源为 **「系统照片图库」**，点击 **「开始扫描」**。
- [ ] 确认弹出 macOS 系统照片访问授权弹窗；授权后右上角状态胶囊变为 **「iCloud 图库 · 已授权完整访问」**。
- [ ] 验证包含 iCloud 云端照片时能正常拉取缩略图并完成 Apple Vision 特征聚类（不占用大量磁盘下载原图）。
- [ ] 勾选 1 张测试照片，点击 **「移至最近删除」**，确认系统二次弹窗提示后，照片成功进入 Apple 照片 App 的 **「最近删除」**（30 天可恢复）。

### 4.3 自定义视觉大模型接入
点击右上角 **「大模型设置」**，按需验证以下协议：
- [ ] **OpenAI 兼容接口**（OpenAI / 通义千问 Qwen-VL / 智谱 GLM-4V / OpenRouter / 硅基流动 / LM Studio）：填入 API Key 后点击 **「测试连接」** 成功，重启 App 后 Key 仍从系统钥匙串自动恢复。
- [ ] **Google Gemini 原生接口**（如 `gemini-2.5-flash`）：填入 API Key 点击 **「测试连接」** 成功。
- [ ] **Anthropic Claude 原生接口**（如 `claude-sonnet-4-20250514`）：填入 API Key 点击 **「测试连接」** 成功。
- [ ] **Ollama 本地原生接口**（如 `ollama pull qwen2.5vl:7b`）：不填 API Key 点击 **「测试连接」** 成功。

### 4.4 AI 选片与断点续传缓存
- [ ] 在单组详情页点击 **「AI 分析此组」**，确认返回最佳照片标记（`AI 最佳`）、评分胶囊、中文推荐理由及表情缺陷标签（如闭眼/模糊等），且其余照片自动勾选为待清理。
- [ ] 点击顶部 **「AI 一键挑最佳」** 跑多组分析；中途点击 **「暂停（已自动缓存）」**，再次点击 **「AI 一键挑最佳」**，确认前面已分析的组直接命中本地缓存（不重复调用 API）。

---

## 5. 验证无误后提交与合并到 `main`

如在 Mac 上做了编译修复或 UI 微调，先提交到 `dev`：
```bash
git add -A
git commit -m "fix(photo-cleaner): macOS build and runtime verification fixes"
git push origin dev
```

全部验收通过后合并到 `main`：
```bash
git checkout main
git pull origin main
git merge --no-ff dev
git push origin main
```
