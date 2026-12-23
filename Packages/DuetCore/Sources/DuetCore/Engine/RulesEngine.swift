import Foundation

/// Evaluates Monarch-style merchant rules enhanced with Duet's automatic couple splitting.
public enum RulesEngine {

    public static func matches(rule: TransactionRule, merchant: String) -> Bool {
        guard rule.isEnabled else { return false }
        let pattern = rule.merchantPattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !pattern.isEmpty else { return false }
        let candidate = merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        switch rule.matchType {
        case .contains:
            return candidate.contains(pattern)
        case .exact:
            return candidate == pattern
        case .startsWith:
            return candidate.hasPrefix(pattern)
        }
    }

    /// Applies the first matching enabled rule (or all matching rules in order) to a transaction.
    public static func apply(
        rules: [TransactionRule],
        to transaction: Transaction
    ) -> Transaction {
        var updated = transaction
        for rule in rules where matches(rule: rule, merchant: updated.merchant) {
            if let rename = rule.renameMerchantTo, !rename.trimmingCharacters(in: .whitespaces).isEmpty {
                updated.merchant = rename
            }
            if let catId = rule.assignCategoryId {
                updated.categoryId = catId
            }
            if let splitMode = rule.assignSplitMode, updated.kind == .expense {
                updated.split.mode = splitMode
                if let pct = rule.assignPartnerAPercentage, splitMode == .customPercentage {
                    updated.split.partnerAPercentage = min(max(pct, 0), 100)
                }
            }
            if !rule.addTags.isEmpty {
                let existing = Set(updated.tags)
                for tag in rule.addTags where !existing.contains(tag) {
                    updated.tags.append(tag)
                }
            }
            if rule.autoMarkReviewed {
                updated.isReviewed = true
            }
        }
        return updated
    }

    /// Batch-applies rules across an existing transaction list and returns updated array + modified count.
    public static func applyToExisting(
        rules: [TransactionRule],
        transactions: [Transaction]
    ) -> (updated: [Transaction], modifiedCount: Int) {
        var count = 0
        let result = transactions.map { tx -> Transaction in
            let next = apply(rules: rules, to: tx)
            if next != tx { count += 1 }
            return next
        }
        return (result, count)
    }
}
