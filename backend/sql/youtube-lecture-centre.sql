-- Import into the CENTRAL ACCOUNT database used by nu_auth_pdo().
-- Additive migration. Existing website YouTube/podcast rows and paid lessons are not changed.
CREATE TABLE IF NOT EXISTS nu_youtube_catalog (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    youtube_id CHAR(11) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    category VARCHAR(20) NOT NULL,
    course_code VARCHAR(16) NULL,
    module_number SMALLINT UNSIGNED NULL,
    unit_number SMALLINT UNSIGNED NULL,
    title VARCHAR(240) NOT NULL,
    caption VARCHAR(1000) NOT NULL DEFAULT '',
    website_enabled TINYINT UNSIGNED NOT NULL DEFAULT 1,
    mobile_enabled TINYINT UNSIGNED NOT NULL DEFAULT 1,
    published TINYINT UNSIGNED NOT NULL DEFAULT 0,
    created_by VARCHAR(80) NOT NULL,
    updated_by VARCHAR(80) NOT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY youtube_video (youtube_id),
    KEY public_web (published,website_enabled,category,id),
    KEY public_app (published,mobile_enabled,category,id),
    KEY course_lectures (course_code,module_number,unit_number,id),
    KEY recent (updated_at,id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
