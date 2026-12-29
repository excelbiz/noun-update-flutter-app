-- Central account database; apply after semester-learning.sql and companion.sql.
CREATE TABLE IF NOT EXISTS nu_mobile_workspace_periods (
 account_id BIGINT UNSIGNED NOT NULL, semester_key CHAR(6) NOT NULL,
 courses_json MEDIUMTEXT NOT NULL, outcomes_json MEDIUMTEXT NOT NULL,
 updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 PRIMARY KEY(account_id,semester_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
