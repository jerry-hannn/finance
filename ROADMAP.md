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

## Phase 2 — Automated Bank Sync & Free Two-Phone Sync (Cloudflare Workers + D1 + Plaid)
- [x] **Cloudflare Workers + D1 Backend Proxy (`backend/cloudflare-worker/`)**: Zero-cost ($0/mo, never pauses, free 7-day Time Travel backups, no credit card) backend holding encrypted Plaid secrets (`AES-256-GCM`), optimistic two-phone workspace sync (`/api/sync/workspace`), household invite-code pairing (`/api/households`, `/api/households/join`), Plaid endpoints (`/api/plaid/link-token`, `/api/plaid/exchange`, `/api/plaid/sync`, `/api/plaid/feed`), webhooks (`/api/plaid/webhook`), and a 6-hour automatic Cron Trigger sync.
- [x] **Plaid Link OAuth Integration (Free Apple ID Compatible)**: Built hosted `/plaid/link` & `/plaid/oauth-redirect` bridge pages opened via Apple's native `ASWebAuthenticationSession` (`DuetApp/Services/PlaidWebAuthSession.swift`, `duet://` callback in `Info.plist`) plus `CloudflareBackendClient` (`DuetCore`) & `BackendSyncManager` (`DuetApp/Services/BackendSyncManager.swift`) — supports Chase, Amex, Capital One, Bank of America, Bilt (Cardless), and Fidelity CMA OAuth with zero paid Apple Developer capabilities.
- [x] **Item Cap Strategy & Duplicate-Link Guard (9 / 10 Free Plaid Trial Slots)**:
  - D1 schema enforces `UNIQUE(household_id, partner_role, institution_id)` and blocks duplicate exchanges (`409 DUPLICATE_INSTITUTION_ITEM`) so neither partner can waste a Trial slot.
  - Built-in **Trial Slot Meter** (`X / 10 free Trial slots`) and **Reconnect (Update Mode)** button inside `BankSyncSheet` (0 extra Trial slots used on re-auth).
- [x] **Pending → Posted & Apple Pay Deduplication**: Added `externalId`, `pendingExternalId`, and `isPending` on `Transaction` plus `DuetStore.ingestPlaidFeed(_:)` to upgrade pending Plaid charges in place when posted while preserving `50/50` / `Solo` swipe decisions, remove canceled pending holds, and clean Fidelity CMA `SPAXX` sweeps + credit card autopays.
- [x] **Auto-Detect Partner Settlements**: Added `TransactionIngestionEngine.detectPotentialPartnerSettlement(...)` and one-tap **Record as Settlement** prompt cards in `BankSyncSheet` when Venmo/Zelle/Apple Cash/Fidelity P2P transfers match a partner's name or handle.
- [x] **Guided Two-Phone Setup Flow & App-Wide UI/UX Refactor**: Replaced basic onboarding with a multi-step Create/Join Setup Wizard (`OnboardingView.swift`, auto-launched on fresh installs and re-launchable from Settings) and eliminated every legacy SwiftUI `Form` and unlabeled field across Settings, Accounts, Investments, Budgets, Recurring, Goals, Rules, and Categories using shared `DuetLabeledField` / `DuetCurrencyField` matte-obsidian components.

## Phase 3 — Power Features & Polish
- [ ] **Camera Receipt OCR (`VisionKit` + `Vision`)**: Snap a photo of Trader Joe's / Costco / restaurant receipts to auto-extract line items, tax, and tip into `ItemizedReceiptSheet`.
- [ ] **SwiftData / SQLite Storage Migration**: Replace single-file JSON with indexed local database + versioned migrations and per-record conflict resolution for multi-year transaction histories.
- [x] **Solo Privacy Controls**: Locked device partner identity (removed casual profile switching in Settings) and added per-partner **Private Solo Expenses** toggle masking the other partner's Solo merchant names, categories, notes, tags, search results, Swipe-to-Sort cards, Account Activity rows, Money Date splurges, and CSV exports while keeping aggregate household totals accurate.
- [ ] **Push Notifications (APNs)**: Notify partner on new shared splits, monthly Money Date reminders, and recorded settlements.
- [ ] **Live Market Quotes for Investments**: Pull daily/delayed prices for Fidelity/Vanguard ETFs and crypto holdings so Net Worth stays fresh automatically.
- [ ] **iOS Widgets & Lock Screen**: WidgetKit widgets for live settle-up tab balance, monthly budget pace, and one-tap Quick Log.
- [ ] **TestFlight & App Store Prep**: Signing, TestFlight distribution for both phones, crash diagnostics, and automated XCUITest coverage.
