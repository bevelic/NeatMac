import AppKit
import NeatMacCore
import SwiftUI

@MainActor
public final class TrashMonitorPanelController {
    private var panel: NSPanel?
    private var currentAlert: TrashedAppAlert?
    private let onClean: @MainActor (TrashedAppAlert) async -> DeletionSummary

    public init(onClean: @escaping @MainActor (TrashedAppAlert) async -> DeletionSummary) {
        self.onClean = onClean
    }

    public func present(alert: TrashedAppAlert) {
        // Merge with existing alert if panel is already visible
        let mergedAlert: TrashedAppAlert
        if let existing = currentAlert, panel?.isVisible == true {
            var byID = Dictionary(uniqueKeysWithValues: existing.entries.map { ($0.id, $0) })
            for entry in alert.entries {
                byID[entry.id] = entry
            }
            let sorted = byID.values.sorted { $0.totalSize > $1.totalSize }
            mergedAlert = TrashedAppAlert(entries: sorted)
        } else {
            mergedAlert = alert
        }
        currentAlert = mergedAlert

        let view = TrashAlertPopupView(
            alert: mergedAlert,
            onIgnore: { [weak self] in
                self?.dismiss()
            },
            onClean: { [weak self] in
                guard let self else { return nil }
                return await self.onClean(mergedAlert)
            },
            onAutoDismiss: { [weak self] in
                self?.dismiss()
            }
        )

        let hosting = NSHostingController(rootView: view)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        let panelWidth: CGFloat = 430
        let panelHeight: CGFloat = min(440, max(230, CGFloat(176 + mergedAlert.entries.count * 52)))

        if let existingPanel = panel {
            existingPanel.contentViewController = hosting
            positionTopRight(panel: existingPanel, width: panelWidth, height: panelHeight, animate: true)
            existingPanel.orderFrontRegardless()
            return
        }

        let newPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        newPanel.level = .floating
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = true
        newPanel.isMovableByWindowBackground = true
        newPanel.hidesOnDeactivate = false
        newPanel.contentViewController = hosting

        positionTopRight(panel: newPanel, width: panelWidth, height: panelHeight, animate: false)
        newPanel.alphaValue = 0
        let targetFrame = newPanel.frame
        newPanel.setFrame(
            NSRect(x: targetFrame.origin.x + 24, y: targetFrame.origin.y + 8, width: targetFrame.width, height: targetFrame.height),
            display: false
        )

        newPanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            newPanel.animator().alphaValue = 1
            newPanel.animator().setFrame(targetFrame, display: true)
        }

        self.panel = newPanel
    }

    public func dismiss() {
        guard let panel else { return }
        self.currentAlert = nil
        let targetFrame = NSRect(
            x: panel.frame.origin.x + 18,
            y: panel.frame.origin.y + 6,
            width: panel.frame.width,
            height: panel.frame.height
        )
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            panel.animator().setFrame(targetFrame, display: true)
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                panel.orderOut(nil)
                self?.panel = nil
            }
        })
    }

    private func positionTopRight(panel: NSPanel, width: CGFloat, height: CGFloat, animate: Bool) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 16
        let origin = NSPoint(
            x: visible.maxX - width - margin,
            y: visible.maxY - height - margin
        )
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: true, animate: animate)
    }
}

private struct TrashAlertPopupView: View {
    let alert: TrashedAppAlert
    let onIgnore: () -> Void
    let onClean: () async -> DeletionSummary?
    let onAutoDismiss: () -> Void

