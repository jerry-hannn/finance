import SwiftUI
import DuetCore

/// Signature floating pill switcher that lets couples pivot the entire app between Ours, Partner A, and Partner B.
struct LensSwitcherPill: View {
    @Binding var lens: HouseholdLens
    let profile: CoupleProfile
    @Namespace private var pillNS

    var body: some View {
        HStack(spacing: 4) {
            ForEach(HouseholdLens.allCases) { option in
                let isSelected = (lens == option)
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        lens = option
                    }
                    DuetHaptics.tap()
                } label: {
                    HStack(spacing: 5) {
                        Text(emoji(for: option))
                            .font(.caption)
                        Text(option.displayName(for: profile))
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(isSelected ? DuetTheme.canvas : DuetTheme.textSecondary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(accent(for: option))
                                .matchedGeometryEffect(id: "lensPill", in: pillNS)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            Capsule()
                .fill(DuetTheme.surfaceElevated)
                .overlay(Capsule().strokeBorder(DuetTheme.borderSubtle, lineWidth: 1))
        )
    }

    private func emoji(for option: HouseholdLens) -> String {
        switch option {
        case .ours: return "💫"
        case .partnerA: return profile.partnerA.emoji
        case .partnerB: return profile.partnerB.emoji
        }
    }

    private func accent(for option: HouseholdLens) -> Color {
        switch option {
        case .ours: return DuetTheme.mint
        case .partnerA: return Color(hex: profile.partnerA.accentHex)
        case .partnerB: return Color(hex: profile.partnerB.accentHex)
        }
    }
}

/// Copilot-style emoji category avatar with tinted ring.
struct CategoryBadge: View {
    let category: FinanceCategory
    var size: CGFloat = 42

    var body: some View {
        let tint = Color(hex: category.colorHex)
        ZStack {
            Circle()
                .fill(tint.opacity(0.18))
                .overlay(Circle().strokeBorder(tint.opacity(0.35), lineWidth: 1))
            Text(category.emoji)
                .font(.system(size: size * 0.48))
        }
        .frame(width: size, height: size)
    }
}

/// Compact capsule badge indicating how an expense is split.
struct SplitModeBadge: View {
    let mode: SplitMode

    var body: some View {
        HStack(spacing: 3) {
            Text(mode.emoji)
                .font(.caption2)
            Text(mode.shortBadge)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .foregroundStyle(badgeColor)
        .background(
            Capsule()
                .fill(badgeColor.opacity(0.16))
                .overlay(Capsule().strokeBorder(badgeColor.opacity(0.3), lineWidth: 0.8))
        )
    }

    private var badgeColor: Color {
        switch mode {
        case .personal: return DuetTheme.textSecondary
        case .even: return DuetTheme.mint
        case .incomeProportional: return DuetTheme.cyan
        case .customPercentage, .exactAmounts: return DuetTheme.lilac
        case .itemizedReceipt: return DuetTheme.amber
        case .treat: return DuetTheme.coral
        case .paidForPartner: return Color(hex: "#FB923C")
        }
    }
}

/// Smooth animated circular ring used for Vibe Score and Shared Goal progress.
struct ProgressRingView: View {
    let progress: Double
    let color: Color
    var lineWidth: CGFloat = 8
    var size: CGFloat = 68

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0.02), 1.0))
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: [color.opacity(0.6), color]),
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 0.82), value: progress)
        }
        .frame(width: size, height: size)
    }
}

/// Reusable partner avatar chip.
struct PartnerChip: View {
    let partner: Partner
    var compact: Bool = false

    var body: some View {
        let color = Color(hex: partner.accentHex)
        HStack(spacing: 5) {
            Text(partner.emoji)
                .font(compact ? .caption2 : .caption)
            Text(partner.name)
                .font(compact ? .caption2.weight(.semibold) : .caption.weight(.semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, compact ? 7 : 10)
        .padding(.vertical, compact ? 3 : 5)
        .background(
            Capsule()
                .fill(color.opacity(0.14))
                .overlay(Capsule().strokeBorder(color.opacity(0.28), lineWidth: 0.8))
        )
    }
}

/// Month selector header bar (< December 2026 >).
struct MonthNavigatorBar: View {
    @Binding var month: MonthKey

    var body: some View {
        HStack(spacing: 14) {
            Button {
                month = month.previous
                DuetHaptics.tap()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DuetTheme.textPrimary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(DuetTheme.surfaceElevated))
            }

            Text(month.displayTitle)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(DuetTheme.textPrimary)
                .frame(minWidth: 120)

            Button {
                month = month.next
                DuetHaptics.tap()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DuetTheme.textPrimary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(DuetTheme.surfaceElevated))
            }
        }
    }
}
