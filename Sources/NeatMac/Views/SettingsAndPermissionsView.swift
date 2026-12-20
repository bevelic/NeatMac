import NeatMacCore
import SwiftUI

struct SettingsAndPermissionsView: View {
    @Bindable var state: AppState

    private let accent = NeatTheme.accent(for: .settings)
    private let gradient = NeatTheme.gradient(for: .settings)

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Header
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(gradient)
                            .frame(width: 42, height: 42)
                            .shadow(color: accent.opacity(0.32), radius: 8, y: 3)
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.t("设置、权限体检与清理历史", "Settings, Permissions & History"))
                            .font(.title2.bold())
                        Text(L10n.t("管理界面语言、开机自启、macOS 系统授权状态，并回查累计清理记录。", "Configure language, launch at login, macOS permissions, and inspect cleanup history."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        state.refreshSystemPermissions()
                    } label: {
                        Label(L10n.t("刷新权限状态", "Refresh Status"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                }

                // 1. System Permissions Checkup
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.t("系统权限体检", "System Permissions Checkup"))
                        .font(.headline)

                    HStack(spacing: 12) {
                        permissionCard(
                            title: L10n.t("完全磁盘访问权限", "Full Disk Access"),
                            subtitle: L10n.t("扫描系统缓存、废纸篓与应用深度残留所需", "Required to scan protected caches, Trash & app leftovers"),
                            isOK: state.fullDiskAccessStatus.isGranted,
                            statusText: state.fullDiskAccessStatus.isGranted
                                ? L10n.t("已授权", "Granted")
                                : L10n.t("建议开启", "Recommended"),
                            actionTitle: L10n.t("前往系统设置", "Open Settings")
                        ) {
                            SystemPermissionsService.openFullDiskAccessSettings()
                        }

                        permissionCard(
                            title: L10n.t("系统照片图库权限", "Photos Library Access"),
                            subtitle: L10n.t("读取 Apple 照片与 iCloud 缩略图并移入最近删除", "Needed for Apple Photos / iCloud similarity scanning"),
                            isOK: state.photoLibraryAuthStatus.canReadPhotos,
                            statusText: state.photoLibraryAuthStatus.canReadPhotos
                                ? L10n.t("已授权", "Granted")
                                : L10n.t("未授权", "Not Granted"),
                            actionTitle: state.photoLibraryAuthStatus == .notDetermined
                                ? L10n.t("立即请求授权", "Request Access")
                                : L10n.t("前往系统设置", "Open Settings")
                        ) {
                            if state.photoLibraryAuthStatus == .notDetermined {
                                Task { await state.requestPhotoLibraryPermission() }
                            } else {
                                SystemPermissionsService.openPhotosPrivacySettings()
                            }
                        }
                    }
                }

                // 2. General Preferences
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.t("通用与外观设置", "General Preferences"))
                        .font(.headline)

                    VStack(spacing: 0) {
                        // Language
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.t("界面语言 / Language", "Language / 界面语言"))
                                    .font(.subheadline.weight(.medium))
                                Text(L10n.t("切换简体中文或 English，立即生效", "Switch between Simplified Chinese and English immediately"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("", selection: $state.appLanguage) {
                                ForEach(AppLanguage.allCases) { lang in
                                    Text(lang.displayName).tag(lang)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 250)
                        }
                        .padding(14)

                        Divider().opacity(0.45)

                        // Launch at Login
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.t("开机自动启动", "Launch at Login"))
                                    .font(.subheadline.weight(.medium))
                                Text(L10n.t("随 macOS 登录自动在菜单栏运行，持续守护废纸篓残留提醒", "Start automatically in the menu bar on login for Trash Monitor"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if state.launchAtLoginStatus == .requiresApproval {
                                Button(L10n.t("在系统设置中批准", "Approve in Settings")) {
                                    SystemPermissionsService.openLoginItemsSettings()
                                }
                                .buttonStyle(NeatSecondaryButtonStyle())
                            }
                            Toggle("", isOn: Binding(
                                get: { state.launchAtLoginStatus.isEnabled },
                                set: { enabled in state.setLaunchAtLogin(enabled) }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }
                        .padding(14)

                        Divider().opacity(0.45)

                        // Default Deletion Mode
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.t("默认删除方式", "Default Deletion Mode"))
                                    .font(.subheadline.weight(.medium))
                                Text(L10n.t("推荐保持「移到废纸篓」，误删随时可恢复", "Recommended: Move to Trash for safe recovery"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            DeletionModeBar(mode: $state.deletionMode, compact: true)
                        }
                        .padding(14)
                    }
                    .neatCard(cornerRadius: 14)
                }

                // 3. Cleanup History
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("清理历史记录", "Cleanup History"))
                                .font(.headline)
                            Text(L10n.t(
                                "NeatMac 已累计为您释放 \(ByteFormat.string(from: state.totalCumulativeFreedBytes))（共 \(state.cleanupHistoryRecords.count) 次清理记录）",
                                "Total space reclaimed by NeatMac: \(ByteFormat.string(from: state.totalCumulativeFreedBytes)) across \(state.cleanupHistoryRecords.count) sessions"
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !state.cleanupHistoryRecords.isEmpty {
                            Button(L10n.t("清空历史", "Clear History")) {
                                state.clearCleanupHistory()
                            }
                            .buttonStyle(NeatSecondaryButtonStyle())
                        }
                    }

                    if state.cleanupHistoryRecords.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundStyle(.secondary)
                            Text(L10n.t("暂无清理记录。完成任意一次清理后，此处会记录释放体积与文件摘要，方便随时回查。", "No cleanup history yet. Completed cleanups will be logged here for auditing."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .neatCard(cornerRadius: 14)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(state.cleanupHistoryRecords.prefix(30)) { record in
                                HStack(alignment: .top, spacing: 12) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(NeatTheme.brandEmerald)
                                        .padding(.top, 2)

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(record.category)
                                                .font(.subheadline.weight(.semibold))
                                            NeatBadgePill(text: record.modeTitle, color: NeatTheme.brandIndigo)
                                            Text(Self.dateFormatter.string(from: record.date))
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                        if !record.sampleItems.isEmpty {
                                            Text(record.sampleItems.prefix(4).joined(separator: "、") + (record.itemCount > 4 ? " …" : ""))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }

                                    Spacer()

                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(ByteFormat.string(from: record.freedBytes))
                                            .font(.subheadline.weight(.bold).monospacedDigit())
                                            .foregroundStyle(NeatTheme.brandEmerald)
                                        Text(L10n.t("\(record.itemCount) 项", "\(record.itemCount) items"))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(12)
                                .neatCard(cornerRadius: 12)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .onAppear {
            state.refreshSystemPermissions()
        }
    }

    private func permissionCard(
        title: String,
        subtitle: String,
        isOK: Bool,
        statusText: String,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle()
                    .fill(isOK ? NeatTheme.brandEmerald : NeatTheme.brandAmber)
                    .frame(width: 9, height: 9)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                NeatBadgePill(text: statusText, color: isOK ? NeatTheme.brandEmerald : NeatTheme.brandAmber)
            }
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            HStack {
                Spacer()
                Button(actionTitle, action: action)
                    .buttonStyle(NeatSecondaryButtonStyle())
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neatCard(cornerRadius: 14, isHighlighted: !isOK, accent: NeatTheme.brandAmber)
    }
}
