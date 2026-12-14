#if os(macOS)
import AppKit
import OverwatchrCore
import SwiftUI

extension AgentRouteUsageLevel {
    var gradient: [Color] {
        switch self {
        case .normal:
            return [Color(red: 0.25, green: 0.86, blue: 0.78), BrandPalette.accent]
        case .elevated:
            return [Color(red: 1.0, green: 0.78, blue: 0.30), Color(red: 1.0, green: 0.58, blue: 0.22)]
        case .critical:
            return [Color(red: 1.0, green: 0.42, blue: 0.36), Color(red: 1.0, green: 0.27, blue: 0.47)]
        }
    }

    var tint: Color { gradient[1] }
}

/// The popover card: one block per provider, one slim bar per quota window.
struct AgentRouteUsageCard: View {
    let state: AgentRouteUsageState
    let onRefresh: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if let snapshot = state.snapshot, !snapshot.accounts.isEmpty {
                ForEach(snapshot.providers) { provider in
                    ProviderUsageSection(provider: provider)
                }
            } else if state.isRefreshing {
                placeholder(systemImage: "hourglass", title: "Reading quotas", message: "Asking AgentRoute for live usage. This takes a few seconds.")
            } else if let error = state.errorMessage {
                placeholder(systemImage: "bolt.horizontal.circle", title: "Usage unavailable", message: error)
            } else {
                placeholder(systemImage: "person.crop.circle.badge.questionmark", title: "No accounts", message: "Add one with agentroute account add.")
            }

            if state.snapshot != nil, let error = state.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.orange.opacity(0.85))
                    .lineLimit(2)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(BrandPalette.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(BrandPalette.border, lineWidth: 1)
                )
        )
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "gauge.with.dots.needle.67percent")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(BrandPalette.accent)
            Text("Subscriptions")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.7))

            Spacer()

            if let fetchedAt = state.snapshot?.fetchedAt {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(Self.age(of: fetchedAt, now: context.date))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
            }

            Button(action: onRefresh) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                    .rotationEffect(.degrees(state.isRefreshing ? 360 : 0))
                    .animation(
                        state.isRefreshing ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                        value: state.isRefreshing
                    )
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .disabled(state.isRefreshing)
            .help("Refresh usage from AgentRoute")
        }
    }

    private func placeholder(systemImage: String, title: String, message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.7))
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.06)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    static func age(of date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "just now" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes)m ago" }
        return "\(minutes / 60)h ago"
    }
}

private struct ProviderUsageSection: View {
    let provider: AgentRouteProviderUsage

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(provider.displayName.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .tracking(0.6)
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 1)
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(provider.accounts) { account in
                    AccountUsageRow(account: account)
                }
            }
        }
    }
}

private struct AccountUsageRow: View {
    let account: AgentRouteAccountUsage

    private var dimmed: Bool { account.state == .stale || account.state == .unavailable }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                    .shadow(color: dotColor.opacity(0.6), radius: 3)
                Text(account.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(dimmed ? 0.7 : 0.95))
                    .lineLimit(1)
                if account.isDefault {
                    Text("ACTIVE")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(BrandPalette.accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule(style: .continuous).fill(BrandPalette.accent.opacity(0.14)))
                }
                Spacer(minLength: 6)
                if let note = account.note {
                    Text(note.split(separator: ";").first.map(String.init) ?? note)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(account.state == .exhausted ? AgentRouteUsageLevel.critical.tint : Color.orange.opacity(0.8))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(note)
                }
            }

            ForEach(Array(account.windows.enumerated()), id: \.offset) { _, window in
                WindowUsageRow(window: window, forceCritical: account.state == .exhausted)
                    .opacity(dimmed ? 0.55 : 1)
            }
        }
    }

    private var dotColor: Color {
        switch account.state {
        case .live: return account.level.tint
        case .exhausted: return AgentRouteUsageLevel.critical.tint
        case .stale: return Color.white.opacity(0.4)
        case .unavailable: return Color.orange
        }
    }
}

