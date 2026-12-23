-- Duet Cloudflare D1 Schema (Two-Phone Sync + Encrypted Plaid Proxy)

CREATE TABLE IF NOT EXISTS households (
    id TEXT PRIMARY KEY,
    invite_code TEXT UNIQUE NOT NULL,
    token_hash TEXT UNIQUE NOT NULL,
    workspace_json TEXT,
    workspace_version INTEGER NOT NULL DEFAULT 0,
    updated_at TEXT NOT NULL,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS household_invite_tokens (
    invite_code TEXT PRIMARY KEY,
    household_id TEXT NOT NULL,
    encrypted_sync_token TEXT NOT NULL,
    created_at TEXT NOT NULL,
    FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS plaid_items (
    item_id TEXT PRIMARY KEY,
    household_id TEXT NOT NULL,
    partner_role TEXT NOT NULL,
    institution_id TEXT NOT NULL,
    institution_name TEXT NOT NULL,
    access_token_enc TEXT NOT NULL,
    cursor TEXT,
    status TEXT NOT NULL DEFAULT 'active',
    error_message TEXT,
    last_synced_at TEXT,
    created_at TEXT NOT NULL,
    UNIQUE(household_id, partner_role, institution_id),
    FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS plaid_accounts (
    account_id TEXT PRIMARY KEY,
    item_id TEXT NOT NULL,
    household_id TEXT NOT NULL,
    partner_role TEXT NOT NULL,
    institution_name TEXT NOT NULL,
    name TEXT NOT NULL,
    official_name TEXT,
    mask TEXT,
    type TEXT NOT NULL,
    subtype TEXT,
    current_balance REAL NOT NULL DEFAULT 0,
    available_balance REAL,
    credit_limit REAL,
    iso_currency_code TEXT NOT NULL DEFAULT 'USD',
    updated_at TEXT NOT NULL,
    FOREIGN KEY (item_id) REFERENCES plaid_items(item_id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS plaid_transactions (
    transaction_id TEXT PRIMARY KEY,
    item_id TEXT NOT NULL,
    account_id TEXT NOT NULL,
    household_id TEXT NOT NULL,
    partner_role TEXT NOT NULL,
    pending_transaction_id TEXT,
    date TEXT NOT NULL,
    name TEXT NOT NULL,
    merchant_name TEXT,
    amount REAL NOT NULL,
    pending INTEGER NOT NULL DEFAULT 0,
    pfc_primary TEXT,
    pfc_detailed TEXT,
    removed INTEGER NOT NULL DEFAULT 0,
    updated_at TEXT NOT NULL,
    FOREIGN KEY (item_id) REFERENCES plaid_items(item_id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_plaid_tx_household ON plaid_transactions(household_id, removed, date DESC);
CREATE INDEX IF NOT EXISTS idx_plaid_accounts_household ON plaid_accounts(household_id);

CREATE TABLE IF NOT EXISTS plaid_link_sessions (
    session_id TEXT PRIMARY KEY,
    household_id TEXT NOT NULL,
    partner_role TEXT NOT NULL,
    mode TEXT NOT NULL,
    item_id TEXT,
    link_token TEXT NOT NULL,
    expires_at TEXT NOT NULL,
    created_at TEXT NOT NULL,
    FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE
);
