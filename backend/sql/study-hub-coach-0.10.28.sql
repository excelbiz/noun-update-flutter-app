-- Run this in the existing Study Hub database after its 0.10.27 mobile migration.
-- No seed lessons, subscription changes, or existing table changes.
CREATE TABLE IF NOT EXISTS study_hub_coach_settings (
  id TINYINT UNSIGNED PRIMARY KEY,
  course_code VARCHAR(12) CHARACTER SET ascii COLLATE ascii_bin NOT NULL DEFAULT '',
  sample_module_id BIGINT UNSIGNED NULL,
  enabled TINYINT NOT NULL DEFAULT 0,
  monthly_cap_microusd BIGINT UNSIGNED NOT NULL DEFAULT 0
) ENGINE=InnoDB;

INSERT IGNORE INTO study_hub_coach_settings (id) VALUES (1);

CREATE TABLE IF NOT EXISTS study_hub_coach_revisions (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  module_id BIGINT UNSIGNED NOT NULL,
  content_json MEDIUMTEXT NOT NULL,
  clip_key CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL,
  created_by BIGINT UNSIGNED NOT NULL,
  approved_by BIGINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  approved_at DATETIME NULL,
  KEY coach_module_revisions (module_id,id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS study_hub_coach_publication (
  module_id BIGINT UNSIGNED PRIMARY KEY,
  revision_id BIGINT UNSIGNED NOT NULL,
  published_by BIGINT UNSIGNED NOT NULL,
  published_at DATETIME NOT NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS study_hub_coach_clips (
  clip_key CHAR(64) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
  profile VARCHAR(160) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  source ENUM('recording','azure') NOT NULL,
  state ENUM('queued','running','ready','uncertain') NOT NULL,
  script_text TEXT NULL,
  billable_chars INT UNSIGNED NOT NULL DEFAULT 0,
  cost_microusd BIGINT UNSIGNED NOT NULL DEFAULT 0,
  budget_month CHAR(7) CHARACTER SET ascii COLLATE ascii_bin NULL,
  file_sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL,
  file_bytes INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  attempted_at DATETIME NULL,
  KEY coach_job_queue (state,created_at),
  KEY coach_budget (budget_month,state)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS study_hub_coach_events (
  event_date DATE NOT NULL,
  course_code VARCHAR(12) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  sample_starts INT UNSIGNED NOT NULL DEFAULT 0,
  completions INT UNSIGNED NOT NULL DEFAULT 0,
  audio_downloads INT UNSIGNED NOT NULL DEFAULT 0,
  app_plays INT UNSIGNED NOT NULL DEFAULT 0,
  return_visits INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (event_date,course_code)
) ENGINE=InnoDB;
