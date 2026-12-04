-- Install in the central account database used by Mobile App Management.
CREATE TABLE IF NOT EXISTS nu_mobile_editorial_posts (
    id INT UNSIGNED NOT NULL AUTO_INCREMENT,
    channel ENUM('announcements','exams') NOT NULL,
    title VARCHAR(180) NOT NULL,
    body TEXT NOT NULL,
    source_url VARCHAR(2048) NULL,
    image_url VARCHAR(1024) NULL,
    published_at DATETIME NULL,
    updated_at DATETIME NOT NULL,
    revision INT UNSIGNED NOT NULL DEFAULT 1,
    PRIMARY KEY (id),
    KEY published_channel (channel, published_at, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
