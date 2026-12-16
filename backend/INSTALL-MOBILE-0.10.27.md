# Install NOUN Update 0.10.27

The cPanel package upgrades the 0.10.26 backend. Use **CHANGES.csv** for the exact cPanel paths. It lists new files, replacements and the database for each SQL script.

## cPanel

1. Keep a backup of the files listed as **Modified** and export the Central Account and Study Hub databases using phpMyAdmin.
2. Import **mobile-accounts-0.10.27.sql** into the existing **Central Account** database for referrals and deletion requests. Import **study-hub-mobile-0.10.27.sql** into the existing **website Study Hub** database for account links and retry-safe activity saves. Both scripts create additive tables.
3. Upload the new PHP modules first, then replace the listed PHP and Python files at the matching paths under **public_html**. Keep your live `config.local.php`, database credentials, payment settings and private document storage.
4. Update **public_html/study-hub-api.php** with the supplied mobile bridge. The full replacement in the private package is based on the website API you supplied. If the website API changed since you exported it, apply **STUDY-HUB-API-HOOK.md** to the latest server copy.
5. Open **Power Space → Mobile App Management**. **Referrals and account requests** shows the review queues. For referral credits, enter the reward approved for that verified referral. The amount is recorded before the wallet credit is attempted. A retry keeps the approved amount and reference.
6. Open **Device notifications** and enter the public OneSignal App ID for each Android edition you use. Match Android Firebase Cloud Messaging credentials with that project. Devices can fetch the public ID when the app next starts. Use OneSignal's dashboard to send an announcement to an opted-in test device first. Local study reminders use the Android device scheduler.
7. Reuse the website Study Hub subscription settings. If the website's private environment has price overrides, set `STUDY_HUB_PREMIUM_AMOUNT_KOBO=200000` and `STUDY_HUB_PREMIUM_DAYS=30` so website and direct-install pricing match. Students with an existing Study Hub profile link it once using their verified Central Account email and the Study Hub password. New learners can create a profile linked to that account. A web password can be set through the existing Study Hub recovery form.

## Device checks before going live

- Sign into a test account on web and Android. Finish a Study Hub lesson and its knowledge check on Android, then confirm the same completion and XP appear on the website. Rate a due flashcard and retry a saved mistake to verify that both sites reflect the revised review schedule. Try a purchased website membership and a direct-install wallet payment using a designated test account. Repeat the confirmation to verify the balance is debited once.
- Use an owned protected Exam Summary and a full-download Premium Past Question. Check the watermark, tap an original contents link, search for a printed word, and save both encrypted PDFs. Open them with the uppercase matric number. Verify that an account without ownership is denied and that a reading-only paper retains its reading entitlement.
- Open News and a course catalogue, turn off data, and reopen the app. Cached public content should be available within its retention window. Check a screen with no cached data for a friendly retry message. With Data Saver on, test that an article image and a video wait for a tap.
- Enable notifications, send a test alert, create a short personal reminder, then leave the app in the background. Tap the reminder to reopen the app. Do a separate push delivery check after configuring OneSignal and Android FCM.
- Use two verified test accounts and distinct wallet links to claim an invite, approve it in Power Space, and verify one ledger credit. Submit one account deletion request and verify that it appears in Power Space. Review the real deletion and retention process for the Central Account, Study Hub, community, payments and other linked services before marking a request complete.

## Play Console

Use the Play Android App Bundle with the existing Play upload key, or register an upload key through Play App Signing for a first release. Keep the key and its password outside the source, shared ZIPs and chat. The production bundle uses `com.nounupdate.noun_update_student_app` and build code **45**. Check the highest code already used in Play Console before uploading. If it is 45 or higher, increase the build code and rebuild. The APK preview has its own install ID and signature.

Use internal testing first. Confirm the required Play Console testing track for your developer account, API target, app access instructions for reviewers, content rating, ads settings and Data safety form. Complete the store privacy policy and account deletion entries with the live public URLs after testing. The deletion URL is `https://nounupdate.com/account/delete-request.php`. The Play edition opens resources already on the account and includes no buttons that lead students to external digital checkout.

- [Google Play target API requirements](https://support.google.com/googleplay/android-developer/answer/11926878)
- [Android app signing](https://developer.android.com/studio/publish/app-signing)
- [Google Play payments policy](https://support.google.com/googleplay/android-developer/answer/9858738)
- [Google Play account deletion requirements](https://support.google.com/googleplay/android-developer/answer/13327111)

## Rollback

Restore the overwritten files from the cPanel backup, including the previous Study Hub API. Keep the new tables and stored approvals, deletion requests, and account links available for review. Any completed wallet credit or debit remains in the Central Wallet ledger and should be reconciled through the existing wallet process. Older Android versions continue calling their previous routes.
