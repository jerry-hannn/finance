import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import test from "node:test";
import { decryptSecret, encryptSecret } from "../src/crypto.ts";
import { createWorkerHandler } from "../src/index.ts";
import { PlaidClientError, type PlaidAccountAPI, type PlaidClient, type PlaidTransactionAPI } from "../src/plaid.ts";
import type { Env } from "../src/types.ts";

/** Minimal D1-compatible adapter backed by real SQLite executing migrations/0001_init.sql. */
function createSqliteD1(): { db: D1Database; raw: DatabaseSync } {
  const raw = new DatabaseSync(":memory:");
  const migration1 = readFileSync(new URL("../migrations/0001_init.sql", import.meta.url), "utf-8");
  const migration2 = readFileSync(new URL("../migrations/0002_investments.sql", import.meta.url), "utf-8");
  raw.exec(migration1);
  raw.exec(migration2);

  function makeStatement(sql: string, params: unknown[] = []): D1PreparedStatement {
    return {
      bind(...values: unknown[]) {
        return makeStatement(sql, values.map((v) => (v === undefined ? null : v)));
      },
      async first<T = unknown>() {
        const stmt = raw.prepare(sql);
        const row = stmt.get(...(params as any[]));
        return (row ?? null) as T;
      },
      async all<T = unknown>() {
        const stmt = raw.prepare(sql);
        const results = stmt.all(...(params as any[])) as T[];
        return { results, success: true, meta: {} as any };
      },
      async run() {
        const stmt = raw.prepare(sql);
        const info = stmt.run(...(params as any[]));
        return {
          success: true,
          results: [],
          meta: { changes: Number(info.changes ?? 0) } as any,
        };
      },
      async raw() {
        throw new Error("raw() not implemented in test shim");
      },
    } as unknown as D1PreparedStatement;
  }

  const db = {
    prepare(sql: string) {
      return makeStatement(sql);
    },
    async batch(statements: D1PreparedStatement[]) {
      const results = [];
      for (const s of statements) {
        results.push(await s.run());
      }
      return results;
    },
  } as unknown as D1Database;

  return { db, raw };
}

function makeCtx(): { ctx: ExecutionContext; flush: () => Promise<void> } {
  const pending: Promise<unknown>[] = [];
  const ctx = {
    waitUntil(promise: Promise<unknown>) {
      pending.push(promise);
    },
    passThroughOnException() {},
  } as unknown as ExecutionContext;
  return {
    ctx,
    async flush() {
      await Promise.all(pending);
    },
  };
}

test("AES-256-GCM secret encryption round-trips cleanly with random IVs", async () => {
  const key = "super-secret-32-byte-test-encryption-key!!";
  const a = await encryptSecret("access-production-abc123", key);
  const b = await encryptSecret("access-production-abc123", key);
  assert.ok(a.startsWith("v1:"));
  assert.notEqual(a, b, "Fresh IV should produce distinct ciphertexts");
  assert.equal(await decryptSecret(a, key), "access-production-abc123");
  assert.equal(await decryptSecret(b, key), "access-production-abc123");
});

