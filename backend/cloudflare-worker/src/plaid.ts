import type { Env } from "./types.ts";

export interface PlaidAccountAPI {
  account_id: string;
  name: string;
  official_name: string | null;
  mask: string | null;
  type: string;
  subtype: string | null;
  balances: {
    current: number | null;
    available: number | null;
    limit: number | null;
    iso_currency_code: string | null;
  };
}

export interface PlaidTransactionAPI {
  transaction_id: string;
  account_id: string;
  pending_transaction_id: string | null;
  date: string;
  name: string;
  merchant_name: string | null;
  amount: number;
  pending: boolean;
  personal_finance_category?: {
    primary?: string;
    detailed?: string;
  } | null;
}

export interface PlaidSyncResponseAPI {
  added: PlaidTransactionAPI[];
  modified: PlaidTransactionAPI[];
  removed: Array<{ transaction_id: string }>;
  next_cursor: string;
  has_more: boolean;
  transactions_update_status?: string;
}

export interface PlaidItemDetailsAPI {
  item_id: string;
  institution_id: string | null;
  products?: string[];
  billed_products?: string[];
  available_products?: string[];
  consented_products?: string[];
  update_type?: string | null;
  error?: PlaidAPIErrorBody | null;
}

export interface PlaidSecurityAPI {
  security_id: string;
  name: string | null;
  ticker_symbol: string | null;
  type: string | null;
  subtype: string | null;
  close_price: number | null;
  is_cash_equivalent?: boolean | null;
  iso_currency_code?: string | null;
}

export interface PlaidHoldingAPI {
  account_id: string;
  security_id: string;
  institution_price: number;
  institution_value: number;
  cost_basis: number | null;
  quantity: number;
  iso_currency_code?: string | null;
}

export interface PlaidInvestmentTransactionAPI {
  investment_transaction_id: string;
  account_id: string;
  security_id: string | null;
  date: string;
  name: string;
  quantity: number;
  amount: number;
  price: number;
  fees: number | null;
  type: string; // "buy" | "sell" | "cash" | "fee" | "transfer" | "cancel"
  subtype: string | null;
  iso_currency_code?: string | null;
}

export interface PlaidAPIErrorBody {
  error_type?: string;
  error_code?: string;
  error_message?: string;
  display_message?: string | null;
}

export class PlaidClientError extends Error {
  readonly status: number;
  readonly errorCode?: string;
  readonly errorType?: string;

  constructor(message: string, status: number, errorCode?: string, errorType?: string) {
    super(message);
    this.name = "PlaidClientError";
    this.status = status;
    this.errorCode = errorCode;
    this.errorType = errorType;
  }
}

export interface PlaidClient {
  createLinkToken(params: {
    clientUserId: string;
    redirectUri: string;
    webhookUrl: string;
    accessToken?: string;
    additionalConsentedProducts?: string[];
  }): Promise<{ link_token: string; expiration: string }>;

  exchangePublicToken(publicToken: string): Promise<{ access_token: string; item_id: string }>;

  getItem?(accessToken: string): Promise<{ item: PlaidItemDetailsAPI }>;

  getAccounts(accessToken: string): Promise<{
    accounts: PlaidAccountAPI[];
    item: { item_id: string; institution_id: string | null };
  }>;

  syncTransactions(
    accessToken: string,
    cursor?: string | null
  ): Promise<{
    added: PlaidTransactionAPI[];
    modified: PlaidTransactionAPI[];
    removedIds: string[];
    nextCursor: string;
    transactionsUpdateStatus?: string | null;
  }>;

  getTransactions?(
    accessToken: string,
    startDate: string,
    endDate: string
  ): Promise<{
    accounts: PlaidAccountAPI[];
    transactions: PlaidTransactionAPI[];
    totalTransactions: number;
  }>;

  refreshTransactions?(accessToken: string): Promise<void>;

  getInvestmentsHoldings?(accessToken: string): Promise<{
    accounts: PlaidAccountAPI[];
    holdings: PlaidHoldingAPI[];
    securities: PlaidSecurityAPI[];
  }>;

