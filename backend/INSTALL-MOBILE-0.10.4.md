# NOUN Update 0.10.4: profile photos, Mock e-Exam and Past Questions

Use this package with the existing mobile backend. It does not replace central
authentication, the wallet tables, payment providers, session tokens, course
content or the website. The app consumes the same JSON routes from
`https://nounupdate.com` by default. It does not render website pages for
student services.

## Upgrade in cPanel

1. Keep your working `public_html/nu-mobile/config.local.php` and `public_html/includes/central-auth.php`.
   Do not copy over credentials or delete working folders. Back up your current
   customisations of the two API entry points. If the live files have edits not
   in the repository, merge only the new route blocks.
2. In the **central account database** (the one `nu_auth_pdo()` uses), confirm
   `nu_accounts.id` is `BIGINT UNSIGNED` and InnoDB, then run
   `sql/profile-photo.sql`. This creates only `nu_mobile_profile_photos`.
   PHP needs GD with JPEG support (and PNG/WebP for uploads submitted in
   those encodings). The Flutter app always sends an optimised JPEG.
3. If enabling native Mock e-Exam, run `sql/mock-native.sql` in the **existing
   Mock question bank database**, not in a new or separate copy of the bank.
   Pass `NU_MOCK_DB_DSN`, `NU_MOCK_DB_USER`, `NU_MOCK_DB_PASSWORD` to PHP as
   server environment variables. These are the same settings used by the
   existing mobile Mock analytics adapter. The database account needs
   SELECT on `courses`, `questions`, `settings`, `mock_users`,
   `user_semester_courses` and SELECT/INSERT/UPDATE on
   `nu_mobile_mock_runs`. Nothing should be written to the existing quiz tables.
4. Deploy the additions under `public_html/nu-mobile/{profile-photo,mock,past-questions}`
   and merge/copy the updated `public_html/api/central/index.php`,
   `public_html/api/v1/index.php` and `public_html/nu-mobile/content.php`.
   The ZIP also carries previous modules, examples and schemas for clean
   installations; an existing server only needs these changes.
5. Sign in with a test central account on Android. Confirm that your existing
   wallet balance and courses are correct, then add, replace and delete a photo,
   reopen the app, start a GST mock, leave, resume, finish, and search GST101
   in Past Questions. An Apple device is needed to verify iOS camera and
   device-specific HEIC conversion.

## Routes and data

| Route | Source |
| --- | --- |
| GET/POST/DELETE `/api/central/index.php?route=/profile/photo` | One private JPEG per authenticated central account. Writes and reads use the existing bearer credential. GET returns an opaque ETag, and successful writes return a revision. Uploads are strictly below 150,000 bytes; the stored result is a fresh 400×400 JPEG without EXIF/GPS. The random revision is also used as the download filename. No file is placed under `public_html`. |
| GET `/api/central/index.php?route=/app/bootstrap` | Includes central matric number if available plus photo revision and availability. The avatar migration is optional at bootstrap and does not affect wallet access. |
| `/mock/courses`, `/mock/active`, `/mock/start`, `/mock/history`, `/mock/attempt/{id}` and its `/save`, `/finish` actions | Central authenticated JSON; verified website GST availability and activation checks, plus authoritative 70/100-question timed rules. A paid non-GST course is accessible only when the central email is verified and matches exactly one already activated Mock account for the current semester. Mobile attempts have their own private history; website attempts, payments and leaderboards are unchanged. |
| GET `/api/v1/past-questions?q=GST101` and `/api/v1/past-questions/pdf` | The server adapts the existing public `past_question.php` course-code search to structured JSON. Requires cURL and DOM, outbound HTTPS to `https://nounupdate.com/past_question.php`, and the existing public `files/` directory. It only serves PDFs actually listed by the catalogue. If you move the catalogue, update the server adapter. |
| GET `/api/v1/timetable/general` | General readings from the same imported timetable table. It lists any recorded batches separately; the existing My Timetable still applies faculty-based filtering. |

An older backend continues to serve current features. Photo and native Mock need
these migrations and files. POP relies on published content from the existing
POP source; this package does not seed student-facing practice papers.
