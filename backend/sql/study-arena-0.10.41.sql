-- Central Account database. Requires 0.10.39 semester workspace migration.
CREATE TABLE IF NOT EXISTS nu_arena_presence (
 account_id BIGINT UNSIGNED PRIMARY KEY, semester_key CHAR(6) NOT NULL, course_code VARCHAR(16) NOT NULL,
 edition VARCHAR(12) NOT NULL, alias VARCHAR(70) NOT NULL, seen INT UNSIGNED NOT NULL, KEY lobby(semester_key,course_code,edition,seen)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_arena_matches (
 id CHAR(32) PRIMARY KEY, semester_key CHAR(6) NOT NULL, course_code VARCHAR(16) NOT NULL,
 challenger BIGINT UNSIGNED NOT NULL, opponent BIGINT UNSIGNED NOT NULL, alias_a VARCHAR(70) NOT NULL, alias_b VARCHAR(70) NOT NULL,
 edition VARCHAR(12) NOT NULL, state ENUM('pending','playing','done','declined','expired') NOT NULL, created INT UNSIGNED NOT NULL, deadline INT UNSIGNED NOT NULL,
 questions_a MEDIUMTEXT NULL, questions_b MEDIUMTEXT NULL, score_a TINYINT UNSIGNED NULL, score_b TINYINT UNSIGNED NULL,
 answers_a TEXT NULL, answers_b TEXT NULL, rewardable TINYINT NOT NULL DEFAULT 0,
 KEY challenger_active(challenger,state,deadline), KEY opponent_active(opponent,state,deadline), KEY course_term(semester_key,course_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_arena_awards (
 match_id CHAR(32) NOT NULL, account_id BIGINT UNSIGNED NOT NULL, rival_id BIGINT UNSIGNED NOT NULL,
 semester_key CHAR(6) NOT NULL, course_code VARCHAR(16) NOT NULL, alias VARCHAR(70) NOT NULL,
 xp SMALLINT UNSIGNED NOT NULL, reward_xp SMALLINT UNSIGNED NOT NULL, day_key DATE NOT NULL,
 PRIMARY KEY(match_id,account_id), KEY user_term(account_id,semester_key), KEY reward_day(account_id,day_key),
 KEY rank_course(semester_key,course_code,account_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_arena_budgets (
 semester_key CHAR(6) PRIMARY KEY, budget_minor BIGINT UNSIGNED NOT NULL DEFAULT 0,
 enabled TINYINT NOT NULL DEFAULT 0, updated_by VARCHAR(80) NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_arena_claims (
 id CHAR(32) PRIMARY KEY, account_id BIGINT UNSIGNED NOT NULL, semester_key CHAR(6) NOT NULL,
 wallet_user_id BIGINT UNSIGNED NOT NULL, points INT UNSIGNED NOT NULL, amount_minor INT UNSIGNED NOT NULL,
 state ENUM('pending','approved','credited','declined') NOT NULL DEFAULT 'pending', created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 reviewed_by VARCHAR(80) NULL, review_reason VARCHAR(240) NULL, wallet_reference VARCHAR(191) NULL,
 KEY owner_term(account_id,semester_key,state), KEY budget_term(semester_key,state), KEY wallet_term(wallet_user_id,semester_key,state)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
