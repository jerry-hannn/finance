import Foundation
import AppIntents
import DuetCore

public extension Notification.Name {
    static let duetWorkspaceDidChangeExternally = Notification.Name("com.duetmoney.workspaceDidChangeExternally")
}

/// iOS Shortcuts / Apple Pay Wallet Automation intent.
/// Bind this action to an iOS Shortcuts "Wallet" automation ("Run Immediately") so every
/// Apple Pay tap on Bilt, Chase, Amex, Capital One, or BoA lands directly in the Swipe-to-Sort queue.
@available(iOS 17.0, *)
struct LogApplePayExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Expense to Duet"
    static let description = IntentDescription(
        "Captures an Apple Pay purchase or quick expense into your Duet Swipe-to-Sort inbox."
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Amount")
    var amount: Double

    @Parameter(title: "Merchant")
    var merchant: String

    @Parameter(title: "Card or Account")
    var cardName: String?

    @Parameter(title: "Date")
    var date: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) at \(\.$merchant)") {
            \.$cardName
            \.$date
        }
    }

    init() {}

    init(amount: Double, merchant: String, cardName: String? = nil, date: Date? = nil) {
        self.amount = amount
        self.merchant = merchant
        self.cardName = cardName
        self.date = date
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let cleanedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard amount > 0, !cleanedMerchant.isEmpty else {
            return .result(dialog: "Skipped logging — missing amount or merchant.")
        }

        let repo = DuetRepository(fileURL: DuetRepository.defaultDocumentsURL())
        let store = DuetStore.loadOrSeedDemo(repository: repo)
        let decimalAmount = CurrencyFormatter.roundCents(Decimal(amount))

        let decision = store.ingestApplePayTap(
            amount: decimalAmount,
            merchant: cleanedMerchant,
            cardName: cardName,
            date: date ?? Date()
        )

        NotificationCenter.default.post(name: .duetWorkspaceDidChangeExternally, object: nil)

        switch decision {
        case .accepted(let tx):
            let formatted = CurrencyFormatter.format(tx.amount, currencyCode: store.data.profile.currencyCode)
            if tx.kind == .transfer {
                return .result(dialog: "Recorded \(formatted) transfer at \(tx.merchant).")
            }
            return .result(dialog: "Added \(formatted) at \(tx.merchant) to your Swipe-to-Sort deck.")
        case .mergedDuplicate:
            return .result(dialog: "Skipped duplicate transaction at \(cleanedMerchant).")
        case .ignoredNoise:
            return .result(dialog: "Ignored internal sweep transaction.")
        }
    }
}

@available(iOS 17.0, *)
struct DuetShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogApplePayExpenseIntent(),
            phrases: [
                "Log expense in \(.applicationName)",
                "Capture Apple Pay tap in \(.applicationName)"
            ],
            shortTitle: "Log Expense",
            systemImageName: "creditcard"
        )
    }
}
