-- Import into the Central Account database (nu_auth_pdo).
CREATE TABLE IF NOT EXISTS nu_learning_courses (
 course_code VARCHAR(16) PRIMARY KEY, title VARCHAR(240) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_learning_enrolments (
 account_id BIGINT UNSIGNED NOT NULL, semester_key CHAR(6) NOT NULL,
 course_code VARCHAR(16) NOT NULL, created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 PRIMARY KEY(account_id,semester_key,course_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_learning_videos (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, course_code VARCHAR(16) NOT NULL,
 module_number INT NOT NULL, unit_number INT NOT NULL, title VARCHAR(240) NOT NULL,
 asset_key CHAR(64) NOT NULL, offline_allowed TINYINT NOT NULL DEFAULT 1,
 published TINYINT NOT NULL DEFAULT 0, updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 UNIQUE KEY lesson(course_code,module_number,unit_number), KEY published_course(published,course_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_learning_requests (
 account_id BIGINT UNSIGNED NOT NULL, semester_key CHAR(6) NOT NULL,
 course_code VARCHAR(16) NOT NULL, resource_type VARCHAR(30) NOT NULL,
 created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 PRIMARY KEY(account_id,semester_key,course_code,resource_type)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS nu_learning_checks (
 video_id BIGINT UNSIGNED PRIMARY KEY, question TEXT NOT NULL,
 options_json TEXT NOT NULL, correct_index INT NOT NULL, explanation TEXT NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
CREATE TABLE IF NOT EXISTS nu_learning_check_results (
 account_id BIGINT UNSIGNED NOT NULL, semester_key CHAR(6) NOT NULL,
 video_id BIGINT UNSIGNED NOT NULL, best_correct TINYINT NOT NULL,
 updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 PRIMARY KEY(account_id,semester_key,video_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
