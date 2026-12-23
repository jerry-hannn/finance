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
  }): Promise<{ link_token: string; expiration: string }>;

  exchangePublicToken(publicToken: string): Promise<{ access_token: string; item_id: string }>;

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
    async createLinkToken({ clientUserId, redirectUri, webhookUrl, accessToken }) {
      const requestBody: Record<string, unknown> = {
        client_name: "Duet",
        language: "en",
        country_codes: ["US"],
        user: { client_user_id: clientUserId },
        redirect_uri: redirectUri,
        webhook: webhookUrl,
      };

      if (accessToken) {
        // Update Mode: re-authenticates an existing Item without consuming a new Plaid Trial slot.
        requestBody.access_token = accessToken;
      } else {
        requestBody.products = ["transactions"];
        requestBody.transactions = { days_requested: 90 };
      }

      return post<{ link_token: string; expiration: string }>("/link/token/create", requestBody);
    },

    async exchangePublicToken(publicToken) {
      return post<{ access_token: string; item_id: string }>("/item/public_token/exchange", {
        public_token: publicToken,
      });
    },

    async getAccounts(accessToken) {
      return post<{
        accounts: PlaidAccountAPI[];
        item: { item_id: string; institution_id: string | null };
      }>("/accounts/get", { access_token: accessToken });
    },

    async syncTransactions(accessToken, initialCursor) {
      let cursor = initialCursor ?? undefined;
      const added: PlaidTransactionAPI[] = [];
      const modified: PlaidTransactionAPI[] = [];
      const removedIds: string[] = [];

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
        cursor = res.next_cursor;
        if (!res.has_more) break;
      }

      return {
        added,
        modified,
        removedIds,
        nextCursor: cursor ?? "",
      };
    },

    async removeItem(accessToken) {
      await post("/item/remove", { access_token: accessToken });
    },
  };
}
