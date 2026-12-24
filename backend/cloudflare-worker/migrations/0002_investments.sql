-- Duet Cloudflare D1 Migration 0002: Plaid Investments Holdings Support
-- Adds cached holdings storage for brokerage/retirement accounts (e.g. Fidelity Roth IRA, 401k, CMA).

CREATE TABLE IF NOT EXISTS plaid_holdings (
    holding_key TEXT PRIMARY KEY,
    item_id TEXT NOT NULL,
    account_id TEXT NOT NULL,
    household_id TEXT NOT NULL,
    partner_role TEXT NOT NULL,
    security_id TEXT NOT NULL,
    symbol TEXT NOT NULL,
    name TEXT NOT NULL,
    security_type TEXT,
    security_subtype TEXT,
    quantity REAL NOT NULL DEFAULT 0,
    institution_price REAL NOT NULL DEFAULT 0,
    institution_value REAL NOT NULL DEFAULT 0,
    cost_basis REAL,
    iso_currency_code TEXT NOT NULL DEFAULT 'USD',
    updated_at TEXT NOT NULL,
    FOREIGN KEY (item_id) REFERENCES plaid_items(item_id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_plaid_holdings_household ON plaid_holdings(household_id);
CREATE INDEX IF NOT EXISTS idx_plaid_holdings_item ON plaid_holdings(item_id);
