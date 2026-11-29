-- Run in the existing Central Wallet database used by nu_cwallet_pdo().
CREATE TABLE IF NOT EXISTS nu_mobile_premium_subscriptions (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, account_id BIGINT UNSIGNED NOT NULL,
 plan_id VARCHAR(50) NOT NULL, status VARCHAR(30) NOT NULL,
 started_at DATETIME NOT NULL, expires_at DATETIME NOT NULL,
 regular_price_minor BIGINT UNSIGNED NOT NULL, amount_paid_minor BIGINT UNSIGNED NOT NULL,
 currency CHAR(3) NOT NULL DEFAULT 'NGN', payment_provider VARCHAR(40) NULL,
 payment_reference VARCHAR(191) NULL, promotion_id VARCHAR(100) NULL,
 auto_renew TINYINT NOT NULL DEFAULT 0, created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 UNIQUE KEY provider_reference(payment_provider,payment_reference),
 KEY account_access(account_id,status,expires_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