private struct WindowUsageRow: View {
    let window: AgentRouteUsageWindow
    let forceCritical: Bool

    private var level: AgentRouteUsageLevel { forceCritical ? .critical : window.level }

    var body: some View {
        HStack(spacing: 8) {
            Text(window.label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.56))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 104, alignment: .leading)

            UsageBar(fraction: (window.usedPercent ?? (forceCritical ? 100 : 0)) / 100, level: level)
                .frame(height: 5)

            Text(AgentRouteUsageFormatter.percent(window.usedPercent))
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(window.usedPercent == nil ? Color.white.opacity(0.4) : (level == .normal ? Color.white.opacity(0.9) : level.tint))
                .frame(width: 34, alignment: .trailing)

            TimelineView(.periodic(from: .now, by: 60)) { context in
                Text(AgentRouteUsageFormatter.timeUntil(window.resetsAt, now: context.date) ?? "")
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.42))
            }
            .frame(width: 44, alignment: .trailing)
            .help(window.resetsAt.map { "Resets \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "")
        }
    }
}

private struct UsageBar: View {
    let fraction: Double
    let level: AgentRouteUsageLevel

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(fraction, 0), 1)
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.08))
                Capsule(style: .continuous)
                    .fill(LinearGradient(colors: level.gradient, startPoint: .leading, endPoint: .trailing))
                    .frame(width: clamped > 0 ? max(proxy.size.width * clamped, proxy.size.height) : 0)
                    .shadow(color: level.tint.opacity(0.45), radius: 3)
            }
            .animation(.easeOut(duration: 0.35), value: clamped)
        }
    }
}

/// Draws the menu bar label as one template image, so it follows the menu
/// bar's light or dark appearance like the system's own items.
enum AgentRouteMenuBarImage {
    private static let height: CGFloat = 18
    private static let barWidthMinimum: CGFloat = 26

    static func render(icon: NSImage?, items: [AgentRouteUsageSummaryItem]) -> NSImage {
        let labelFont = NSFont.systemFont(ofSize: 9, weight: .semibold)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .bold)
        let segments = items.map { item -> (NSAttributedString, CGFloat) in
            let text = NSMutableAttributedString(
                string: item.label + " ",
                attributes: [.font: labelFont, .foregroundColor: NSColor.black.withAlphaComponent(0.72)]
            )
            text.append(NSAttributedString(
                string: AgentRouteUsageFormatter.percent(item.percent),
                attributes: [.font: valueFont, .foregroundColor: NSColor.black]
            ))
            return (text, max(ceil(text.size().width), barWidthMinimum))
        }

        let iconWidth: CGFloat = icon == nil ? 0 : 18
        let gap: CGFloat = 7
        let width = iconWidth + segments.reduce(0) { $0 + gap + $1.1 }
        let image = NSImage(size: NSSize(width: max(width, 1), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            if let icon {
                icon.draw(in: NSRect(x: 0, y: 2, width: 18, height: 14))
                x = iconWidth
            }
            for (index, segment) in segments.enumerated() {
                x += gap
                let (text, segmentWidth) = segment
                text.draw(at: NSPoint(x: x + (segmentWidth - text.size().width) / 2, y: 6.5))

                let track = NSRect(x: x, y: 2, width: segmentWidth, height: 3)
                NSColor.black.withAlphaComponent(0.28).setFill()
                NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()
                let fraction = min(max((items[index].percent ?? 0) / 100, 0), 1)
                if fraction > 0 {
                    var fill = track
                    fill.size.width = max(track.width * fraction, track.height)
                    NSColor.black.setFill()
                    NSBezierPath(roundedRect: fill, xRadius: 1.5, yRadius: 1.5).fill()
                }
                x += segmentWidth
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    static func accessibilityText(_ items: [AgentRouteUsageSummaryItem]) -> String {
        items.map { "\($0.label) \(AgentRouteUsageFormatter.percent($0.percent)) used" }.joined(separator: ", ")
    }
}
#endif
