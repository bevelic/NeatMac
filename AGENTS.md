# 项目约定

## 核心命令
- 文案检查：`./scripts/check-vale.sh`（可传具体文件路径；不传参数时检查 Git 暂存区）
- 构建验证：`swift build`（单元测试：`swift test`；打包 `.app`：`./scripts/build_app.sh`）

## 收尾硬要求
- 修改 `README.md`、`.swift`、`.strings`、`Localizable.xcstrings` 或其他可见文案后，必须运行 `./scripts/check-vale.sh` 并清零所有 `error`。
- 不得通过删除规则、降级 `level`、添加忽略注释或使用 `--no-verify` 规避检查。
- 如遇合理误报（例如注释提及旧版系统兼容术语），保留报错并在汇报中说明文件、行号与原因，由用户决定是否调整 `.vale/styles/MacProse/`。

## 语义与文案基准（按需追加）
- 只在此处沉淀 Vale 无法机检的“正反例”（保持精简，不复制词表）：
  - 反例：`管理您的快捷键设置` -> 正例：`快捷键`
  - 反例：`点击此处添加您的新项目` -> 正例：`添加项目`
  - 反例：`哎呀，出了点小问题，请稍后再试哦` -> 正例：`保存失败：网络超时，请重试`
