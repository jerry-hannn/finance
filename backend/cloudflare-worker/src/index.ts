import {
  decryptSecret,
  encryptSecret,
  generateInviteCode,
  randomBase64Url,
  sha256Hex,
  timingSafeEqual,
} from "./crypto.ts";
import {
  renderPlaidErrorHtml,
  renderPlaidLinkHtml,
  renderPlaidOAuthRecoveryHtml,
} from "./linkPages.ts";
import {
  createPlaidClient,
  PlaidClientError,
  type PlaidAccountAPI,
  type PlaidClient,
  type PlaidSecurityAPI,
  type PlaidTransactionAPI,
} from "./plaid.ts";
import type {
  Env,
  HouseholdRow,
  PartnerRole,
  PlaidAccountRow,
  PlaidHoldingRow,
  PlaidItemRow,
  PlaidLinkSessionRow,
  PlaidTransactionRow,
} from "./types.ts";

const JSON_HEADERS: Record<string, string> = {
  "Content-Type": "application/json; charset=utf-8",
  "Cache-Control": "no-store",
};

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), { status, headers: JSON_HEADERS });
}

function errorJson(message: string, status = 400, code?: string, extra?: Record<string, unknown>): Response {
  return json({ error: message, ...(code ? { code } : {}), ...(extra ?? {}) }, status);
}

function getEncryptionKey(env: Env): string {
  const key = env.TOKEN_ENCRYPTION_KEY?.trim();
  if (!key || key.length < 16) {
    throw new Error(
      "Missing TOKEN_ENCRYPTION_KEY secret (set with `npx wrangler secret put TOKEN_ENCRYPTION_KEY`)."
    );
  }
  return key;
}

function getTrialMaxItems(env: Env): number {
  const parsed = Number(env.PLAID_TRIAL_MAX_ITEMS ?? "10");
  return Number.isFinite(parsed) && parsed > 0 ? parsed : 10;
}

function parseCookie(header: string | null, name: string): string | null {
  if (!header) return null;
  for (const part of header.split(";")) {
    const [k, ...rest] = part.trim().split("=");
    if (k === name) return decodeURIComponent(rest.join("="));
  }
  return null;
}

function isoDateDaysAgo(daysAgo: number): string {
  const d = new Date(Date.now() - daysAgo * 24 * 60 * 60 * 1000);
  return d.toISOString().slice(0, 10);
}

function isRetirementAccount(acct: Pick<PlaidAccountAPI, "name" | "official_name" | "subtype">): boolean {
  const combined = `${acct.subtype ?? ""} ${acct.name ?? ""} ${acct.official_name ?? ""}`.toLowerCase();
  return [
    "401",
    "403",
    "457",
    "ira",
    "roth",
    "pension",
    "retirement",
    "keogh",
    "sep",
    "simple",
    "profit sharing",
    "workplace",
    "thrift",
    "529",
  ].some((kw) => combined.includes(kw));
}

function isCoreSweepDescription(name: string): boolean {
  const n = name.toLowerCase();
  return [
    "spaxx",
    "fdrxx",
    "fcash",
    "fzfxx",
    "sprxx",
    "fidelity government money market",
    "redemption from core",
    "purchase into core",
    "reinvestment fidelity",
    "auto liquidate",
    "core account sweep",
    "cash sweep",
    "you bought fidelity",
    "you sold fidelity",
  ].some((kw) => n.includes(kw));
}

function deriveHoldingSymbol(sec: PlaidSecurityAPI | undefined): string {
  const ticker = sec?.ticker_symbol?.trim();
  if (ticker) return ticker.toUpperCase();
  if (sec?.is_cash_equivalent || (sec?.type ?? "").toLowerCase() === "cash") return "CASH";
  const words = (sec?.name ?? "FUND")
    .replace(/[^A-Za-z0-9 ]+/g, " ")
    .trim()
    .split(/\s+/)
    .filter(Boolean);
  if (words.length === 0) return "FUND";
  if (words.length === 1) return words[0].slice(0, 6).toUpperCase();
  return words
    .slice(0, 4)
    .map((w) => w[0])
    .join("")
    .toUpperCase();
}

async function authenticateHousehold(request: Request, env: Env): Promise<HouseholdRow | null> {
  const auth = request.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return null;
  const rawToken = auth.slice(7).trim();
  if (!rawToken) return null;

  const tokenHash = await sha256Hex(rawToken);
  const row = await env.DB.prepare(
    "SELECT id, invite_code, token_hash, workspace_json, workspace_version, updated_at, created_at FROM households WHERE token_hash = ?"
  )
    .bind(tokenHash)
    .first<HouseholdRow>();
  return row ?? null;
}

type SyncTriggerSource = "manual" | "exchange" | "webhook" | "cron";