test("End-to-end household pairing, optimistic workspace sync, Plaid Trial guard, OAuth bridge & webhooks", async () => {
  const { db, raw } = createSqliteD1();
  const env: Env = {
    DB: db,
    PLAID_ENV: "production",
    PLAID_CLIENT_ID: "client_test",
    PLAID_SECRET: "secret_test",
    TOKEN_ENCRYPTION_KEY: "unit-test-encryption-key-material-32bytes!",
    DUET_SIGNUP_SECRET: "jerry-alyssa-secret",
    PLAID_TRIAL_MAX_ITEMS: "10",
  };

  let syncCallCount = 0;
  let lastLinkTokenAccessToken: string | undefined;
  let removedItemCalls = 0;

  const mockAccounts: PlaidAccountAPI[] = [
    {
      account_id: "plaid_acct_chase_sapphire",
      name: "Chase Sapphire Preferred",
      official_name: "CHASE SAPPHIRE PREFERRED",
      mask: "4821",
      type: "credit",
      subtype: "credit card",
      balances: { current: 842.5, available: 14157.5, limit: 15000, iso_currency_code: "USD" },
    },
  ];

  const firstBatchTx: PlaidTransactionAPI[] = [
    {
      transaction_id: "tx_pending_1",
      account_id: "plaid_acct_chase_sapphire",
      pending_transaction_id: null,
      date: "2026-12-21",
      name: "TRADER JOES #104",
      merchant_name: "Trader Joe's",
      amount: 64.25,
      pending: true,
      personal_finance_category: { primary: "FOOD_AND_DRINK", detailed: "FOOD_AND_DRINK_GROCERIES" },
    },
  ];

  const secondBatchTx: PlaidTransactionAPI[] = [
    {
      transaction_id: "tx_posted_1",
      account_id: "plaid_acct_chase_sapphire",
      pending_transaction_id: "tx_pending_1",
      date: "2026-12-22",
      name: "TRADER JOES #104",
      merchant_name: "Trader Joe's",
      amount: 64.25,
      pending: false,
      personal_finance_category: { primary: "FOOD_AND_DRINK", detailed: "FOOD_AND_DRINK_GROCERIES" },
    },
  ];

  const mockPlaid: PlaidClient = {
    async createLinkToken(params) {
      lastLinkTokenAccessToken = params.accessToken;
      return {
        link_token: params.accessToken ? "link-update-token-999" : "link-new-token-123",
        expiration: "2026-12-24T00:00:00Z",
      };
    },
    async exchangePublicToken(publicToken) {
      return {
        access_token: `access-prod-${publicToken}`,
        item_id: `item_${publicToken}`,
      };
    },
    async getAccounts() {
      return {
        accounts: mockAccounts,
        item: { item_id: "item_pub_chase_1", institution_id: "ins_56" },
      };
    },
    async syncTransactions(_accessToken, cursor) {
      syncCallCount += 1;
      if (!cursor) {
        return { added: firstBatchTx, modified: [], removedIds: [], nextCursor: "cursor_v1" };
      }
      return {
        added: secondBatchTx,
        modified: [],
        removedIds: ["tx_pending_1"],
        nextCursor: "cursor_v2",
      };
    },
    async removeItem() {
      removedItemCalls += 1;
    },
  };

  const worker = createWorkerHandler(() => mockPlaid);
  const { ctx, flush } = makeCtx();

  // 1. Health check
  const healthRes = await worker.fetch(new Request("https://duet-sync.workers.dev/health"), env, ctx);
  assert.equal(healthRes.status, 200);
  const health = (await healthRes.json()) as any;
  assert.equal(health.ok, true);
  assert.equal(health.maxTrialSlots, 10);

  // 2. Reject wrong signup secret, then create household
  const badSignup = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/households", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signupSecret: "wrong" }),
    }),
    env,
    ctx
  );
  assert.equal(badSignup.status, 403);

  const createRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/households", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signupSecret: "jerry-alyssa-secret" }),
    }),
    env,
    ctx
  );
  assert.equal(createRes.status, 201);
  const created = (await createRes.json()) as any;
  assert.ok(created.inviteCode.startsWith("DUET-"));
  assert.ok(created.syncToken.length > 20);

  // 3. Partner 2 joins with invite code and receives same sync token
  const joinRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/households/join", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ inviteCode: created.inviteCode.toLowerCase() }),
    }),
    env,
    ctx
  );
  assert.equal(joinRes.status, 200);
  const joined = (await joinRes.json()) as any;
  assert.equal(joined.householdId, created.householdId);
  assert.equal(joined.syncToken, created.syncToken);

  const authHeaders = {
    Authorization: `Bearer ${created.syncToken}`,
    "Content-Type": "application/json",
  };

  // 4. Optimistic two-phone workspace sync & 409 conflict
  const push1 = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/sync/workspace", {
      method: "PUT",
      headers: authHeaders,
      body: JSON.stringify({ baseVersion: 0, workspace: { schemaVersion: 2, note: "from-jerry" } }),
    }),
    env,
    ctx
  );
  assert.equal(push1.status, 200);
  assert.equal(((await push1.json()) as any).version, 1);

  const stalePush = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/sync/workspace", {
      method: "PUT",
      headers: authHeaders,
      body: JSON.stringify({ baseVersion: 0, workspace: { schemaVersion: 2, note: "stale-alyssa" } }),
    }),
    env,
    ctx
  );
  assert.equal(stalePush.status, 409);
  const conflictBody = (await stalePush.json()) as any;
  assert.equal(conflictBody.code, "VERSION_CONFLICT");
  assert.equal(conflictBody.workspace.note, "from-jerry");

  // 5. Link Token + Hosted OAuth Web Bridge (/plaid/link & /plaid/oauth-redirect)
  const linkTokenRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/link-token", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({ partnerRole: "partnerA" }),
    }),
    env,
    ctx
  );
  assert.equal(linkTokenRes.status, 200);
  const linkPayload = (await linkTokenRes.json()) as any;
  assert.equal(linkPayload.mode, "new");
  assert.ok(linkPayload.launchUrl.includes("/plaid/link?session="));

  const linkHtmlRes = await worker.fetch(new Request(linkPayload.launchUrl), env, ctx);
  assert.equal(linkHtmlRes.status, 200);
  const cookieHeader = linkHtmlRes.headers.get("Set-Cookie") ?? "";
  assert.ok(cookieHeader.includes("duet_plaid_session="));
  const linkHtml = await linkHtmlRes.text();
  assert.ok(linkHtml.includes("link-new-token-123"));
  assert.ok(linkHtml.includes("duet://plaid-callback"));

  // OAuth redirect resumes via cookie without needing session query param
  const sessionCookie = cookieHeader.split(";")[0];
  const oauthRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/plaid/oauth-redirect?oauth_state_id=xyz", {
      headers: { Cookie: sessionCookie },
    }),
    env,
    ctx
  );
  assert.equal(oauthRes.status, 200);
  const oauthHtml = await oauthRes.text();
  assert.ok(oauthHtml.includes("link-new-token-123"));
  assert.ok(oauthHtml.includes('"isOAuthResume":true'));

  // 6. Exchange Public Token -> AES-256-GCM at rest + initial accounts/transactions
  const exchRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/exchange", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({
        publicToken: "pub_chase_1",
        partnerRole: "partnerA",
        institutionId: "ins_56",
        institutionName: "Chase",
      }),
    }),
    env,
    ctx
  );
  assert.equal(exchRes.status, 201);
  const exchBody = (await exchRes.json()) as any;
  assert.equal(exchBody.usedTrialSlots, 1);
  assert.equal(exchBody.accounts.length, 1);
  assert.equal(exchBody.transactions.length, 1);
  assert.equal(exchBody.transactions[0].pending, true);

  // Verify access token is encrypted in SQLite and NOT plaintext
  const storedItem = raw
    .prepare("SELECT access_token_enc FROM plaid_items WHERE item_id = ?")
    .get("item_pub_chase_1") as { access_token_enc: string };
  assert.ok(storedItem.access_token_enc.startsWith("v1:"));
  assert.ok(!storedItem.access_token_enc.includes("access-prod-pub_chase_1"));

  // 7. Duplicate-Institution Guard blocks linking Jerry's Chase again
  const dupRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/exchange", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({
        publicToken: "pub_chase_dup",
        partnerRole: "partnerA",
        institutionId: "ins_56",
        institutionName: "Chase",
      }),
    }),
    env,
    ctx
  );
  assert.equal(dupRes.status, 409);
  const dupBody = (await dupRes.json()) as any;
  assert.equal(dupBody.code, "DUPLICATE_INSTITUTION_ITEM");
  assert.equal(dupBody.existingItemId, "item_pub_chase_1");

  // 8. Update Mode uses decrypted existing access_token (0 new Trial slots!)
  const updateTokenRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/link-token", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({ partnerRole: "partnerA", itemId: "item_pub_chase_1" }),
    }),
    env,
    ctx
  );
  assert.equal(updateTokenRes.status, 200);
  assert.equal(lastLinkTokenAccessToken, "access-prod-pub_chase_1");

  // 9. Webhook SYNC_UPDATES_AVAILABLE triggers incremental pending -> posted sync via ctx.waitUntil
  const webhookRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/webhook", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        webhook_type: "TRANSACTIONS",
        webhook_code: "SYNC_UPDATES_AVAILABLE",
        item_id: "item_pub_chase_1",
      }),
    }),
    env,
    ctx
  );
  assert.equal(webhookRes.status, 200);
  await flush();
  assert.equal(syncCallCount, 2);

  const feedRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/feed", { headers: authHeaders }),
    env,
    ctx
  );
  const feed = (await feedRes.json()) as any;
  assert.equal(feed.transactions.length, 1);
  assert.equal(feed.transactions[0].transactionId, "tx_posted_1");
  assert.equal(feed.transactions[0].pendingTransactionId, "tx_pending_1");
  assert.equal(feed.transactions[0].pending, false);
  assert.ok(feed.removedTransactionIds.includes("tx_pending_1"));
  assert.equal(removedItemCalls, 0);
});

