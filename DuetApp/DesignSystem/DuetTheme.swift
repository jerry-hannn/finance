import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Refined matte-dark design system inspired by Copilot Money, Apple Wallet, and Mercury.
public enum DuetTheme {
    // MARK: - Core Neutral Surfaces
    public static let canvas = Color(hex: "#09090B")
    public static let surface = Color(hex: "#131316")
    public static let surfaceElevated = Color(hex: "#1C1C21")
    public static let borderSubtle = Color.white.opacity(0.07)
    public static let borderHighlight = Color.white.opacity(0.15)
    public static let separator = Color.white.opacity(0.06)

    // MARK: - Primary & Semantic Accents (Restrained, High-Contrast)
    public static let accent = Color.white
    public static let mint = Color(hex: "#34D399")
    public static let lilac = Color(hex: "#A78BFA")
    public static let coral = Color(hex: "#F87171")
    public static let amber = Color(hex: "#FBBF24")
    public static let cyan = Color(hex: "#60A5FA")

    // MARK: - Text Hierarchy
    public static let textPrimary = Color(hex: "#FAFAFA")
    public static let textSecondary = Color(hex: "#A1A1AA")
    public static let textMuted = Color(hex: "#71717A")

    // MARK: - Subtle Tonal Surfaces
    public static let partnerGradient = LinearGradient(
        colors: [mint, cyan],
        startPoint: .leading,
        endPoint: .trailing
    )

    public static let reviewCardGradient = LinearGradient(
        colors: [Color(hex: "#16171D"), Color(hex: "#111216")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // MARK: - Geometry
    public static let cardRadius: CGFloat = 18
    public static let pillRadius: CGFloat = 999
    public static let innerRadius: CGFloat = 12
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
            (r, g, b) = (250, 250, 250)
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

/// Clean architectural matte card container with crisp hairline border and zero neon glow.
public struct DuetCardModifier: ViewModifier {
    var padding: CGFloat

    public init(padding: CGFloat = 16) {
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
                            .strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75)
                    )
            )
    }
}

public extension View {
    func duetCard(padding: CGFloat = 16) -> some View {
        modifier(DuetCardModifier(padding: padding))
    }
}
