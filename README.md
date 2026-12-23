# Duet — Personal Finance for Couples on iOS

**Money for two, without the ick.**

Duet is a native **SwiftUI (iOS 17+)** personal finance app built for Gen-Z couples. It fuses the obsidian dark-mode craft and spending-pace intelligence of **Copilot Money**, the household wealth, cashflow, goals, and rollover budgeting depth of **Monarch Money**, and a **first-class expense-splitting engine** that leaves Splitwise behind — all working 100% locally with manual accounts, manual expense logging, CSV import/export, and a drop-in **Plaid-ready** provider architecture.

---

## Why Duet Hits Different

| Capability | Monarch Money | Copilot Money | Duet (Couples-First) |
|---|:---:|:---:|:---:|
| **Yours / Mine / Ours Lens** | Household view | Individual-first | **Instant animated `Ours \| Partner A \| Partner B` lens** pivoting every chart, budget, & net worth view |
| **Copilot Spending Pace Chart** | — | ✅ | **✅ Actual cumulative spend vs. ideal daily pace + last-month ghost curve** |
| **Rollover Category Budgets** | ✅ | — | **✅ Monthly budgets with rollover carryovers + daily pace needles** |
| **Swipe-to-Review Inbox** | Manual | ✅ | **✅ Tinder/Copilot-style swipe card deck with 1-tap `50/50`, `Fair`, `Solo`, `Treat ✨` actions** |
| **Expense Splitting** | Basic tags | Basic split | **8 native modes: 50/50, Income-Proportional ("Fair Split"), Custom %, Exact $, Itemized Receipt w/ Auto Tax & Tip Proration, Treat Mode ("My Treat ✨"), & 100% IOU** |
| **Budget-True Net Cost** | Double-counts reimbursements | Partial | **✅ Your budget only counts your true share — zero reimbursement distortion** |
| **Investments & Net Worth** | ✅ | ✅ | **✅ Multi-account Net Worth timeline, credit utilization, asset allocation donut & editable holdings** |
| **Recurring & Subscriptions** | ✅ | ✅ | **✅ Monthly/annualized subscription audit + 1-tap "Log Paid" auto-splitting** |
| **Couple Rituals** | — | — | **✅ Interactive 5-slide Monthly "Money Date" Wrapped report + Couple Vibe Score (0–100) + partner emoji reactions** |
| **Offline Manual & CSV** | Plaid-heavy | Plaid-heavy | **✅ 100% manual-first + Bank/Monarch/Mint CSV import/export + Offline Plaid Sandbox simulator** |

---

## Feature Highlights

### 1. Better Expense Splitting (Native to Budgets & Net Worth)
- **8 Split Modes**:
  1. **50/50 Even** (penny-accurate rounding — never loses a cent)
  2. **Fair Split (Income-Proportional)** — automatically splits rent & shared bills by each partner's monthly take-home income ratio (e.g., 58% / 42%)
  3. **Custom Percentage Slider** — tactile 0–100% slider
  4. **Exact Dollar Amounts**
  5. **Itemized Receipt Splitter** — add line items from Trader Joe's, Target, Costco, or dinner, tag each item as `50/50`, `Fair`, `Partner A`, or `Partner B`, and Duet **auto-prorates tax & tip proportionally**
  6. **My Treat ✨** — marks a date night or coffee as a gift ($0 debt created, celebrates generosity!)
  7. **100% For You (IOU)** — when you front something completely for your partner
  8. **Just Me (Solo)** — private spending kept out of the shared tab
- **Live Running Tab & One-Tap Settle-Up**: Always see who owes whom (or "All Square ✨"), record full or partial settlements via Venmo, Apple Cash, Zelle, Bank Transfer, or Cash, and copy a friendly settle-up message.

