export interface Env {
  DB: D1Database;
  PLAID_ENV?: string; // "sandbox" | "production"
  PLAID_CLIENT_ID?: string;
  PLAID_SECRET?: string;
  /** 32-byte base64 key used to encrypt Plaid access_tokens and pairing tokens at rest (AES-256-GCM). */
  TOKEN_ENCRYPTION_KEY?: string;
  /** Optional shared passphrase required when calling POST /api/households to prevent public signups. */
  DUET_SIGNUP_SECRET?: string;
  /** Defaults to "10" for Plaid's free Trial tier. */
  PLAID_TRIAL_MAX_ITEMS?: string;
}

export type PartnerRole = "partnerA" | "partnerB";

export interface HouseholdRow {
  id: string;
  invite_code: string;
  token_hash: string;
  workspace_json: string | null;
  workspace_version: number;
  updated_at: string;
  created_at: string;
}

export interface PlaidItemRow {
  item_id: string;
  household_id: string;
  partner_role: PartnerRole;
  institution_id: string;
  institution_name: string;
  access_token_enc: string;
  cursor: string | null;
  status: "active" | "login_required" | "error";
  error_message: string | null;
  last_synced_at: string | null;
  created_at: string;
}

export interface PlaidAccountRow {
  account_id: string;
  item_id: string;
  household_id: string;
  partner_role: PartnerRole;
  institution_name: string;
  name: string;
  official_name: string | null;
  mask: string | null;
  type: string;
  subtype: string | null;
  current_balance: number;
  available_balance: number | null;
  credit_limit: number | null;
  iso_currency_code: string;
  updated_at: string;
}

export interface PlaidTransactionRow {
  transaction_id: string;
  item_id: string;
  account_id: string;
  household_id: string;
  partner_role: PartnerRole;
  pending_transaction_id: string | null;
  date: string;
  name: string;
  merchant_name: string | null;
  amount: number;
  pending: number;
  pfc_primary: string | null;
  pfc_detailed: string | null;
  removed: number;
  updated_at: string;
}

export interface PlaidHoldingRow {
  holding_key: string;
  item_id: string;
  account_id: string;
  household_id: string;
  partner_role: PartnerRole;
  security_id: string;
  symbol: string;
  name: string;
  security_type: string | null;
  security_subtype: string | null;
  quantity: number;
  institution_price: number;
  institution_value: number;
  cost_basis: number | null;
  iso_currency_code: string;
  updated_at: string;
}

export interface PlaidLinkSessionRow {
  session_id: string;
  household_id: string;
  partner_role: PartnerRole;
  mode: "new" | "update";
  item_id: string | null;
  link_token: string;
  expires_at: string;
  created_at: string;
}
