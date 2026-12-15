# Install NOUN Update 0.10.26

This cPanel package upgrades a site already running the 0.10.25 server update. Its manifest lists every server file in this package.

## cPanel deployment

1. Back up the files marked Modified in `CHANGES.csv`. Upload the files inside the ZIP's `public_html` directory to the corresponding locations on nounupdate.com.
2. To retain mobile support initiations, import `sql/mobile-support-0.10.26.sql` into the existing Central Account database using phpMyAdmin. The script creates a support event table if needed.
3. In Power Space → Mobile App Management, check the Mobile App Support section. The default phone number is NOUN Update's current support number. Enter support hours and expected response time when you want those details displayed in the app.
4. Install the Android preview from its separate ZIP. Open the app with a test account and verify that a new theme can be applied, the profile cover changes, and the preferences persist after restarting.
5. Try a reading activity in Study Hub and confirm its completion. Test the Study sounds control. From a wallet transaction, tap support and verify the preview contains the transaction reference. WhatsApp opens with a draft and the student sends it. In Power Space the matching record is a support initiation.
6. Check a purchased summary, a Premium Past Question, a news article containing a table, and the wallet balance against the website. Test any live payment or microphone behavior with a designated test account and Android phone.

## Rollback

Restore the cPanel backups taken in step 1. The new support module can stay on the server during rollback. Keep the support event table so its records are available for reference. The 0.10.25 app and the 0.10.26 preview can be installed side by side. Return to the original app to use its local data.

## App and website requirements

The appearance update extends the existing account settings JSON. Keep the shared Central Account and wallet setup for purchase and profile access. The Android preview uses test advertising and a separate application ID. The full source archive is supplied separately for backup.
