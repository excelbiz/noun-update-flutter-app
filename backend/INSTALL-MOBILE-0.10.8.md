# NOUN Update 0.10.8: activate the study tools

The 0.10.8 APK points to the existing NOUN Update site. The new screens work
against the updated site API. Installing the APK alone does not install PHP,
configure the question bank, or enable summary checkout.

## Deploy on staging first

1. Back up the live mobile API files. Merge `public_html/api/central/index.php`
   and `public_html/api/v1/index.php` if they have your own changes. Upload the
   additions in `public_html/nu-mobile/`, keeping its deny-access `.htaccess`.
   Preserve your existing `nu-mobile/config.local.php`, central auth and wallet
   bootstrap, website checkout files, credentials, and payment settings.
2. Import `sql/study-commerce.sql` into the **central wallet database** returned
   by `nu_cwallet_pdo()`. It creates five app tables; it does not change any
   account, balance, existing order, or ledger entry. The account-to-wallet
   link is read from the central identity connection (`nu_auth_pdo()`).
   Both purchases use the same wallet account row, orders and ledger in a
   transaction. Use the existing wallet account, not another copy.
3. For **Mock e-Exam**, import `sql/mock-native.sql` into the **existing Mock
   question bank** if it does not already contain `nu_mobile_mock_runs`.
   Set `mock_db` in protected `nu-mobile/config.local.php` or keep your current
   `NU_MOCK_DB_DSN`, `NU_MOCK_DB_USER` and `NU_MOCK_DB_PASSWORD` settings.
   Use the website's existing courses, questions, settings and enrollment
   tables. Mobile practice attempts are separate; current GST and activated
   course rules are preserved.
4. Confirm `content_db` points to the Power Space database with your Exam
   Summary `files` catalogue. Keep its existing approved `download_roots`
   (default: `public_html/file_storage`). PDFs must be readable and local to an
   approved directory. Course Summary uses your existing
   `course/lib/summary_engine.php` and the database with `extracted_texts` and
   `course_summaries_v2`. If that database differs from the `wallet_db` set in
   the old mobile config, set `summary_db` explicitly. The existing
   `SUMMARY_PRICE` applies unless you set `course_summary_price` in private
   config. The engine's existing credentials must be available to PHP.
5. For **Past Questions**, the default adapter reads the existing public
   `past_question.php` catalogue (PHP cURL and DOM required). If your host
   blocks same-site requests or the site's catalogue HTML has changed, set
   `past_questions_file` to a **private, operator-reviewed** JSON file outside
   `public_html`. Start from `templates/mobile-past-questions.json`. Include
   only papers already approved for public use, with their actual PDF
   basenames in `public_html/files/`. Each item has `published: true`,
   `course_code`, `title`, `filename`, and optional `exam` and `period` fields.
   A configured index is authoritative; draft entries will not be served.

## Verify before enabling student purchases

- Open `/api/v1/index.php?route=/exam-summaries&q=GST101`,
  `/api/v1/index.php?route=/course-summaries/catalogue&q=GST101`,
  and `/api/v1/index.php?route=/past-questions&q=GST101`. Look for JSON
  containing the expected source records (choose a code you actually publish).
- Without credentials, a request to
  `/api/central/index.php?route=/mock/courses` should return JSON
  `401 LOGIN_REQUIRED`. Sign in on a staging APK and open a free GST Mock.
- Review and cancel an Exam Summary order; the wallet must not change. On a
  **test wallet**, pay for a staging PDF, re-open the same order, and check
  that exactly one debit appears and the PDF opens in the app. A second test
  account must not see the PDF. The catalogue still shows your site's price,
  and review shows the existing service charge.
- On a test wallet, open a Course Summary whose first section is available.
  Verify that it unlocks once, that Unit 1 opens, and that reopening the course
  doesn't charge again. If generation of the first unit fails, no charge
  should appear.

This upgrade doesn't migrate orders or unlocks from the old separate website
wallet. It does not match accounts by email or replace the visible legacy
records. Keep that site's history and access in place.

If you need to roll back, restore your previous PHP files. Do not delete new
orders, access records, or wallet ledger entries.