async function syncSinglePlaidItem(
  item: PlaidItemRow,
  env: Env,
  plaid: PlaidClient,
  options: { trigger?: SyncTriggerSource } = {}
): Promise<{
  added: number;
  modified: number;
  removed: number;
  holdingsCount: number;
  txSyncStatus: string;
  txGetStatus: string;
  txRefreshStatus: string;
  invTxStatus: string;
  invTxRawCount: number;
}> {
  const encKey = getEncryptionKey(env);
  const accessToken = await decryptSecret(item.access_token_enc, encKey);
  const nowIso = new Date().toISOString();
  const trigger: SyncTriggerSource = options.trigger ?? "manual";

  try {
    const accountsResp = await plaid.getAccounts(accessToken);

    const existingTxRow = await env.DB.prepare(
      "SELECT COUNT(*) as cnt FROM plaid_transactions WHERE item_id = ? AND removed = 0"
    )
      .bind(item.item_id)
      .first<{ cnt: number }>();
    const existingTxCount = Number(existingTxRow?.cnt ?? 0);

    const hasDepositoryOrCredit = accountsResp.accounts.some((a) => {
      const t = a.type.toLowerCase();
      return t === "depository" || t === "credit";
    });
    const hasInvestmentAccounts = accountsResp.accounts.some(
      (a) => a.type.toLowerCase() === "investment"
    );

    // Standard Transactions sync (checking/savings/CMA depository/credit cards).
    let txSync: {
      added: PlaidTransactionAPI[];
      modified: PlaidTransactionAPI[];
      removedIds: string[];
      nextCursor: string;
      transactionsUpdateStatus?: string | null;
    } = {
      added: [],
      modified: [],
      removedIds: [],
      nextCursor: item.cursor ?? "",
      transactionsUpdateStatus: null,
    };

    let txSyncStatus = "ok";
    let txGetStatus = "skipped";
    let txRefreshStatus = "skipped";
    let needsTransactionsConsent = false;
    let nextCursorToSave: string | null = item.cursor && item.cursor.length > 0 ? item.cursor : null;
    const standardTxById = new Map<string, PlaidTransactionAPI>();

    try {
      txSync = await plaid.syncTransactions(accessToken, nextCursorToSave);
      if (txSync.transactionsUpdateStatus) {
        txSyncStatus = txSync.transactionsUpdateStatus;
      }

      // Self-heal: if D1 has 0 stored transactions for this Item but a cursor was already saved,
      // replay /transactions/sync from scratch once so we never stay stuck behind an empty cursor.
      if (
        existingTxCount === 0 &&
        txSync.added.length === 0 &&
        txSync.modified.length === 0 &&
        nextCursorToSave !== null
      ) {
        const fullReplay = await plaid.syncTransactions(accessToken, null);
        txSync = fullReplay;
        txSyncStatus = fullReplay.transactionsUpdateStatus
          ? `${fullReplay.transactionsUpdateStatus}(replay)`
          : "ok(replay)";
      }

      if (txSync.nextCursor && txSync.transactionsUpdateStatus !== "NOT_READY") {
        nextCursorToSave = txSync.nextCursor;
      }
    } catch (err) {
      if (
        err instanceof PlaidClientError &&
        (err.errorCode === "ADDITIONAL_CONSENT_REQUIRED" || err.errorCode === "PRODUCT_NOT_ENABLED")
      ) {
        txSyncStatus = err.errorCode;
        if (hasDepositoryOrCredit) {
          needsTransactionsConsent = true;
        }
      } else if (
        err instanceof PlaidClientError &&
        err.errorCode &&
        ["PRODUCTS_NOT_SUPPORTED", "NO_ACCOUNTS", "PRODUCT_NOT_READY"].includes(err.errorCode)
      ) {
        txSyncStatus = err.errorCode;
      } else {
        throw err;
      }
    }

    for (const tx of [...txSync.added, ...txSync.modified]) {
      standardTxById.set(tx.transaction_id, tx);
    }

    // Fallback: if this Item has a depository/credit account (like Fidelity CMA) and /transactions/sync
    // produced 0 rows while D1 still has 0 rows, try /transactions/get (90-day window) directly.
    if (
      hasDepositoryOrCredit &&
      !needsTransactionsConsent &&
      existingTxCount === 0 &&
      standardTxById.size === 0 &&
      plaid.getTransactions
    ) {
      try {
        const txGetResp = await plaid.getTransactions(
          accessToken,
          isoDateDaysAgo(90),
          isoDateDaysAgo(0)
        );
        txGetStatus = `ok(${txGetResp.transactions.length})`;
        for (const tx of txGetResp.transactions) {
          if (!standardTxById.has(tx.transaction_id)) {
            standardTxById.set(tx.transaction_id, tx);
          }
        }
      } catch (err) {
        if (err instanceof PlaidClientError) {
          txGetStatus = err.errorCode ?? `HTTP_${err.status}`;
          if (err.errorCode === "ADDITIONAL_CONSENT_REQUIRED" || err.errorCode === "PRODUCT_NOT_ENABLED") {
            needsTransactionsConsent = true;
          }
        } else {
          txGetStatus = "error";
        }
      }
    }

    // Manual on-demand nudge: if still 0 standard transactions on a depository/credit Item,
    // ask Plaid to pull fresh transactions from the institution via /transactions/refresh (free on Trial).
    if (
      trigger === "manual" &&
      hasDepositoryOrCredit &&
      !needsTransactionsConsent &&
      existingTxCount === 0 &&
      standardTxById.size === 0 &&
      plaid.refreshTransactions
    ) {
      try {
        await plaid.refreshTransactions(accessToken);
        txRefreshStatus = "requested";
      } catch (err) {
        if (err instanceof PlaidClientError) {
          txRefreshStatus = err.errorCode ?? `HTTP_${err.status}`;
        } else {
          txRefreshStatus = "error";
        }
      }
    }

    const accountMap = new Map<string, PlaidAccountAPI>();
    for (const acct of accountsResp.accounts) {
      accountMap.set(acct.account_id, acct);
    }

    const statements: D1PreparedStatement[] = [];
    let holdingsCount = 0;
    let invTxAddedCount = 0;
    let invTxRawCount = 0;
    let invNonRetRaw = 0;
    const invNonRetSkipped: Record<string, number> = {};
    let invTxStatus = "skipped";
    let needsInvestmentsConsent = false;

    const recordInvSkip = (reason: string) => {
      invNonRetSkipped[reason] = (invNonRetSkipped[reason] ?? 0) + 1;
    };

    // Fetch Investments Holdings & CMA Cash Activity for brokerages / Fidelity CMA / Roth IRA / 401k.
    if (hasInvestmentAccounts) {
      if (plaid.getInvestmentsHoldings) {
        try {
          const holdingsResp = await plaid.getInvestmentsHoldings(accessToken);
          for (const acct of holdingsResp.accounts) {
            accountMap.set(acct.account_id, acct);
          }

          const secMap = new Map<string, PlaidSecurityAPI>();
          for (const sec of holdingsResp.securities) {
            secMap.set(sec.security_id, sec);
          }

          statements.push(
            env.DB.prepare("DELETE FROM plaid_holdings WHERE item_id = ?").bind(item.item_id)
          );

          for (const h of holdingsResp.holdings) {
            const qty = Number(h.quantity ?? 0);
            const value = Number(h.institution_value ?? 0);
            if (qty <= 0 && value <= 0) continue;

            const sec = secMap.get(h.security_id);
            const symbol = deriveHoldingSymbol(sec);
            const displayName = (sec?.name ?? symbol).trim();
            const price =
              Number(h.institution_price ?? 0) > 0
                ? Number(h.institution_price)
                : Number(sec?.close_price ?? 0) > 0
                  ? Number(sec?.close_price)
                  : qty > 0
                    ? value / qty
                    : 1;
            const holdingKey = `${h.account_id}:${h.security_id}`;

            statements.push(
              env.DB.prepare(
                `INSERT INTO plaid_holdings (
                  holding_key, item_id, account_id, household_id, partner_role,
                  security_id, symbol, name, security_type, security_subtype,
                  quantity, institution_price, institution_value, cost_basis, iso_currency_code, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(holding_key) DO UPDATE SET
                  symbol = excluded.symbol,
                  name = excluded.name,
                  security_type = excluded.security_type,
                  security_subtype = excluded.security_subtype,
                  quantity = excluded.quantity,
                  institution_price = excluded.institution_price,
                  institution_value = excluded.institution_value,
                  cost_basis = excluded.cost_basis,
                  iso_currency_code = excluded.iso_currency_code,
                  updated_at = excluded.updated_at`
              ).bind(
                holdingKey,
                item.item_id,
                h.account_id,
                item.household_id,
                item.partner_role,
                h.security_id,
                symbol,
                displayName,
                sec?.type ?? null,
                sec?.subtype ?? null,
                qty,
                price,
                value,
                h.cost_basis ?? null,
                h.iso_currency_code ?? sec?.iso_currency_code ?? "USD",
                nowIso
              )
            );
            holdingsCount += 1;
          }
        } catch (err) {
          if (
            err instanceof PlaidClientError &&
            (err.errorCode === "ADDITIONAL_CONSENT_REQUIRED" || err.errorCode === "PRODUCT_NOT_ENABLED")
          ) {
            needsInvestmentsConsent = true;
          } else if (
            !(
              err instanceof PlaidClientError &&
              err.errorCode &&
              ["PRODUCT_NOT_READY", "PRODUCTS_NOT_SUPPORTED", "NO_INVESTMENT_ACCOUNTS"].includes(err.errorCode)
            )
          ) {
            throw err;
          }
        }
      }

      if (plaid.getInvestmentsTransactions && !needsInvestmentsConsent) {
        try {
          const invTxResp = await plaid.getInvestmentsTransactions(
            accessToken,
            isoDateDaysAgo(90),
            isoDateDaysAgo(0)
          );
          invTxStatus = "ok";
          invTxRawCount = invTxResp.investmentTransactions.length;
          for (const acct of invTxResp.accounts) {
            if (!accountMap.has(acct.account_id)) {
              accountMap.set(acct.account_id, acct);
            }
          }

          for (const invTx of invTxResp.investmentTransactions) {
            const acct = accountMap.get(invTx.account_id);
            if (!acct) continue;
            // Keep Roth IRA / 401k / workplace retirement accounts in Holdings only — never flood spending feed with retirement trades.
            if (isRetirementAccount(acct)) continue;
            invNonRetRaw += 1;

            const txType = (invTx.type ?? "").toLowerCase();
            const txSub = (invTx.subtype ?? "").toLowerCase();
            const rawName = (invTx.name ?? "").trim();
            if (!rawName || invTx.amount === 0) {
              recordInvSkip("empty_or_zero");
              continue;
            }

            // Skip security buys/sells, cancellations, dividend reinvestments, and core SPAXX sweeps.
            if (txType === "buy" || txType === "sell" || txType === "cancel") {
              recordInvSkip(`type:${txType}`);
              continue;
            }
            if (txSub === "reinvestment" || txSub === "buy" || txSub === "sell") {
              recordInvSkip(`sub:${txSub}`);
              continue;
            }
            if (isCoreSweepDescription(rawName)) {
              recordInvSkip("core_sweep");
              continue;
            }

            // Surface real cash/checking/bill-pay/transfer/fee/other activity from CMA & taxable brokerage accounts.
            if (txType !== "cash" && txType !== "transfer" && txType !== "fee" && txType !== "other") {
              recordInvSkip(`unhandled:${txType || "none"}`);
              continue;
            }

            // Normalize sign to Plaid Transactions convention: positive = outflow/expense, negative = inflow/income.
            let normalizedAmount = invTx.amount;
            const inflowSubtypes = new Set([
              "deposit",
              "dividend",
              "interest",
              "qualified dividend",
              "non-qualified dividend",
              "return of principal",
              "contribution",
              "distribution",
            ]);
            const outflowSubtypes = new Set([
              "withdrawal",
              "fee",
              "tax",
              "tax withheld",
              "management fee",
              "account fee",
            ]);
            if (inflowSubtypes.has(txSub)) {
              normalizedAmount = -Math.abs(invTx.amount);
            } else if (outflowSubtypes.has(txSub) || txType === "fee") {
              normalizedAmount = Math.abs(invTx.amount);
            }

            let pfcPrimary: string | null = null;
            if (inflowSubtypes.has(txSub) && normalizedAmount < 0) {
              pfcPrimary = "INCOME";
            } else if (txType === "transfer") {
              pfcPrimary = normalizedAmount < 0 ? "TRANSFER_IN" : "TRANSFER_OUT";
            }

            const syntheticId = `inv_${invTx.investment_transaction_id}`;
            statements.push(
              env.DB.prepare(
                `INSERT INTO plaid_transactions (
                  transaction_id, item_id, account_id, household_id, partner_role,
                  pending_transaction_id, date, name, merchant_name, amount,
                  pending, pfc_primary, pfc_detailed, removed, updated_at
                ) VALUES (?, ?, ?, ?, ?, NULL, ?, ?, NULL, ?, 0, ?, ?, 0, ?)
                ON CONFLICT(transaction_id) DO UPDATE SET
                  account_id = excluded.account_id,
                  date = excluded.date,
                  name = excluded.name,
                  amount = excluded.amount,
                  pfc_primary = excluded.pfc_primary,
                  pfc_detailed = excluded.pfc_detailed,
                  removed = 0,
                  updated_at = excluded.updated_at`
              ).bind(
                syntheticId,
                item.item_id,
                invTx.account_id,
                item.household_id,
                item.partner_role,
                invTx.date,
                rawName,
                normalizedAmount,
                pfcPrimary,
                txSub || null,
                nowIso
              )
            );
            invTxAddedCount += 1;
          }
        } catch (err) {
          if (
            err instanceof PlaidClientError &&
            (err.errorCode === "ADDITIONAL_CONSENT_REQUIRED" || err.errorCode === "PRODUCT_NOT_ENABLED")
          ) {
            needsInvestmentsConsent = true;
            invTxStatus = "needs_consent";
          } else if (err instanceof PlaidClientError && err.errorCode === "PRODUCT_NOT_READY") {
            invTxStatus = "product_not_ready";
          } else if (
            err instanceof PlaidClientError &&
            err.errorCode &&
            ["PRODUCTS_NOT_SUPPORTED", "NO_INVESTMENT_ACCOUNTS"].includes(err.errorCode)
          ) {
            invTxStatus = err.errorCode.toLowerCase();
          } else {
            throw err;
          }
        }
      }
    }

    for (const acct of accountMap.values()) {
      statements.push(
        env.DB.prepare(
          `INSERT INTO plaid_accounts (
            account_id, item_id, household_id, partner_role, institution_name,
            name, official_name, mask, type, subtype,
            current_balance, available_balance, credit_limit, iso_currency_code, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(account_id) DO UPDATE SET
            name = excluded.name,
            official_name = excluded.official_name,
            mask = excluded.mask,
            type = excluded.type,
            subtype = excluded.subtype,
            current_balance = excluded.current_balance,
            available_balance = excluded.available_balance,
            credit_limit = excluded.credit_limit,
            iso_currency_code = excluded.iso_currency_code,
            updated_at = excluded.updated_at`
        ).bind(
          acct.account_id,
          item.item_id,
          item.household_id,
          item.partner_role,
          item.institution_name,
          acct.name,
          acct.official_name,
          acct.mask,
          acct.type,
          acct.subtype,
          acct.balances.current ?? 0,
          acct.balances.available,
          acct.balances.limit,
          acct.balances.iso_currency_code ?? "USD",
          nowIso
        )
      );
    }

    for (const tx of standardTxById.values()) {
      statements.push(
        env.DB.prepare(
          `INSERT INTO plaid_transactions (
            transaction_id, item_id, account_id, household_id, partner_role,
            pending_transaction_id, date, name, merchant_name, amount,
            pending, pfc_primary, pfc_detailed, removed, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)
          ON CONFLICT(transaction_id) DO UPDATE SET
            account_id = excluded.account_id,
            pending_transaction_id = excluded.pending_transaction_id,
            date = excluded.date,
            name = excluded.name,
            merchant_name = excluded.merchant_name,
            amount = excluded.amount,
            pending = excluded.pending,
            pfc_primary = excluded.pfc_primary,
            pfc_detailed = excluded.pfc_detailed,
            removed = 0,
            updated_at = excluded.updated_at`
        ).bind(
          tx.transaction_id,
          item.item_id,
          tx.account_id,
          item.household_id,
          item.partner_role,
          tx.pending_transaction_id,
          tx.date,
          tx.name,
          tx.merchant_name,
          tx.amount,
          tx.pending ? 1 : 0,
          tx.personal_finance_category?.primary ?? null,
          tx.personal_finance_category?.detailed ?? null,
          nowIso
        )
      );
    }

    for (const removedId of txSync.removedIds) {
      statements.push(
        env.DB.prepare(
          "UPDATE plaid_transactions SET removed = 1, updated_at = ? WHERE transaction_id = ? AND household_id = ?"
        ).bind(nowIso, removedId, item.household_id)
      );
    }

    const totalTxAfterSync = existingTxCount + standardTxById.size + invTxAddedCount;

    if (needsInvestmentsConsent || needsTransactionsConsent) {
      const missingAccess =
        needsInvestmentsConsent && needsTransactionsConsent
          ? "Transactions & Investments"
          : needsTransactionsConsent
            ? "Transactions"
            : "Investments & CMA activity";
      statements.push(
        env.DB.prepare(
          "UPDATE plaid_items SET cursor = ?, status = 'login_required', error_message = ?, last_synced_at = ? WHERE item_id = ?"
        ).bind(
          nextCursorToSave,
          `Tap Reconnect to grant ${missingAccess} access (0 new slots).`,
          nowIso,
          item.item_id
        )
      );
    } else if (hasDepositoryOrCredit && totalTxAfterSync === 0) {
      let itemProductsSummary = "n/a";
      if (plaid.getItem) {
        try {
          const itemResp = await plaid.getItem(accessToken);
          const d = itemResp.item;
          const parts: string[] = [];
          if (d.products?.length) parts.push(`p:${d.products.join("+")}`);
          if (d.billed_products?.length) parts.push(`b:${d.billed_products.join("+")}`);
          if (d.consented_products?.length) parts.push(`c:${d.consented_products.join("+")}`);
          if (d.available_products?.length) parts.push(`a:${d.available_products.join("+")}`);
          if (d.error?.error_code) parts.push(`err:${d.error.error_code}`);
          itemProductsSummary = parts.length > 0 ? parts.join("|") : "empty";
        } catch (err) {
          itemProductsSummary =
            err instanceof PlaidClientError ? `err:${err.errorCode ?? err.status}` : "err";
        }
      }

      const skippedEntries = Object.entries(invNonRetSkipped)
        .map(([k, v]) => `${k}:${v}`)
        .join(",");
      const invSummary = `${invTxStatus}(raw=${invTxRawCount},cma=${invNonRetRaw}${
        skippedEntries ? `,skip=${skippedEntries}` : ""
      })`;

      console.log(
        JSON.stringify({
          event: "plaid_zero_tx_diag",
          trigger,
          institutionId: item.institution_id,
          txSyncStatus,
          txGetStatus,
          txRefreshStatus,
          invSummary,
          itemProductsSummary,
          hadCursor: Boolean(item.cursor),
          hasCursorAfter: Boolean(nextCursorToSave),
        })
      );

      const isNotReady =
        txSyncStatus === "NOT_READY" ||
        txSyncStatus === "PRODUCT_NOT_READY" ||
        txGetStatus === "PRODUCT_NOT_READY";
      const diagnosticMessage = isNotReady
        ? `Plaid is still loading ${item.institution_name} transactions (${txSyncStatus}; refresh=${txRefreshStatus}) — tap Sync again in a minute.`
        : `0 transactions from Plaid [sync=${txSyncStatus}, get=${txGetStatus}, refresh=${txRefreshStatus}, inv=${invSummary}, item=${itemProductsSummary}]`;

      statements.push(
        env.DB.prepare(
          "UPDATE plaid_items SET cursor = ?, status = 'active', error_message = ?, last_synced_at = ? WHERE item_id = ?"
        ).bind(nextCursorToSave, diagnosticMessage, nowIso, item.item_id)
      );
    } else if (invTxStatus === "product_not_ready") {
      statements.push(
        env.DB.prepare(
          "UPDATE plaid_items SET cursor = ?, status = 'active', error_message = ?, last_synced_at = ? WHERE item_id = ?"
        ).bind(
          nextCursorToSave,
          "Plaid is still loading 90-day investment/CMA activity in the background — tap Sync again in a minute.",
          nowIso,
          item.item_id
        )
      );
    } else {
      statements.push(
        env.DB.prepare(
          "UPDATE plaid_items SET cursor = ?, status = 'active', error_message = NULL, last_synced_at = ? WHERE item_id = ?"
        ).bind(nextCursorToSave, nowIso, item.item_id)
      );
    }

    // D1 free tier allows 50 statements per batch; chunk safely in groups of 40.
    for (let i = 0; i < statements.length; i += 40) {
      await env.DB.batch(statements.slice(i, i + 40));
    }

    const totalAdded = standardTxById.size - txSync.modified.length + invTxAddedCount;
    return {
      added: Math.max(0, totalAdded),
      modified: txSync.modified.length,
      removed: txSync.removedIds.length,
      holdingsCount,
      txSyncStatus,
      txGetStatus,
      txRefreshStatus,
      invTxStatus,
      invTxRawCount,
    };
  } catch (err) {
    const isLoginRequired =
      err instanceof PlaidClientError &&
      (err.errorCode === "ITEM_LOGIN_REQUIRED" || err.errorCode === "INVALID_ACCESS_TOKEN");
    const status = isLoginRequired ? "login_required" : "error";
    const message = err instanceof Error ? err.message : String(err);

    await env.DB.prepare(
      "UPDATE plaid_items SET status = ?, error_message = ? WHERE item_id = ?"
    )
      .bind(status, message, item.item_id)
      .run();

    throw err;
  }
}

