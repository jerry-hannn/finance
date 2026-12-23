# Duet — Roadmap to a Real Daily-Driver App

Living checklist tracking everything needed to take **Duet** from a polished single-device prototype to a real two-phone couples finance app tailored to our setup:
- **Jerry's Active Accounts (5 Plaid Items)**: Chase, Bilt (2.0 / Cardless), Capital One, Bank of America, Fidelity CMA *(Amex inactive)*
- **Alyssa's Active Accounts (4 Plaid Items)**: Chase, Amex, Capital One, Fidelity CMA *(Bilt inactive, no BoA)*
- **Total = 9 Plaid Items** — fits inside **Plaid's free Trial tier (10 live Production Items, unlimited API calls)** with **1 spare slot**.

---

## Phase 1 — Core Daily Usability (Zero External Paid Services)
- [x] **Apple Pay Wallet Auto-Capture (`AppIntents`)**: Added `LogApplePayExpenseIntent` & `DuetShortcutsProvider` (`DuetApp/Intents/LogApplePayExpenseIntent.swift`) plus an in-app 60-second Shortcuts guide & interactive tap simulator (`DuetApp/Features/Settings/ApplePaySetupView.swift`). Every Apple Pay tap lands straight in the **Swipe-to-Sort** queue with fuzzy Wallet card matching and category inference.
- [x] **Two-Phone Sync via CloudKit (`CKShare`)**: Implemented zero-server `CloudSyncManager` (`DuetApp/Services/CloudSyncManager.swift`), `CloudSyncView` (`DuetApp/Features/Settings/CloudSyncView.swift`), cold-launch & active `CKShare.Metadata` invite acceptance (`DuetApp/App/DuetApp.swift`, `CKSharingSupported` in `Info.plist`), and deterministic record-level `WorkspaceMerger` (`Packages/DuetCore/Sources/DuetCore/Services/WorkspaceMerger.swift`) with `updatedAt` timestamps and `deletedRecordIds` tombstones while keeping each phone's `activeUserRole` local.
- [x] **Face ID / Touch ID Lock & Privacy Blur**: Added `SecurityLockManager` (`DuetApp/Services/SecurityLockManager.swift`), `PrivacyLockOverlayView` app-switcher privacy shield (`DuetApp/App/DuetApp.swift`), and `NSFaceIDUsageDescription` (`Info.plist`), toggled in Settings.
- [x] **Smart Transfer & Fidelity CMA Cleaner**: Built `TransactionIngestionEngine` (`Packages/DuetCore/Sources/DuetCore/Engine/TransactionIngestionEngine.swift`) wired into Apple Pay, CSV, and Bank Sync ingestion:
  - Auto-classifies credit card autopays (`Fidelity CMA -> Chase / Amex / Bilt / Cardless / C1 / BoA`) as `.transfer` so bill payments never double-count as spending.
  - Auto-filters Fidelity CMA `SPAXX` / `FDRXX` / `FCASH` core money-market sweep/redemption pairs so only real paychecks, bills, and transfers appear in Activity.
  - Deduplicates matching charges within a ±3-day window (e.g., instant Apple Pay tap vs. posted statement row) while preserving existing `50/50` / `Solo` swipe decisions.
- [x] **Venmo & Apple Cash Settle-Up Deep Links**: Built `PaymentLinkBuilder` (`Packages/DuetCore/Sources/DuetCore/Services/PaymentLinkBuilder.swift`), editable partner Venmo handles in `SettingsView`, `LSApplicationQueriesSchemes` (`venmo`) in `Info.plist`, and one-tap **Venmo** (with web fallback) & **Apple Cash** (Messages) launchers in `SettleUpSheet`.

## Phase 2 — Automated Bank Sync (Plaid / Hybrid)
- [ ] **Lightweight Backend Proxy (Cloudflare Workers / Supabase Edge Functions / Fly.io)**: Securely hold `PLAID_CLIENT_ID` & `PLAID_SECRET`, serve `/link/token/create`, `/item/public_token/exchange`, `/transactions/sync`, and handle Plaid webhooks.
- [ ] **Plaid Link iOS SDK Integration**: Implement `PlaidAPISyncProvider: BankSyncProvider` in `DuetCore` supporting OAuth webviews for Chase, Amex, Capital One, Bank of America, Bilt (Cardless), and Fidelity CMA (request Fidelity OAuth access in Plaid Dashboard).
- [ ] **Item Cap Strategy (9 / 10 Free Plaid Trial Slots)**:
  - *Confirmed Free Path (Plaid Trial — 10 live Items)*: Connect all 9 active logins (Jerry: Chase, Bilt, C1, BoA, Fidelity = 5; Alyssa: Chase, Amex, C1, Fidelity = 4) with 1 spare slot left over.
  - *Duplicate-Link Guard*: Deleting a Plaid Trial Item does **not** return the slot, so the Phase 2 proxy must block re-linking an already connected `(partner, institution)` pair and always use Plaid Link **Update Mode** for re-authentication.
- [ ] **Pending → Posted & Apple Pay Deduplication**: Connect Plaid's `pending_transaction_id` & `transactions/sync` cursor flow to `TransactionIngestionEngine` so instant Apple Pay logs merge seamlessly with posted Plaid charges while preserving `50/50` / `Solo` swipes.
- [ ] **Auto-Detect Partner Settlements**: Detect Venmo/Zelle/Fidelity transfers between partners and prompt to record as a `Settlement` rather than income/expense.

## Phase 3 — Power Features & Polish
- [ ] **Camera Receipt OCR (`VisionKit` + `Vision`)**: Snap a photo of Trader Joe's / Costco / restaurant receipts to auto-extract line items, tax, and tip into `ItemizedReceiptSheet`.
- [ ] **SwiftData / SQLite Storage Migration**: Replace single-file JSON with indexed local database + versioned migrations and per-record conflict resolution for multi-year transaction histories.
- [ ] **Solo Privacy Controls**: Optional toggle to mask Solo transaction merchants/notes from the other partner while still including totals in household cashflow/net worth (if desired).
- [ ] **Push Notifications (APNs)**: Notify partner on new shared splits, monthly Money Date reminders, and recorded settlements.
- [ ] **Live Market Quotes for Investments**: Pull daily/delayed prices for Fidelity/Vanguard ETFs and crypto holdings so Net Worth stays fresh automatically.
- [ ] **iOS Widgets & Lock Screen**: WidgetKit widgets for live settle-up tab balance, monthly budget pace, and one-tap Quick Log.
- [ ] **TestFlight & App Store Prep**: Signing, TestFlight distribution for both phones, crash diagnostics, and automated XCUITest coverage.
