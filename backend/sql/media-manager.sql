-- Import into the CENTRAL ACCOUNT database (nu_auth_pdo), NOT the Power Space or wallet DB.
-- Requires the existing nu_learning_videos table from semester-learning.sql.
CREATE TABLE IF NOT EXISTS nu_media_stream_videos (
 video_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
 stream_uid CHAR(32) NOT NULL UNIQUE,
 state VARCHAR(24) NOT NULL DEFAULT 'pending',
 upload_url TEXT NULL,
 source_bytes BIGINT UNSIGNED NULL,
 source_name VARCHAR(255) NULL,
 duration_seconds DECIMAL(12,3) NULL,
 updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 CONSTRAINT fk_media_stream_lesson FOREIGN KEY (video_id) REFERENCES nu_learning_videos(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS nu_mobile_media_photos (
 id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
 asset_key CHAR(64) NOT NULL UNIQUE,
 title VARCHAR(240) NOT NULL,
 caption VARCHAR(1000) NOT NULL DEFAULT '',
 mime VARCHAR(32) NOT NULL,
 published TINYINT NOT NULL DEFAULT 0,
 created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 KEY public_feed(published,id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