async function buildPlaidFeedPayload(householdId: string, env: Env) {
  const [itemsRes, accountsRes, activeTxRes, removedTxRes, holdingsRes] = await Promise.all([
    env.DB.prepare(
      `SELECT item_id, household_id, partner_role, institution_id, institution_name, status, error_message, last_synced_at, created_at
       FROM plaid_items WHERE household_id = ? ORDER BY created_at ASC`
    )
      .bind(householdId)
      .all<Omit<PlaidItemRow, "access_token_enc" | "cursor">>(),
    env.DB.prepare(
      `SELECT * FROM plaid_accounts WHERE household_id = ? ORDER BY institution_name ASC, name ASC`
    )
      .bind(householdId)
      .all<PlaidAccountRow>(),
    env.DB.prepare(
      `SELECT * FROM plaid_transactions WHERE household_id = ? AND removed = 0 ORDER BY date DESC LIMIT 1500`
    )
      .bind(householdId)
      .all<PlaidTransactionRow>(),
    env.DB.prepare(
      `SELECT transaction_id FROM plaid_transactions WHERE household_id = ? AND removed = 1 ORDER BY updated_at DESC LIMIT 500`
    )
      .bind(householdId)
      .all<{ transaction_id: string }>(),
    env.DB.prepare(
      `SELECT * FROM plaid_holdings WHERE household_id = ? ORDER BY institution_value DESC`
    )
      .bind(householdId)
      .all<PlaidHoldingRow>()
      .catch(() => ({ results: [] as PlaidHoldingRow[] })),
  ]);

  const items = (itemsRes.results ?? []).map((it) => ({
    itemId: it.item_id,
    partnerRole: it.partner_role,
    institutionId: it.institution_id,
    institutionName: it.institution_name,
    status: it.status,
    errorMessage: it.error_message,
    lastSyncedAt: it.last_synced_at,
  }));

  const accounts = (accountsRes.results ?? []).map((a) => ({
    accountId: a.account_id,
    itemId: a.item_id,
    partnerRole: a.partner_role,
    institutionName: a.institution_name,
    name: a.name,
    officialName: a.official_name,
    mask: a.mask,
    type: a.type,
    subtype: a.subtype,
    currentBalance: a.current_balance,
    availableBalance: a.available_balance,
    creditLimit: a.credit_limit,
    isoCurrencyCode: a.iso_currency_code,
    updatedAt: a.updated_at,
  }));

  const transactions = (activeTxRes.results ?? []).map((t) => ({
    transactionId: t.transaction_id,
    itemId: t.item_id,
    accountId: t.account_id,
    partnerRole: t.partner_role,
    pendingTransactionId: t.pending_transaction_id,
    date: t.date,
    name: t.name,
    merchantName: t.merchant_name,
    amount: t.amount,
    pending: Boolean(t.pending),
    categoryPrimary: t.pfc_primary,
    categoryDetailed: t.pfc_detailed,
  }));

  const holdings = (holdingsRes.results ?? []).map((h) => ({
    holdingKey: h.holding_key,
    itemId: h.item_id,
    accountId: h.account_id,
    partnerRole: h.partner_role,
    securityId: h.security_id,
    symbol: h.symbol,
    name: h.name,
    securityType: h.security_type,
    securitySubtype: h.security_subtype,
    quantity: h.quantity,
    institutionPrice: h.institution_price,
    institutionValue: h.institution_value,
    costBasis: h.cost_basis,
    isoCurrencyCode: h.iso_currency_code,
    updatedAt: h.updated_at,
  }));

  return {
    items,
    usedTrialSlots: items.length,
    maxTrialSlots: getTrialMaxItems(env),
    accounts,
    transactions,
    removedTransactionIds: (removedTxRes.results ?? []).map((r) => r.transaction_id),
    holdings,
  };
}

