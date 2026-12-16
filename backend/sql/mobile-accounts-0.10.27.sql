-- Import in the existing Central Account database.
CREATE TABLE IF NOT EXISTS nu_mobile_referral_codes (
  account_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
  code CHAR(12) CHARACTER SET ascii COLLATE ascii_bin NOT NULL UNIQUE,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS nu_mobile_referrals (
  invited_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
  inviter_id BIGINT UNSIGNED NOT NULL,
  status ENUM('pending','approved','credited','declined') NOT NULL DEFAULT 'pending',
  reward_minor INT UNSIGNED NULL,
  reviewed_by BIGINT UNSIGNED NULL,
  wallet_reference VARCHAR(191) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  KEY referral_inviter (inviter_id, created_at),
  KEY referral_status (status, created_at)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS nu_mobile_deletion_requests (
  account_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
  status ENUM('requested','processing','completed') NOT NULL DEFAULT 'requested',
  reviewed_by BIGINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  KEY deletion_status (status, created_at)
) ENGINE=InnoDB;
