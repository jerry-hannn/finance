import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Gen-Z neo-minimalist dark-first design system inspired by Copilot Money, Monarch, and Apple Journal.
public enum DuetTheme {
    // MARK: - Core Surfaces
    public static let canvas = Color(hex: "#090B10")
    public static let surface = Color(hex: "#131620")
    public static let surfaceElevated = Color(hex: "#1B2030")
    public static let borderSubtle = Color.white.opacity(0.08)
    public static let borderHighlight = Color.white.opacity(0.16)

    // MARK: - Vibrant Gen-Z Accents
    public static let mint = Color(hex: "#34F5C5")
    public static let lilac = Color(hex: "#B58CFF")
    public static let coral = Color(hex: "#FF6B8B")
    public static let amber = Color(hex: "#FFD166")
    public static let cyan = Color(hex: "#4CC9F0")

    // MARK: - Text Hierarchy
    public static let textPrimary = Color.white
    public static let textSecondary = Color(hex: "#94A3B8")
    public static let textMuted = Color(hex: "#64748B")

    // MARK: - Gradients
    public static let duetGradient = LinearGradient(
        colors: [mint, cyan, lilac],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public static let partnerGradient = LinearGradient(
        colors: [mint, lilac],
        startPoint: .leading,
        endPoint: .trailing
    )

    public static let warmVibeGradient = LinearGradient(
        colors: [coral, amber],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public static let moneyDateGradient = LinearGradient(
        colors: [Color(hex: "#1E1B4B"), Color(hex: "#311647"), Color(hex: "#112A36")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // MARK: - Corner Radii
    public static let cardRadius: CGFloat = 22
    public static let pillRadius: CGFloat = 999
    public static let innerRadius: CGFloat = 14
}

public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (52, 245, 197)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

public enum DuetHaptics {
    public static func tap() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    public static func medium() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }

    public static func success() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    public static func warning() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        #endif
    }
}

public struct DuetCardModifier: ViewModifier {
    var glowColor: Color?
    var padding: CGFloat

    public init(glowColor: Color? = nil, padding: CGFloat = 18) {
        self.glowColor = glowColor
        self.padding = padding
    }

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                    .fill(DuetTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        (glowColor ?? .white).opacity(glowColor == nil ? 0.04 : 0.14),
                                        .clear
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                            .strokeBorder(
                                (glowColor ?? .white).opacity(glowColor == nil ? 0.08 : 0.25),
                                lineWidth: 1
                            )
                    )
            )
    }
}

public extension View {
    func duetCard(glow: Color? = nil, padding: CGFloat = 18) -> some View {
        modifier(DuetCardModifier(glowColor: glow, padding: padding))
    }
}