type ExchangeOutcome =
  | {
      ok: true;
      item: PlaidItemRow;
      syncStats: Awaited<ReturnType<typeof syncSinglePlaidItem>>;
    }
  | {
      ok: false;
      status: number;
      code: string;
      message: string;
      extra?: Record<string, unknown>;
    };

/**
 * Shared Plaid public_token exchange with Duplicate-Institution Guard, AES-256-GCM storage,
 * and immediate initial account/transaction/holdings sync. Used by both POST /api/plaid/exchange
 * and browser-driven POST /plaid/complete.
 */
async function exchangeAndStorePlaidItem(params: {
  householdId: string;
  partnerRole: PartnerRole;
  publicToken: string;
  institutionId: string;
  institutionName: string;
  env: Env;
  plaid: PlaidClient;
}): Promise<ExchangeOutcome> {
  const { householdId, partnerRole, publicToken, env, plaid } = params;
  const institutionId = params.institutionId.trim();
  const institutionName = (params.institutionName || "Connected Bank").trim() || "Connected Bank";

  // Duplicate-Item Guard: block linking the same (partner, institution) twice!
  if (institutionId) {
    const duplicate = await env.DB.prepare(
      "SELECT item_id, institution_name FROM plaid_items WHERE household_id = ? AND partner_role = ? AND institution_id = ?"
    )
      .bind(householdId, partnerRole, institutionId)
      .first<{ item_id: string; institution_name: string }>();

    if (duplicate) {
      return {
        ok: false,
        status: 409,
        code: "DUPLICATE_INSTITUTION_ITEM",
        message: `${duplicate.institution_name} is already linked for this partner. Use Reconnect (Update Mode) instead so you don't burn a Plaid Trial slot.`,
        extra: { existingItemId: duplicate.item_id },
      };
    }
  }

  const exchanged = await plaid.exchangePublicToken(publicToken);
  const acctMeta = await plaid.getAccounts(exchanged.access_token);
  const resolvedInstId = institutionId || acctMeta.item.institution_id || exchanged.item_id;

  // Double-check resolved institution ID from Plaid in case Link metadata omitted it
  const postDuplicate = await env.DB.prepare(
    "SELECT item_id, institution_name FROM plaid_items WHERE household_id = ? AND partner_role = ? AND institution_id = ?"
  )
    .bind(householdId, partnerRole, resolvedInstId)
    .first<{ item_id: string; institution_name: string }>();

  if (postDuplicate) {
    await plaid.removeItem(exchanged.access_token).catch(() => {});
    return {
      ok: false,
      status: 409,
      code: "DUPLICATE_INSTITUTION_ITEM",
      message: `${postDuplicate.institution_name} is already linked for this partner. Use Reconnect (Update Mode) instead.`,
      extra: { existingItemId: postDuplicate.item_id },
    };
  }

  const encryptedAccessToken = await encryptSecret(exchanged.access_token, getEncryptionKey(env));
  const nowIso = new Date().toISOString();

  const newItem: PlaidItemRow = {
    item_id: exchanged.item_id,
    household_id: householdId,
    partner_role: partnerRole,
    institution_id: resolvedInstId,
    institution_name: institutionName,
    access_token_enc: encryptedAccessToken,
    cursor: null,
    status: "active",
    error_message: null,
    last_synced_at: null,
    created_at: nowIso,
  };

  await env.DB.prepare(
    `INSERT INTO plaid_items (
      item_id, household_id, partner_role, institution_id, institution_name,
      access_token_enc, cursor, status, error_message, last_synced_at, created_at
    ) VALUES (?, ?, ?, ?, ?, ?, NULL, 'active', NULL, NULL, ?)`
  )
    .bind(
      newItem.item_id,
      newItem.household_id,
      newItem.partner_role,
      newItem.institution_id,
      newItem.institution_name,
      newItem.access_token_enc,
      newItem.created_at
    )
    .run();

  const syncStats = await syncSinglePlaidItem(newItem, env, plaid, { trigger: "exchange" });
  return { ok: true, item: newItem, syncStats };
}