  getInvestmentsTransactions?(
    accessToken: string,
    startDate: string,
    endDate: string
  ): Promise<{
    accounts: PlaidAccountAPI[];
    investmentTransactions: PlaidInvestmentTransactionAPI[];
    securities: PlaidSecurityAPI[];
  }>;

  removeItem(accessToken: string): Promise<void>;
}

export function plaidBaseUrl(plaidEnv: string | undefined): string {
  switch ((plaidEnv ?? "sandbox").toLowerCase()) {
    case "production":
      return "https://production.plaid.com";
    case "development":
      return "https://development.plaid.com";
    default:
      return "https://sandbox.plaid.com";
  }
}

export function createPlaidClient(env: Env, fetchImpl: typeof fetch = fetch): PlaidClient {
  const base = plaidBaseUrl(env.PLAID_ENV);

  async function post<T>(path: string, body: Record<string, unknown>): Promise<T> {
    if (!env.PLAID_CLIENT_ID || !env.PLAID_SECRET) {
      throw new PlaidClientError(
        "Missing PLAID_CLIENT_ID or PLAID_SECRET Worker secrets. Set them with `npx wrangler secret put`.",
        503,
        "PLAID_NOT_CONFIGURED"
      );
    }

    const res = await fetchImpl(`${base}${path}`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "PLAID-CLIENT-ID": env.PLAID_CLIENT_ID,
        "PLAID-SECRET": env.PLAID_SECRET,
      },
      body: JSON.stringify(body),
    });

    const payload = (await res.json().catch(() => ({}))) as T & PlaidAPIErrorBody;
    if (!res.ok) {
      throw new PlaidClientError(
        payload.display_message || payload.error_message || `Plaid HTTP ${res.status}`,
        res.status,
        payload.error_code,
        payload.error_type
      );
    }
    return payload;
  }

  return {
    async createLinkToken({ clientUserId, redirectUri, webhookUrl, accessToken, additionalConsentedProducts }) {
      const requestBody: Record<string, unknown> = {
        client_name: "Duet",
        language: "en",
        country_codes: ["US"],
        user: { client_user_id: clientUserId },
        redirect_uri: redirectUri,
        webhook: webhookUrl,
      };

      if (accessToken) {
        // Update Mode: re-authenticates or adds consented products (e.g. Investments) on an existing Item with 0 new Trial slots.
        requestBody.access_token = accessToken;
        if (additionalConsentedProducts && additionalConsentedProducts.length > 0) {
          requestBody.additional_consented_products = additionalConsentedProducts;
        }
      } else {
        // Request Transactions for checking/credit cards + optional Investments for brokerages & Fidelity CMA/IRA/401k.
        requestBody.products = ["transactions"];
        requestBody.optional_products = ["investments"];
        requestBody.transactions = { days_requested: 90 };
      }

      return post<{ link_token: string; expiration: string }>("/link/token/create", requestBody);
    },

    async exchangePublicToken(publicToken) {
      return post<{ access_token: string; item_id: string }>("/item/public_token/exchange", {
        public_token: publicToken,
      });
    },

    async getItem(accessToken) {
      return post<{ item: PlaidItemDetailsAPI }>("/item/get", { access_token: accessToken });
    },

    async getAccounts(accessToken) {
      return post<{
        accounts: PlaidAccountAPI[];
        item: { item_id: string; institution_id: string | null };
      }>("/accounts/get", { access_token: accessToken });
    },

    async syncTransactions(accessToken, initialCursor) {
      // Per Plaid docs, if TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION occurs mid-loop,
      // restart the entire pagination pass from initialCursor.
      for (let attempt = 0; attempt < 3; attempt++) {
        let cursor = initialCursor && initialCursor.length > 0 ? initialCursor : undefined;
        const added: PlaidTransactionAPI[] = [];
        const modified: PlaidTransactionAPI[] = [];
        const removedIds: string[] = [];
        let transactionsUpdateStatus: string | null = null;

        try {
          // Guard against infinite loops; 25 pages covers 12,500+ transactions per sync.
          for (let page = 0; page < 25; page++) {
            const res = await post<PlaidSyncResponseAPI>("/transactions/sync", {
              access_token: accessToken,
              ...(cursor ? { cursor } : {}),
              count: 500,
            });
            added.push(...(res.added ?? []));
            modified.push(...(res.modified ?? []));
            for (const r of res.removed ?? []) {
              if (r.transaction_id) removedIds.push(r.transaction_id);
            }
            if (res.transactions_update_status) {
              transactionsUpdateStatus = res.transactions_update_status;
            }
            cursor = res.next_cursor;
            if (!res.has_more) break;
          }

          return {
            added,
            modified,
            removedIds,
            nextCursor: cursor ?? "",
            transactionsUpdateStatus,
          };
        } catch (err) {
          if (
            err instanceof PlaidClientError &&
            err.errorCode === "TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION" &&
            attempt < 2
          ) {
            continue;
          }
          throw err;
        }
      }

      return {
        added: [],
        modified: [],
        removedIds: [],
        nextCursor: initialCursor ?? "",
        transactionsUpdateStatus: null,
      };
    },

    async getTransactions(accessToken, startDate, endDate) {
      const allTx: PlaidTransactionAPI[] = [];
      let accounts: PlaidAccountAPI[] = [];
      let totalTransactions = 0;
      let offset = 0;

      for (let page = 0; page < 10; page++) {
        const res = await post<{
          accounts?: PlaidAccountAPI[];
          transactions?: PlaidTransactionAPI[];
          total_transactions?: number;
        }>("/transactions/get", {
          access_token: accessToken,
          start_date: startDate,
          end_date: endDate,
          options: { count: 500, offset },
        });
        if (page === 0) accounts = res.accounts ?? [];
        const batch = res.transactions ?? [];
        allTx.push(...batch);
        offset += batch.length;
        totalTransactions = res.total_transactions ?? offset;
        if (batch.length === 0 || offset >= totalTransactions) break;
      }

      return {
        accounts,
        transactions: allTx,
        totalTransactions,
      };
    },

    async refreshTransactions(accessToken) {
      await post("/transactions/refresh", { access_token: accessToken });
    },

    async getInvestmentsHoldings(accessToken) {
      const res = await post<{
        accounts?: PlaidAccountAPI[];
        holdings?: PlaidHoldingAPI[];
        securities?: PlaidSecurityAPI[];
      }>("/investments/holdings/get", { access_token: accessToken });
      return {
        accounts: res.accounts ?? [],
        holdings: res.holdings ?? [],
        securities: res.securities ?? [],
      };
    },

    async getInvestmentsTransactions(accessToken, startDate, endDate) {
      const allTx: PlaidInvestmentTransactionAPI[] = [];
      const securityMap = new Map<string, PlaidSecurityAPI>();
      let accounts: PlaidAccountAPI[] = [];
      let offset = 0;

      for (let page = 0; page < 10; page++) {
        const res = await post<{
          accounts?: PlaidAccountAPI[];
          investment_transactions?: PlaidInvestmentTransactionAPI[];
          securities?: PlaidSecurityAPI[];
          total_investment_transactions?: number;
        }>("/investments/transactions/get", {
          access_token: accessToken,
          start_date: startDate,
          end_date: endDate,
          options: { count: 500, offset },
        });
        if (page === 0) accounts = res.accounts ?? [];
        for (const sec of res.securities ?? []) {
          securityMap.set(sec.security_id, sec);
        }
        const batch = res.investment_transactions ?? [];
        allTx.push(...batch);
        offset += batch.length;
        const total = res.total_investment_transactions ?? offset;
        if (batch.length === 0 || offset >= total) break;
      }

      return {
        accounts,
        investmentTransactions: allTx,
        securities: Array.from(securityMap.values()),
      };
    },

    async removeItem(accessToken) {
      await post("/item/remove", { access_token: accessToken });
    },
  };
}
