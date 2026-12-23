import Foundation

/// Builds deep links for settling up via Venmo and iMessage / Apple Cash.
public enum PaymentLinkBuilder {

    public enum VenmoAction: String, Sendable {
        case pay
        case charge
    }

    /// Strips leading `@` and whitespace from a Venmo handle.
    public static func sanitizedVenmoHandle(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "@", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Constructs a native `venmo://paycharge` URL pre-filled with recipient, dollar amount, and note.
    public static func venmoURL(
        action: VenmoAction,
        recipientHandle: String?,
        amount: Decimal,
        note: String
    ) -> URL? {
        let rounded = CurrencyFormatter.roundCents(abs(amount))
        guard rounded > 0 else { return nil }

        var components = URLComponents()
        components.scheme = "venmo"
        components.host = "paycharge"

        var items: [URLQueryItem] = [
            URLQueryItem(name: "txn", value: action.rawValue),
            URLQueryItem(name: "amount", value: String(format: "%.2f", NSDecimalNumber(decimal: rounded).doubleValue)),
            URLQueryItem(name: "note", value: note)
        ]

        if let handle = sanitizedVenmoHandle(recipientHandle) {
            items.insert(URLQueryItem(name: "recipients", value: handle), at: 1)
        }

        components.queryItems = items
        return components.url
    }

    /// Web fallback for Venmo when the Venmo app is not installed.
    public static func venmoWebFallbackURL(recipientHandle: String?) -> URL? {
        guard let handle = sanitizedVenmoHandle(recipientHandle) else {
            return URL(string: "https://venmo.com")
        }
        return URL(string: "https://account.venmo.com/u/\(handle)")
    }

    /// Pre-filled Messages URL so partners can immediately send Apple Cash in iMessage.
    public static func messagesURL(body: String) -> URL? {
        var components = URLComponents()
        components.scheme = "sms"
        components.queryItems = [URLQueryItem(name: "body", value: body)]
        return components.url
    }
}
