-- Import into the Central Wallet database (nu_cwallet_pdo).
-- Wallet debit and entitlement insert must share this database transaction.
CREATE TABLE IF NOT EXISTS nu_learning_terms (
 account_id BIGINT UNSIGNED NOT NULL, semester_key CHAR(6) NOT NULL,
 order_id BIGINT UNSIGNED NULL, source VARCHAR(24) NOT NULL,
 activated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 granted_by VARCHAR(80) NULL, note VARCHAR(240) NULL,
 PRIMARY KEY(account_id,semester_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