test("Fidelity sync caches Roth IRA/401k holdings, surfaces CMA cash activity without SPAXX noise, and adds investments consent in Update Mode", async () => {
  const { db } = createSqliteD1();
  const env: Env = {
    DB: db,
    PLAID_ENV: "production",
    PLAID_CLIENT_ID: "client_test",
    PLAID_SECRET: "secret_test",
    TOKEN_ENCRYPTION_KEY: "unit-test-encryption-key-material-32bytes!",
    PLAID_TRIAL_MAX_ITEMS: "10",
  };

  let lastAdditionalProducts: string[] | undefined;
  let invTxCalls = 0;

  const fidelityAccounts: PlaidAccountAPI[] = [
    {
      account_id: "fid_cma",
      name: "Cash Management Account",
      official_name: "Fidelity Cash Management Account",
      mask: "1010",
      type: "investment",
      subtype: "cash management",
      balances: { current: 9400, available: 9400, limit: null, iso_currency_code: "USD" },
    },
    {
      account_id: "fid_roth",
      name: "Roth IRA",
      official_name: "Fidelity Roth IRA",
      mask: "2020",
      type: "investment",
      subtype: "roth",
      balances: { current: 25000, available: null, limit: null, iso_currency_code: "USD" },
    },
    {
      account_id: "fid_401k",
      name: "Workplace 401k",
      official_name: "Company 401(k) Plan",
      mask: "3030",
      type: "investment",
      subtype: "401k",
      balances: { current: 42000, available: null, limit: null, iso_currency_code: "USD" },
    },
  ];

  const mockPlaid: PlaidClient = {
    async createLinkToken(params) {
      lastAdditionalProducts = params.additionalConsentedProducts;
      return { link_token: "link-fid-token", expiration: "2026-12-25T00:00:00Z" };
    },
    async exchangePublicToken(publicToken) {
      return { access_token: `access-prod-${publicToken}`, item_id: "item_fidelity_1" };
    },
    async getAccounts() {
      return { accounts: fidelityAccounts, item: { item_id: "item_fidelity_1", institution_id: "ins_12" } };
    },
    async syncTransactions() {
      // Fidelity investment accounts return 0 transactions on /transactions/sync
      return { added: [], modified: [], removedIds: [], nextCursor: "cur_fid_0" };
    },
    async getInvestmentsHoldings() {
      return {
        accounts: fidelityAccounts,
        securities: [
          {
            security_id: "sec_fxaix",
            name: "Fidelity 500 Index Fund",
            ticker_symbol: "FXAIX",
            type: "mutual fund",
            subtype: "mutual fund",
            close_price: 200,
          },
          {
            security_id: "sec_spaxx",
            name: "Fidelity Government Money Market",
            ticker_symbol: "SPAXX",
            type: "mutual fund",
            subtype: "money market fund",
            close_price: 1,
            is_cash_equivalent: true,
          },
        ],
        holdings: [
          {
            account_id: "fid_roth",
            security_id: "sec_fxaix",
            institution_price: 200,
            institution_value: 25000,
            cost_basis: 20000,
            quantity: 125,
          },
          {
            account_id: "fid_cma",
            security_id: "sec_spaxx",
            institution_price: 1,
            institution_value: 9400,
            cost_basis: 9400,
            quantity: 9400,
          },
        ],
      };
    },
    async getInvestmentsTransactions() {
      invTxCalls += 1;
      return {
        accounts: fidelityAccounts,
        securities: [],
        investmentTransactions: [
          // Real CMA paycheck deposit -> KEEP (negative inflow)
          {
            investment_transaction_id: "cma_dep_1",
            account_id: "fid_cma",
            security_id: null,
            date: "2026-12-20",
            name: "DIRECT DEPOSIT EMPLOYER",
            quantity: 0,
            amount: 3400,
            price: 0,
            fees: 0,
            type: "cash",
            subtype: "deposit",
          },
          // Real CMA Chase credit card autopay -> KEEP (positive outflow)
          {
            investment_transaction_id: "cma_bill_1",
            account_id: "fid_cma",
            security_id: null,
            date: "2026-12-21",
            name: "CHASE CREDIT CRD EPAY",
            quantity: 0,
            amount: 1250,
            price: 0,
            fees: 0,
            type: "cash",
            subtype: "withdrawal",
          },
          // Core SPAXX auto-sweep buy -> MUST FILTER OUT
          {
            investment_transaction_id: "cma_spaxx_sweep",
            account_id: "fid_cma",
            security_id: "sec_spaxx",
            date: "2026-12-20",
            name: "YOU BOUGHT FIDELITY GOVERNMENT MONEY MARKET (SPAXX)",
            quantity: 3400,
            amount: 3400,
            price: 1,
            fees: 0,
            type: "buy",
            subtype: "buy",
          },
          // 401k internal contribution/dividend -> MUST FILTER OUT from spending feed
          {
            investment_transaction_id: "k401_contrib",
            account_id: "fid_401k",
            security_id: "sec_fxaix",
            date: "2026-12-20",
            name: "401K PAYROLL CONTRIBUTION",
            quantity: 5,
            amount: -1000,
            price: 200,
            fees: 0,
            type: "cash",
            subtype: "contribution",
          },
        ],
      };
    },
    async removeItem() {},
  };

  const worker = createWorkerHandler(() => mockPlaid);
  const { ctx, flush } = makeCtx();

  const createRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/households", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({}),
    }),
    env,
    ctx
  );
  const { syncToken } = (await createRes.json()) as any;
  const authHeaders = {
    Authorization: `Bearer ${syncToken}`,
    "Content-Type": "application/json",
  };

  // Exchange Fidelity token
  const exRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/exchange", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({
        publicToken: "pub_fid_1",
        partnerRole: "partnerA",
        institutionId: "ins_12",
        institutionName: "Fidelity",
      }),
    }),
    env,
    ctx
  );
  assert.equal(exRes.status, 201);
  const exBody = (await exRes.json()) as any;

  // Verify 3 accounts, 2 holdings, and ONLY the 2 real CMA cash transactions (SPAXX sweep & 401k filtered out!)
  assert.equal(exBody.accounts.length, 3);
  assert.equal(exBody.holdings.length, 2);
  assert.equal(exBody.transactions.length, 2);

  const dep = exBody.transactions.find((t: any) => t.transactionId === "inv_cma_dep_1");
  const bill = exBody.transactions.find((t: any) => t.transactionId === "inv_cma_bill_1");
  assert.ok(dep, "CMA deposit should be surfaced");
  assert.equal(dep.amount, -3400, "Deposit must be negative inflow");
  assert.equal(dep.categoryPrimary, "INCOME");
  assert.ok(bill, "CMA withdrawal should be surfaced");
  assert.equal(bill.amount, 1250, "Withdrawal must be positive outflow");

  // Update Mode on Fidelity Item must pass additionalConsentedProducts: ["investments"] (0 new slots!)
  const updateRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/link-token", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({ partnerRole: "partnerA", itemId: "item_fidelity_1" }),
    }),
    env,
    ctx
  );
  assert.equal(updateRes.status, 200);
  assert.deepEqual(lastAdditionalProducts, ["investments"]);

  // INVESTMENTS_TRANSACTIONS: HISTORICAL_UPDATE webhook triggers background re-sync
  const whRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/webhook", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        webhook_type: "INVESTMENTS_TRANSACTIONS",
        webhook_code: "HISTORICAL_UPDATE",
        item_id: "item_fidelity_1",
      }),
    }),
    env,
    ctx
  );
  assert.equal(whRes.status, 200);
  await flush();
  assert.equal(invTxCalls, 2);
});

