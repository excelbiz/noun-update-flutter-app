# NOUN Update 0.10.35

## Upload the cPanel update first

Back up the four PHP files listed in `CHANGES.csv`. Upload the replacement files at the same destinations. Upload `public_html/api/central/index.php` last. Keep the existing private Community relay and Study Hub mobile bridge in place. This release uses the existing tables.

## Verify on staging

1. Install the signed preview. Use three test students with Community rules accepted. Give two students the same course in their synced workspaces and the third another course. From Home → Status Views → Community, post text and a photo for the shared course. Confirm neither the update nor its photo opens for the third student. Check a block, a removed course, owner deletion and a status older than 24 hours. NOUN Update announcements appear on the second tab.
2. Open a test Study Hub membership. Check that Daily revision plan reflects website due dates and that Flashcard library can search and edit a personal card. From a course journey, save available activities for offline study. Start a flashcard review while connected and open Mistake Notebook to save the list.
3. Turn off connectivity and reopen Study Hub. Read a saved lesson and record a rating in the saved flashcard review. The app saves the submission and displays a sync notice. Reconnect and confirm one review and one lesson completion in the website. Cached practice is scoped to this login and expires at the earlier of the membership expiry and 24 hours.
4. Queue a community message without service and reconnect with the conversation open. Verify the message delivers once. Check a photo or video status on a physical phone, together with accessibility and data saver.
5. Use the signed APK for direct Android testing. The Play bundle uses account entitlements and is unsigned for the existing Play upload process.

## Rollback

Restore the four backed-up files and install the previous APK. Keep the private relay and account data. The current server prevents campus-wide student statuses. Apply that privacy change again before reopening status posting if you roll back the server.
