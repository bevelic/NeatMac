import AppKit
import NeatMacCore
import SwiftUI

struct SpaceExplorerView: View {
    enum DisplayMode: String, CaseIterable, Identifiable {
        case pie
        case list

        var id: String { rawValue }
        var title: String {
            switch self {
            case .pie: return L10n.t("饼图", "Pie Chart")
            case .list: return L10n.t("列表", "List")
            }
        }
        var systemImage: String {
            switch self {
            case .pie: return "chart.pie.fill"
            case .list: return "list.bullet"
            }
        }
    }

    @Bindable var state: AppState
    @State private var displayMode: DisplayMode = .pie
    @Namespace private var modeNS
    @Environment(\.colorScheme) private var colorScheme

    private var totalListedBytes: Int64 {
        state.spaceExplorerEntries.reduce(0) { $0 + $1.size }
    }

    private var maxEntryBytes: Int64 {
        state.spaceExplorerEntries.map(\.size).max() ?? 1
    }

    private var breadcrumbs: [URL] {
        var list: [URL] = []
        var cursor = state.spaceExplorerCurrentURL.standardizedFileURL
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL

        while true {
            list.append(cursor)
            if cursor.path == home.path || cursor.path == "/" { break }
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path { break }
            cursor = parent
        }
        return list.reversed()
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(NeatTheme.gradient(for: .spaceExplorer))
                        .frame(width: 42, height: 42)
                        .shadow(color: NeatTheme.brandTeal.opacity(0.32), radius: 8, y: 3)
                    Image(systemName: "chart.bar.doc.horizontal.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("空间分析")
                        .font(.title2.bold())
                    Text("逐层分析文件夹占用体积，点击任意文件夹即可下钻定位空间大户。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if state.hasScannedSpace {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(ByteFormat.string(from: totalListedBytes))
                            .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(NeatTheme.gradient(for: .spaceExplorer))
                            .contentTransition(.numericText())
                        Text("当前目录 \(state.spaceExplorerEntries.count) 项")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }

                QuickFolderMenuButton(
                    currentURL: state.spaceExplorerCurrentURL,
                    accent: NeatTheme.brandTeal,
                    panelTitle: "选择要分析空间的目录或磁盘"
                ) { url in
                    Task { await state.scanSpaceExplorer(directory: url) }
                }

                Button {
                    Task { await state.scanSpaceExplorer() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.gradient(for: .spaceExplorer)))
                .disabled(state.isScanningSpace)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            // Breadcrumb bar
            HStack(spacing: 6) {
                let parentURL = state.spaceExplorerCurrentURL.deletingLastPathComponent()
                let canGoUp = parentURL.path != state.spaceExplorerCurrentURL.path

                Button {
                    Task { await state.scanSpaceExplorer(directory: parentURL) }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption.weight(.bold))
                }
                .buttonStyle(NeatSecondaryButtonStyle(compact: true))
                .disabled(!canGoUp || state.isScanningSpace)
                .help("返回上一级目录")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(breadcrumbs.enumerated()), id: \.offset) { idx, url in
                            if idx > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            let isLast = idx == breadcrumbs.count - 1
                            Button {
                                Task { await state.scanSpaceExplorer(directory: url) }
                            } label: {
                                Text(displayTitle(for: url))
                                    .font(.caption.weight(isLast ? .semibold : .medium))
                                    .foregroundStyle(isLast ? NeatTheme.brandTeal : .secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(
                                        isLast ? NeatTheme.brandTeal.opacity(0.12) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer()

                // View mode switcher: List / Pie Chart
                HStack(spacing: 3) {
                    ForEach(DisplayMode.allCases) { mode in
                        let isSelected = displayMode == mode
                        Button {
                            withAnimation(NeatTheme.snappySpring) {
                                displayMode = mode
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: mode.systemImage)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(mode.title)
                                    .font(.caption.weight(isSelected ? .semibold : .medium))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(colorScheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.92))
                                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.06), radius: 4, y: 1)
                                        .matchedGeometryEffect(id: "spaceModePill", in: modeNS)
                                }
                            }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .neatLiquidGlass(in: Capsule(), tint: Color.primary.opacity(0.03), interactive: true)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            if state.isScanningSpace {
                ScanningRadarView(
                    title: "正在分析目录占用",
                    subtitle: "正在并发计算 \(displayTitle(for: state.spaceExplorerCurrentURL)) 中各项的磁盘占用…",
                    accent: NeatTheme.brandTeal,
                    symbol: "chart.bar.doc.horizontal.fill"
                )
            } else if !state.hasScannedSpace {
                NeatEmptyStateView(
                    icon: "chart.bar.doc.horizontal.fill",
                    title: "开始分析磁盘空间",
                    subtitle: "点击下方按钮分析当前目录占用排行，支持点击文件夹逐层深入查看。",
                    accent: NeatTheme.brandTeal,
                    actionTitle: "分析个人目录 (~)"
                ) {
                    Task { await state.scanSpaceExplorer() }
                }
            } else if state.spaceExplorerEntries.isEmpty {
                NeatEmptyStateView(
                    icon: "folder",
                    title: "此目录为空",
                    subtitle: "当前文件夹中没有可见的子项目。",
                    accent: NeatTheme.brandTeal
                )
            } else if displayMode == .pie {
                SpacePieChartWorkspace(
                    entries: state.spaceExplorerEntries,
                    totalBytes: max(totalListedBytes, 1),
                    directoryTitle: displayTitle(for: state.spaceExplorerCurrentURL),
                    canDelete: { entry in
                        !state.safetyPolicy.isProtectedCoreUserPath(entry.url) && !state.safetyPolicy.isSystemManagedPath(entry.url)
                    },
                    onDrillDown: { entry in
                        guard entry.canDrillDown else { return }
                        Task { await state.scanSpaceExplorer(directory: entry.url) }
                    },
                    onDelete: { entry in
                        state.requestDeleteSpaceEntry(entry)
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.985)))
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(state.spaceExplorerEntries) { entry in
                            SpaceEntryRowCard(
                                entry: entry,
                                totalBytes: max(totalListedBytes, 1),
                                maxEntryBytes: max(maxEntryBytes, 1),
                                canDelete: !state.safetyPolicy.isProtectedCoreUserPath(entry.url) && !state.safetyPolicy.isSystemManagedPath(entry.url),
                                onDrillDown: {
                                    guard entry.canDrillDown else { return }
                                    Task { await state.scanSpaceExplorer(directory: entry.url) }
                                },
                                onDelete: {
                                    state.requestDeleteSpaceEntry(entry)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
                .transition(.opacity)
            }
        }
        .task {
            if !state.hasScannedSpace {
                await state.scanSpaceExplorer()
            }
        }
    }

    private func displayTitle(for url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if url.standardizedFileURL.path == home { return "个人目录 (~)" }
        if url.path == "/" { return "Macintosh HD" }
        return url.lastPathComponent
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择要分析空间的目录或磁盘"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = state.spaceExplorerCurrentURL
        if panel.runModal() == .OK, let url = panel.url {
            Task { await state.scanSpaceExplorer(directory: url) }
        }
    }
}

private struct SpaceEntryRowCard: View {
    let entry: SpaceExplorerEntry
    let totalBytes: Int64
    let maxEntryBytes: Int64
    let canDelete: Bool
    let onDrillDown: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private var sharePercent: Double {
        Double(entry.size) / Double(totalBytes)
    }

    private var barRatio: Double {
        min(1.0, max(0.03, Double(entry.size) / Double(maxEntryBytes)))
    }

    var body: some View {
        let accent: Color = sharePercent > 0.35 ? NeatTheme.brandRose : (entry.isDirectory ? NeatTheme.brandTeal : NeatTheme.brandIndigo)

        HStack(spacing: 12) {
            FileIconView(url: entry.url, size: 30)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(entry.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)

                    if entry.canDrillDown {
                        NeatBadgePill(text: "\(entry.childCount) 项", color: accent)
                    } else if entry.isPackage {
                        NeatBadgePill(text: "软件包", color: NeatTheme.brandIndigo)
                    }

                    Text(String(format: "%.1f%%", sharePercent * 100))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.07))
                        Capsule()
                            .fill(LinearGradient(colors: [accent, accent.opacity(0.6)], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * CGFloat(barRatio))
                    }
                }
                .frame(height: 5.5)
            }

            Spacer(minLength: 10)

            Text(ByteFormat.string(from: entry.size))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(.primary)
                .frame(minWidth: 74, alignment: .trailing)

            HStack(spacing: 2) {
                NeatIconActionButton(systemImage: "magnifyingglass", helpText: "在 Finder 中显示", tint: accent) {
                    RunningAppController.revealInFinder(entry.url)
                }

                if canDelete {
                    NeatIconActionButton(systemImage: "trash", helpText: "移到废纸篓 / 删除", tint: NeatTheme.brandCoral, action: onDelete)
                }

                if entry.canDrillDown {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(isHovered ? accent : Color.secondary.opacity(0.45))
                        .frame(width: 20)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .neatCard(cornerRadius: 12, isHighlighted: isHovered, accent: accent)
        .contentShape(Rectangle())
        .onTapGesture {
            if entry.canDrillDown {
                onDrillDown()
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) { isHovered = hovering }
        }
    }
}

// MARK: - Interactive Smooth Donut Pie Chart Mode

private struct SpacePieSlice: Identifiable, Equatable {
    let id: String
    let title: String
    let size: Int64
    let fraction: Double
    let startAngle: Double
    let endAngle: Double
    let color: Color
    let entry: SpaceExplorerEntry?
    let otherCount: Int

    static func == (lhs: SpacePieSlice, rhs: SpacePieSlice) -> Bool {
        lhs.id == rhs.id && lhs.size == rhs.size && lhs.startAngle == rhs.startAngle && lhs.endAngle == rhs.endAngle
    }
}

private struct DonutSliceShape: Shape {
    var startAngle: Double
    var endAngle: Double
    var innerRatio: CGFloat

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(startAngle, endAngle) }
        set {
            startAngle = newValue.first
            endAngle = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outerRadius = min(rect.width, rect.height) / 2
        let innerRadius = outerRadius * innerRatio

        let span = endAngle - startAngle
        guard span > 0.001 else { return Path() }

        let gapDeg = span > 4 ? 1.1 : 0.0
        let a0 = Angle.degrees(startAngle - 90 + gapDeg / 2)
        let a1 = Angle.degrees(endAngle - 90 - gapDeg / 2)

        var path = Path()
        path.addArc(center: center, radius: outerRadius, startAngle: a0, endAngle: a1, clockwise: false)
        path.addArc(center: center, radius: innerRadius, startAngle: a1, endAngle: a0, clockwise: true)
        path.closeSubpath()
        return path
    }
}

private struct SpacePieChartWorkspace: View {
    let entries: [SpaceExplorerEntry]
    let totalBytes: Int64
    let directoryTitle: String
    let canDelete: (SpaceExplorerEntry) -> Bool
    let onDrillDown: (SpaceExplorerEntry) -> Void
    let onDelete: (SpaceExplorerEntry) -> Void

