import Foundation

/// Parsed preview row before importing into DuetStore.
public struct CSVParsedRow: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let merchant: String
    public let amount: Decimal
    public let kind: TransactionKind
    public let rawCategory: String?
    public let rawSplitMode: SplitMode?
    public let notes: String

    public init(
        id: UUID = UUID(),
        date: Date,
        merchant: String,
        amount: Decimal,
        kind: TransactionKind,
        rawCategory: String? = nil,
        rawSplitMode: SplitMode? = nil,
        notes: String = ""
    ) {
        self.id = id
        self.date = date
        self.merchant = merchant
        self.amount = abs(amount)
        self.kind = kind
        self.rawCategory = rawCategory
        self.rawSplitMode = rawSplitMode
        self.notes = notes
    }
}

/// Imports bank/Monarch/Mint CSV statements and exports Duet transactions to clean RFC-4180 CSV.
public enum CSVService {

    /// Parses standard CSV text (supports quoted fields, ISO & US dates, positive/negative amounts).
    /// Expected header columns (case-insensitive, flexible names):
    /// Date | Merchant/Description/Name | Amount | Category (optional) | Type/Kind (optional) | Split (optional) | Notes (optional)
    public static func parseTransactions(from csvText: String) -> [CSVParsedRow] {
        let lines = csvText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)

        guard lines.count >= 2 else { return [] }

        let headers = parseCSVLine(lines[0]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        let dateIdx = headers.firstIndex { $0.contains("date") } ?? 0
        let merchantIdx = headers.firstIndex { $0.contains("merchant") || $0.contains("description") || $0.contains("name") || $0.contains("payee") } ?? 1
        let amountIdx = headers.firstIndex { $0.contains("amount") || $0.contains("total") || $0.contains("value") } ?? 2
        let categoryIdx = headers.firstIndex { $0.contains("category") }
        let kindIdx = headers.firstIndex { $0 == "type" || $0 == "kind" || $0.contains("direction") }
        let splitIdx = headers.firstIndex { $0.contains("split") }
        let notesIdx = headers.firstIndex { $0.contains("note") || $0.contains("memo") }

        var rows: [CSVParsedRow] = []

        for line in lines.dropFirst() {
            let cols = parseCSVLine(line)
            guard cols.count > max(dateIdx, max(merchantIdx, amountIdx)) else { continue }

            let rawDate = cols[dateIdx].trimmingCharacters(in: .whitespacesAndNewlines)
            let merchant = cols[merchantIdx].trimmingCharacters(in: .whitespacesAndNewlines)
            let rawAmt = cols[amountIdx]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "$", with: "")
                .replacingOccurrences(of: ",", with: "")
                .replacingOccurrences(of: " ", with: "")

            guard !merchant.isEmpty, let parsedDecimal = Decimal(string: rawAmt), parsedDecimal != 0 else {
                continue
            }

            let date = parseDate(rawDate) ?? Date()

            let explicitKind: TransactionKind? = kindIdx.flatMap { idx -> TransactionKind? in
                guard idx < cols.count else { return nil }
                let val = cols[idx].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if val.contains("income") || val.contains("credit") || val.contains("deposit") { return .income }
                if val.contains("transfer") { return .transfer }
                if val.contains("expense") || val.contains("debit") { return .expense }
                return nil
            }

            let kind: TransactionKind
            if let explicit = explicitKind {
                kind = explicit
            } else {
                // Bank statement convention: negative = outflow/expense; positive = inflow/income
                // unless explicit type says otherwise. If all amounts in simple manual CSV are positive
                // and no kind column is given, treat positive as expense unless category mentions paycheck/income.
                let catLower = (categoryIdx.flatMap { $0 < cols.count ? cols[$0] : nil } ?? "").lowercased()
                if parsedDecimal < 0 {
                    kind = .expense
                } else if catLower.contains("income") || catLower.contains("paycheck") || catLower.contains("salary") {
                    kind = .income
                } else if rawAmt.hasPrefix("+") {
                    kind = .income
                } else {
                    kind = .expense
                }
            }

            let rawCategory = categoryIdx.flatMap { $0 < cols.count ? cols[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil }
            let rawSplit = splitIdx.flatMap { idx -> SplitMode? in
                guard idx < cols.count else { return nil }
                let s = cols[idx].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if s.contains("50") || s.contains("even") { return .even }
                if s.contains("fair") || s.contains("income") { return .incomeProportional }
                if s.contains("treat") { return .treat }
                if s.contains("iou") || s.contains("100") { return .paidForPartner }
                if s.contains("solo") || s.contains("personal") { return .personal }
                return nil
            }
            let notes = notesIdx.flatMap { $0 < cols.count ? cols[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil } ?? ""

            rows.append(
                CSVParsedRow(
                    date: date,
                    merchant: merchant,
                    amount: abs(parsedDecimal),
                    kind: kind,
                    rawCategory: rawCategory?.isEmpty == true ? nil : rawCategory,
                    rawSplitMode: rawSplit,
                    notes: notes
                )
            )
        }

        return rows
    }

    /// Exports Duet transactions to a clean CSV string compatible with Monarch/Copilot/Excel.
    public static func exportTransactions(
        _ transactions: [Transaction],
        categories: [FinanceCategory],
        accounts: [Account],
        profile: CoupleProfile
    ) -> String {
        let catMap = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        let acctMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.name) })
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")

        var lines: [String] = [
            "Date,Merchant,Amount,Type,Category,Account,Paid By,Split Mode,\(escapeCSV(profile.partnerA.name)) Share,\(escapeCSV(profile.partnerB.name)) Share,Reviewed,Notes"
        ]

        for tx in transactions.sorted(by: { $0.date > $1.date }) {
            let masked = profile.isTransactionMaskedForActiveViewer(tx)
            let split = SplitEngine.computeSplit(for: tx, profile: profile)
            let signedAmount = tx.kind == .expense ? -tx.amount : tx.amount
            let row = [
                df.string(from: tx.date),
                escapeCSV(masked ? "Private Solo Expense" : tx.merchant),
                "\(CurrencyFormatter.roundCents(signedAmount))",
                tx.kind.displayName,
                escapeCSV(masked ? "Private" : (catMap[tx.categoryId] ?? "Uncategorized")),
                escapeCSV(masked ? "Private Account" : (acctMap[tx.accountId] ?? "Manual Account")),
                escapeCSV(profile.partner(for: tx.paidBy).name),
                escapeCSV(tx.split.mode.displayName),
                "\(split.partnerAShare)",
                "\(split.partnerBShare)",
                tx.isReviewed ? "Yes" : "No",
                escapeCSV(masked ? "" : tx.notes)
            ].joined(separator: ",")
            lines.append(row)
        }

        return lines.joined(separator: "\n")
    }

    /// Parses a single RFC-4180 CSV line respecting double-quoted commas.
    public static func parseCSVLine(_ line: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        let chars = Array(line)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if ch == "\"" {
                if inQuotes && i + 1 < chars.count && chars[i + 1] == "\"" {
                    current.append("\"")
                    i += 1
                } else {
                    inQuotes.toggle()
                }
            } else if ch == "," && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(ch)
            }
            i += 1
        }
        result.append(current)
        return result
    }

    private static func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }

    private static func parseDate(_ raw: String) -> Date? {
        let formats = ["yyyy-MM-dd", "MM/dd/yyyy", "M/d/yyyy", "MM/dd/yy", "yyyy/MM/dd"]
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        for fmt in formats {
            df.dateFormat = fmt
            if let date = df.date(from: raw) {
                return date
            }
        }
        return nil
    }
}
