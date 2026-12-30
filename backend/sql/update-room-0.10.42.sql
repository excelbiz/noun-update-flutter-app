-- Central Account database; additive, no chat history changes.
CREATE TABLE IF NOT EXISTS nu_update_room_presence (
 account_id BIGINT UNSIGNED PRIMARY KEY, display_name VARCHAR(80) NOT NULL,
 seen INT UNSIGNED NOT NULL, KEY recent(seen)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