    @State private var hoveredSliceID: String?
    @State private var selectedSliceID: String?
    @State private var hoverFromPie = false
    @State private var revealProgress: Double = 0
    @Environment(\.colorScheme) private var colorScheme

    private static let palette: [Color] = [
        NeatTheme.brandTeal,
        NeatTheme.brandBlue,
        NeatTheme.brandIndigo,
        NeatTheme.brandViolet,
        NeatTheme.brandRose,
        NeatTheme.brandCoral,
        NeatTheme.brandAmber,
        NeatTheme.brandEmerald,
        Color(red: 0.46, green: 0.54, blue: 0.68)
    ]

    private var slices: [SpacePieSlice] {
        let positive = entries.filter { $0.size > 0 }
        let total = max(Double(positive.reduce(0) { $0 + $1.size }), 1)
        let maxPrimary = 8

        var items: [(id: String, title: String, size: Int64, entry: SpaceExplorerEntry?, otherCount: Int)] = []
        for entry in positive.prefix(maxPrimary) {
            items.append((entry.id, entry.name, entry.size, entry, 0))
        }
        if positive.count > maxPrimary {
            let rest = positive.dropFirst(maxPrimary)
            let restBytes = rest.reduce(0) { $0 + $1.size }
            if restBytes > 0 {
                items.append(("__others__", L10n.t("其他 (\(rest.count) 项)", "Others (\(rest.count))"), restBytes, nil, rest.count))
            }
        }

        var cursor: Double = 0
        return items.enumerated().map { idx, item in
            let fraction = Double(item.size) / total
            let start = cursor
            let end = (idx == items.count - 1) ? 360.0 : min(360.0, cursor + fraction * 360.0)
            cursor = end
            let color = Self.palette[idx % Self.palette.count]
            return SpacePieSlice(
                id: item.id,
                title: item.title,
                size: item.size,
                fraction: fraction,
                startAngle: start,
                endAngle: end,
                color: color,
                entry: item.entry,
                otherCount: item.otherCount
            )
        }
    }