test("Fidelity depository CMA diagnostics, /transactions/refresh nudge, /transactions/get fallback, cursor replay & Update Mode consent", async () => {
  const { db, raw } = createSqliteD1();
  const env: Env = {
    DB: db,
    PLAID_ENV: "production",
    PLAID_CLIENT_ID: "client_test",
    PLAID_SECRET: "secret_test",
    TOKEN_ENCRYPTION_KEY: "unit-test-encryption-key-material-32bytes!",
    PLAID_TRIAL_MAX_ITEMS: "10",
  };

  const cmaAccounts: PlaidAccountAPI[] = [
    {
      account_id: "fid_roth",
      name: "ROTH IRA",
      official_name: "ROTH IRA",
      mask: "1111",
      type: "investment",
      subtype: "roth",
      balances: { current: 25000, available: null, limit: null, iso_currency_code: "USD" },
    },
    {
      account_id: "fid_cma_dep",
      name: "Cash Management (Individual - TOD)",
      official_name: "Cash Management (Individual - TOD)",
      mask: "2222",
      type: "depository",
      subtype: "cash management",
      balances: { current: 8400, available: 8400, limit: null, iso_currency_code: "USD" },
    },
  ];

  let phase: "not_ready" | "fallback_get" | "stale_cursor_replay" = "not_ready";
  let refreshCalls = 0;
  const syncCursorsSeen: Array<string | null | undefined> = [];
  let lastUpdateAdditionalProducts: string[] | undefined;

  const mockPlaid: PlaidClient = {
    async createLinkToken(params) {
      lastUpdateAdditionalProducts = params.additionalConsentedProducts;
      return { link_token: "link-cma-test", expiration: "2026-12-30T00:00:00Z" };
    },
    async exchangePublicToken() {
      return { access_token: "access-fid-cma", item_id: "item_fid_cma" };
    },
    async getItem() {
      return {
        item: {
          item_id: "item_fid_cma",
          institution_id: "ins_12",
          products: ["investments"],
          billed_products: ["investments"],
          consented_products: ["investments"],
          available_products: ["transactions", "balance"],
        },
      };
    },
    async getAccounts() {
      return { accounts: cmaAccounts, item: { item_id: "item_fid_cma", institution_id: "ins_12" } };
    },
    async syncTransactions(_accessToken, cursor) {
      syncCursorsSeen.push(cursor);
      if (phase === "not_ready") {
        return {
          added: [],
          modified: [],
          removedIds: [],
          nextCursor: "",
          transactionsUpdateStatus: "NOT_READY",
        };
      }
      if (phase === "fallback_get") {
        return {
          added: [],
          modified: [],
          removedIds: [],
          nextCursor: "cur_empty_1",
          transactionsUpdateStatus: "HISTORICAL_UPDATE_COMPLETE",
        };
      }
      // phase === "stale_cursor_replay": non-empty cursor returns 0, replay with null returns tx
      if (cursor) {
        return {
          added: [],
          modified: [],
          removedIds: [],
          nextCursor: cursor,
          transactionsUpdateStatus: "HISTORICAL_UPDATE_COMPLETE",
        };
      }
      return {
        added: [
          {
            transaction_id: "cma_replay_tx_1",
            account_id: "fid_cma_dep",
            pending_transaction_id: null,
            date: "2026-12-22",
            name: "DIRECT DEPOSIT PAYROLL",
            merchant_name: null,
            amount: -3200,
            pending: false,
            personal_finance_category: { primary: "INCOME", detailed: "INCOME_WAGES" },
          },
        ],
        modified: [],
        removedIds: [],
        nextCursor: "cur_replayed_2",
        transactionsUpdateStatus: "HISTORICAL_UPDATE_COMPLETE",
      };
    },
    async getTransactions() {
      if (phase === "not_ready") {
        throw new PlaidClientError("Product not ready", 400, "PRODUCT_NOT_READY", "ITEM_ERROR");
      }
      if (phase === "fallback_get") {
        return {
          accounts: cmaAccounts,
          totalTransactions: 1,
          transactions: [
            {
              transaction_id: "cma_get_tx_1",
              account_id: "fid_cma_dep",
              pending_transaction_id: null,
              date: "2026-12-21",
              name: "CHASE CREDIT CRD EPAY",
              merchant_name: "Chase",
              amount: 950.25,
              pending: false,
              personal_finance_category: { primary: "LOAN_PAYMENTS", detailed: "LOAN_PAYMENTS_CREDIT_CARD_PAYMENT" },
            },
          ],
        };
      }
      return { accounts: cmaAccounts, totalTransactions: 0, transactions: [] };
    },
    async refreshTransactions() {
      refreshCalls += 1;
    },
    async getInvestmentsHoldings() {
      return { accounts: cmaAccounts, holdings: [], securities: [] };
    },
    async getInvestmentsTransactions() {
      return { accounts: cmaAccounts, investmentTransactions: [], securities: [] };
    },
    async removeItem() {},
  };

  const worker = createWorkerHandler(() => mockPlaid);
  const { ctx } = makeCtx();

  const createRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/households", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({}),
    }),
    env,
    ctx
  );
  const { syncToken } = (await createRes.json()) as any;
  const authHeaders = {
    Authorization: `Bearer ${syncToken}`,
    "Content-Type": "application/json",
  };

  // 1. Exchange during NOT_READY -> surfaces loading diagnostic, keeps cursor NULL, does NOT call refresh on exchange
  const exRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/exchange", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({
        publicToken: "pub_fid_cma",
        partnerRole: "partnerA",
        institutionId: "ins_12",
        institutionName: "Fidelity",
      }),
    }),
    env,
    ctx
  );
  assert.equal(exRes.status, 201);
  assert.equal(refreshCalls, 0);
  const rowAfterExchange = raw
    .prepare("SELECT cursor, status, error_message FROM plaid_items WHERE item_id = 'item_fid_cma'")
    .get() as any;
  assert.equal(rowAfterExchange.cursor, null, "NOT_READY must not store an empty cursor");
  assert.equal(rowAfterExchange.status, "active");
  assert.match(rowAfterExchange.error_message, /NOT_READY/);

  // 2. Manual sync while still NOT_READY -> triggers /transactions/refresh nudge
  const sync1Res = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/sync", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({ itemId: "item_fid_cma" }),
    }),
    env,
    ctx
  );
  assert.equal(sync1Res.status, 200);
  const sync1Body = (await sync1Res.json()) as any;
  assert.equal(refreshCalls, 1, "Manual sync with 0 depository tx should nudge /transactions/refresh");
  assert.equal(sync1Body.syncedItems[0].txRefreshStatus, "requested");

  // 3. Update Mode inspects /item/get and asks for missing "transactions" consent (not already-consented "investments")
  const updRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/link-token", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({ partnerRole: "partnerA", itemId: "item_fid_cma" }),
    }),
    env,
    ctx
  );
  assert.equal(updRes.status, 200);
  assert.deepEqual(lastUpdateAdditionalProducts, ["transactions"]);

  // 4. Fallback /transactions/get populates CMA transaction and clears error_message
  phase = "fallback_get";
  const sync2Res = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/sync", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({ itemId: "item_fid_cma" }),
    }),
    env,
    ctx
  );
  assert.equal(sync2Res.status, 200);
  const sync2Body = (await sync2Res.json()) as any;
  assert.equal(sync2Body.transactions.length, 1);
  assert.equal(sync2Body.transactions[0].transactionId, "cma_get_tx_1");
  assert.equal(sync2Body.items[0].errorMessage, null, "error_message must clear once tx are present");

  // 5. Stale cursor self-heal: clear transactions table while keeping non-empty cursor -> replays from null cursor
  raw.exec("DELETE FROM plaid_transactions WHERE item_id = 'item_fid_cma'");
  phase = "stale_cursor_replay";
  syncCursorsSeen.length = 0;
  const sync3Res = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/sync", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({ itemId: "item_fid_cma" }),
    }),
    env,
    ctx
  );
  assert.equal(sync3Res.status, 200);
  const sync3Body = (await sync3Res.json()) as any;
  assert.deepEqual(syncCursorsSeen, ["cur_empty_1", null], "Should replay /transactions/sync from null cursor");
  assert.equal(sync3Body.transactions.length, 1);
  assert.equal(sync3Body.transactions[0].transactionId, "cma_replay_tx_1");
});

