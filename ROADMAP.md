# Duet — Roadmap to a Real Daily-Driver App

Living checklist tracking everything needed to take **Duet** from a polished single-device prototype to a real two-phone couples finance app tailored to our setup:
- **Credit Cards (both partners)**: Chase, Amex, Bilt (2.0 / Cardless), Capital One, Bank of America (primary spend on Bilt, Chase, Amex)
- **Primary Checking / Savings (both partners)**: Fidelity Cash Management Accounts (CMAs)

---

## Phase 1 — Core Daily Usability (Zero External Paid Services)
- [ ] **Apple Pay Wallet Auto-Capture (`AppIntents`)**: Expose a `LogExpenseIntent` so each partner links an iOS Shortcuts *Wallet* automation ("When I tap Apple Pay → Log to Duet"). Every in-person Apple Pay tap on Bilt, Chase, Amex, C1, or BoA lands automatically in the **Swipe-to-Sort** queue with merchant, amount, and card.
- [ ] **Two-Phone Sync via CloudKit (`CKShare`)**: Migrate local JSON storage to a shared CloudKit private/shared database (or Supabase) with Sign in with Apple / household pairing so both iPhones stay synced in real time without running a custom server.
- [ ] **Face ID / Touch ID Lock & Privacy Blur**: Protect financial data with `LocalAuthentication` and mask app preview in the iOS app switcher.
- [ ] **Smart Transfer & Fidelity CMA Cleaner**:
  - Auto-classify credit card payments (`Fidelity CMA -> Chase / Amex / Bilt / C1 / BoA`) as `.transfer` so payments never double-count as spending.
  - Auto-filter Fidelity CMA `SPAXX` / `FDRXX` core money-market sweep/redemption pairs so only real paychecks, bills, and transfers appear in Activity.
- [ ] **Venmo & Apple Cash Settle-Up Deep Links**: Open Venmo (`venmo://paycharge`) pre-filled with exact amount, partner handle, and note directly from the Settle Up sheet.

## Phase 2 — Automated Bank Sync (Plaid / Hybrid)
- [ ] **Lightweight Backend Proxy (Cloudflare Workers / Supabase Edge Functions / Fly.io)**: Securely hold `PLAID_CLIENT_ID` & `PLAID_SECRET`, serve `/link/token/create`, `/item/public_token/exchange`, `/transactions/sync`, and handle Plaid webhooks.
- [ ] **Plaid Link iOS SDK Integration**: Implement `PlaidAPISyncProvider: BankSyncProvider` in `DuetCore` supporting OAuth webviews for Chase, Amex, Capital One, Bank of America, Bilt (Cardless), and Fidelity CMA.
- [ ] **Item Cap Strategy**:
  - *Free Path (Plaid Trial — 10 live Items)*: Connect the 8 core logins (both partners' Chase, Amex, Bilt, Fidelity) + 2 additional logins; use Apple Pay Shortcuts + CSV for secondary cards.
  - *Full Path (Plaid Pay-as-You-Go)*: Connect all 12+ institution logins across both partners with no Item cap.
- [ ] **Pending → Posted & Apple Pay Deduplication**: Match instant Apple Pay logs against posted Plaid charges (amount + card + date window) while preserving the partner's `50/50` / `Solo` swipe decision and custom splits.
- [ ] **Auto-Detect Partner Settlements**: Detect Venmo/Zelle/Fidelity transfers between partners and prompt to record as a `Settlement` rather than income/expense.

## Phase 3 — Power Features & Polish
- [ ] **Camera Receipt OCR (`VisionKit` + `Vision`)**: Snap a photo of Trader Joe's / Costco / restaurant receipts to auto-extract line items, tax, and tip into `ItemizedReceiptSheet`.
- [ ] **SwiftData / SQLite Storage Migration**: Replace single-file JSON with indexed local database + versioned migrations and per-record conflict resolution for multi-year transaction histories.
- [ ] **Solo Privacy Controls**: Optional toggle to mask Solo transaction merchants/notes from the other partner while still including totals in household cashflow/net worth (if desired).
- [ ] **Push Notifications (APNs)**: Notify partner on new shared splits, monthly Money Date reminders, and recorded settlements.
- [ ] **Live Market Quotes for Investments**: Pull daily/delayed prices for Fidelity/Vanguard ETFs and crypto holdings so Net Worth stays fresh automatically.
- [ ] **iOS Widgets & Lock Screen**: WidgetKit widgets for live settle-up tab balance, monthly budget pace, and one-tap Quick Log.
- [ ] **TestFlight & App Store Prep**: Signing, TestFlight distribution for both phones, crash diagnostics, and automated XCUITest coverage.