### 2. Copilot Money + Monarch Money Parity
- **Pulse (Dashboard)**: Animated `Ours / Partner A / Partner B` lens switcher, live settle-up card, unreviewed expense banner, Copilot-style Spending Pace chart, 6-month Net Worth pulse, Couple Vibe Score, upcoming bills, and shared goals.
- **Activity (Transactions & Rules)**: Searchable & filterable feed, manual Expense/Income/Transfer entry, swipe actions, partner emoji reactions (`❤️ 🔥 😂 👀 🙌`), Copilot-style Swipe-to-Review card deck, and Monarch-style Auto-Categorization & Auto-Split Rules.
- **Plan (Budgets, Cashflow, Recurring, Goals)**: Category progress bars with today-pace needles & rollover badges, 6-month Cashflow Income vs. Spending bar chart & Savings Rate %, recurring bill & subscription annualizer, and Shared Goals with per-partner contribution tracking & milestone badges.
- **Wealth (Accounts & Investments)**: Manual Checking, HYSA, Credit Cards (with credit utilization), Brokerage, Retirement, Crypto, Property, and Loans; balance history charts; manual balance updates; Investment Portfolio with Swift Charts `SectorMark` asset allocation donut and tap-to-edit holdings.
- **Money Date (Monthly Couple Wrapped)**: 5-slide interactive story reviewing your Vibe Score, Net Worth glow-up, savings rate, biggest splurge, no-spend days, insights, and a Money Date conversation prompt.

---

## Architecture

```text
finance/
├── Package.swift                       # Cross-platform Swift Package for DuetCore
├── Duet.xcodeproj/                     # Ready-to-open Xcode 16 project (iOS 17.0+)
├── project.yml                         # XcodeGen specification
├── Packages/DuetCore/
│   ├── Sources/DuetCore/
│   │   ├── Models/                     # CoupleProfile, Account, Category, Transaction, Settlement, Budget, RecurringItem, FinancialGoal, TransactionRule, MoneyDateReport
│   │   ├── Engine/                     # SplitEngine, FinanceAnalyticsEngine, BudgetEngine, InvestmentEngine, RulesEngine, RecurringEngine, MoneyDateEngine
│   │   ├── Services/                   # DuetStore (atomic JSON), CSVService, BankSyncProvider, DemoDataFactory
│   │   └── Utilities/                  # CurrencyFormatter, DateHelpers
│   └── Tests/DuetCoreTests/            # Comprehensive XCTest suite (runs on macOS & Linux)
└── DuetApp/
    ├── App/                            # DuetApp (@main), DuetAppModel (@Observable), Info.plist
    ├── Assets.xcassets/                # Custom AppIcon (1024x1024), AccentColor, LaunchBackground
    ├── DesignSystem/                   # DuetTheme (obsidian palette + haptics), DuetComponents
    └── Features/                       # Dashboard, Split, Transactions, Plan, Accounts, MoneyDate, Settings
```

---

## Getting Started

### Run the iOS App in Xcode
1. Clone this repository on macOS with **Xcode 16+** (iOS 17.0+ Simulator or physical iPhone).
2. Double-click **`Duet.xcodeproj`** (or run `open Duet.xcodeproj`).
3. Select an iPhone simulator (e.g., iPhone 16 Pro) and press **`Cmd + R`**.
4. Duet launches pre-loaded with a realistic Gen-Z demo couple (**Alex & Maya**) so you can explore every chart, itemized receipt, swipe review, and Money Date immediately. To enter your own finances from scratch, open **Settings (top-right slider icon) -> Start Fresh Blank Household**.

### Run Core Engine Unit Tests (macOS or Linux)
```bash
swift test
```

### Connecting Live Banks Later (Plaid Drop-In)
Duet uses a clean protocol boundary in [`BankSyncProvider.swift`](Packages/DuetCore/Sources/DuetCore/Services/BankSyncProvider.swift):
- Out of the box, `DemoPlaidSyncProvider` lets you test bank syncing offline alongside manual entry and CSV import.
- When you have Plaid API credentials, implement a `PlaidAPISyncProvider: BankSyncProvider` calling your backend's `/link/token/create`, `/item/public_token/exchange`, and `/transactions/sync` endpoints, and pass it into `DuetAppModel(bankSyncProvider:)`.
