import SwiftUI

struct StatusPill: View {
    let text: String
    let color: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.caption2)
            }
            Text(text)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.14), in: Capsule())
        .foregroundStyle(color)
        .overlay(
            Capsule()
                .strokeBorder(color.opacity(0.28), lineWidth: 0.75)
        )
    }
}

struct LeadStatusBadge: View {
    let status: LeadStatus

    var body: some View {
        StatusPill(text: status.rawValue, color: status.color, icon: status.icon)
    }
}

struct CallOutcomeBadge: View {
    let outcome: CallOutcome

    var body: some View {
        StatusPill(text: outcome.rawValue, color: outcome.color, icon: outcome.icon)
    }
}

struct FollowUpStatusBadge: View {
    let status: FollowUpStatus
    var isOverdue: Bool = false

    var body: some View {
        if status == .pending && isOverdue {
            StatusPill(text: "Overdue", color: .red, icon: "clock.badge.exclamationmark.fill")
        } else {
            StatusPill(text: status.rawValue, color: status.color, icon: status.icon)
        }
    }
}

struct PaymentStatusBadge: View {
    let status: PaymentStatus
    var isOverdue: Bool = false

    var body: some View {
        if isOverdue && status != .paid {
            StatusPill(text: "\(status.rawValue) • Overdue", color: .red, icon: "exclamationmark.circle.fill")
        } else {
            StatusPill(text: status.rawValue, color: status.color)
        }
    }
}

struct SummaryMetricCard: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    let icon: String
    let tint: Color
    var fillHeight: Bool = false
    var action: (() -> Void)? = nil

    @State private var isHovered = false

    var body: some View {
        if let action {
            Button(action: action) {
                cardContent
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHovered = hovering
            }
        } else {
            cardContent
        }
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .padding(6)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            if let subtitle, !subtitle.isEmpty {
                HStack(spacing: 4) {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if action != nil {
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(isHovered ? AnyShapeStyle(tint) : AnyShapeStyle(.tertiary))
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    action != nil && isHovered
                        ? AnyShapeStyle(tint.opacity(0.6))
                        : AnyShapeStyle(.separator.opacity(0.5)),
                    lineWidth: action != nil && isHovered ? 1.25 : 0.75
                )
        )
    }
}
