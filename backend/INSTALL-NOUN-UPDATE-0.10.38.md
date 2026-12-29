# NOUN Update 0.10.38 — semester learning and website-triggered Android notifications

Use staging before production. Back up the current PHP files and all affected databases. This is a cumulative update from 0.10.36.

## Semester learning

Follow `docs/semester-learning-0.10.37.md` in the source archive, or the included `INSTALL-SEMESTER-LEARNING-0.10.37.md` in the manual cPanel package. Import `sql/semester-learning.sql` into Central Accounts and `sql/semester-learning-wallet.sql` into Central Wallet. Preserve existing wallet records and local credentials. The existing Mock Admin system setting controls the active semester. Configure the private MP4 directory, import courses, publish lectures and verify access.

## Automatic push

1. Import `sql/mobile-push-0.10.38.sql` into the **existing Central Account database**, not Mock or the wallet database.
2. Copy every changed public_html file to its matching location; preserve local configuration. For the supplied sidebar replacement, copy `notification-logout-sidebar.php` into the exact existing Power Space location after backing up the original.
3. In Power Space → Mobile App Management, enter the Android OneSignal App ID for the direct APK and, separately, for the Play edition if configured. In each matching OneSignal app, configure Firebase Cloud Messaging and the correct Android package. The app ID is public; the REST API key is private.
4. Copy `private-examples/mobile-push.example.php` as `/home/CPANEL_USER/nounupdate-private/mobile-push.php`, outside public_html. Use mode 0600 and configure the matching REST API key(s). Keep enabled=false at first. An optional OneSignal Android channel UUID can select a high-importance channel configured in the dashboard; do not enter the channel name. Android users can still mute notifications or disable pop-ups.
5. Run a **silent** baseline with a PHP 8.1+ CLI (PDO MySQL, cURL and mbstring installed). Replace CPANEL_USER and PHP executable path with your host's actual values.

       /usr/local/bin/php /home/CPANEL_USER/public_html/nu-mobile/push/run.php --baseline

   Review Power Space → Mobile Push Notifications. Each expected public source must show its successful baseline. Existing rows are never pushed by the scanner. A source that cannot be read is not initialized.
6. Set enabled=true in the private config. Add the following command under cPanel Cron Jobs, every minute (or your host's minimum supported interval):

       * * * * * /usr/local/bin/php /home/CPANEL_USER/public_html/nu-mobile/push/run.php >> /home/CPANEL_USER/nounupdate-private/mobile-push.log 2>&1

   Rotate the private log. Ensure the command is not externally callable. Apache denies web access to the worker directory.
7. Install the 0.10.38 direct test APK. Allow Android notifications. Enable general and exam notification preferences. Use OneSignal's test-device facilities with a single consented device first. Test a publish from Power Space with a staging project. Then confirm a new live publication reaches an opted-in device with the app in foreground, background and closed, and confirm an article opens when tapped. No broadcast was sent during development.

### Coverage

The worker reads the existing public news, blog, guides, scholarships, careers, mobile announcements and exam posts, course material catalogue, exam summary catalogue, published lecture videos, and eligible premium past questions when that service is enabled. Each newly visible record is queued once with deduplication, an idempotency UUID, category and opt-in filtering, bounded retries, and 24-hour expiration. Lecture replacements with a new asset key can produce a new publication event. Drafts and future publications are ignored according to the existing publication conditions. Titles are plain text and do not include protected lesson content. Legacy edits to an already-notified article are silent. Bulk uploads may legitimately create multiple notifications; batch uploads should be staged and monitored.

For upload handlers not included in the source, e.g. legacy free past-question or TMA archive upload forms, integrate the trusted server-only hook after a successfully committed, publicly available upload. Obtain the real Central Account PDO using the existing central-auth helper:

```php
require_once $root.'/nu-mobile/push/service.php';
// Stable, unique publication ID supplied by the actual committed record.
nu_push_enqueue(nu_auth_pdo(),'tma_upload',(string)$publishedId,
    'New TMA archive resource',$publicCourseLabel,
    ['target'=>'tma_archive'],'tmas');
```

Do not call it on drafts, failed uploads, unpublished rows, untrusted user submissions or a public endpoint. A hook event and a scanner event for the same publication should use the same source/key to avoid duplicate alerts. The source package does not include the actual legacy upload handlers, so those extra integrations cannot be verified or installed automatically. Never send a real test broadcast without operator approval.

### Troubleshooting

- No project configured: ensure the direct/Play App IDs match the private REST keys and the app's Firebase project. If an APK embeds an older ID via the GitHub repository variable, rebuild with the correct ID or remove the variable to use the server config.
- No source scan: check CLI path, cPanel cron, database access and migrations; do not expose the private log.
- No pop-up: Android notification permissions, Do Not Disturb, battery settings, the OneSignal channel importance and user preferences can affect visible delivery. Priority alone does not guarantee a heads-up notification.
- Accepted: OneSignal accepted the request; check provider delivery reports and a real device to verify display.
- Roll back by disabling the private push config and cron, restoring prior files, and retaining notification and financial records.

The 0.10.38 build is a direct test APK signed by CI for sideloading, separate from the signed production Play Store package. Production Play Billing, final Play signing and live website deployment remain separate.
