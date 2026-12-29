-- Import into the existing Central Account database.
CREATE TABLE IF NOT EXISTS nu_mobile_push_sources (
 source VARCHAR(40) PRIMARY KEY, initialized_at DATETIME NOT NULL, checked_at DATETIME NOT NULL,
 last_error VARCHAR(160) NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_mobile_push_events (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, source VARCHAR(40) NOT NULL,
 publication_key VARCHAR(128) NOT NULL, title VARCHAR(180) NOT NULL,
 body VARCHAR(240) NOT NULL, data_json TEXT NOT NULL, preference VARCHAR(20) NOT NULL,
 baseline TINYINT NOT NULL DEFAULT 0, created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 UNIQUE KEY once_per_publication(source,publication_key), KEY recent_events(baseline,created_at,id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_mobile_push_deliveries (
 event_id BIGINT UNSIGNED NOT NULL, app_id CHAR(36) NOT NULL,
 request_id CHAR(36) NOT NULL, status VARCHAR(20) NOT NULL DEFAULT 'pending',
 attempts INT UNSIGNED NOT NULL DEFAULT 0, next_attempt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 provider_id VARCHAR(64) NULL, last_error VARCHAR(160) NULL,
 PRIMARY KEY(event_id,app_id), UNIQUE KEY request_once(request_id), KEY retry_due(status,next_attempt)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
