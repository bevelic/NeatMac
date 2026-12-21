import AppKit
import NeatMacCore
import SwiftUI

struct ExclusionListView: View {
    @Bindable var state: AppState
    @State private var newKind: ExclusionEntry.Kind = .path
    @State private var newValue = ""
    @State private var newNote = ""
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(NeatTheme.gradient(for: .exclusions))
                        .frame(width: 42, height: 42)
                        .shadow(color: NeatTheme.brandAmber.opacity(0.32), radius: 8, y: 3)
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("防误删保护与排除列表")
                        .font(.title2.bold())
                    Text("内置保护 Apple 系统组件、系统级目录、运行中应用与核心用户数据，并支持添加自定义排除规则。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            // Add Exclusion Card
            HStack(spacing: 10) {
                NeatDropdownButton(
                    title: newKind.title,
                    icon: newKind == .path ? "folder.fill" : "app.badge.checkmark",
                    iconTint: NeatTheme.brandAmber
                ) {
                    ForEach(ExclusionEntry.Kind.allCases, id: \.self) { kind in
                        Button {
                            newKind = kind
                        } label: {
                            Label(
                                kind.title,
                                systemImage: newKind == kind ? "circle.inset.filled" : "circle"
                            )
                        }
                    }
                }

                TextField(
                    newKind == .path ? "输入要保护的绝对路径，例如 ~/Library/Caches/..." : "输入要保护的 Bundle ID，例如 com.example.app",
                    text: $newValue
                )
                .textFieldStyle(.plain)
                .font(.subheadline)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.88))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
                )

                if newKind == .path {
                    Button("浏览…") {
                        choosePath()
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                }

                TextField("备注（可选）", text: $newNote)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .frame(width: 145)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.88))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
                    )

                Button("添加") {
                    withAnimation(NeatTheme.snappySpring) {
                        state.addExclusion(kind: newKind, value: newValue, note: newNote)
                        newValue = ""
                        newNote = ""
                    }
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .exclusions)))
                .disabled(newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(14)
            .neatCard(cornerRadius: 14)
            .padding(.horizontal, 20)
            .padding(.bottom, 14)

            if state.exclusionEntries.isEmpty {
                NeatEmptyStateView(
                    icon: "shield.lefthalf.filled",
                    title: "暂无自定义排除项",
                    subtitle: "你可以在上方添加路径或 Bundle ID，或在任意扫描结果中点击屏蔽图标快速加入排除列表。",
                    accent: NeatTheme.brandAmber
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(state.exclusionEntries) { entry in
                            ExclusionEntryCard(entry: entry) {
                                withAnimation(NeatTheme.snappySpring) {
                                    state.removeExclusion(id: entry.id)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
        }
    }

    private func choosePath() {
        let panel = NSOpenPanel()
        panel.title = "选择要加入排除列表的文件或文件夹"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true

        if panel.runModal() == .OK, let url = panel.url {
            newValue = url.path
        }
    }
}

private struct ExclusionEntryCard: View {
    let entry: ExclusionEntry
    let onRemove: () -> Void

    @State private var isHovered = false

    var body: some View {
        let accent = entry.kind == .path ? NeatTheme.brandAmber : NeatTheme.brandViolet

        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(accent.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: entry.kind == .path ? "folder.fill.badge.minus" : "app.badge.checkmark")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(entry.value)
                        .font(.subheadline.weight(.medium))
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    NeatBadgePill(text: entry.kind.title, color: accent)
                }

                if !entry.note.isEmpty {
                    Text(entry.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            HStack(spacing: 2) {
                if entry.kind == .path {
                    NeatIconActionButton(
                        systemImage: "magnifyingglass",
                        helpText: "在 Finder 中显示",
                        tint: accent
                    ) {
                        RunningAppController.revealInFinder(URL(fileURLWithPath: entry.value))
                    }
                }

                NeatIconActionButton(
                    systemImage: "trash",
                    helpText: "移除排除项",
                    tint: NeatTheme.brandCoral,
                    action: onRemove
                )
            }
            .opacity(isHovered ? 1.0 : 0.6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .neatCard(cornerRadius: 12, isHighlighted: isHovered, accent: accent)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}