    private var activeSliceID: String? {
        hoveredSliceID ?? selectedSliceID
    }

    private var activeSlice: SpacePieSlice? {
        guard let activeSliceID else { return nil }
        return slices.first { $0.id == activeSliceID }
    }

    private var animationKey: String {
        "\(directoryTitle)-\(entries.count)-\(totalBytes)"
    }

    var body: some View {
        HStack(spacing: 18) {
            // Left: Interactive Donut Chart Card
            VStack(spacing: 14) {
                ZStack {
                    // Subtle backdrop track
                    Circle()
                        .stroke(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.05), lineWidth: 52)
                        .frame(width: 244, height: 244)

                    // Donut slices with exact polar-coordinate hit-testing
                    ZStack {
                        ForEach(slices) { slice in
                            let isActive = activeSliceID == slice.id
                            let isDimmed = activeSliceID != nil && !isActive
                            let animatedStart = slice.startAngle * revealProgress
                            let animatedEnd = slice.endAngle * revealProgress
                            let shape = DonutSliceShape(startAngle: animatedStart, endAngle: animatedEnd, innerRatio: 0.56)

                            shape
                                .fill(
                                    LinearGradient(
                                        colors: [slice.color, slice.color.opacity(0.76)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay(
                                    shape.stroke(
                                        Color.white.opacity(isActive ? 0.65 : (colorScheme == .dark ? 0.14 : 0.40)),
                                        lineWidth: isActive ? 1.8 : 0.75
                                    )
                                )
                                .scaleEffect(isActive ? 1.045 : 1.0)
                                .opacity(isDimmed ? 0.42 : 1.0)
                                .shadow(
                                    color: isActive ? slice.color.opacity(0.48) : Color.black.opacity(0.08),
                                    radius: isActive ? 14 : 4,
                                    y: isActive ? 4 : 2
                                )
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(width: 296, height: 296)
                    .contentShape(Circle())
                    .onContinuousHover(coordinateSpace: .local) { phase in
                        switch phase {
                        case .active(let location):
                            let hit = hitSlice(at: location, diameter: 296)
                            if hoveredSliceID != hit?.id {
                                withAnimation(.spring(response: 0.20, dampingFraction: 0.82)) {
                                    hoverFromPie = true
                                    hoveredSliceID = hit?.id
                                }
                            }
                        case .ended:
                            if hoveredSliceID != nil {
                                withAnimation(.spring(response: 0.20, dampingFraction: 0.82)) {
                                    hoveredSliceID = nil
                                }
                            }
                        }
                    }
                    .onTapGesture(coordinateSpace: .local) { location in
                        guard let slice = hitSlice(at: location, diameter: 296) else { return }
                        if let entry = slice.entry, entry.canDrillDown {
                            onDrillDown(entry)
                        } else {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                                hoverFromPie = true
                                selectedSliceID = (selectedSliceID == slice.id) ? nil : slice.id
                            }
                        }
                    }

                    // Center readout
                    VStack(spacing: 4) {
                        if let slice = activeSlice {
                            Text(slice.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: 132)
                            Text(ByteFormat.string(from: slice.size))
                                .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(slice.color)
                                .contentTransition(.numericText())
                            Text(String(format: "%.1f%%", slice.fraction * 100))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .contentTransition(.numericText())
                            if slice.entry?.canDrillDown == true {
                                Text(L10n.t("点击下钻", "Click to open"))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(slice.color.opacity(0.85))
                                    .padding(.top, 1)
                            }
                        } else {
                            Text(directoryTitle)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: 132)
                            Text(ByteFormat.string(from: totalBytes))
                                .font(.system(size: 21, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.primary)
                                .contentTransition(.numericText())
                            Text(L10n.t("共 \(entries.count) 项", "\(entries.count) items"))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .allowsHitTesting(false)
                }
                .padding(.top, 10)

                Text(L10n.t("悬停扇区查看详情 · 点击文件夹扇区可逐层下钻", "Hover slices for details · Click folders to drill down"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(20)
            .frame(width: 360)
            .frame(maxHeight: .infinity)
            .neatCard(cornerRadius: 16)

            // Right: Synchronized Interactive Legend List
            ScrollViewReader { scrollProxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(slices) { slice in
                            let isActive = activeSliceID == slice.id
                            HStack(spacing: 11) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(slice.color)
                                    .frame(width: isActive ? 6 : 4.5, height: 30)
                                    .shadow(color: isActive ? slice.color.opacity(0.65) : .clear, radius: 5)

                                if let entry = slice.entry {
                                    FileIconView(url: entry.url, size: 24)
                                } else {
                                    Image(systemName: "ellipsis.circle.fill")
                                        .font(.system(size: 18))
                                        .foregroundStyle(slice.color)
                                        .frame(width: 24)
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(slice.title)
                                            .font(.subheadline.weight(isActive ? .bold : .semibold))
                                            .foregroundStyle(Color.primary.opacity(isActive ? 1.0 : 0.90))
                                            .lineLimit(1)
                                        if let entry = slice.entry, entry.canDrillDown {
                                            NeatBadgePill(text: "\(entry.childCount) 项", color: slice.color)
                                        }
                                        Spacer(minLength: 4)
                                        Text(ByteFormat.string(from: slice.size))
                                            .font(.subheadline.weight(.bold).monospacedDigit())
                                            .foregroundStyle(isActive ? slice.color : .primary)
                                        Text(String(format: "%.1f%%", slice.fraction * 100))
                                            .font(.caption.weight(isActive ? .semibold : .regular).monospacedDigit())
                                            .foregroundStyle(isActive ? slice.color : .secondary)
                                            .frame(width: 44, alignment: .trailing)
                                    }

                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.primary.opacity(0.07))
                                            Capsule()
                                                .fill(slice.color)
                                                .frame(width: max(4, geo.size.width * CGFloat(slice.fraction * revealProgress)))
                                        }
                                    }
                                    .frame(height: 4.5)
                                }

                                if let entry = slice.entry {
                                    HStack(spacing: 2) {
                                        NeatIconActionButton(systemImage: "magnifyingglass", helpText: "在 Finder 中显示", tint: NeatTheme.brandIndigo) {
                                            RunningAppController.revealInFinder(entry.url)
                                        }
                                        if canDelete(entry) {
                                            NeatIconActionButton(systemImage: "trash", helpText: "移到废纸篓 / 删除", tint: NeatTheme.brandCoral) {
                                                onDelete(entry)
                                            }
                                        }
                                        if entry.canDrillDown {
                                            Image(systemName: "chevron.right")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(isActive ? slice.color : Color.secondary.opacity(0.45))
                                                .frame(width: 18)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isActive ? slice.color.opacity(colorScheme == .dark ? 0.18 : 0.12) : Color.clear)
                            )
                            .neatCard(cornerRadius: 12, isHighlighted: isActive, accent: slice.color)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(isActive ? slice.color.opacity(0.75) : Color.clear, lineWidth: 1.5)
                            )
                            .scaleEffect(isActive ? 1.008 : 1.0)
                            .id(slice.id)
                            .contentShape(Rectangle())
                            .onHover { hovering in
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                                    if hovering {
                                        hoverFromPie = false
                                        hoveredSliceID = slice.id
                                    } else if hoveredSliceID == slice.id {
                                        hoveredSliceID = nil
                                    }
                                }
                            }
                            .onTapGesture {
                                if let entry = slice.entry, entry.canDrillDown {
                                    onDrillDown(entry)
                                } else {
                                    withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                                        hoverFromPie = false
                                        selectedSliceID = (selectedSliceID == slice.id) ? nil : slice.id
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 2)
                    .padding(.bottom, 16)
                }
                .onChange(of: activeSliceID) { _, newID in
                    if hoverFromPie, let newID {
                        withAnimation(.easeOut(duration: 0.22)) {
                            scrollProxy.scrollTo(newID, anchor: .center)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .onAppear {
            revealProgress = 0
            withAnimation(.spring(response: 0.62, dampingFraction: 0.84)) {
                revealProgress = 1
            }
        }
        .onChange(of: animationKey) { _, _ in
            hoveredSliceID = nil
            selectedSliceID = nil
            revealProgress = 0
            withAnimation(.spring(response: 0.56, dampingFraction: 0.84)) {
                revealProgress = 1
            }
        }
    }

    private func hitSlice(at point: CGPoint, diameter: CGFloat) -> SpacePieSlice? {
        let radius = diameter / 2
        let dx = point.x - radius
        let dy = point.y - radius
        let distance = hypot(dx, dy)
        let innerRadius = radius * 0.54
        let outerRadius = radius * 1.04
        guard distance >= innerRadius && distance <= outerRadius else { return nil }

        var degrees = atan2(dy, dx) * 180.0 / .pi + 90.0
        if degrees < 0 { degrees += 360.0 }
        return slices.first(where: { degrees >= $0.startAngle && degrees < $0.endAngle }) ?? slices.last
    }
}