    @State private var expandedEntryIDs: Set<String> = []
    @State private var isCleaning = false
    @State private var completedSummary: DeletionSummary?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let summary = completedSummary {
                completedView(summary)
            } else {
                activeAlertView
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                    lineWidth: 1
                )
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.18), radius: 22, y: 10)
    }

    private var activeAlertView: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(NeatTheme.brandGradient)
                        .frame(width: 42, height: 42)
                        .shadow(color: NeatTheme.brandIndigo.opacity(0.35), radius: 6, y: 3)
                    Image(systemName: "sparkles")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 4) {
                    (
                        Text("要完全卸载 ")
                        + Text("\(alert.entries.count)").foregroundColor(NeatTheme.brandIndigo)
                        + Text(" 个应用程序吗？")
                    )
                    .font(.headline)

                    Text("\(alert.entries.count) 个应用程序已被移动到废纸篓，留下了 \(ByteFormat.string(from: alert.totalRemovableSize)) 的关联残留文件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                NeatIconActionButton(systemImage: "xmark", helpText: "忽略", tint: .primary, action: onIgnore)
            }

            Divider().opacity(0.5)

            // Detected apps list
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(alert.entries) { entry in
                        let isExpanded = expandedEntryIDs.contains(entry.id)
                        VStack(spacing: 4) {
                            HStack(spacing: 10) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.secondary)
                                    .rotationEffect(.degrees(isExpanded ? 90 : 0))

                                ZStack {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(NeatTheme.brandViolet.opacity(0.14))
                                        .frame(width: 26, height: 26)
                                    Image(systemName: "app.dashed")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(NeatTheme.brandViolet)
                                }

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(entry.app.name)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Text("\(entry.removableItems.count) 项可清理残留")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Text(ByteFormat.string(from: entry.totalRemovableSize))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(NeatTheme.brandIndigo)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.035))
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(NeatTheme.snappySpring) {
                                    if isExpanded {
                                        expandedEntryIDs.remove(entry.id)
                                    } else {
                                        expandedEntryIDs.insert(entry.id)
                                    }
                                }
                            }

                            if isExpanded {
                                VStack(spacing: 3) {
                                    ForEach(entry.removableItems.prefix(8)) { item in
                                        HStack(spacing: 6) {
                                            Text(item.name)
                                                .font(.caption)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            Spacer()
                                            Text(ByteFormat.string(from: item.size))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                            Button {
                                                RunningAppController.revealInFinder(item.url)
                                            } label: {
                                                Image(systemName: "magnifyingglass")
                                                    .font(.caption2)
                                            }
                                            .buttonStyle(.plain)
                                            .foregroundStyle(.secondary)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 2)
                                    }
                                    if entry.removableItems.count > 8 {
                                        Text("还有 \(entry.removableItems.count - 8) 项…")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 12)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 190)

            if alert.totalManualCount > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .font(.caption)
                        .foregroundStyle(NeatTheme.brandAmber)
                    Text("另有 \(alert.totalManualCount) 项系统级文件需手动处理（不请求 root 提权）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            // Action Buttons
            HStack(spacing: 10) {
                Button {
                    onIgnore()
                } label: {
                    Text("忽略")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NeatSecondaryButtonStyle())
                .disabled(isCleaning)

                Button {
                    guard !isCleaning else { return }
                    isCleaning = true
                    Task {
                        let summary = await onClean()
                        await MainActor.run {
                            withAnimation(NeatTheme.snappySpring) {
                                isCleaning = false
                                completedSummary = summary
                            }
                        }
                        try? await Task.sleep(nanoseconds: 1_700_000_000)
                        await MainActor.run {
                            onAutoDismiss()
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if isCleaning {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        }
                        Text(isCleaning ? "正在清理…" : "卸载残留")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(NeatPrimaryButtonStyle(gradient: NeatTheme.brandGradient))
                .disabled(isCleaning || alert.totalRemovableCount == 0)
            }
        }
    }

    private func completedView(_ summary: DeletionSummary) -> some View {
        VStack(spacing: 12) {
            Spacer()
            ZStack {
                Circle()
                    .fill(NeatTheme.brandEmerald.opacity(0.16))
                    .frame(width: 54, height: 54)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(NeatTheme.brandEmerald)
            }
            Text("残留已移到废纸篓")
                .font(.headline)
            Text("已清理 \(summary.succeededURLs.count) 项，释放 \(ByteFormat.string(from: summary.freedBytes))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
