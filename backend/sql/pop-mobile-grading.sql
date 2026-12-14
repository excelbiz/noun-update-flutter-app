-- Run in the website POP database containing ai_question_cache and user_exam_history.
CREATE TABLE IF NOT EXISTS nu_mobile_pop_submissions (
    account_id BIGINT UNSIGNED NOT NULL,
    request_key CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    fingerprint CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    result_json JSON NULL,
    last_attempt_at DATETIME NOT NULL,
    PRIMARY KEY (account_id, request_key),
    KEY recent_account (account_id, last_attempt_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_mobile_pop_preparation_limits (
    account_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
    window_hour BIGINT UNSIGNED NOT NULL,
    requests INT UNSIGNED NOT NULL DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_mobile_pop_papers (
    id VARCHAR(80) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
    course_code VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    difficulty VARCHAR(12) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    paper_json JSON NOT NULL,
    created_at DATETIME NOT NULL,
    KEY recent_course (course_code, difficulty, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
