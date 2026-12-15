-- Run in the Central Account database. Existing records and tables are preserved.
CREATE TABLE IF NOT EXISTS nu_mobile_support_events (
    reference CHAR(23) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
    account_id BIGINT UNSIGNED NOT NULL,
    category VARCHAR(24) CHARACTER SET ascii NOT NULL,
    screen VARCHAR(47) CHARACTER SET ascii NOT NULL,
    app_version VARCHAR(11) CHARACTER SET ascii NOT NULL,
    initiated_at DATETIME NOT NULL,
    KEY support_account_time (account_id, initiated_at),
    KEY support_recent (initiated_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
