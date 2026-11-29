-- Import into the existing content database used by the mobile timetable API.
-- The requested exceptions are initial configuration, pending semester verification.
CREATE TABLE IF NOT EXISTS nu_mobile_academic_revisions (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    admin_id BIGINT UNSIGNED NULL,
    reason VARCHAR(250) NOT NULL,
    restored_from BIGINT UNSIGNED NULL,
    published_at DATETIME NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS nu_mobile_academic_head (
    id TINYINT UNSIGNED NOT NULL PRIMARY KEY,
    revision_id BIGINT UNSIGNED NOT NULL,
    FOREIGN KEY (revision_id) REFERENCES nu_mobile_academic_revisions(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS nu_mobile_academic_rules (
    revision_id BIGINT UNSIGNED NOT NULL,
    rule_key CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    course_code VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    component_key VARCHAR(40) NOT NULL,
    format VARCHAR(32) NOT NULL,
    scope VARCHAR(16) NOT NULL,
    semester CHAR(6) NOT NULL DEFAULT '',
    programme VARCHAR(360) NOT NULL DEFAULT '',
    faculty VARCHAR(360) NOT NULL DEFAULT '',
    course_level SMALLINT UNSIGNED NULL,
    source_url VARCHAR(1000) NULL,
    PRIMARY KEY (revision_id,rule_key),
    KEY revision_course (revision_id,course_code),
    FOREIGN KEY (revision_id) REFERENCES nu_mobile_academic_revisions(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

START TRANSACTION;
INSERT IGNORE INTO nu_mobile_academic_revisions (id,admin_id,reason,published_at)
VALUES (1,NULL,'Initial examination exceptions supplied by NOUN Update for verification',UTC_TIMESTAMP());
INSERT IGNORE INTO nu_mobile_academic_rules (revision_id,rule_key,course_code,component_key,format,scope)
SELECT 1,SHA2(code,256),code,'theory',assessment,'exception' FROM (
    SELECT 'CLL203' AS code,'pop' AS assessment UNION ALL SELECT 'CLL231','pop'
    UNION ALL SELECT 'CLL232','pop' UNION ALL SELECT 'CLL233','pop' UNION ALL SELECT 'CLL234','pop'
    UNION ALL SELECT 'JIL100','pop' UNION ALL SELECT 'JIL111','pop' UNION ALL SELECT 'JIL112','pop'
    UNION ALL SELECT 'JIL211','pop' UNION ALL SELECT 'GST302','e_exam'
    UNION ALL SELECT 'NOU707','e_exam' UNION ALL SELECT 'NOU807','e_exam'
) AS initial_rules;
INSERT IGNORE INTO nu_mobile_academic_head (id,revision_id) VALUES (1,1);
COMMIT;
