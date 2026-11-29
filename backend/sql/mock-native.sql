-- Run against the existing Mock e-Exam database (NU_MOCK_DB_DSN).
-- Uses the existing question bank and activation rules without rewriting the website.
CREATE TABLE IF NOT EXISTS nu_mobile_mock_runs (
  id CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL PRIMARY KEY,
  account_id BIGINT UNSIGNED NOT NULL,
  active_account_id BIGINT UNSIGNED NULL UNIQUE,
  course_id BIGINT UNSIGNED NOT NULL,
  course_code VARCHAR(64) NOT NULL,
  course_title VARCHAR(255) NOT NULL,
  mode VARCHAR(10) NOT NULL,
  questions_json MEDIUMTEXT NOT NULL,
  answers_json MEDIUMTEXT NOT NULL,
  visited_json TEXT NOT NULL,
  current_index SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  started_at BIGINT UNSIGNED NOT NULL,
  deadline BIGINT UNSIGNED NULL,
  finished_at BIGINT UNSIGNED NULL,
  score SMALLINT UNSIGNED NULL,
  question_count SMALLINT UNSIGNED NOT NULL,
  KEY mobile_mock_history (account_id, finished_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
