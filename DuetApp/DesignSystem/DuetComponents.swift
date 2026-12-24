import SwiftUI
import DuetCore
#if canImport(UIKit)
import UIKit
#endif

/// Clean monochrome segmented pill switcher pivoting the app between Ours, Partner A, and Partner B.
struct LensSwitcherPill: View {
    @Binding var lens: HouseholdLens
    let profile: CoupleProfile
    @Namespace private var pillNS

    var body: some View {
        HStack(spacing: 2) {
            ForEach(HouseholdLens.allCases) { option in
                let isSelected = (lens == option)
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        lens = option
                    }
                    DuetHaptics.tap()
                } label: {
                    HStack(spacing: 6) {
                        if let dotColor = dotColor(for: option) {
                            Circle()
                                .fill(dotColor)
                                .frame(width: 6, height: 6)
                        }
                        Text(option.displayName(for: profile))
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? DuetTheme.canvas : DuetTheme.textSecondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Color.white)
                                .matchedGeometryEffect(id: "lensPill", in: pillNS)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(DuetTheme.surface)
                .overlay(Capsule().strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
        )
    }

    private func dotColor(for option: HouseholdLens) -> Color? {
        switch option {
        case .ours: return nil
        case .partnerA: return Color(hex: profile.partnerA.accentHex)
        case .partnerB: return Color(hex: profile.partnerB.accentHex)
        }
    }
}

/// Crisp SF Symbol badge for spending and income categories.
struct CategoryBadge: View {
    let category: FinanceCategory
    var size: CGFloat = 38

    var body: some View {
        let tint = Color(hex: category.colorHex)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .fill(tint.opacity(0.13))
            Image(systemName: category.iconName)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }
}

/// Generic SF Symbol icon tile used for accounts, bills, goals, and insights.
struct SymbolBadge: View {
    let systemName: String
    let tint: Color
    var size: CGFloat = 38

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .fill(tint.opacity(0.13))
            Image(systemName: systemName)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }
}

/// Clean circular monogram avatar for a partner.
struct PartnerAvatar: View {
    let partner: Partner
    var size: CGFloat = 24

    var body: some View {
        let color = Color(hex: partner.accentHex)
        ZStack {
            Circle()
                .fill(color.opacity(0.18))
                .overlay(Circle().strokeBorder(color.opacity(0.45), lineWidth: 0.8))
            Text(partner.initials)
                .font(.system(size: size * 0.44, weight: .bold))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }
}

/// Understated tag showing how an expense is split (or "Unsorted" until reviewed).
struct SplitModeBadge: View {
    let mode: SplitMode
    var isReviewed: Bool = true

    var body: some View {
        Text(isReviewed ? mode.shortBadge : "Unsorted")
            .font(.caption2.weight(.medium))
            .foregroundStyle(badgeColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(badgeColor.opacity(isReviewed ? 0.12 : 0.15))
            )
    }

    private var badgeColor: Color {
        guard isReviewed else { return DuetTheme.amber }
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

/// Crisp circular progress ring without rainbow gradients.
struct ProgressRingView: View {
    let progress: Double
    let color: Color
    var lineWidth: CGFloat = 5.5
    var size: CGFloat = 56

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0.02), 1.0))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.55, dampingFraction: 0.85), value: progress)
        }
        .frame(width: size, height: size)
    }
}

/// Minimal partner chip pairing a monogram circle with the partner's name.
struct PartnerChip: View {
    let partner: Partner
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 5 : 6) {
            PartnerAvatar(partner: partner, size: compact ? 16 : 20)
            Text(partner.name)
                .font(compact ? .caption2.weight(.medium) : .caption.weight(.semibold))
                .foregroundStyle(DuetTheme.textPrimary)
        }
        .padding(.trailing, compact ? 8 : 10)
        .padding(.leading, compact ? 3 : 4)
        .padding(.vertical, compact ? 3 : 4)
        .background(
            Capsule()
                .fill(DuetTheme.surfaceElevated)
                .overlay(Capsule().strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
        )
    }
}

/// Consistent uppercase section eyebrow.
struct SectionLabel: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(DuetTheme.textMuted)
            .textCase(.uppercase)
    }
}

/// Minimal inline month navigator (< December 2026 >).
struct MonthNavigatorBar: View {
    @Binding var month: MonthKey

    var body: some View {
        HStack(spacing: 12) {
            Button {
                month = month.previous
                DuetHaptics.tap()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DuetTheme.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(DuetTheme.surface))
                    .overlay(Circle().strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
            }

            Text(month.displayTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DuetTheme.textPrimary)
                .frame(minWidth: 116)

            Button {
                month = month.next
                DuetHaptics.tap()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DuetTheme.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(DuetTheme.surface))
                    .overlay(Circle().strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
            }
        }
    }
}

/// Explicitly labeled matte-dark text input following Duet's modern design language.
struct DuetLabeledField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var helper: String? = nil
    var keyboard: UIKeyboardType = .default
    var disableAutocap: Bool = false
    var isMonospaced: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(DuetTheme.textMuted)
                .textCase(.uppercase)

            TextField(placeholder, text: $text)
                .font(isMonospaced ? .caption.monospaced() : .subheadline)
                .foregroundStyle(DuetTheme.textPrimary)
                .keyboardType(keyboard)
                .textInputAutocapitalization(disableAutocap ? .never : .words)
                .autocorrectionDisabled(disableAutocap)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(DuetTheme.surfaceElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75)
                        )
                )

            if let helper {
                Text(helper)
                    .font(.caption2)
                    .foregroundStyle(DuetTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Explicitly labeled matte-dark numeric/currency input with leading prefix or trailing suffix.
struct DuetCurrencyField: View {
    let label: String
    var prefix: String = "$"
    var suffix: String? = nil
    let placeholder: String
    @Binding var text: String
    var helper: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(DuetTheme.textMuted)
                .textCase(.uppercase)

            HStack(spacing: 5) {
                if !prefix.isEmpty {
                    Text(prefix)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textMuted)
                }
                TextField(placeholder, text: $text)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(DuetTheme.textPrimary)
                    .keyboardType(.decimalPad)
                if let suffix {
                    Text(suffix)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DuetTheme.textMuted)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(DuetTheme.surfaceElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75)
                    )
            )

            if let helper {
                Text(helper)
                    .font(.caption2)
                    .foregroundStyle(DuetTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

