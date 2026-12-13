CREATE TABLE IF NOT EXISTS nu_mobile_funding_requests (
    wallet_user_id BIGINT UNSIGNED NOT NULL,
    request_key VARCHAR(100) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    provider VARCHAR(32) NOT NULL,
    amount_minor BIGINT UNSIGNED NOT NULL,
    intent_reference VARCHAR(191) DEFAULT NULL,
    checkout_url VARCHAR(1000) DEFAULT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (wallet_user_id, request_key),
    UNIQUE KEY uq_mobile_funding_intent (intent_reference),
    KEY idx_mobile_funding_recent (wallet_user_id, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
