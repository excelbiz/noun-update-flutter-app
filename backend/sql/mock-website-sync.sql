-- Install in the existing website Mock question-bank database.
CREATE TABLE IF NOT EXISTS nu_mobile_mock_site_attempts (
    run_id CHAR(32) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
    website_attempt_id BIGINT UNSIGNED NULL UNIQUE,
    mock_user_id BIGINT UNSIGNED NOT NULL,
    question_count SMALLINT UNSIGNED NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
