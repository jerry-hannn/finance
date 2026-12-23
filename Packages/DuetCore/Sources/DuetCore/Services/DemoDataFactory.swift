import Foundation

/// Seeds a rich, realistic Gen-Z couple ("Alex 🧢 & Maya ✨") so users can immediately explore
/// Monarch + Copilot + Next-Gen Expense Splitting features on first launch.
public enum DemoDataFactory {

    public static func makeDemoWorkspace(referenceDate: Date = Date(), calendar: Calendar = .current) -> DuetWorkspaceData {
        let profile = CoupleProfile(
            householdName: "Alex & Maya",
            partnerA: Partner(
                role: .partnerA,
                name: "Alex",
                emoji: "🧢",
                accentHex: "#34F5C5",
                monthlyNetIncome: 5800,
                venmoHandle: "@alex-k"
            ),
            partnerB: Partner(
                role: .partnerB,
                name: "Maya",
                emoji: "✨",
                accentHex: "#B58CFF",
                monthlyNetIncome: 4200,
                venmoHandle: "@maya-lin"
            ),
            defaultSplitMode: .even,
            currencyCode: "USD",
            monthlyMoneyDateDay: 1,
            activeUserRole: .partnerA,
            hasCompletedOnboarding: true
        )

        func monthsAgo(_ m: Int, day: Int) -> Date {
            let current = MonthKey(date: referenceDate, calendar: calendar)
            let target = current.addingMonths(-m, calendar: calendar)
            let clampedDay = min(day, target.daysInMonth(calendar: calendar))
            let candidate = DateHelpers.date(year: target.year, month: target.month, day: clampedDay, calendar: calendar)
            return min(candidate, referenceDate)
        }

        func daysAgo(_ d: Int) -> Date {
            calendar.date(byAdding: .day, value: -d, to: referenceDate) ?? referenceDate
        }

        func daysAhead(_ d: Int) -> Date {
            calendar.date(byAdding: .day, value: d, to: referenceDate) ?? referenceDate
        }

        // MARK: - Accounts (with 6-month history for rich Net Worth charts)
        let jointHYSAId = UUID()
        let alexCheckingId = UUID()
        let mayaCheckingId = UUID()
        let alexSapphireId = UUID()
        let mayaAmexId = UUID()
        let alexBrokerageId = UUID()
        let mayaRothId = UUID()
        let alexCryptoId = UUID()
        let mayaLoanId = UUID()

        func history(_ values: [Decimal]) -> [BalanceSnapshot] {
            let count = values.count
            return values.enumerated().map { idx, bal in
                let mAgo = (count - 1) - idx
                let dt = mAgo == 0 ? referenceDate : monthsAgo(mAgo, day: 28)
                return BalanceSnapshot(date: dt, balance: bal)
            }
        }

        let accounts: [Account] = [
            Account(
                id: jointHYSAId,
                name: "Our Adventure HYSA",
                institution: "SoFi",
                type: .savings,
                ownership: .joint,
                balance: 18450.00,
                apr: 4.30,
                mask: "8821",
                isManual: true,
                lastSyncedAt: referenceDate,
                balanceHistory: history([13200, 14100, 15250, 16300, 17400, 18450])
            ),
            Account(
                id: alexCheckingId,
                name: "Alex Checking",
                institution: "Chase",
                type: .checking,
                ownership: .partnerA,
                balance: 4820.40,
                mask: "4109",
                isManual: true,
                lastSyncedAt: referenceDate,
                balanceHistory: history([3600, 3950, 4120, 4400, 4610, 4820.40])
            ),
            Account(
                id: mayaCheckingId,
                name: "Maya Checking",
                institution: "Ally",
                type: .checking,
                ownership: .partnerB,
                balance: 3690.15,
                mask: "2294",
                isManual: true,
                lastSyncedAt: referenceDate,
                balanceHistory: history([2900, 3100, 3250, 3400, 3520, 3690.15])
            ),
            Account(
                id: alexSapphireId,
                name: "Sapphire Preferred",
                institution: "Chase",
                type: .creditCard,
                ownership: .partnerA,
                balance: 1485.30,
                creditLimit: 14000,
                apr: 21.49,
                mask: "9042",
                isManual: true,
                lastSyncedAt: referenceDate,
                balanceHistory: history([1820, 1690, 1540, 1620, 1390, 1485.30])
            ),
            Account(
                id: mayaAmexId,
                name: "Amex Gold",
                institution: "American Express",
                type: .creditCard,
                ownership: .partnerB,
                balance: 912.60,
                creditLimit: 10000,
                apr: 22.99,
                mask: "3004",
                isManual: true,
                lastSyncedAt: referenceDate,
                balanceHistory: history([1240, 1180, 990, 1050, 880, 912.60])
            ),
            Account(
                id: alexBrokerageId,
                name: "Alex Fidelity + 401k",
                institution: "Fidelity",
                type: .investment,
                ownership: .partnerA,
                balance: 42680.00,
                mask: "7712",
                isManual: true,
                lastSyncedAt: referenceDate,
                balanceHistory: history([35400, 36900, 38100, 39500, 41200, 42680])
            ),
            Account(
                id: mayaRothId,
                name: "Maya Roth IRA",
                institution: "Vanguard",
                type: .retirement,
                ownership: .partnerB,
                balance: 29450.00,
                mask: "5581",
                isManual: true,
                lastSyncedAt: referenceDate,
                balanceHistory: history([24500, 25300, 26400, 27200, 28300, 29450])
            ),
            Account(
                id: alexCryptoId,
                name: "Coinbase Vault",
                institution: "Coinbase",
                type: .crypto,
                ownership: .partnerA,
                balance: 6420.00,
                mask: "ETH",
                isManual: true,
                lastSyncedAt: referenceDate,
                balanceHistory: history([4800, 5200, 5600, 5100, 5950, 6420])
            ),
            Account(
                id: mayaLoanId,
                name: "Federal Student Loan",
                institution: "Nelnet",
                type: .loan,
                ownership: .partnerB,
                balance: 9850.00,
                apr: 4.50,
                mask: "0419",
                isManual: true,
                lastSyncedAt: referenceDate,
                balanceHistory: history([11350, 11050, 10750, 10450, 10150, 9850])
            )
        ]

        // MARK: - Investment Holdings
        let holdings: [InvestmentHolding] = [
            InvestmentHolding(accountId: alexBrokerageId, symbol: "VOO", name: "Vanguard S&P 500 ETF", assetClass: .usEquity, shares: 48, averageCostBasis: 452, currentPrice: 545, lastUpdated: referenceDate),
            InvestmentHolding(accountId: alexBrokerageId, symbol: "QQQM", name: "Invesco NASDAQ 100", assetClass: .usEquity, shares: 54, averageCostBasis: 175, currentPrice: 215, lastUpdated: referenceDate),
            InvestmentHolding(accountId: alexBrokerageId, symbol: "SGOV", name: "0-3 Month Treasury ETF", assetClass: .cash, shares: 49, averageCostBasis: 100.2, currentPrice: 100.2, lastUpdated: referenceDate),
            InvestmentHolding(accountId: mayaRothId, symbol: "VTI", name: "Vanguard Total Stock", assetClass: .usEquity, shares: 66, averageCostBasis: 248, currentPrice: 295, lastUpdated: referenceDate),
            InvestmentHolding(accountId: mayaRothId, symbol: "VXUS", name: "Vanguard Total Intl", assetClass: .intlEquity, shares: 112, averageCostBasis: 58, currentPrice: 64.5, lastUpdated: referenceDate),
            InvestmentHolding(accountId: mayaRothId, symbol: "BND", name: "Vanguard Total Bond", assetClass: .bonds, shares: 38, averageCostBasis: 72.1, currentPrice: 72.5, lastUpdated: referenceDate),
            InvestmentHolding(accountId: alexCryptoId, symbol: "BTC", name: "Bitcoin", assetClass: .crypto, shares: Decimal(string: "0.048")!, averageCostBasis: 68500, currentPrice: 92500, lastUpdated: referenceDate),
            InvestmentHolding(accountId: alexCryptoId, symbol: "ETH", name: "Ethereum", assetClass: .crypto, shares: Decimal(string: "0.60")!, averageCostBasis: 2800, currentPrice: 3300, lastUpdated: referenceDate)
        ]

        // MARK: - Itemized Trader Joe's Receipt (Showcases Better Expense Splitting!)
        let tjItems: [ReceiptLineItem] = [
            ReceiptLineItem(name: "Organic Avocados & Greens", amount: 24.50, assignment: .sharedEven),
            ReceiptLineItem(name: "Wild Salmon & Dumplings", amount: 36.00, assignment: .sharedEven),
            ReceiptLineItem(name: "Alex's Cold Brew & Protein", amount: 26.80, assignment: .partnerA),
            ReceiptLineItem(name: "Maya's Matcha & Oat Milk", amount: 18.40, assignment: .partnerB),
            ReceiptLineItem(name: "Olive Oil & Pasta Pantry", amount: 22.30, assignment: .sharedFair)
        ]
        let tjTax: Decimal = 7.45
        let tjTotal = SplitEngine.receiptTotal(lineItems: tjItems, tax: tjTax, tip: 0)

        let dinnerItems: [ReceiptLineItem] = [
            ReceiptLineItem(name: "Spicy Miso Ramen x2", amount: 38.00, assignment: .sharedEven),
            ReceiptLineItem(name: "Crispy Gyoza Appetizer", amount: 14.00, assignment: .sharedEven),
            ReceiptLineItem(name: "Alex's Sapporo Draft", amount: 9.00, assignment: .partnerA),
            ReceiptLineItem(name: "Maya's Yuzu Mocktail", amount: 11.00, assignment: .partnerB)
        ]
        let dinnerTax: Decimal = 6.30
        let dinnerTip: Decimal = 14.40
        let dinnerTotal = SplitEngine.receiptTotal(lineItems: dinnerItems, tax: dinnerTax, tip: dinnerTip)

        // MARK: - Current Month & Prior 2 Months Transactions
        var transactions: [Transaction] = [
            // Current month incomes
            Transaction(date: monthsAgo(0, day: 1), merchant: "Stripe Payroll", amount: 2900, kind: .income, categoryId: DefaultCategories.paycheckId, accountId: alexCheckingId, paidBy: .partnerA, isReviewed: true, isRecurring: true),
            Transaction(date: monthsAgo(0, day: 15), merchant: "Stripe Payroll", amount: 2900, kind: .income, categoryId: DefaultCategories.paycheckId, accountId: alexCheckingId, paidBy: .partnerA, isReviewed: true, isRecurring: true),
            Transaction(date: monthsAgo(0, day: 1), merchant: "Figma Payroll", amount: 2100, kind: .income, categoryId: DefaultCategories.paycheckId, accountId: mayaCheckingId, paidBy: .partnerB, isReviewed: true, isRecurring: true),
            Transaction(date: monthsAgo(0, day: 15), merchant: "Figma Payroll", amount: 2100, kind: .income, categoryId: DefaultCategories.paycheckId, accountId: mayaCheckingId, paidBy: .partnerB, isReviewed: true, isRecurring: true),

            // Current month shared & personal expenses (mix of reviewed & unreviewed for Swipe Review!)
            Transaction(
                date: monthsAgo(0, day: 1),
                merchant: "Avalon Lofts Rent",
                amount: 2650.00,
                kind: .expense,
                categoryId: DefaultCategories.rentId,
                accountId: alexCheckingId,
                paidBy: .partnerA,
                split: .fair,
                isReviewed: true,
                isRecurring: true,
                tags: ["housing", "fair-split"],
                notes: "Split 58/42 by income ratio 🏠"
            ),
            Transaction(
                date: daysAgo(1),
                merchant: "Trader Joe's",
                amount: tjTotal,
                kind: .expense,
                categoryId: DefaultCategories.groceriesId,
                accountId: mayaAmexId,
                paidBy: .partnerB,
                split: SplitConfiguration(mode: .itemizedReceipt, lineItems: tjItems, receiptTax: tjTax, receiptTip: 0),
                isReviewed: false,
                tags: ["groceries", "receipt"],
                notes: "Sunday meal prep haul 🥑",
                reactions: [PartnerReaction(partner: .partnerA, emoji: "🔥", comment: "Those dumplings hit every time")]
            ),
            Transaction(
                date: daysAgo(2),
                merchant: "Ramen Nagi",
                amount: dinnerTotal,
                kind: .expense,
                categoryId: DefaultCategories.dateNightId,
                accountId: alexSapphireId,
                paidBy: .partnerA,
                split: SplitConfiguration(mode: .itemizedReceipt, lineItems: dinnerItems, receiptTax: dinnerTax, receiptTip: dinnerTip),
                isReviewed: false,
                tags: ["date-night"],
                notes: "Friday night ramen date 🍜",
                reactions: [PartnerReaction(partner: .partnerB, emoji: "❤️", comment: "10/10 cozy vibe")]
            ),
            Transaction(
                date: daysAgo(3),
                merchant: "Maru Coffee",
                amount: 16.50,
                kind: .expense,
                categoryId: DefaultCategories.coffeeId,
                accountId: mayaAmexId,
                paidBy: .partnerB,
                split: .treat,
                isReviewed: true,
                tags: ["treat"],
                notes: "Cream tops on me ✨"
            ),
            Transaction(
                date: daysAgo(4),
                merchant: "Whole Foods Market",
                amount: 94.20,
                kind: .expense,
                categoryId: DefaultCategories.groceriesId,
                accountId: alexSapphireId,
                paidBy: .partnerA,
                split: .even,
                isReviewed: false,
                notes: "Midweek restock"
            ),
            Transaction(
                date: daysAgo(5),
                merchant: "ConEd Electric & Fiber",
                amount: 148.00,
                kind: .expense,
                categoryId: DefaultCategories.utilitiesId,
                accountId: mayaCheckingId,
                paidBy: .partnerB,
                split: .even,
                isReviewed: true,
                isRecurring: true
            ),
            Transaction(
                date: daysAgo(6),
                merchant: "Spotify Duo",
                amount: 16.99,
                kind: .expense,
                categoryId: DefaultCategories.subscriptionsId,
                accountId: alexSapphireId,
                paidBy: .partnerA,
                split: .even,
                isReviewed: true,
                isRecurring: true
            ),
            Transaction(
                date: daysAgo(7),
                merchant: "Equinox / Pilates ClassPass",
                amount: 139.00,
                kind: .expense,
                categoryId: DefaultCategories.wellnessId,
                accountId: mayaAmexId,
                paidBy: .partnerB,
                split: .personal,
                isReviewed: true
            ),
            Transaction(
                date: daysAgo(8),
                merchant: "Uniqlo SoHo",
                amount: 118.40,
                kind: .expense,
                categoryId: DefaultCategories.shoppingId,
                accountId: alexSapphireId,
                paidBy: .partnerA,
                split: .personal,
                isReviewed: false,
                notes: "Winter knit sweater"
            ),
            Transaction(
                date: daysAgo(9),
                merchant: "Sweetgreen",
                amount: 36.80,
                kind: .expense,
                categoryId: DefaultCategories.diningId,
                accountId: mayaAmexId,
                paidBy: .partnerB,
                split: .even,
                isReviewed: true
            ),
            Transaction(
                date: daysAgo(10),
                merchant: "Uber / Metro Pass",
                amount: 84.00,
                kind: .expense,
                categoryId: DefaultCategories.transitId,
                accountId: alexSapphireId,
                paidBy: .partnerA,
                split: SplitConfiguration(mode: .customPercentage, partnerAPercentage: 60),
                isReviewed: true
            ),
            Transaction(
                date: daysAgo(11),
                merchant: "Alamo Drafthouse Cinema",
                amount: 68.50,
                kind: .expense,
                categoryId: DefaultCategories.dateNightId,
                accountId: alexSapphireId,
                paidBy: .partnerA,
                split: .treat,
                isReviewed: true,
                notes: "My treat for movie night 🍿"
            ),
            Transaction(
                date: daysAgo(12),
                merchant: "IKEA Home Accent",
                amount: 124.00,
                kind: .expense,
                categoryId: DefaultCategories.homeId,
                accountId: mayaAmexId,
                paidBy: .partnerB,
                split: .even,
                isReviewed: true,
                notes: "Warm floor lamp & planters 🪴"
            ),
            Transaction(
                date: daysAgo(14),
                merchant: "Sephora Pickup (For Maya)",
                amount: 54.00,
                kind: .expense,
                categoryId: DefaultCategories.shoppingId,
                accountId: alexSapphireId,
                paidBy: .partnerA,
                split: .paidForPartner,
                isReviewed: true,
                notes: "Grabbed on my way home 🤝"
            )
        ]

        // Add 2 prior months of realistic data so Rollover Budgets, Ghost Pace Line, and 3-Month Cashflow Charts pop!
        for m in 1...2 {
            let rentSettled = SplitConfiguration(mode: .incomeProportional, isSettled: true)
            let evenSettled = SplitConfiguration(mode: .even, isSettled: true)
            transactions.append(contentsOf: [
                Transaction(date: monthsAgo(m, day: 1), merchant: "Stripe Payroll", amount: 5800, kind: .income, categoryId: DefaultCategories.paycheckId, accountId: alexCheckingId, paidBy: .partnerA, isReviewed: true),
                Transaction(date: monthsAgo(m, day: 1), merchant: "Figma Payroll", amount: 4200, kind: .income, categoryId: DefaultCategories.paycheckId, accountId: mayaCheckingId, paidBy: .partnerB, isReviewed: true),
                Transaction(date: monthsAgo(m, day: 1), merchant: "Avalon Lofts Rent", amount: 2650, kind: .expense, categoryId: DefaultCategories.rentId, accountId: alexCheckingId, paidBy: .partnerA, split: rentSettled, isReviewed: true, isRecurring: true),
                Transaction(date: monthsAgo(m, day: 4), merchant: "Trader Joe's", amount: 185, kind: .expense, categoryId: DefaultCategories.groceriesId, accountId: mayaAmexId, paidBy: .partnerB, split: evenSettled, isReviewed: true),
                Transaction(date: monthsAgo(m, day: 8), merchant: "ConEd Electric & Fiber", amount: 142, kind: .expense, categoryId: DefaultCategories.utilitiesId, accountId: mayaCheckingId, paidBy: .partnerB, split: evenSettled, isReviewed: true),
                Transaction(date: monthsAgo(m, day: 12), merchant: "Osteria Dinner", amount: 145, kind: .expense, categoryId: DefaultCategories.dateNightId, accountId: alexSapphireId, paidBy: .partnerA, split: evenSettled, isReviewed: true),
                Transaction(date: monthsAgo(m, day: 15), merchant: "Whole Foods Market", amount: 215, kind: .expense, categoryId: DefaultCategories.groceriesId, accountId: alexSapphireId, paidBy: .partnerA, split: evenSettled, isReviewed: true),
                Transaction(date: monthsAgo(m, day: 18), merchant: "Takeout & Thai", amount: 162, kind: .expense, categoryId: DefaultCategories.diningId, accountId: mayaAmexId, paidBy: .partnerB, split: evenSettled, isReviewed: true),
                Transaction(date: monthsAgo(m, day: 21), merchant: "Matcha & Cafes", amount: 78, kind: .expense, categoryId: DefaultCategories.coffeeId, accountId: mayaAmexId, paidBy: .partnerB, split: .personal, isReviewed: true),
                Transaction(date: monthsAgo(m, day: 23), merchant: "Spotify + Streaming", amount: 64, kind: .expense, categoryId: DefaultCategories.subscriptionsId, accountId: alexSapphireId, paidBy: .partnerA, split: evenSettled, isReviewed: true),
                Transaction(date: monthsAgo(m, day: 25), merchant: "Transit & Rides", amount: 135, kind: .expense, categoryId: DefaultCategories.transitId, accountId: alexSapphireId, paidBy: .partnerA, split: evenSettled, isReviewed: true),
                Transaction(date: monthsAgo(m, day: 26), merchant: "Gym & Pilates", amount: 189, kind: .expense, categoryId: DefaultCategories.wellnessId, accountId: mayaAmexId, paidBy: .partnerB, split: .personal, isReviewed: true)
            ])
        }

        transactions.sort { $0.date > $1.date }

        // MARK: - Settlements (Maya paid partial toward rent so a realistic live tab remains!)
        let settlements: [Settlement] = [
            Settlement(
                date: monthsAgo(0, day: 3),
                fromPartner: .partnerB,
                toPartner: .partnerA,
                amount: 1000.00,
                method: .venmo,
                note: "Rent transfer for the month 🏠"
            ),
            Settlement(
                date: monthsAgo(1, day: 28),
                fromPartner: .partnerB,
                toPartner: .partnerA,
                amount: 1120.00,
                method: .appleCash,
                note: "Last month settle-up ✨"
            )
        ]
        // Note: Remove the older month settlement from affecting unsettled current-month balance by only keeping active current-month settlement:
        let activeSettlements = [settlements[0]]

        // MARK: - Budgets (Monarch Rollover + Copilot Pacing)
        let budgets: [BudgetItem] = [
            BudgetItem(categoryId: DefaultCategories.rentId, monthlyLimit: 2650, rolloverEnabled: false),
            BudgetItem(categoryId: DefaultCategories.utilitiesId, monthlyLimit: 180, rolloverEnabled: false),
            BudgetItem(categoryId: DefaultCategories.groceriesId, monthlyLimit: 550, rolloverEnabled: true),
            BudgetItem(categoryId: DefaultCategories.diningId, monthlyLimit: 320, rolloverEnabled: false),
            BudgetItem(categoryId: DefaultCategories.coffeeId, monthlyLimit: 110, rolloverEnabled: false),
            BudgetItem(categoryId: DefaultCategories.dateNightId, monthlyLimit: 260, rolloverEnabled: true),
            BudgetItem(categoryId: DefaultCategories.subscriptionsId, monthlyLimit: 95, rolloverEnabled: false),
            BudgetItem(categoryId: DefaultCategories.transitId, monthlyLimit: 180, rolloverEnabled: false),
            BudgetItem(categoryId: DefaultCategories.shoppingId, monthlyLimit: 280, rolloverEnabled: true),
            BudgetItem(categoryId: DefaultCategories.wellnessId, monthlyLimit: 220, rolloverEnabled: false),
            BudgetItem(categoryId: DefaultCategories.homeId, monthlyLimit: 160, rolloverEnabled: true)
        ]

        // MARK: - Recurring Bills & Subscriptions
        let recurringItems: [RecurringItem] = [
            RecurringItem(name: "Avalon Lofts Rent", emoji: "🏠", amount: 2650, frequency: .monthly, nextDueDate: daysAhead(9), categoryId: DefaultCategories.rentId, accountId: alexCheckingId, paidBy: .partnerA, split: .fair, isSubscription: false),
            RecurringItem(name: "ConEd Electric & Fiber", emoji: "⚡️", amount: 148, frequency: .monthly, nextDueDate: daysAhead(4), categoryId: DefaultCategories.utilitiesId, accountId: mayaCheckingId, paidBy: .partnerB, split: .even, isSubscription: false),
            RecurringItem(name: "Spotify Duo", emoji: "🎧", amount: 16.99, frequency: .monthly, nextDueDate: daysAhead(6), categoryId: DefaultCategories.subscriptionsId, accountId: alexSapphireId, paidBy: .partnerA, split: .even, isSubscription: true),
            RecurringItem(name: "Netflix + Hulu Bundle", emoji: "🎬", amount: 31.99, frequency: .monthly, nextDueDate: daysAhead(12), categoryId: DefaultCategories.subscriptionsId, accountId: mayaAmexId, paidBy: .partnerB, split: .even, isSubscription: true),
            RecurringItem(name: "iCloud+ 2TB Family", emoji: "☁️", amount: 9.99, frequency: .monthly, nextDueDate: daysAhead(15), categoryId: DefaultCategories.subscriptionsId, accountId: alexSapphireId, paidBy: .partnerA, split: .even, isSubscription: true),
            RecurringItem(name: "ClassPass Studio", emoji: "🧘", amount: 79.00, frequency: .monthly, nextDueDate: daysAhead(18), categoryId: DefaultCategories.wellnessId, accountId: mayaAmexId, paidBy: .partnerB, split: .personal, isSubscription: true)
        ]

        // MARK: - Shared Couple Goals
        let goals: [FinancialGoal] = [
            FinancialGoal(
                name: "Tokyo & Kyoto 2027",
                emoji: "🇯🇵",
                colorHex: "#FF6B8B",
                targetAmount: 6500,
                currentAmount: 4250,
                targetDate: calendar.date(byAdding: .month, value: 6, to: referenceDate),
                monthlyContributionTarget: 450,
                ownership: .joint,
                linkedAccountId: jointHYSAId,
                contributions: [
                    GoalContribution(date: daysAgo(5), partner: .partnerA, amount: 250, note: "Ramen & Shinkansen fund 🚄"),
                    GoalContribution(date: daysAgo(5), partner: .partnerB, amount: 200, note: "Kyoto ryokan savings ✨"),
                    GoalContribution(date: monthsAgo(1, day: 15), partner: .partnerA, amount: 2200, note: "Bonus transfer"),
                    GoalContribution(date: monthsAgo(1, day: 15), partner: .partnerB, amount: 1600, note: "Initial trip deposit")
                ]
            ),
            FinancialGoal(
                name: "6-Month Safety Net",
                emoji: "🛡️",
                colorHex: "#34F5C5",
                targetAmount: 20000,
                currentAmount: 14200,
                targetDate: calendar.date(byAdding: .month, value: 8, to: referenceDate),
                monthlyContributionTarget: 750,
                ownership: .joint,
                linkedAccountId: jointHYSAId,
                contributions: [
                    GoalContribution(date: daysAgo(12), partner: .partnerA, amount: 450, note: "Monthly auto-save"),
                    GoalContribution(date: daysAgo(12), partner: .partnerB, amount: 300, note: "Monthly auto-save")
                ]
            ),
            FinancialGoal(
                name: "Upgraded Couch & Rug",
                emoji: "🛋️",
                colorHex: "#FFD166",
                targetAmount: 2400,
                currentAmount: 1350,
                targetDate: calendar.date(byAdding: .month, value: 3, to: referenceDate),
                monthlyContributionTarget: 350,
                ownership: .joint,
                contributions: [
                    GoalContribution(date: daysAgo(10), partner: .partnerA, amount: 750, note: "Living room glow-up"),
                    GoalContribution(date: daysAgo(10), partner: .partnerB, amount: 600, note: "Living room glow-up")
                ]
            )
        ]

        // MARK: - Auto-Categorization & Auto-Split Rules
        let rules: [TransactionRule] = [
            TransactionRule(
                name: "Trader Joe's Auto 50/50",
                merchantPattern: "trader joe",
                matchType: .contains,
                assignCategoryId: DefaultCategories.groceriesId,
                assignSplitMode: .even,
                addTags: ["groceries"]
            ),
            TransactionRule(
                name: "Rent Fair Split",
                merchantPattern: "avalon lofts",
                matchType: .contains,
                assignCategoryId: DefaultCategories.rentId,
                assignSplitMode: .incomeProportional,
                addTags: ["housing", "fair-split"],
                autoMarkReviewed: true
            ),
            TransactionRule(
                name: "Spotify Duo Auto-Split",
                merchantPattern: "spotify",
                matchType: .contains,
                assignCategoryId: DefaultCategories.subscriptionsId,
                assignSplitMode: .even,
                addTags: ["subscription"],
                autoMarkReviewed: true
            )
        ]

        return DuetWorkspaceData(
            profile: profile,
            accounts: accounts,
            holdings: holdings,
            categories: DefaultCategories.all,
            transactions: transactions,
            settlements: activeSettlements,
            budgets: budgets,
            recurringItems: recurringItems,
            goals: goals,
            rules: rules
        )
    }
}
