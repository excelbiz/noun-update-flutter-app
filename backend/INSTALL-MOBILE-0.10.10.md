# NOUN Update 0.10.10 cPanel setup

Install the website API before opening the Android preview. This package uses
the existing website databases and Central Wallet.

1. Back up the affected website files and database. Merge the contents of the
   package's `public_html/` folder into the live web root using File Manager.
   Keep the production `nu-mobile/config.local.php`, website config, central
   auth and wallet files, and `api/premium-tma/answer.php`. This package adds
   `api/premium-tma/mobile.php` alongside the existing controller.
2. For **Past Questions**, add `'past_questions_source' => 'website',` to the
   existing protected `public_html/nu-mobile/config.local.php`. This makes the
   mobile catalogue use the same public search as the website, even if a stale
   manifest path is still configured. Search GST101 to verify the connection.
3. For **POP Exam Practice**, sign in to the new preview and search for a course
   that has already run successfully on the website at the same difficulty.
   The app uses the website POP API database via `api/_bootstrap.php`. It lists
   complete cached papers with one compulsory and five optional questions.
   The app can also open published legacy JSON papers. If a course and difficulty
   have no complete saved paper, use a previously cached combination or generate
   a paper through the existing website flow before rechecking.
4. For **Mock e-Exam**, point `mock_db` or the existing `NU_MOCK_DB_*` settings
   at the database used by website Mock. A question-bank error points to that
   connection or its tables. An attempt-storage error points to
   `nu_mobile_mock_runs` or its grants. If the table is missing, import
   `sql/mock-native.sql` into the existing attempt database through phpMyAdmin.
   The default is the Mock database. If the Mock connection is read-only, retain
   the existing attempt database and set `mock_attempt_db` to a connection
   that can read, insert and update the table there. Use a different database
   only when setting up new storage or after migrating existing attempts.
5. For **Exam Summaries**, keep the existing approved PDF directories in
   `download_roots`. Same-site legacy HTTP and www URLs now resolve directly to
   local files. If checkout names an unmapped catalogue ID, upload the matching
   PDF to an approved location and map the ID in the existing config, for example
   `'exam_summary_local_files' => [123 => 'file_storage/GST101-summary.pdf'],`.
   The value is relative to the web root. The quote and purchase both verify the
   local PDF. Keep any existing Central Wallet tables and orders. If mobile
   checkout tables are missing, import `sql/study-commerce.sql` into the existing
   Central Wallet database.
6. For **TMA Solver**, retain or enable `'tma_solver_enabled' => true,` after
   setup. The new fallback works with the reviewed original v16 answer controller
   and the existing private solver core. A customised version needs the price
   hook described in `INSTALL-MOBILE-0.10.9.md` and
   `templates/premium-tma-v16-mobile.patch`. Verify the authenticated solver
   quote shows **₦30** before accepting test purchases. The private site's
   `NUTMA_PRICE_MINOR` must be `3000` if that is the intended price. Confirm one
   authorized test answer posts the expected debit and the same answer reopens
   without a second debit. The TMA Archive is still free.

To check the database connections without writing data, extract the `tools/`
folder outside the web root and run this from cPanel Terminal. Pass the real
web-root path, a known POP course and, if relevant, the Exam Summary ID.

```bash
php ~/mobile-tools/study-preflight.php ~/public_html MTH301 123
```

Use **Account → App Settings → Study connections** in the preview for the
phone check. Start a free GST Mock practice, open a POP paper, search GST101
Past Questions, verify the TMA quote and open an already unlocked Smart Course
Summary. The compact layout groups section takeaways and merges repeated term
and definition blocks in cached summaries. Verify one controlled Exam Summary
purchase and PDF download before public launch.
