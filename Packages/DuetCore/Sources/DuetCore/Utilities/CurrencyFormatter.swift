import Foundation

/// Precision rounding and locale-safe currency/percentage formatters for Duet.
public enum CurrencyFormatter {
    /// Rounds a Decimal value to 2 decimal places using standard half-up rounding.
    public static func roundCents(_ value: Decimal) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, 2, .plain)
        return result
    }

    public static func format(
        _ amount: Decimal,
        currencyCode: String = "USD",
        showSign: Bool = false,
        compact: Bool = false
    ) -> String {
        let doubleVal = NSDecimalNumber(decimal: amount).doubleValue
        if compact && abs(doubleVal) >= 1_000 {
            let sign = doubleVal < 0 ? "-" : (showSign && doubleVal > 0 ? "+" : "")
            let absVal = abs(doubleVal)
            if absVal >= 1_000_000 {
                return "\(sign)$\(String(format: "%.2fM", absVal / 1_000_000))"
            } else {
                return "\(sign)$\(String(format: "%.1fk", absVal / 1_000))"
            }
        }

        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        formatter.maximumFractionDigits = 2
        formatter.minimumFractionDigits = 2
        if currencyCode == "USD" {
            formatter.currencySymbol = "$"
        }

        let formatted = formatter.string(from: NSDecimalNumber(decimal: abs(amount))) ?? "$0.00"
        if amount < 0 {
            return "-\(formatted)"
        } else if showSign && amount > 0 {
            return "+\(formatted)"
        }
        return formatted
    }

    public static func formatWhole(
        _ amount: Decimal,
        currencyCode: String = "USD",
        showSign: Bool = false
    ) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        formatter.maximumFractionDigits = 0
        formatter.minimumFractionDigits = 0
        if currencyCode == "USD" {
            formatter.currencySymbol = "$"
        }
        let formatted = formatter.string(from: NSDecimalNumber(decimal: abs(amount))) ?? "$0"
        if amount < 0 {
            return "-\(formatted)"
        } else if showSign && amount > 0 {
            return "+\(formatted)"
        }
        return formatted
    }

    public static func formatPercent(_ percent: Double, showSign: Bool = false, decimals: Int = 1) -> String {
        let sign = (showSign && percent > 0) ? "+" : ""
        return "\(sign)\(String(format: "%.\(decimals)f", percent))%"
    }
}
