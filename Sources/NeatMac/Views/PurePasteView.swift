import AppKit
import NeatMacCore
import SwiftUI

struct PurePasteView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case formatting
        case customRules
        case exceptions
        case playground

        var id: String { rawValue }

        var title: String {
            switch self {
            case .formatting: return L10n.t("格式与文本", "Formatting")
            case .customRules: return L10n.t("自定义规则", "Custom Rules")
            case .exceptions: return L10n.t("排除与保护", "Exceptions")
            case .playground: return L10n.t("效果测试", "Test Rules")
            }
        }

        var systemImage: String {
            switch self {
            case .formatting: return "text.alignleft"
            case .customRules: return "wand.and.stars"
            case .exceptions: return "shield.lefthalf.filled"
            case .playground: return "play.square.fill"
            }
        }
    }

    @Bindable var state: AppState
    @State private var selectedTab: Tab = .formatting
    @State private var customTrackingInput = ""
    @State private var newRuleName = ""
    @State private var newRulePattern = ""
    @State private var newRuleReplacement = ""
    @State private var newRuleIsRegex = false
    @State private var newRuleCaseSensitive = false
    @State private var newAppBundleID = ""
    @State private var newAppDisplayName = ""
    @State private var sandboxInput = "https://link.zhihu.com/?target=https%3A%2F%2Fexample.com%2Farticle%3Futm_source%3Dwechat%26id%3D42   \n\n这是一段从网页复制的\u{200B}示例文本，  包含多余空格和隐藏零宽字符。\n作者：示例作者\n链接：https://zhihu.com/question/123\n来源：知乎\n著作权归作者所有。"
    @Namespace private var tabNS
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neatAppearance) private var appearance

    private var accent: Color {
        appearance.resolvedAccent(for: .purePaste)
    }

    private let gradient = NeatTheme.gradient(for: .purePaste)

    private var isPausedNow: Bool {
        if let until = state.purePastePausedUntil {
            return until > Date()
        }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            headerView
            statusControlStrip
            tabBarView

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch selectedTab {
                    case .formatting:
                        formattingTabView
                    case .customRules:
                        customRulesTabView
                    case .exceptions:
                        exceptionsTabView
                    case .playground:
                        playgroundTabView
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .onAppear {
            customTrackingInput = state.purePasteConfig.customTrackingParameters.joined(separator: ", ")
            if state.installedApps.isEmpty && !state.isLoadingApps {
                Task { await state.loadInstalledApps() }
            }
        }
    }

    // MARK: - Header & Status Strip

    private var headerView: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(gradient)
                    .frame(width: 42, height: 42)
                    .shadow(color: accent.opacity(0.32), radius: 8, y: 3)
                Image(systemName: "doc.plaintext.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("纯净粘贴", "Pure Paste"))
                    .font(.title2.bold())
                Text(L10n.t("复制文本时自动清除字体样式、链接追踪参数和隐藏字符。", "Strip rich formatting, tracking URLs, and invisible characters when copying text."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                state.purifyClipboardNow()
            } label: {
                Label(L10n.t("去格式", "Clean Now"), systemImage: "wand.and.rays")
            }
            .buttonStyle(NeatSecondaryButtonStyle())

            HStack(spacing: 8) {
                Text(state.purePasteConfig.isEnabled ? L10n.t("已开启", "On") : L10n.t("已关闭", "Off"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(state.purePasteConfig.isEnabled ? accent : .secondary)
                Toggle("", isOn: $state.purePasteConfig.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .neatCard(cornerRadius: 10, isHighlighted: state.purePasteConfig.isEnabled, accent: accent)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    private var statusControlStrip: some View {
        HStack(spacing: 12) {
            // Engine status pill
            HStack(spacing: 7) {
                Circle()
                    .fill(
                        !state.purePasteConfig.isEnabled
                            ? Color.secondary.opacity(0.4)
                            : (isPausedNow ? NeatTheme.brandAmber : NeatTheme.brandEmerald)
                    )
                    .frame(width: 8, height: 8)
                Text(engineStatusLabel)
                    .font(.caption.weight(.medium))
            }

            Divider().frame(height: 14)

            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(accent)
                Text(L10n.t("本次已处理 \(state.purePasteCleanedCount) 次", "\(state.purePasteCleanedCount) cleaned"))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if let latest = state.purePasteRecentEvents.first {
                Divider().frame(height: 14)
                HStack(spacing: 5) {
                    Image(systemName: "bolt.fill")
                        .font(.caption2)
                        .foregroundStyle(NeatTheme.brandEmerald)
                    Text(L10n.t("最近耗时 \(AppState.formatMicroseconds(latest.durationMicroseconds))", "Last: \(AppState.formatMicroseconds(latest.durationMicroseconds))"))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if state.purePasteConfig.isEnabled {
                if isPausedNow {
                    Button {
                        state.resumePurePaste()
                    } label: {
                        Label(L10n.t("恢复监听", "Resume"), systemImage: "play.fill")
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(gradient: gradient))
                } else {
                    Button {
                        state.armSkipNextPurePasteCopy()
                    } label: {
                        Label(
                            state.purePasteSkipNextArmed
                                ? L10n.t("将跳过下次", "Skipping")
                                : L10n.t("跳过下次", "Skip Next"),
                            systemImage: "forward.frame"
                        )
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())

                    Button {
                        state.pausePurePaste(minutes: 5)
                    } label: {
                        Label(L10n.t("暂停 5 分钟", "Pause 5m"), systemImage: "pause.circle")
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .neatCard(cornerRadius: 12)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private var engineStatusLabel: String {
        if !state.purePasteConfig.isEnabled {
            return L10n.t("已关闭（仍可手动清除剪贴板格式）", "Off (manual clean available)")
        }
        if isPausedNow {
            return L10n.t("已暂停", "Paused")
        }
        if state.purePasteSkipNextArmed {
            return L10n.t("运行中 · 下一次复制将保留原格式", "Active · next copy kept as-is")
        }
        return L10n.t("运行中", "Active")
    }

    private var tabBarView: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(NeatTheme.snappySpring) {
                        selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 12, weight: .semibold))
                        Text(tab.title)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        if tab == .customRules && !state.purePasteConfig.customRules.isEmpty {
                            Text("\(state.purePasteConfig.customRules.count)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(accent.opacity(0.18), in: Capsule())
                                .foregroundStyle(accent)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.13) : Color.white.opacity(0.92))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.22 : 0.8), lineWidth: 0.8)
                                )
                                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.07), radius: 5, y: 2)
                                .matchedGeometryEffect(id: "purePasteTabPill", in: tabNS)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Button(L10n.t("恢复默认", "Reset Defaults")) {
                state.resetPurePasteConfig()
                customTrackingInput = ""
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.trailing, 6)
        }
        .padding(4)
        .neatLiquidGlass(in: Capsule(), tint: Color.primary.opacity(0.03), interactive: true)
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
    }

    // MARK: - 1. Formatting & Precise Text Control

    private var formattingTabView: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Automatic Formatting Removal
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader(
                    title: L10n.t("格式处理", "Formatting"),
                    subtitle: L10n.t("清除从网页、文档和聊天软件复制的字体、字号、颜色与背景。", "Strip fonts, sizes, colors, and backgrounds copied from web pages or documents.")
                )

                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: $state.purePasteConfig.stripRichTextFormatting) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("清除富文本格式", "Strip Rich Text Formatting"))
                                .font(.subheadline.weight(.medium))
                            Text(L10n.t("粘贴时自动采用目标应用的默认字体和段落样式。", "Pasted text inherits the destination app's native typography."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    Divider().opacity(0.4)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.t("超链接处理", "Hyperlink Handling"))
                            .font(.subheadline.weight(.medium))

                        HStack(spacing: 8) {
                            ForEach(PurePasteLinkHandling.allCases) { mode in
                                let active = state.purePasteConfig.linkHandling == mode
                                Button {
                                    withAnimation(NeatTheme.snappySpring) {
                                        state.purePasteConfig.linkHandling = mode
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(active ? accent : .secondary)
                                                .font(.caption)
                                            Text(mode.shortTitle)
                                                .font(.subheadline.weight(.semibold))
                                        }
                                        Text(linkHandlingDescription(mode))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(10)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(active ? accent.opacity(colorScheme == .dark ? 0.18 : 0.10) : Color.primary.opacity(0.04))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(active ? accent.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(14)
                .neatCard(cornerRadius: 14)
            }

            // Precise Text Controls
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader(
                    title: L10n.t("文本清理", "Text Cleanup"),
                    subtitle: L10n.t("按需处理空格、换行、隐藏字符和网站复制附带的版权说明。", "Clean whitespace, line breaks, invisible characters, and appended copy notices.")
                )

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 10) {
                    optionToggleCard(
                        title: L10n.t("清除隐藏字符", "Strip Invisible Chars"),
                        subtitle: L10n.t("删除网页和文档中不可见的零宽空格、BOM 与软连字符。", "Remove zero-width spaces, BOM, and soft hyphens."),
                        isOn: $state.purePasteConfig.stripZeroWidthCharacters
                    )
                    optionToggleCard(
                        title: L10n.t("统一换行符为 LF (\\n)", "Normalize Line Endings"),
                        subtitle: L10n.t("将 Windows CRLF / CR 统一转为 macOS 标准 LF。", "Convert CRLF/CR to standard LF."),
                        isOn: $state.purePasteConfig.normalizeLineEndingsToLF
                    )
                    optionToggleCard(
                        title: L10n.t("删除行尾空格", "Trim Trailing Spaces"),
                        subtitle: L10n.t("清理每行末尾多余的空格与制表符，保留行首缩进。", "Remove trailing spaces/tabs while keeping indentation."),
                        isOn: $state.purePasteConfig.trimTrailingWhitespacePerLine
                    )
                    optionToggleCard(
                        title: L10n.t("清除首尾空白", "Trim Outer Whitespace"),
                        subtitle: L10n.t("去掉整段文本开头和结尾的多余空格与换行。", "Strip leading and trailing spaces/newlines."),
                        isOn: $state.purePasteConfig.trimOuterWhitespace
                    )
                    optionToggleCard(
                        title: L10n.t("合并多余空格", "Collapse Multiple Spaces"),
                        subtitle: L10n.t("将行内连续空格合并为一个（保留行首缩进）。", "Collapse inline spaces while preserving indentation."),
                        isOn: $state.purePasteConfig.collapseSpaces
                    )
                    optionToggleCard(
                        title: L10n.t("合并段落内断行", "Unwrap Hard Line Breaks"),
                        subtitle: L10n.t("修复从 PDF 或网页复制的意外换行，保留段落与列表。", "Join broken lines while preserving paragraphs and lists."),
                        isOn: $state.purePasteConfig.unwrapLineBreaks
                    )
                    optionToggleCard(
                        title: L10n.t("删除空行", "Remove Blank Lines"),
                        subtitle: L10n.t("移除文本中的所有空白行。", "Strip all empty lines."),
                        isOn: $state.purePasteConfig.removeBlankLines
                    )
                    optionToggleCard(
                        title: L10n.t("去掉复制版权说明", "Strip Copy Notices"),
                        subtitle: L10n.t("移除知乎、CSDN、掘金等复制时附带的作者与来源声明。", "Remove appended attribution blocks from web articles."),
                        isOn: $state.purePasteConfig.stripCopyrightTrailers
                    )
                    optionToggleCard(
                        title: L10n.t("保留代码缩进", "Preserve Code Structure"),
                        subtitle: L10n.t("从编辑器或终端复制代码时，跳过断行与空格合并。", "Keep indentation and line breaks when copying code."),
                        isOn: $state.purePasteConfig.protectCodeBlocks
                    )
                }
            }

            // URL Cleaning
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader(
                    title: L10n.t("链接清理", "URL Cleanup"),
                    subtitle: L10n.t("还原外链跳转并移除追踪参数，保留分 P、令牌等正常参数。", "Unwrap redirect links and remove tracking parameters while preserving functional params.")
                )

                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: $state.purePasteConfig.unwrapRedirectLinks) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("还原跳转链接", "Unwrap Redirect Links"))
                                .font(.subheadline.weight(.medium))
                            Text(L10n.t("自动提取知乎、CSDN、掘金、Google、YouTube 等中转链接的真实地址。", "Extract real destination URLs from redirect wrappers."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    Divider().opacity(0.4)

                    Toggle(isOn: $state.purePasteConfig.stripTrackingParameters) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("移除链接追踪参数", "Strip Tracking Parameters"))
                                .font(.subheadline.weight(.medium))
                            Text(L10n.t("自动清理常见追踪参数（如 utm_*、fbclid、spm、vd_source），可在下方追加自定义参数。", "Remove common tracking query params; add custom names below."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    if state.purePasteConfig.stripTrackingParameters {
                        HStack(spacing: 10) {
                            TextField(
                                L10n.t("自定义需剥离参数（英文逗号分隔，例如：ref_id, from_app）", "Custom tracking params (comma-separated)"),
                                text: $customTrackingInput
                            )
                            .textFieldStyle(.plain)
                            .font(.subheadline)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(appearance.theme.inputFillColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(appearance.theme.inputBorderColor, lineWidth: 1)
                            )

                            Button(L10n.t("保存参数", "Save Params")) {
                                let list = customTrackingInput
                                    .split(separator: ",")
                                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                    .filter { !$0.isEmpty }
                                state.purePasteConfig.customTrackingParameters = list
                                state.statusMessage = L10n.t("已更新自定义追踪参数列表", "Updated custom tracking parameters")
                            }
                            .buttonStyle(NeatSecondaryButtonStyle())
                        }
                    }
                }
                .padding(14)
                .neatCard(cornerRadius: 14)
            }
        }
    }

    // MARK: - 2. Custom Regex / Find-Replace Rules

    private var customRulesTabView: some View {
        let regexError = newRuleIsRegex ? PurePasteTextProcessor.validateRegex(newRulePattern) : nil

        return VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                title: L10n.t("自定义文本替换与正则规则", "Custom Find-Replace & Regex Rules"),
                subtitle: L10n.t("规则按顺序执行并自动预编译缓存，匹配任意文本片段或正则表达式。", "Rules execute in order with compiled regex caching.")
            )

            // Add Rule Form
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    inputField(placeholder: L10n.t("规则名称（例如：去除引用编号）", "Rule name"), text: $newRuleName)
                        .frame(width: 210)
                    inputField(placeholder: newRuleIsRegex ? L10n.t("正则表达式，例如：\\[\\d+\\]", "Regex pattern") : L10n.t("要查找的文本", "Find text"), text: $newRulePattern)
                    inputField(placeholder: L10n.t("替换为（留空表示删除）", "Replace with (empty to delete)"), text: $newRuleReplacement)
                        .frame(width: 200)
                }

                HStack(spacing: 14) {
                    Toggle(L10n.t("正则表达式", "Regex"), isOn: $newRuleIsRegex)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                    Toggle(L10n.t("区分大小写", "Case Sensitive"), isOn: $newRuleCaseSensitive)
                        .toggleStyle(.checkbox)
                        .font(.caption)

                    if let regexError {
                        Text(L10n.t("正则语法错误：\(regexError)", "Regex error: \(regexError)"))
                            .font(.caption)
                            .foregroundStyle(NeatTheme.brandCoral)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button(L10n.t("添加规则", "Add Rule")) {
                        let rule = PurePasteCustomRule(
                            name: newRuleName.trimmingCharacters(in: .whitespacesAndNewlines),
                            pattern: newRulePattern,
                            replacement: newRuleReplacement,
                            isRegex: newRuleIsRegex,
                            caseSensitive: newRuleCaseSensitive,
                            isEnabled: true
                        )
                        withAnimation(NeatTheme.snappySpring) {
                            state.addPurePasteCustomRule(rule)
                            newRuleName = ""
                            newRulePattern = ""
                            newRuleReplacement = ""
                        }
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(gradient: gradient))
                    .disabled(newRulePattern.isEmpty || regexError != nil)
                }
            }
            .padding(14)
            .neatCard(cornerRadius: 14)

            // Quick Presets
            HStack(spacing: 8) {
                Text(L10n.t("快捷预设：", "Presets:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                presetButton(
                    title: L10n.t("去除 [1] 引用编号", "Strip [1] Citations"),
                    rule: PurePasteCustomRule(name: "去除引用编号", pattern: #"\[\d+\]"#, replacement: "", isRegex: true)
                )
                presetButton(
                    title: L10n.t("移除 Markdown 加粗", "Strip Markdown Bold"),
                    rule: PurePasteCustomRule(name: "移除 Markdown 加粗", pattern: #"\*\*(.+?)\*\*"#, replacement: "$1", isRegex: true)
                )
                presetButton(
                    title: L10n.t("去除行首项目符号", "Strip Bullet Prefixes"),
                    rule: PurePasteCustomRule(name: "去除行首项目符号", pattern: #"(?m)^\s*[•·▪◦]\s*"#, replacement: "", isRegex: true)
                )
                Spacer()
            }

            if state.purePasteConfig.customRules.isEmpty {
                NeatEmptyStateView(
                    icon: "wand.and.stars",
                    title: L10n.t("暂无自定义规则", "No Custom Rules"),
                    subtitle: L10n.t("在上方添加文本替换或正则表达式，或选用快捷预设。", "Add a find-replace or regex rule above, or pick a preset."),
                    accent: accent
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(state.purePasteConfig.customRules) { rule in
                        HStack(spacing: 12) {
                            Toggle("", isOn: Binding(
                                get: { rule.isEnabled },
                                set: { _ in state.togglePurePasteCustomRule(id: rule.id) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(rule.name.isEmpty ? L10n.t("未命名规则", "Untitled Rule") : rule.name)
                                        .font(.subheadline.weight(.semibold))
                                    if rule.isRegex {
                                        NeatBadgePill(text: "Regex", color: NeatTheme.brandViolet)
                                    }
                                    if rule.caseSensitive {
                                        NeatBadgePill(text: "Aa", color: NeatTheme.brandBlue)
                                    }
                                }
                                HStack(spacing: 6) {
                                    Text(rule.pattern)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Image(systemName: "arrow.right")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                    Text(rule.replacement.isEmpty ? L10n.t("(删除)", "(delete)") : rule.replacement)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }

                            Spacer()

                            NeatIconActionButton(
                                systemImage: "trash",
                                helpText: L10n.t("删除规则", "Delete Rule"),
                                tint: NeatTheme.brandCoral
                            ) {
                                withAnimation(NeatTheme.snappySpring) {
                                    state.removePurePasteCustomRule(id: rule.id)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .neatCard(cornerRadius: 12)
                    }
                }
            }
        }
    }

    // MARK: - 3. Smart Exceptions & App Rules

    private var exceptionsTabView: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Built-in Smart Protections
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader(
                    title: L10n.t("内置保护", "Built-in Protections"),
                    subtitle: L10n.t("自动跳过密码、文件、图片以及表格和设计软件的专有剪贴板对象。", "Automatically skip passwords, files, images, and proprietary spreadsheet or design payloads.")
                )

                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: $state.purePasteConfig.ignorePasswordManagers) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("保护密码管理器内容", "Protect Password Managers"))
                                .font(.subheadline.weight(.medium))
                            Text(L10n.t("自动跳过 1Password、Bitwarden、Apple 密码、钥匙串访问等复制的密码与临时内容。", "Automatically skip passwords and temporary items from password managers."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    Divider().opacity(0.4)

                    Toggle(isOn: $state.purePasteConfig.ignoreNonTextContent) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("自动跳过文件与图片媒体", "Skip Files, Images & Media"))
                                .font(.subheadline.weight(.medium))
                            Text(L10n.t("在访达复制文件或复制 PNG/JPEG/TIFF/PDF/SVG 时完全放行。", "Leave Finder files, images, and PDFs completely untouched."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    Divider().opacity(0.4)

                    Toggle(isOn: $state.purePasteConfig.ignoreCompositeObjects) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("保护表格与设计软件复合对象", "Protect Composite Objects (Spreadsheets & Design Layers)"))
                                .font(.subheadline.weight(.medium))
                            Text(L10n.t("检测到 Excel/Numbers 单元格公式、Figma/Sketch/Keynote/Adobe 图层或 Xcode 界面对象时自动放行，避免丢失原生结构。", "Skip proprietary payloads from Excel, Keynote, Figma, Sketch, Adobe, and Xcode."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                }
                .padding(14)
                .neatCard(cornerRadius: 14)
            }

            // App Filter List
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    sectionHeader(
                        title: L10n.t("按应用过滤", "App-Specific Rules"),
                        subtitle: L10n.t("精细控制特定应用是否启用自动净化，支持排除列表与白名单模式。", "Control which apps are excluded or included.")
                    )
                    Spacer()
                    Picker("", selection: $state.purePasteConfig.appFilterMode) {
                        ForEach(PurePasteAppFilterMode.allCases) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }

                // Add App Bar
                HStack(spacing: 10) {
                    if !state.installedApps.isEmpty {
                        Menu {
                            ForEach(state.installedApps.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })) { app in
                                Button {
                                    state.addPurePasteAppRule(bundleID: app.bundleIdentifier, displayName: app.name)
                                } label: {
                                    Text("\(app.name) (\(app.bundleIdentifier))")
                                }
                            }
                        } label: {
                            Label(L10n.t("从已安装应用选择…", "Pick Installed App…"), systemImage: "plus.app")
                        }
                        .menuStyle(.borderlessButton)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(appearance.theme.inputFillColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(appearance.theme.inputBorderColor, lineWidth: 1)
                        )
                    }

                    inputField(placeholder: L10n.t("手动输入 Bundle ID，例如 com.apple.Notes", "Bundle ID, e.g. com.apple.Notes"), text: $newAppBundleID)
                    inputField(placeholder: L10n.t("显示名称（可选）", "Display name"), text: $newAppDisplayName)
                        .frame(width: 150)

                    Button(L10n.t("添加", "Add")) {
                        withAnimation(NeatTheme.snappySpring) {
                            state.addPurePasteAppRule(bundleID: newAppBundleID, displayName: newAppDisplayName)
                            newAppBundleID = ""
                            newAppDisplayName = ""
                        }
                    }
                    .buttonStyle(NeatPrimaryButtonStyle(gradient: gradient))
                    .disabled(newAppBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(14)
                .neatCard(cornerRadius: 14)

                if state.purePasteConfig.appRules.isEmpty {
                    Text(L10n.t("当前未配置任何应用规则。", "No app rules configured."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 8) {
                        ForEach(state.purePasteConfig.appRules) { rule in
                            HStack(spacing: 10) {
                                Image(systemName: "app.badge.checkmark")
                                    .foregroundStyle(accent)
                                    .font(.subheadline)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rule.displayName)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Text(rule.bundleIdentifier)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                NeatIconActionButton(
                                    systemImage: "xmark.circle.fill",
                                    helpText: L10n.t("移除应用", "Remove App"),
                                    tint: .secondary
                                ) {
                                    withAnimation(NeatTheme.snappySpring) {
                                        state.removePurePasteAppRule(bundleID: rule.bundleIdentifier)
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .neatCard(cornerRadius: 10)
                        }
                    }
                }
            }

            // Performance Guardrail
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader(
                    title: L10n.t("大文本限制", "Large Text Limit"),
                    subtitle: L10n.t("超过上限时仍会清除富文本格式，但跳过 URL 扫描与正则替换，避免大段日志卡顿。", "Above this threshold, rich formatting is still stripped while URL/regex passes are skipped.")
                )

                HStack(spacing: 12) {
                    Text(L10n.t("文本替换长度上限", "Text Transform Limit"))
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Picker("", selection: $state.purePasteConfig.maxTransformCharacters) {
                        Text("100,000 字符 (~100 KB)").tag(100_000)
                        Text("512,000 字符 (~512 KB)").tag(512_000)
                        Text("1,000,000 字符 (~1 MB)").tag(1_000_000)
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }
                .padding(14)
                .neatCard(cornerRadius: 14)
            }
        }
    }

    // MARK: - 4. Live Sandbox & Recent Activity

    private var playgroundTabView: some View {
        let previewResult = PurePasteTextProcessor.shared.process(
            plainText: sandboxInput,
            hadRichFormatting: false,
            config: state.purePasteConfig
        )

        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    sectionHeader(
                        title: L10n.t("规则测试", "Test Rules"),
                        subtitle: L10n.t("输入或读取当前剪贴板文本，查看当前规则的处理结果与耗时。", "Preview how current rules transform text and inspect execution latency.")
                    )
                    Spacer()
                    Button(L10n.t("读取当前剪贴板", "Load Clipboard")) {
                        if let str = NSPasteboard.general.string(forType: .string) {
                            sandboxInput = str
                        }
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                }

                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L10n.t("原始文本", "Input"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(sandboxInput.count) 字符")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        TextEditor(text: $sandboxInput)
                            .font(.system(size: 12.5, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .frame(height: 150)
                            .background(appearance.theme.inputFillColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(appearance.theme.inputBorderColor, lineWidth: 1)
                            )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L10n.t("净化结果", "Output"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent)
                            Spacer()
                            Text("\(previewResult.outputText.count) 字符 · \(AppState.formatMicroseconds(previewResult.durationMicroseconds))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(NeatTheme.brandEmerald)
                        }
                        ScrollView {
                            Text(previewResult.outputText)
                                .font(.system(size: 12.5, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                        }
                        .frame(height: 150)
                        .background(accent.opacity(colorScheme == .dark ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(accent.opacity(0.28), lineWidth: 1)
                        )
                    }
                }

                HStack(spacing: 6) {
                    Text(L10n.t("命中规则：", "Applied:"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if previewResult.appliedRules.isEmpty {
                        Text(L10n.t("无变化", "No changes"))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(previewResult.appliedRules, id: \.self) { tag in
                            NeatBadgePill(text: tag, color: accent)
                        }
                    }
                    Spacer()
                }
            }
            .padding(14)
            .neatCard(cornerRadius: 14)

            // Recent Events
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader(
                    title: L10n.t("最近记录（仅保存在内存中）", "Recent Activity (In-Memory Only)"),
                    subtitle: L10n.t("用于查看最近处理过的剪贴板记录，退出应用后自动清空。", "Review recent clipboard changes; cleared when app quits.")
                )

                if state.purePasteRecentEvents.isEmpty {
                    Text(L10n.t("开启自动净化后，复制任意富文本或带追踪参数的链接即可在此查看记录。", "Enable Pure Paste and copy formatted text or tracked URLs to see activity here."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .neatCard(cornerRadius: 12)
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(state.purePasteRecentEvents.enumerated()), id: \.offset) { _, event in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(event.sourceAppName ?? L10n.t("系统剪贴板", "Clipboard"))
                                            .font(.subheadline.weight(.semibold))
                                        ForEach(event.appliedRules.prefix(3), id: \.self) { tag in
                                            NeatBadgePill(text: tag, color: accent)
                                        }
                                    }
                                    Text(event.previewText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(AppState.formatMicroseconds(event.durationMicroseconds))
                                        .font(.caption.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(NeatTheme.brandEmerald)
                                    Text("\(event.originalCharCount) → \(event.resultCharCount)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .neatCard(cornerRadius: 12)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Reusable Subviews

    private func sectionHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func optionToggleCard(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(12)
        .neatCard(cornerRadius: 12, isHighlighted: isOn.wrappedValue, accent: accent)
    }

    private func inputField(placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.subheadline)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(appearance.theme.inputFillColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(appearance.theme.inputBorderColor, lineWidth: 1)
            )
    }

    private func presetButton(title: String, rule: PurePasteCustomRule) -> some View {
        Button {
            withAnimation(NeatTheme.snappySpring) {
                state.addPurePasteCustomRule(rule)
            }
        } label: {
            Text("+ \(title)")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(accent.opacity(0.12), in: Capsule())
                .foregroundStyle(accent)
        }
        .buttonStyle(.plain)
    }

    private func linkHandlingDescription(_ mode: PurePasteLinkHandling) -> String {
        switch mode {
        case .stripAll:
            return L10n.t("仅保留纯文本，彻底移除超链接与样式", "Plain text only, strips all links and styles")
        case .preserveCleanLinks:
            return L10n.t("保留可点击链接，剥离原字体颜色底纹", "Keep clickable links without source styling")
        case .convertToMarkdown:
            return L10n.t("转换为 [文本](URL) 方便笔记与文档写作", "Convert to [text](URL) for docs & notes")
        }
    }
}
