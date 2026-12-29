# NOUN Update 0.10.37 — semester learning integration

## Scope

This source continues 0.10.36. It adds a semester course selector, a private MP4 library, ₦7,000 wallet activation, per-lesson knowledge checks, private offline saving, missing-resource requests and Power Space controls. Recent chat messages support reactions. The existing Study Hub screens remain accessible for prior activities.

The authoritative active semester is the Mock admin database's `settings.current_semester`. The app fetches it on opening the semester screen and on foreground refresh. Timetable and assessment API routes also read that setting. There is no automatic device-date rollover. The existing Mock admin page remains the place to change the semester.

## Deployment order

1. Back up the relevant databases and current PHP files. Deploy to staging first.
2. Import `backend/sql/semester-learning.sql` into the Central Account database used by `nu_auth_pdo()`.
3. Import `backend/sql/semester-learning-wallet.sql` into the Central Wallet database used by `nu_cwallet_pdo()`. These may be different databases. Both must use InnoDB. The wallet entitlement and debit share one transaction.
4. Copy the changed `backend/public_html/` files to their corresponding locations under `public_html/`. Keep the existing website's account, wallet, Mock, Study Hub and Power Space helpers installed. Do not replace local configuration or credentials.
5. Confirm the existing mobile bootstrap can connect to the Mock database through its `mock_db` configuration or `NU_MOCK_DB_*` environment variables. The database user needs SELECT access to `settings`. The setting must be a key such as `2027_1`.
6. Create a private directory outside every web document root, writable by PHP. Set `NU_LEARNING_VIDEO_DIR` to its absolute path in the PHP environment or the existing private .noun-summary.env file read by mobile bootstrap. Back up this directory separately. Use restrictive permissions and ensure sufficient free space. Set appropriate PHP upload/post size and timeout limits for the files you will upload. The form limits uploads to 1 GB.
7. Open Power Space → Mobile App Management → Semester Study Hub and lecture videos. Import course_code,title CSV rows or add courses individually. Upload MP4 files as drafts, preview and publish. Add optional knowledge checks. Replacing a lesson returns it to draft and preserves its ID. Old private files require manual retention/cleanup after confirming they are no longer referenced.
8. Change the semester in the existing Mock admin's System Settings. Verify the actual location of mock_admin.php if it differs from /mock_admin.php. The new controls read that database directly.
9. Build and test the Flutter app using the existing GitHub Actions workflow or the local Flutter toolchain. Follow README.md for generated Android runner configuration. The source archive does not include a compiled APK or AAB.

## Payment and entitlement

Direct-edition activation uses the existing Central Wallet and debits ₦7,000 once per account and semester. The purchase transaction locks the wallet row, checks existing access, records the order and inserts the entitlement. The new semester has a separate entitlement. Switching semesters does not delete old purchases. A concurrent change of the Mock setting and a wallet transaction span separate databases, so a change during checkout may require admin reconciliation.

Power Space can grant a semester after independently verifying an existing payment or approving complimentary access. Record the verification reference or reason. The grant form does not verify payment automatically. Existing 30-day purchases retain their original records. New mobile monthly purchases are disabled. The existing website's own payment pages have not been changed by this package.

The Play edition remains consumption-only for this feature. Google Play Billing and automatic Play purchase verification are not implemented. Do not advertise in-app purchase in the Play edition. For Play checkout, integrate and test Billing and server verification before enabling it.

## Video and offline limitations

This first implementation uses private local MP4 storage and authenticated HTTP range streaming. It does not integrate Bunny Stream or Cloudflare Stream. Measure bandwidth, concurrent streams and disk usage before a public rollout. A CDN or managed video service may be needed for scale.

Offline files are stored in app-private storage with account-scoped metadata in secure storage. They are not DRM-encrypted. Offline access is checked against a 72-hour lease from the last online verification. A disconnected device cannot immediately learn about a revoked entitlement or semester change. Device-clock manipulation and a compromised device can bypass this local check. Interrupted downloads restart. Test with real Android devices, slow connections and low storage.

## Existing Study Hub and community

The mobile Study Hub bridge recognises the new semester entitlement for native learning paths when the student has linked a Study Hub profile. It restricts native paths to selected courses. Some legacy website-backed tools still require their original membership and return a setup message for semester-only accounts. Complete their migration before advertising all legacy features as included in ₦7,000. The website's own Study Hub API and checkout need a separate integration with the semester entitlement. Existing legacy records are preserved.

Chat reactions sync for the most recent 80 messages per conversation on the existing refresh cycle. Existing replies, media, voice notes, reporting and blocking remain in place. This release does not add end-to-end encryption, server-side message editing or full WhatsApp parity.

## Release verification

Run PHP lint on all changed PHP files, then `php backend/tests/semester-learning.php`. Run `python3 backend/tests/semester-learning-contract.py` for static wiring checks. Run `flutter analyze --no-fatal-infos` and `flutter test` with the existing project's supported Flutter/Dart versions.

On staging, verify two accounts cannot access each other's private lessons, unselected courses, unpublished videos or another account's downloads. Test duplicate and interrupted purchases, insufficient funds, a semester switch during checkout, old purchases, admin CSRF protection, admin preview, uploads, network range requests, offline playback after restart and expiry. Check chat reporting and blocking with two accounts. Verify app foreground refresh after changing the Mock admin setting. Verify timetable availability for the new semester before rollout.

Rollback by restoring the previous app and PHP files. Preserve the new tables and wallet orders for reconciliation. Do not delete or manually rewrite financial records.