export function createWorkerHandler(plaidFactory: (env: Env) => PlaidClient = createPlaidClient) {
  return {
    async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
      const url = new URL(request.url);
      const { pathname } = url;
      const method = request.method.toUpperCase();

      try {
        // 1. Health Check
        if (method === "GET" && pathname === "/health") {
          return json({
            ok: true,
            service: "duet-cloudflare-worker",
            plaidEnv: env.PLAID_ENV ?? "sandbox",
            plaidConfigured: Boolean(env.PLAID_CLIENT_ID && env.PLAID_SECRET),
            maxTrialSlots: getTrialMaxItems(env),
          });
        }

        // 2. Hosted Plaid Link & OAuth Redirect Bridge (opened in Mobile Safari or desktop browser)
        if (method === "GET" && (pathname === "/plaid/link" || pathname === "/plaid/oauth-redirect")) {
          const isOAuth = pathname === "/plaid/oauth-redirect";
          const sessionId =
            url.searchParams.get("session") ??
            parseCookie(request.headers.get("Cookie"), "duet_plaid_session");

          let session: PlaidLinkSessionRow | null = null;
          if (sessionId) {
            session = await env.DB.prepare("SELECT * FROM plaid_link_sessions WHERE session_id = ?")
              .bind(sessionId)
              .first<PlaidLinkSessionRow>();
          } else if (isOAuth && url.searchParams.has("oauth_state_id")) {
            // App-to-App OAuth (e.g., Chase app -> Safari) can land in a fresh tab without cookies;
            // fall back to the most recent active session from the last 10 minutes (Plaid still verifies
            // that oauth_state_id cryptographically matches this link_token!).
            const cutoffIso = new Date(Date.now() - 10 * 60 * 1000).toISOString();
            const nowIso = new Date().toISOString();
            session = await env.DB.prepare(
              `SELECT * FROM plaid_link_sessions
               WHERE created_at >= ? AND expires_at > ?
               ORDER BY created_at DESC LIMIT 1`
            )
              .bind(cutoffIso, nowIso)
              .first<PlaidLinkSessionRow>();
          }

          if (!session) {
            if (isOAuth && url.searchParams.has("oauth_state_id")) {
              return new Response(renderPlaidOAuthRecoveryHtml(), {
                status: 200,
                headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" },
              });
            }
            return new Response(
              renderPlaidErrorHtml("Missing bank link session. Please start again from Duet."),
              { status: 400, headers: { "Content-Type": "text/html; charset=utf-8" } }
            );
          }

          if (new Date(session.expires_at).getTime() < Date.now()) {
            return new Response(
              renderPlaidErrorHtml("This bank connection session expired. Please tap Connect Bank again in Duet."),
              { status: 410, headers: { "Content-Type": "text/html; charset=utf-8" } }
            );
          }

          const html = renderPlaidLinkHtml(session, isOAuth);
          const headers = new Headers({
            "Content-Type": "text/html; charset=utf-8",
            "Cache-Control": "no-store",
          });
          if (!isOAuth) {
            headers.set(
              "Set-Cookie",
              `duet_plaid_session=${encodeURIComponent(session.session_id)}; Path=/; Max-Age=900; HttpOnly; Secure; SameSite=Lax`
            );
          }
          return new Response(html, { status: 200, headers });
        }

        // 2b. Session bootstrap lookup used by OAuth recovery when cookies were stripped
        if (method === "GET" && pathname === "/plaid/session-bootstrap") {
          const sessionId = (url.searchParams.get("session") ?? "").trim();
          if (!sessionId) {
            return errorJson("Missing session id.", 400);
          }
          const session = await env.DB.prepare("SELECT * FROM plaid_link_sessions WHERE session_id = ?")
            .bind(sessionId)
            .first<PlaidLinkSessionRow>();
          if (!session || new Date(session.expires_at).getTime() < Date.now()) {
            return errorJson("This bank connection session expired. Please start again from Duet.", 410);
          }
          return json({
            sessionId: session.session_id,
            linkToken: session.link_token,
            partnerRole: session.partner_role,
            mode: session.mode,
            itemId: session.item_id ?? "",
          });
        }

        // 2c. Server-side Plaid Link completion called by the Safari / browser page on onSuccess.
        // Authenticated by the single-use 24-byte sessionId stored in plaid_link_sessions.
        if (method === "POST" && pathname === "/plaid/complete") {
          const body = (await request.json().catch(() => ({}))) as {
            sessionId?: string;
            publicToken?: string;
            institutionId?: string;
            institutionName?: string;
          };

          const sessionId = (body.sessionId ?? "").trim();
          if (!sessionId) {
            return errorJson("sessionId is required.", 400);
          }

          const session = await env.DB.prepare("SELECT * FROM plaid_link_sessions WHERE session_id = ?")
            .bind(sessionId)
            .first<PlaidLinkSessionRow>();

          if (!session || new Date(session.expires_at).getTime() < Date.now()) {
            return errorJson("This bank connection session expired. Please start again from Duet.", 410, "SESSION_EXPIRED");
          }

          // Atomically claim the single-use session before exchanging so duplicate submits can never double-burn a Trial slot
          const claimed = await env.DB.prepare("DELETE FROM plaid_link_sessions WHERE session_id = ?")
            .bind(sessionId)
            .run();
          if ((claimed.meta?.changes ?? 0) === 0) {
            return errorJson("This bank connection session was already completed.", 409, "SESSION_ALREADY_USED");
          }

          const plaid = plaidFactory(env);

          if (session.mode === "update" && session.item_id) {
            const existingItem = await env.DB.prepare(
              "SELECT * FROM plaid_items WHERE item_id = ? AND household_id = ?"
            )
              .bind(session.item_id, session.household_id)
              .first<PlaidItemRow>();

            if (!existingItem) {
              return errorJson("Connected bank item not found for Update Mode.", 404);
            }

            await syncSinglePlaidItem(existingItem, env, plaid, { trigger: "update_mode" });
            return json({
              ok: true,
              mode: "update",
              itemId: existingItem.item_id,
              institutionName: existingItem.institution_name,
            });
          }

          const publicToken = (body.publicToken ?? "").trim();
          if (!publicToken) {
            return errorJson("publicToken is required to link a new bank.", 400);
          }

          const outcome = await exchangeAndStorePlaidItem({
            householdId: session.household_id,
            partnerRole: session.partner_role,
            publicToken,
            institutionId: body.institutionId ?? "",
            institutionName: body.institutionName ?? "Connected Bank",
            env,
            plaid,
          });

          if (!outcome.ok) {
            return errorJson(outcome.message, outcome.status, outcome.code, outcome.extra);
          }

          return json(
            {
              ok: true,
              mode: "new",
              itemId: outcome.item.item_id,
              institutionName: outcome.item.institution_name,
            },
            201
          );
        }

        // 3. Household Bootstrap (Phone 1 creates household & gets invite code for Phone 2)
        if (method === "POST" && pathname === "/api/households") {
          const body = (await request.json().catch(() => ({}))) as { signupSecret?: string };
          if (env.DUET_SIGNUP_SECRET) {
            const supplied = body.signupSecret ?? "";
            if (!timingSafeEqual(supplied, env.DUET_SIGNUP_SECRET)) {
              return errorJson("Invalid signup secret.", 403, "INVALID_SIGNUP_SECRET");
            }
          }

          const encKey = getEncryptionKey(env);
          const householdId = crypto.randomUUID();
          const syncToken = randomBase64Url(32);
          const tokenHash = await sha256Hex(syncToken);
          const inviteCode = generateInviteCode();
          const encryptedToken = await encryptSecret(syncToken, encKey);
          const nowIso = new Date().toISOString();

          await env.DB.batch([
            env.DB.prepare(
              `INSERT INTO households (id, invite_code, token_hash, workspace_json, workspace_version, updated_at, created_at)
               VALUES (?, ?, ?, NULL, 0, ?, ?)`
            ).bind(householdId, inviteCode, tokenHash, nowIso, nowIso),
            env.DB.prepare(
              `INSERT INTO household_invite_tokens (invite_code, household_id, encrypted_sync_token, created_at)
               VALUES (?, ?, ?, ?)`
            ).bind(inviteCode, householdId, encryptedToken, nowIso),
          ]);

          return json({ householdId, syncToken, inviteCode }, 201);
        }

        // 4. Household Pairing (Phone 2 enters invite code to join the same household)
        if (method === "POST" && pathname === "/api/households/join") {
          const body = (await request.json().catch(() => ({}))) as { inviteCode?: string };
          const code = (body.inviteCode ?? "").trim().toUpperCase();
          if (!code) {
            return errorJson("Invite code is required.", 400);
          }

          const row = await env.DB.prepare(
            "SELECT household_id, encrypted_sync_token FROM household_invite_tokens WHERE invite_code = ?"
          )
            .bind(code)
            .first<{ household_id: string; encrypted_sync_token: string }>();

          if (!row) {
            return errorJson("Invite code not found.", 404, "INVALID_INVITE_CODE");
          }

          const syncToken = await decryptSecret(row.encrypted_sync_token, getEncryptionKey(env));
          return json({
            householdId: row.household_id,
            syncToken,
            inviteCode: code,
          });
        }

        // 5. Plaid Webhook Listener (unauthenticated from Plaid servers; triggers background sync)
        if (method === "POST" && pathname === "/api/plaid/webhook") {
          const body = (await request.json().catch(() => ({}))) as {
            webhook_type?: string;
            webhook_code?: string;
            item_id?: string;
            error?: { error_message?: string };
          };

          if (body.item_id) {
            const item = await env.DB.prepare("SELECT * FROM plaid_items WHERE item_id = ?")
              .bind(body.item_id)
              .first<PlaidItemRow>();

            if (item) {
              if (
                body.webhook_code === "ITEM_LOGIN_REQUIRED" ||
                body.webhook_code === "PENDING_EXPIRATION"
              ) {
                await env.DB.prepare(
                  "UPDATE plaid_items SET status = 'login_required', error_message = ? WHERE item_id = ?"
                )
                  .bind(body.error?.error_message ?? "Bank login needs refresh", item.item_id)
                  .run();
              } else if (
                (body.webhook_type === "TRANSACTIONS" &&
                  (body.webhook_code === "SYNC_UPDATES_AVAILABLE" ||
                    body.webhook_code === "DEFAULT_UPDATE" ||
                    body.webhook_code === "INITIAL_UPDATE" ||
                    body.webhook_code === "HISTORICAL_UPDATE")) ||
                (body.webhook_type === "HOLDINGS" && body.webhook_code === "DEFAULT_UPDATE") ||
                (body.webhook_type === "INVESTMENTS_TRANSACTIONS" &&
                  (body.webhook_code === "DEFAULT_UPDATE" || body.webhook_code === "HISTORICAL_UPDATE"))
              ) {
                const plaid = plaidFactory(env);
                ctx.waitUntil(
                  syncSinglePlaidItem(item, env, plaid, { trigger: "webhook" }).catch(() => {
                    /* error already persisted on plaid_items row */
                  })
                );
              }
            }
          }

          return json({ received: true });
        }

        // === Authenticated Household Endpoints ===
        const household = await authenticateHousehold(request, env);
        if (!household) {
          return errorJson("Unauthorized — missing or invalid Bearer sync token.", 401, "UNAUTHORIZED");
        }

        // 6. Two-Phone Workspace Sync (GET)
        if (method === "GET" && pathname === "/api/sync/workspace") {
          return json({
            householdId: household.id,
            inviteCode: household.invite_code,
            version: household.workspace_version,
            updatedAt: household.updated_at,
            workspace: household.workspace_json ? JSON.parse(household.workspace_json) : null,
          });
        }

        // 7. Two-Phone Workspace Sync (PUT with optimistic concurrency control)
        if (method === "PUT" && pathname === "/api/sync/workspace") {
          const body = (await request.json().catch(() => null)) as {
            baseVersion?: number;
            workspace?: unknown;
          } | null;

          if (!body || !body.workspace || typeof body.workspace !== "object") {
            return errorJson("Request body must include workspace JSON.", 400);
          }

          const baseVersion = typeof body.baseVersion === "number" ? body.baseVersion : 0;
          if (household.workspace_version > 0 && baseVersion < household.workspace_version) {
            return errorJson("Remote workspace is newer; merge locally and retry.", 409, "VERSION_CONFLICT", {
              version: household.workspace_version,
              updatedAt: household.updated_at,
              workspace: household.workspace_json ? JSON.parse(household.workspace_json) : null,
            });
          }

          const nextVersion = household.workspace_version + 1;
          const nowIso = new Date().toISOString();
          const serialized = JSON.stringify(body.workspace);

          const updateResult = await env.DB.prepare(
            `UPDATE households
             SET workspace_json = ?, workspace_version = ?, updated_at = ?
             WHERE id = ? AND workspace_version = ?`
          )
            .bind(serialized, nextVersion, nowIso, household.id, household.workspace_version)
            .run();

          if ((updateResult.meta?.changes ?? 0) === 0) {
            const latest = await env.DB.prepare(
              "SELECT workspace_json, workspace_version, updated_at FROM households WHERE id = ?"
            )
              .bind(household.id)
              .first<Pick<HouseholdRow, "workspace_json" | "workspace_version" | "updated_at">>();
            return errorJson("Concurrent write conflict; merge and retry.", 409, "VERSION_CONFLICT", {
              version: latest?.workspace_version ?? household.workspace_version,
              updatedAt: latest?.updated_at ?? nowIso,
              workspace: latest?.workspace_json ? JSON.parse(latest.workspace_json) : null,
            });
          }

          return json({
            householdId: household.id,
            version: nextVersion,
            updatedAt: nowIso,
          });
        }

        // 8. List Connected Plaid Items & Trial Slot Usage
        if (method === "GET" && pathname === "/api/plaid/items") {
          const feed = await buildPlaidFeedPayload(household.id, env);
          return json({
            items: feed.items,
            usedTrialSlots: feed.usedTrialSlots,
            maxTrialSlots: feed.maxTrialSlots,
          });
        }

        // 9. Get Cached Plaid Feed (fast app-open refresh from webhook/cron data)
        if (method === "GET" && pathname === "/api/plaid/feed") {
          const feed = await buildPlaidFeedPayload(household.id, env);
          return json(feed);
        }

        // 10. Create Plaid Link Token (New Item OR Update Mode) + Hosted OAuth Session
        if (method === "POST" && pathname === "/api/plaid/link-token") {
          const body = (await request.json().catch(() => ({}))) as {
            partnerRole?: PartnerRole;
            itemId?: string;
          };

          const partnerRole: PartnerRole = body.partnerRole === "partnerB" ? "partnerB" : "partnerA";
          const plaid = plaidFactory(env);
          const origin = url.origin;
          const redirectUri = `${origin}/plaid/oauth-redirect`;
          const webhookUrl = `${origin}/api/plaid/webhook`;

          let accessToken: string | undefined;
          let mode: "new" | "update" = "new";
          let resolvedItemId: string | null = null;
          let additionalConsentedProducts: string[] | undefined;

          if (body.itemId) {
            const existingItem = await env.DB.prepare(
              "SELECT * FROM plaid_items WHERE item_id = ? AND household_id = ?"
            )
              .bind(body.itemId, household.id)
              .first<PlaidItemRow>();

            if (!existingItem) {
              return errorJson("Plaid item not found for Update Mode.", 404);
            }
            accessToken = await decryptSecret(existingItem.access_token_enc, getEncryptionKey(env));
            mode = "update";
            resolvedItemId = existingItem.item_id;

            // Inspect accounts & existing Plaid consent so Update Mode requests any missing
            // Investments or Transactions consent with 0 new Trial slots.
            const acctTypesRes = await env.DB.prepare(
              "SELECT DISTINCT lower(type) as acct_type FROM plaid_accounts WHERE item_id = ?"
            )
              .bind(existingItem.item_id)
              .all<{ acct_type: string }>();
            const acctTypes = new Set((acctTypesRes.results ?? []).map((r) => r.acct_type));
            const hasInv = acctTypes.has("investment");
            const hasDepOrCred = acctTypes.has("depository") || acctTypes.has("credit");

            const wantedProducts: string[] = [];
            let checkedItemConsent = false;
            if (plaid.getItem) {
              try {
                const itemInfo = await plaid.getItem(accessToken);
                const d = itemInfo.item;
                const alreadyConsented = new Set([
                  ...(d.consented_products ?? []),
                  ...(d.products ?? []),
                  ...(d.billed_products ?? []),
                ]);
                checkedItemConsent = true;
                if (hasInv && !alreadyConsented.has("investments")) {
                  wantedProducts.push("investments");
                }
                if (hasDepOrCred && !alreadyConsented.has("transactions")) {
                  wantedProducts.push("transactions");
                }
              } catch {
                // Fall back to DB heuristics below if /item/get fails
              }
            }
            if (!checkedItemConsent) {
              if (hasInv) wantedProducts.push("investments");
              if (
                hasDepOrCred &&
                (existingItem.error_message ?? "").toLowerCase().includes("transactions")
              ) {
                wantedProducts.push("transactions");
              }
            }
            if (wantedProducts.length > 0) {
              additionalConsentedProducts = wantedProducts;
            }
          } else {
            // Check free Trial Item cap before launching Plaid Link for a brand-new institution!
            const countRow = await env.DB.prepare(
              "SELECT COUNT(*) as cnt FROM plaid_items WHERE household_id = ?"
            )
              .bind(household.id)
              .first<{ cnt: number }>();
            const used = Number(countRow?.cnt ?? 0);
            const maxSlots = getTrialMaxItems(env);
            if (used >= maxSlots) {
              return errorJson(
                `Plaid Trial cap reached (${used}/${maxSlots} Items). Use Update Mode to refresh existing connections instead of linking new ones.`,
                409,
                "TRIAL_ITEM_CAP_REACHED"
              );
            }
          }

          const tokenResp = await plaid.createLinkToken({
            clientUserId: `${household.id}_${partnerRole}`,
            redirectUri,
            webhookUrl,
            accessToken,
            additionalConsentedProducts,
          });

          const sessionId = randomBase64Url(24);
          const now = Date.now();
          const expiresAt = new Date(now + 15 * 60 * 1000).toISOString();

          await env.DB.prepare(
            `INSERT INTO plaid_link_sessions (session_id, household_id, partner_role, mode, item_id, link_token, expires_at, created_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?)`
          )
            .bind(
              sessionId,
              household.id,
              partnerRole,
              mode,
              resolvedItemId,
              tokenResp.link_token,
              expiresAt,
              new Date(now).toISOString()
            )
            .run();

          return json({
            linkToken: tokenResp.link_token,
            expiration: tokenResp.expiration,
            sessionId,
            mode,
            launchUrl: `${origin}/plaid/link?session=${encodeURIComponent(sessionId)}`,
          });
        }

        // 11. Exchange Plaid Public Token (with Duplicate-Institution Guard + AES-256-GCM Encryption)
        if (method === "POST" && pathname === "/api/plaid/exchange") {
          const body = (await request.json().catch(() => ({}))) as {
            publicToken?: string;
            partnerRole?: PartnerRole;
            institutionId?: string;
            institutionName?: string;
          };

          if (!body.publicToken) {
            return errorJson("publicToken is required.", 400);
          }

          const partnerRole: PartnerRole = body.partnerRole === "partnerB" ? "partnerB" : "partnerA";
          const plaid = plaidFactory(env);
          const outcome = await exchangeAndStorePlaidItem({
            householdId: household.id,
            partnerRole,
            publicToken: body.publicToken,
            institutionId: body.institutionId ?? "",
            institutionName: body.institutionName ?? "Connected Bank",
            env,
            plaid,
          });

          if (!outcome.ok) {
            return errorJson(outcome.message, outcome.status, outcome.code, outcome.extra);
          }

          const feed = await buildPlaidFeedPayload(household.id, env);
          return json(
            {
              itemId: outcome.item.item_id,
              syncStats: outcome.syncStats,
              ...feed,
            },
            201
          );
        }

        // 12. Manual Sync Trigger (all connected items or a single itemId after Update Mode)
        if (method === "POST" && pathname === "/api/plaid/sync") {
          const body = (await request.json().catch(() => ({}))) as { itemId?: string };
          const itemsRes = body.itemId
            ? await env.DB.prepare(
                "SELECT * FROM plaid_items WHERE household_id = ? AND item_id = ?"
              )
                .bind(household.id, body.itemId)
                .all<PlaidItemRow>()
            : await env.DB.prepare("SELECT * FROM plaid_items WHERE household_id = ?")
                .bind(household.id)
                .all<PlaidItemRow>();

          const plaid = plaidFactory(env);
          const syncedItems: Array<{
            itemId: string;
            added: number;
            modified: number;
            removed: number;
            holdingsCount: number;
            txSyncStatus: string;
            txGetStatus: string;
            txRefreshStatus: string;
            invTxStatus: string;
            invTxRawCount: number;
          }> = [];
          const errors: Array<{ itemId: string; institutionName: string; message: string }> = [];

          for (const item of itemsRes.results ?? []) {
            try {
              const stats = await syncSinglePlaidItem(item, env, plaid, { trigger: "manual" });
              syncedItems.push({ itemId: item.item_id, ...stats });
            } catch (err) {
              errors.push({
                itemId: item.item_id,
                institutionName: item.institution_name,
                message: err instanceof Error ? err.message : String(err),
              });
            }
          }

          const feed = await buildPlaidFeedPayload(household.id, env);
          return json({ syncedItems, errors, ...feed });
        }

        return errorJson("Route not found.", 404, "NOT_FOUND");
      } catch (err) {
        if (err instanceof PlaidClientError) {
          return errorJson(err.message, err.status >= 400 ? err.status : 502, err.errorCode);
        }
        const message = err instanceof Error ? err.message : "Internal server error";
        return errorJson(message, 500, "INTERNAL_ERROR");
      }
    },

    async scheduled(_event: ScheduledEvent, env: Env, ctx: ExecutionContext): Promise<void> {
      const plaid = plaidFactory(env);
      const items = await env.DB.prepare(
        "SELECT * FROM plaid_items WHERE status = 'active'"
      ).all<PlaidItemRow>();

      const jobs = (items.results ?? []).map((item) =>
        syncSinglePlaidItem(item, env, plaid, { trigger: "cron" }).catch(() => {
          /* individual item failures are recorded on the plaid_items row */
        })
      );
      ctx.waitUntil(Promise.all(jobs));
    },
  };
}

export default createWorkerHandler();
