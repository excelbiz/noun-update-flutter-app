# NOUN Update 0.10.24

## Upload and install

1. Extract the cPanel ZIP. Merge the files under its `public_html` into the matching directories on nounupdate.com. Preserve your existing `nu-mobile/config.local.php` and central account settings.
2. If upgrading from a release before 0.10.23, follow the POP storage setup in `INSTALL-MOBILE-0.10.23.md`.
3. Extract and install the Android preview APK. Sign in with a NOUN Update account and open Community. Review the updated Community rules.

## Student Community

- Private chats begin from a message in a shared group. The sender can include one introduction. The recipient can accept or decline from Private inbox. Blocking stops private messaging.
- Chat history and downloaded attachments stay on the device until the student clears the chat. Pins, read positions and chat search use device history. Archived chats are readable on the device after a student changes courses or study centre.
- The private delivery relay retains recent chats for up to 72 hours, student posts for up to 14 days, and statuses for 24 hours. The device retrieves recent private messages and previously opened groups while Community is open. Media is saved when received or opened. Install upgrades over the same app to retain local history. Separate preview installs have separate device storage.
- Students can post to General or their saved study centre. Centre posts are marked as student posts. Photos and video can accompany posts and statuses.
- The website validates links for all chat and update submissions. It allows NOUN and NOUN Update first-party websites and approved university portal hosts. Community does not accept file attachments such as PDFs, Word documents, or ZIP archives. Reports can be reviewed under **Power Space → Mobile App Management → Student Community reports**.
- Community uses the existing private relay directory in `community_relay_dir`, or `nounupdate-private/mobile-community` next to `public_html`. The PHP account needs write access and directory permissions `0700`. Allow at least `16M` for PHP `upload_max_filesize` and `post_max_size` for supported media uploads. No Community database migration is required.

## App guide

From Home, open **App guide** to look up a feature and follow its steps. On supported screens, use the question-mark button to open the page’s guide. Guided tips and text size can be changed in App guide or Settings.
