import NeatMacCore
import SwiftUI

// MARK: - Animated Custom Checkbox

struct NeatCheckbox: View {
    let isChecked: Bool
    var accent: Color = NeatTheme.brandIndigo
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isChecked ? accent : Color.clear)
                    .frame(width: 18, height: 18)

                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        isChecked ? accent : Color.secondary.opacity(0.45),
                        lineWidth: 1.5
                    )
                    .frame(width: 18, height: 18)

                if isChecked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
            .scaleEffect(isChecked ? 1.0 : 0.96)
            .opacity(isDisabled ? 0.4 : 1.0)
            .animation(NeatTheme.bouncySpring, value: isChecked)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }
}

// MARK: - Colored Category Pill

struct NeatBadgePill: View {
    let text: String
    let color: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
            }
            Text(text)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(color.opacity(0.13), in: Capsule())
        .foregroundStyle(color)
    }
}

// MARK: - Compact Non-Intrusive PRO Badge

struct NeatProBadge: View {
    var inverted: Bool = false

    private static let goldGradient = LinearGradient(
        colors: [
            Color(red: 0.98, green: 0.72, blue: 0.18),
            Color(red: 0.92, green: 0.48, blue: 0.12)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    var body: some View {
        Text("PRO")
            .font(.system(size: 8.5, weight: .heavy, design: .rounded))
            .tracking(0.4)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .foregroundStyle(inverted ? Color(red: 0.22, green: 0.14, blue: 0.02) : .white)
            .background(
                Capsule()
                    .fill(inverted ? AnyShapeStyle(Color(red: 1.0, green: 0.90, blue: 0.56)) : AnyShapeStyle(Self.goldGradient))
            )
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(inverted ? 0.45 : 0.28), lineWidth: 0.6)
            )
            .help(L10n.t("Pro 特性 · 当前试运行阶段限时免费开放体验", "Pro Feature · Free to try during preview phase"))
    }
}

// MARK: - Hover Icon Action Button

struct NeatIconActionButton: View {
    let systemImage: String
    let helpText: String
    var tint: Color = .secondary
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isHovered ? tint : .secondary)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isHovered ? tint.opacity(0.14) : Color.clear)
                )
                .scaleEffect(isHovered ? 1.06 : 1.0)
                .animation(NeatTheme.snappySpring, value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

// MARK: - Scanning Radar Pulse Animation

struct ScanningRadarView: View {
    let title: String
    let subtitle: String
    var accent: Color = NeatTheme.brandIndigo
    var symbol: String = "magnifyingglass"

    @State private var pulse = false
    @State private var rotate = false

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .stroke(accent.opacity(0.28), lineWidth: 1.5)
                        .frame(width: 64 + CGFloat(index) * 26, height: 64 + CGFloat(index) * 26)
                        .scaleEffect(pulse ? 1.18 : 0.88)
                        .opacity(pulse ? 0.08 : 0.55)
                        .animation(
                            .easeOut(duration: 1.8)
                                .repeatForever(autoreverses: false)
                                .delay(Double(index) * 0.45),
                            value: pulse
                        )
                }

                Circle()
                    .trim(from: 0, to: 0.32)
                    .stroke(
                        AngularGradient(
                            colors: [accent.opacity(0), accent],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round)
                    )
                    .frame(width: 72, height: 72)
                    .rotationEffect(.degrees(rotate ? 360 : 0))
                    .animation(.linear(duration: 1.2).repeatForever(autoreverses: false), value: rotate)

                Circle()
                    .fill(accent.opacity(0.14))
                    .frame(width: 56, height: 56)

                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .frame(width: 130, height: 130)

            VStack(spacing: 5) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            pulse = true
            rotate = true
        }
    }
}

// MARK: - Stylized Empty State

struct NeatEmptyStateView: View {
    let icon: String
    let title: String
    let subtitle: String
    var accent: Color = NeatTheme.brandIndigo
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.12))
                    .frame(width: 76, height: 76)
                Circle()
                    .strokeBorder(accent.opacity(0.22), lineWidth: 1)
                    .frame(width: 76, height: 76)
                Image(systemName: icon)
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(accent)
            }

            VStack(spacing: 6) {
                Text(title)
                    .font(.title3.weight(.semibold))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(NeatPrimaryButtonStyle(
                        gradient: LinearGradient(
                            colors: [accent, NeatTheme.brandCyan],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    ))
                    .padding(.top, 4)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
