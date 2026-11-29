-- Run in the existing central wallet database (nu_cwallet_pdo()).
-- Additive only: the current account, balance, orders and ledger stay in place.
CREATE TABLE IF NOT EXISTS nu_mobile_exam_quotes (
    id CHAR(32) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
    account_id BIGINT UNSIGNED NOT NULL,
    wallet_user_id BIGINT UNSIGNED NOT NULL,
    items_json JSON NOT NULL,
    subtotal_minor BIGINT UNSIGNED NOT NULL,
    fee_minor BIGINT UNSIGNED NOT NULL,
    total_minor BIGINT UNSIGNED NOT NULL,
    expires_at DATETIME NOT NULL,
    KEY account_expiry(account_id,expires_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS nu_mobile_exam_items (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id BIGINT UNSIGNED NOT NULL,
    account_id BIGINT UNSIGNED NOT NULL,
    file_id BIGINT UNSIGNED NOT NULL,
    name VARCHAR(255) NOT NULL,
    file_path TEXT NOT NULL,
    price_minor BIGINT UNSIGNED NOT NULL,
    UNIQUE KEY account_file(account_id,file_id),
    KEY account_order(account_id,order_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS nu_mobile_course_access (
    account_id BIGINT UNSIGNED NOT NULL,
    course_code VARCHAR(20) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    order_id BIGINT UNSIGNED NOT NULL,
    PRIMARY KEY(account_id,course_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS nu_mobile_course_progress (
    account_id BIGINT UNSIGNED NOT NULL,
    course_code VARCHAR(20) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    source_hash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    prompt_version VARCHAR(50) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    last_revealed_section INT NOT NULL,
    PRIMARY KEY(account_id,course_code,source_hash,prompt_version)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS nu_mobile_study_rate (
    account_id BIGINT UNSIGNED NOT NULL,
    scope VARCHAR(24) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    window_id INT UNSIGNED NOT NULL,
    hits INT UNSIGNED NOT NULL,
    PRIMARY KEY(account_id,scope)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
