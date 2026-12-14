# NOUN Update 0.10.23

## Upload the website update

1. Extract the cPanel ZIP in a temporary directory. Merge its `public_html` files into the existing `public_html` with the same paths. The package uses your existing `nu-mobile/config.local.php`, `includes/central-auth.php`, `includes/premium-pq-core.php`, and `api/_bootstrap.php`.
2. Open **Power Space → Mobile App Management → Study Setup → POP Exam Practice**. Click **Install missing tables**. If the database user cannot create tables, import `public_html/nu-mobile/migrations/pop-mobile-grading.sql` in the existing website POP database.
3. Extract the Android preview ZIP and install its APK. It installs alongside older previews. Sign in with your website NOUN Update account.

## Check readers and POP practice

- Open an owned Exam Summary and an owned Premium Past Question. The Android reader shows watermarked pages, uses the signed-in account to check ownership, and activates Android screen protection.
- Use **Download protected PDF** when the purchase includes a download. Use your uppercase matric number without spaces or slashes to open the saved PDF. Reader-only Premium Past Question purchases open inside the app.
- If an item reports a locked private master, use the publisher's original to repair it. If the publisher intentionally encrypted a private master, Power Space can use the known password through `study_pdf_master_passwords` in `nu-mobile/config.local.php`. Key it by the source's 48-character private identifier. Keep the setting inside the protected server configuration.
- Run **Exam Summary Files** for a detailed file check. If the renderer dependency is missing, install PyMuPDF in the Python executable configured for the mobile PDF reader. PHP uses `proc_open` for the page renderer.
- In **POP Exam Practice**, enter a written course code such as JIL100, choose a difficulty, and tap **Start written practice**. Submit a test answer to check the generator and grader. The ZIP includes the supplied website hub and its separate generator at their live paths.

## Account and Community

- Test sign-in and account creation in the app. **Forgot password** sends the website's existing reset email. Follow the link on the website or paste it into the app's reset screen.
- Open **Student Community**. Students see general discussion and groups from their saved courses, study centre and programme. The Android app keeps local chat history and saved media in its private storage.
- The private relay keeps messages and attachments for up to 72 hours, subject to its storage limits. It removes expired files during community requests. The default location is `nounupdate-private/mobile-community` beside `public_html`. The directory must be writable by PHP with permissions `0700`. Use `community_relay_dir` in the existing mobile configuration for a different private path.
- The app accepts photos, video and audio attachments up to 12 MB. In cPanel's PHP settings, allow at least `16M` for both `upload_max_filesize` and `post_max_size` if the host currently rejects smaller uploads.
- In **Power Space → Mobile App Management → Student Community reports**, review reports, hide reported messages, or suspend a sender. Reports and account moderation settings use the private relay directory. Review reported media before the delivery copy expires.
