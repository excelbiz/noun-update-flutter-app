-- Run once in the database returned by includes/central-auth.php / nu_auth_pdo().
-- Only installs the account-owned avatar store. Does not modify existing records.
CREATE TABLE IF NOT EXISTS nu_mobile_profile_photos (
  account_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
  revision CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  photo_jpeg MEDIUMBLOB NOT NULL,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_nu_mobile_photo_account FOREIGN KEY (account_id) REFERENCES nu_accounts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
