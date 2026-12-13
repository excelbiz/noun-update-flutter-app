CREATE TABLE IF NOT EXISTS nu_mobile_paper_views (
    wallet_user_id BIGINT UNSIGNED NOT NULL,
    paper_id BIGINT UNSIGNED NOT NULL,
    order_id BIGINT UNSIGNED NOT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (wallet_user_id, paper_id),
    UNIQUE KEY uq_mobile_paper_view_order (order_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
