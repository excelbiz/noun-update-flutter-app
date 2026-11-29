# NOUN Update 0.10.11

Use the existing NOUN Update website databases and Central Wallet. Back up the
files and databases below before making changes. Keep the live
`public_html/nu-mobile/config.local.php`, website API configuration, central
auth includes, private solver and wallet credentials.

1. Merge the ZIP's `public_html/` folder into the existing web root. Deploy the
   public and signed-in API folders together. The ZIP includes the mobile
   TMA bridge `api/premium-tma/mobile.php`. The existing website POP generator,
   site pages and `api/premium-tma/answer.php` are used in place.
2. In phpMyAdmin, import the following additive SQL files into their existing
   databases. Check the database name in each service's current private
   configuration before importing.

   | SQL file | Existing database |
   | --- | --- |
   | `sql/pop-mobile-grading.sql` | Website POP database from `api/config.php`, containing `ai_question_cache` and `user_exam_history`. |
   | `sql/mock-native.sql` | Existing mobile Mock attempt database. When `mock_attempt_db` is unset, this is the configured Mock question bank database. |
   | `sql/premium-wallet.sql` | Central Wallet database used by `nu_cwallet_pdo()`. |
   | `sql/study-commerce.sql` | Central Wallet database, if its mobile summary tables are missing. |

3. In the existing **central account database** used by `nu_auth_pdo()`, the
   `nu_mobile_configuration` row controls Premium sales. Verify that the
   Central Wallet connection and tables are ready, then open subscriptions
   and renewals using the existing row and prices.

   ```sql
   UPDATE nu_mobile_configuration
   SET new_subscriptions_enabled = 1, renewals_enabled = 1
   WHERE id = 1 AND premium_enabled = 1;
   ```

   The app uses the plan amounts in `nu_mobile_premium_plans`. Existing active
   subscriptions in the account database are honoured. New wallet orders, debits
   and subscription records commit together in the Central Wallet database.
4. In the protected mobile config, keep `'past_questions_source' => 'website'`.
   Keep the working website Mock question bank in `mock_db` or its environment
   settings. The configured attempt user must be able to select, insert and
   update `nu_mobile_mock_runs`. Apply the schema to the database holding old
   attempts if the app already uses an attempt database.
5. Keep `'tma_solver_enabled' => true` once setup is ready. Mobile expects the
   website solver to quote **3000 kobo (₦30)** from the actual billing core.
   The supplied bridge accepts the reviewed original v16 controller. If the
   app says a customised live controller needs its price hook, use
   `templates/premium-tma-v16-mobile.patch` as a merge guide. Confirm the
   displayed quote and reuse a previously purchased answer to check recovery.
6. Install the Android preview and sign in to a dedicated test account. From
   **Account → App Settings → Study connections**, check Past Questions, Mock,
   Premium and TMA. With a practiced POP course, open a complete saved paper
   and choose **Open graded practice**. The app submits to the website grader,
   counts the compulsory question and up to three optional questions, and
   shows the percentage and marks out of 70. Verified account emails are used
   to save the result in the website's existing POP history. The POP database
   user needs insert permission for `user_exam_history` and select, insert and
   update permissions for `nu_mobile_pop_submissions`.
7. In Exam Summary, quote **VTE115** or another existing catalogue item whose
   `files.file_path` is a downloadable Google Drive PDF. Confirm one approved
   wallet purchase, then open it from **My Exam Summaries**. **Download PDF**
   and **Print PDF** are in the PDF reader menu. The server probes the PDF
   before payment and retrieves it only through the buyer's order. Drive
   files must allow the server to download the PDF without interactive Google
   sign-in. If a file requires sign-in, use an approved local PDF through the
   existing `exam_summary_local_files` option. The existing Paystack receipts
   and Central Wallet orders are separate purchase records.
8. Open **Hire a Writer** and check the estimate. The app reads the current
   options and pricing from the existing website form and previews the brief
   before handing it to WhatsApp for the user to send. Check the published
   news article in the app to review heading, paragraph and same-site image
   rendering. The app's product directory excludes PAS across its themes.

The read-only `tools/study-preflight.php` can check the site POP paper, grader
storage, Mock storage and a specific Exam Summary ID using the installed
configuration. Run it outside the web root, for example
`php ~/mobile-tools/study-preflight.php ~/public_html PHS401 463`.
