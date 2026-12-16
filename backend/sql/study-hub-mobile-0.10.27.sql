-- Import in the existing website Study Hub database.
CREATE TABLE IF NOT EXISTS study_hub_mobile_links (
  central_account_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
  study_user_id BIGINT UNSIGNED NOT NULL UNIQUE,
  linked_email VARCHAR(191) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS study_hub_mobile_actions (
  user_id BIGINT UNSIGNED NOT NULL,
  request_id CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  module_id BIGINT UNSIGNED NOT NULL,
  response_json TEXT NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, request_id),
  KEY study_hub_mobile_action_time (created_at)
) ENGINE=InnoDB;