test("Safari App-to-App OAuth redirect recovery without cookies and single-use POST /plaid/complete", async () => {
  const { db } = createSqliteD1();
  const env: Env = {
    DB: db,
    PLAID_ENV: "production",
    PLAID_CLIENT_ID: "client_test",
    PLAID_SECRET: "secret_test",
    TOKEN_ENCRYPTION_KEY: "unit-test-encryption-key-material-32bytes!",
    PLAID_TRIAL_MAX_ITEMS: "10",
  };

  let exchangeCalls = 0;
  let syncCalls = 0;

  const mockPlaid: PlaidClient = {
    async createLinkToken() {
      return { link_token: "link-production-chase-safari-1", expiration: "2099-01-01T00:00:00Z" };
    },
    async exchangePublicToken(publicToken) {
      exchangeCalls += 1;
      assert.equal(publicToken, "public-production-chase-abc");
      return { access_token: "access-production-chase-1", item_id: "item_chase_1" };
    },
    async getAccounts() {
      return {
        accounts: [
          {
            account_id: "acct_chase_csr",
            name: "Sapphire Reserve",
            official_name: "CHASE SAPPHIRE RESERVE",
            mask: "9012",
            type: "credit",
            subtype: "credit card",
            balances: { current: 512.4, available: 19487.6, limit: 20000, iso_currency_code: "USD" },
          },
        ],
        item: { item_id: "item_chase_1", institution_id: "ins_56" },
      };
    },
    async syncTransactions() {
      syncCalls += 1;
      return {
        added: [
          {
            transaction_id: "chase_tx_1",
            account_id: "acct_chase_csr",
            pending_transaction_id: null,
            date: "2026-12-23",
            name: "SWEETGREEN",
            merchant_name: "Sweetgreen",
            amount: 18.45,
            pending: false,
            personal_finance_category: { primary: "FOOD_AND_DRINK", detailed: "FOOD_AND_DRINK_RESTAURANT" },
          },
        ],
        modified: [],
        removedIds: [],
        nextCursor: "cursor_chase_1",
        transactionsUpdateStatus: "HISTORICAL_UPDATE_COMPLETE",
      };
    },
    async removeItem() {},
  };

  const worker = createWorkerHandler(() => mockPlaid);
  const { ctx } = makeCtx();

  const createRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/households", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({}),
    }),
    env,
    ctx
  );
  const { syncToken } = (await createRes.json()) as any;
  const authHeaders = { Authorization: `Bearer ${syncToken}`, "Content-Type": "application/json" };

  // 1. Create Link token + launchUrl
  const ltRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/link-token", {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({ partnerRole: "partnerA" }),
    }),
    env,
    ctx
  );
  assert.equal(ltRes.status, 200);
  const { sessionId, launchUrl } = (await ltRes.json()) as any;
  assert.ok(sessionId);

  // 2. Initial Safari load (/plaid/link) sets Path=/ cookie and embeds sessionId + /plaid/complete
  const linkPageRes = await worker.fetch(new Request(launchUrl), env, ctx);
  assert.equal(linkPageRes.status, 200);
  assert.ok((linkPageRes.headers.get("Set-Cookie") ?? "").includes("Path=/;"));
  const linkHtml = await linkPageRes.text();
  assert.ok(linkHtml.includes(sessionId));
  assert.ok(linkHtml.includes("/plaid/complete"));

  // 3. Chase App-to-App returns to /plaid/oauth-redirect?oauth_state_id=... in a cookieless Safari tab -> still resumes!
  const oauthRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/plaid/oauth-redirect?oauth_state_id=chase_state_xyz"),
    env,
    ctx
  );
  assert.equal(oauthRes.status, 200);
  const oauthHtml = await oauthRes.text();
  assert.ok(oauthHtml.includes("link-production-chase-safari-1"));
  assert.ok(oauthHtml.includes("receivedRedirectUri"));

  // 4. Session bootstrap endpoint works before session is consumed
  const bootRes = await worker.fetch(
    new Request(`https://duet-sync.workers.dev/plaid/session-bootstrap?session=${encodeURIComponent(sessionId)}`),
    env,
    ctx
  );
  assert.equal(bootRes.status, 200);
  const bootJson = (await bootRes.json()) as any;
  assert.equal(bootJson.linkToken, "link-production-chase-safari-1");

  // 5. Safari page calls POST /plaid/complete -> exchanges public_token & syncs Chase directly on Worker
  const completeRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/plaid/complete", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        sessionId,
        publicToken: "public-production-chase-abc",
        institutionId: "ins_56",
        institutionName: "Chase",
      }),
    }),
    env,
    ctx
  );
  assert.equal(completeRes.status, 201);
  const completeJson = (await completeRes.json()) as any;
  assert.equal(completeJson.ok, true);
  assert.equal(completeJson.itemId, "item_chase_1");
  assert.equal(completeJson.institutionName, "Chase");
  assert.equal(exchangeCalls, 1);
  assert.equal(syncCalls, 1);

  // 6. Replaying POST /plaid/complete with the same sessionId is rejected (zero double Trial slot burn!)
  const replayRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/plaid/complete", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        sessionId,
        publicToken: "public-production-chase-abc",
        institutionId: "ins_56",
        institutionName: "Chase",
      }),
    }),
    env,
    ctx
  );
  assert.equal(replayRes.status, 410);
  assert.equal(exchangeCalls, 1);

  // 7. When Duet returns to foreground and fetches /api/plaid/feed, Chase account & tx are already there!
  const feedRes = await worker.fetch(
    new Request("https://duet-sync.workers.dev/api/plaid/feed", { headers: authHeaders }),
    env,
    ctx
  );
  assert.equal(feedRes.status, 200);
  const feed = (await feedRes.json()) as any;
  assert.equal(feed.items.length, 1);
  assert.equal(feed.items[0].institutionName, "Chase");
  assert.equal(feed.accounts.length, 1);
  assert.equal(feed.transactions.length, 1);
  assert.equal(feed.transactions[0].merchantName, "Sweetgreen");
});


