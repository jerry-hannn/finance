# Duet Sync — Cloudflare Workers + D1 Backend

Zero-cost ($0/month) backend powering **Two-Phone Sync** and **Plaid Bank Sync** for Duet on a free Apple ID (no CloudKit, no paid Apple Developer Program, no credit card, and no 7-day inactivity pausing).

## Features
- **Two-Phone Sync**: Optimistic-concurrency JSON workspace sync (`409 Conflict` auto-merge via `WorkspaceMerger`) paired with a one-time invite code (`DUET-XXXX-XXXX-XXXX`).
- **Plaid OAuth Bridge (No Paid Apple Capabilities)**: Serves `/plaid/link` and `/plaid/oauth-redirect` inside Apple's `ASWebAuthenticationSession` with `duet://plaid-callback`, enabling full OAuth for Chase, Amex, Capital One, Bank of America, Bilt (Cardless), and Fidelity CMA on a free Personal Team.
- **9/10 Plaid Trial Cap Protection**: Enforces `UNIQUE(household_id, partner_role, institution_id)` so neither partner can accidentally link the same bank twice and waste a Trial slot. Re-authentication uses Plaid Link **Update Mode** (0 extra slots).
- **Encrypted at Rest**: Plaid `access_token` values are encrypted with **AES-256-GCM** using your `TOKEN_ENCRYPTION_KEY` Worker secret before writing to D1.
- **Always Fresh**: Handles Plaid webhooks (`SYNC_UPDATES_AVAILABLE`, `ITEM_LOGIN_REQUIRED`) plus an automatic 6-hour Cron Trigger fallback.

---

## 5-Minute Deploy Guide ($0 Free Tier)

### 1. Install dependencies & log into Cloudflare
```bash
cd backend/cloudflare-worker
npm install
npx wrangler login
```

### 2. Create the free D1 database & apply schema
```bash
npx wrangler d1 create duet-db
```
Copy the printed `database_id` into `wrangler.toml` (`database_id = "..."`), then apply the schema:
```bash
npm run db:migrate:remote
```

### 3. Generate & store secrets
Generate a random 32-byte encryption key:
```bash
openssl rand -base64 32
```
Store your Worker secrets (they are encrypted by Cloudflare and never committed to git):
```bash
npx wrangler secret put TOKEN_ENCRYPTION_KEY   # paste the openssl key above
npx wrangler secret put PLAID_CLIENT_ID        # from dashboard.plaid.com
npx wrangler secret put PLAID_SECRET           # Sandbox secret first, then Production Trial secret
npx wrangler secret put DUET_SIGNUP_SECRET     # optional private passphrase to lock household creation
```

### 4. Register Plaid OAuth Redirect URI
Deploy once to get your Worker URL (`https://duet-sync.<your-subdomain>.workers.dev`):
```bash
npm run deploy
```
Then in the **Plaid Dashboard -> Team Settings -> API -> Allowed redirect URIs**, add:
```text
https://duet-sync.<your-subdomain>.workers.dev/plaid/oauth-redirect
```
*(When you switch from Plaid Sandbox to Plaid Trial Production, also request **Fidelity** OAuth access under Plaid Dashboard -> OAuth Institutions, change `PLAID_ENV = "production"` in `wrangler.toml`, update `PLAID_SECRET` with your Production secret, and run `npm run deploy` again.)*

### 5. Connect Duet on Both iPhones
1. **Phone 1 (Jerry):** Open Duet -> **Settings -> Two-Phone Sync** -> enter your Worker URL -> tap **Create Household** -> copy the invite code (`DUET-...`).
2. **Phone 2 (Alyssa):** Open Duet -> **Settings -> Two-Phone Sync** -> enter the same Worker URL -> paste the invite code -> tap **Join Household**.
3. Go to **Wealth -> Sync** on either phone to link Chase, Bilt, Amex, Capital One, Bank of America, and Fidelity CMAs!
