import NeatMacCore
import SwiftUI

struct OverviewView: View {
    @Bindable var state: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // Header
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(NeatTheme.gradient(for: .overview))
                            .frame(width: 42, height: 42)
                            .shadow(color: NeatTheme.brandBlue.opacity(0.32), radius: 8, y: 3)
                        Image(systemName: "gauge.with.dots.needle.33percent")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.t("系统概览与性能监测", "System Overview & Smart Scan"))
                            .font(.title2.bold())
                        if let m = state.systemMetrics {
                            Text("\(m.chipName) · macOS \(m.macOSVersion) · \(L10n.t("已运行", "Uptime")) \(formatUptime(m.uptimeSeconds))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text(L10n.t("实时监测磁盘空间、内存与 CPU 占用，一键体检或快速直达各项清理工具。", "Live disk, memory, and CPU monitoring with one-click Smart Scan."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    if state.totalCumulativeFreedBytes > 0 {
                        NeatBadgePill(
                            text: L10n.t("累计已释放 \(ByteFormat.string(from: state.totalCumulativeFreedBytes))", "Reclaimed \(ByteFormat.string(from: state.totalCumulativeFreedBytes))"),
                            color: NeatTheme.brandEmerald,
                            icon: "sparkles"
                        )
                    }

                    Button {
                        state.refreshSystemMetrics()
                    } label: {
                        Label(L10n.t("刷新状态", "Refresh"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(NeatSecondaryButtonStyle())
                }

                // One-Click Smart Scan Hero Card
                smartScanCard

                // 3 Live Metric Cards
                if let m = state.systemMetrics {
                    HStack(spacing: 14) {
                        diskCard(m.disk)
                        memoryCard(m.memory)
                        cpuCard(m.cpuUsageFraction)
                    }
                }

                // Quick-Launch Action Grid
                VStack(alignment: .leading, spacing: 12) {
                    Text("快捷清理与工具")
                        .font(.headline)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        quickActionCard(
                            section: .uninstaller,
                            title: "应用干净卸载",
                            subtitle: "深度扫描 11 类用户目录、厂商子目录与系统项",
                            metric: state.installedApps.isEmpty ? nil : "\(state.installedApps.count) 个应用"
                        )
                        quickActionCard(
                            section: .leftovers,
                            title: "应用残留清理",
                            subtitle: "对照已安装清单识别孤儿缓存、偏好与容器",
                            metric: state.hasScannedLeftovers ? ByteFormat.string(from: state.totalLeftoverSize) : nil
                        )
                        quickActionCard(
                            section: .developerCleaner,
                            title: "开发垃圾清理",
                            subtitle: "Xcode、Brew、Node、Rust target 与 node_modules",
                            metric: state.hasScannedDevJunk ? ByteFormat.string(from: state.totalDevJunkSize) : nil
                        )
                        quickActionCard(
                            section: .largeFiles,
                            title: "大文件清理",
                            subtitle: "通过 Spotlight 查找大体积视频、镜像与压缩包",
                            metric: state.hasScannedLargeFiles ? ByteFormat.string(from: state.totalLargeFileSize) : nil
                        )
                        quickActionCard(
                            section: .spaceExplorer,
                            title: "空间分析",
                            subtitle: "逐层钻取目录体积，直观定位空间占用大户",
                            metric: nil
                        )
                        quickActionCard(
                            section: .duplicates,
                            title: "重复文件查找",
                            subtitle: "SHA-256 精确比对内容，智能保留一份原文件",
                            metric: state.hasScannedDuplicates ? ByteFormat.string(from: state.totalDuplicateReclaimableSize) : nil
                        )
                        quickActionCard(
                            section: .photoCleaner,
                            title: L10n.t("AI 智能照片清理", "AI Photo Cleaner"),
                            subtitle: L10n.t("支持 iCloud 图库与本地文件夹，自定义视觉大模型挑最佳表情", "iCloud Photos & local folders with custom VLM best-shot picking"),
                            metric: state.hasScannedPhotos && !state.similarPhotoGroups.isEmpty
                                ? L10n.t("\(state.similarPhotoGroups.count) 组相似", "\(state.similarPhotoGroups.count) groups")
                                : nil
                        )
                        quickActionCard(
                            section: .startupItems,
                            title: L10n.t("启动项管理", "Startup Items"),
                            subtitle: L10n.t("管理开机自启代理与后台守护进程，清理失效启动项", "Manage login agents, daemons & orphaned plists"),
                            metric: state.hasScannedStartupItems ? "\(state.startupItems.count)" : nil
                        )
                    }
                }
            }
            .padding(20)
        }
        .task {
            state.refreshSystemMetrics()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if state.selectedSection == .overview {
                    state.refreshSystemMetrics()
                }
            }
        }
    }

    private var smartScanCard: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(NeatTheme.brandGradient)
                    .frame(width: 50, height: 50)
                    .shadow(color: NeatTheme.brandIndigo.opacity(0.35), radius: 10, y: 4)
                if state.isRunningSmartScan {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.t("一键全盘体检", "One-Click Smart Scan"))
                    .font(.headline)
                if state.isRunningSmartScan {
                    Text(state.smartScanStatusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if state.hasCompletedSmartScan {
                    HStack(spacing: 8) {
                        Text(L10n.t("可安全清理 \(ByteFormat.string(from: state.smartScanReclaimableBytes))", "Safe to clean: \(ByteFormat.string(from: state.smartScanReclaimableBytes))"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(NeatTheme.brandEmerald)
                        NeatBadgePill(text: L10n.t("系统垃圾 \(ByteFormat.string(from: state.selectedJunkSize))", "Junk \(ByteFormat.string(from: state.selectedJunkSize))"), color: NeatTheme.brandEmerald)
                        NeatBadgePill(text: L10n.t("残留 \(ByteFormat.string(from: state.selectedLeftoverSize))", "Leftovers \(ByteFormat.string(from: state.selectedLeftoverSize))"), color: NeatTheme.brandViolet)
                        NeatBadgePill(text: L10n.t("开发缓存 \(ByteFormat.string(from: state.selectedDevJunkSize))", "Dev \(ByteFormat.string(from: state.selectedDevJunkSize))"), color: NeatTheme.brandIndigo)
                    }
                } else {
                    Text(L10n.t("并发扫描系统垃圾、已卸载应用残留与开发工具缓存，安全汇总后一键释放空间。", "Concurrently scan system junk, app leftovers, and developer caches for one-click safe cleanup."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if state.hasCompletedSmartScan && state.smartScanSelectedCount > 0 && !state.isRunningSmartScan {
                Button(L10n.t("一键清理", "Clean Now")) {
                    state.requestSmartScanClean()
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .systemJunk)))
                .disabled(state.isDeleting)
            }

            Button {
                Task { await state.runSmartScan() }
            } label: {
                Label(
                    state.isRunningSmartScan
                        ? L10n.t("体检中…", "Scanning…")
                        : (state.hasCompletedSmartScan ? L10n.t("重新体检", "Rescan") : L10n.t("开始体检", "Start Scan")),
                    systemImage: "sparkles"
                )
            }
            .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.brandGradient))
            .disabled(state.isRunningSmartScan)
        }
        .padding(16)
        .neatCard(cornerRadius: 16, isHighlighted: state.hasCompletedSmartScan, accent: NeatTheme.brandIndigo)
    }

    private func diskCard(_ disk: DiskSpaceInfo) -> some View {
        let color = disk.usedFraction > 0.85 ? NeatTheme.brandCoral : NeatTheme.brandBlue
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Macintosh HD", systemImage: "internaldrive.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(color)
                Spacer()
                Text("\(Int((disk.usedFraction * 100).rounded()))%")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(color)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(LinearGradient(colors: [color, NeatTheme.brandCyan], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, geo.size.width * CGFloat(disk.usedFraction)))
                        .animation(.easeOut(duration: 0.4), value: disk.usedFraction)
                }
            }
            .frame(height: 8)

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("可用空间")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(ByteFormat.string(from: disk.availableBytes))
                        .font(.headline.monospacedDigit())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("总容量")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(ByteFormat.string(from: disk.totalBytes))
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .neatCard(cornerRadius: 16)
    }

    private func memoryCard(_ memory: MemoryUsageInfo) -> some View {
        let color = memory.usedFraction > 0.85 ? NeatTheme.brandAmber : NeatTheme.brandViolet
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("内存占用", systemImage: "memorychip.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(color)
                Spacer()
                Text("\(Int((memory.usedFraction * 100).rounded()))%")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(color)
                    .contentTransition(.numericText())
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(LinearGradient(colors: [color, NeatTheme.brandIndigo], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, geo.size.width * CGFloat(memory.usedFraction)))
                        .animation(.easeOut(duration: 0.35), value: memory.usedFraction)
                }
            }
            .frame(height: 8)

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("已使用")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(ByteFormat.string(from: memory.usedBytes))
                        .font(.headline.monospacedDigit())
                        .contentTransition(.numericText())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("物理内存")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(ByteFormat.string(from: memory.totalBytes))
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .neatCard(cornerRadius: 16)
    }

    private func cpuCard(_ cpu: Double) -> some View {
        let color = cpu > 0.8 ? NeatTheme.brandCoral : NeatTheme.brandEmerald
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("CPU 负载", systemImage: "cpu.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(color)
                Spacer()
                Text("\(Int((cpu * 100).rounded()))%")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(color)
                    .contentTransition(.numericText())
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(LinearGradient(colors: [color, NeatTheme.brandCyan], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, geo.size.width * CGFloat(cpu)))
                        .animation(.easeOut(duration: 0.35), value: cpu)
                }
            }
            .frame(height: 8)

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("当前状态")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(cpu < 0.35 ? "流畅空闲" : (cpu < 0.75 ? "中等负载" : "高负载运行"))
                        .font(.headline)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("核心数")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(ProcessInfo.processInfo.activeProcessorCount) 核")
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .neatCard(cornerRadius: 16)
    }

    private func quickActionCard(section: SidebarSection, title: String, subtitle: String, metric: String?) -> some View {
        QuickLaunchCard(section: section, title: title, subtitle: subtitle, metric: metric) {
            withAnimation(NeatTheme.snappySpring) {
                state.selectedSection = section
            }
        }
    }

    private func formatUptime(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        let days = hours / 24
        if days > 0 {
            return "\(days) 天 \(hours % 24) 小时"
        }
        let mins = (Int(seconds) % 3600) / 60
        return "\(hours) 小时 \(mins) 分钟"
    }
}

private struct QuickLaunchCard: View {
    let section: SidebarSection
    let title: String
    let subtitle: String
    let metric: String?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let accent = NeatTheme.accent(for: section)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(NeatTheme.gradient(for: section))
                            .frame(width: 34, height: 34)
                            .shadow(color: accent.opacity(0.3), radius: 5, y: 2)
                        Image(systemName: section.systemImage)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    if let metric {
                        NeatBadgePill(text: metric, color: accent)
                    } else {
                        Image(systemName: "arrow.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isHovered ? accent : Color.secondary.opacity(0.45))
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .neatCard(cornerRadius: 14, isHighlighted: isHovered, accent: accent)
            .scaleEffect(isHovered ? 1.015 : 1.0)
            .animation(NeatTheme.snappySpring, value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
