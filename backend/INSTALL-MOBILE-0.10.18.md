# NOUN Update 0.10.18 Android preview

## Install the website update

1. Back up the cPanel files being replaced. Copy the contents of the package’s `public_html/` into your existing `public_html/`. Keep `nu-mobile/config.local.php`, the existing website controllers, and their private credentials.
2. In phpMyAdmin, import `sql/pop-mobile-grading.sql` into the same database that holds `ai_question_cache` and `user_exam_history`. It adds the preparation limit table and retains the submission table. With `academic_classification_enabled` on, the website content database also needs the academic assessment tables from `sql/academic-classification.sql` and the published session rules. Confirm the website’s `api/generate-exam.php` can generate and grade a paper through HTTPS on this host.
3. Confirm `mock_db` in `nu-mobile/config.local.php` points to the website’s Mock database. Set `mock_attempt_db` only if app attempts already live in a separate database. The adapter checks the question bank and then the Central Account database for existing attempts when the two settings match. Import `sql/mock-native.sql` into the database storing app attempts if the table is missing.
4. Confirm `api/premium-tma/answer.php` and the private `premium-tma-core.php` are your working website files. Set `tma_solver_enabled` to `true` if your existing config disabled mobile access. The app reads the price directly from the billing core. If your config contains `tma_expected_price_minor`, it must match the core’s price in kobo.
5. Both study readers can reuse the Python executable from the website’s `includes/summary-private-storage.php`. Set `premium_paper_python` only for a separate tested executable with PyMuPDF and Pillow. A failed explicit path falls back to the other configured interpreter or the existing website interpreter. PHP needs `proc_open` and read access to the approved source files.
6. For an initial install, import `sql/study-commerce.sql` and `sql/mobile-wallet-funding.sql` into the existing Central Wallet database. Import `sql/mobile-paper-access.sql` into the database used by `ppq_db()`. The same database needs the wallet tables and `nu_mobile_study_rate` from `sql/study-commerce.sql`. Enable Premium Papers in [Mobile App Management](https://nounupdate.com/power-space/mobile-app-management.php#papers) after testing access.

In the existing `nu-mobile/config.local.php`, keep any tested settings and use the database with the website’s `files` table for `content_db`. The mobile API ignores empty environment values and can reuse an explicitly configured `summary_db` when the content defaults are incomplete. Remove example PDF paths and the sample file mapping for ID 123 if you copied it as a placeholder.

### Set up exam storage from Power Space

Sign in to Power Space and open [Study setup](https://nounupdate.com/power-space/mobile-study-setup.php). Each exam section shows the database the app uses and any missing mobile tables. Click **Install missing tables** in the affected section. This applies the same SQL supplied for phpMyAdmin and preserves existing exam records. If the PHP database user lacks CREATE access, import the corresponding SQL file in the database shown on the page.

For a direct Mock repair in phpMyAdmin, select the database configured for mobile attempts and import `sql/mock-native.sql`. If you use the same database for the Mock bank and attempts, select the database named in `mock_db` in your existing mobile configuration. The SQL creates the mobile attempt table only when it is missing.

After the page reports exam storage ready, run **Study connections** in the 0.10.18 app. Open **GST101** in Mock Practice Mode and try preparing a written paper for a published POP course.

Run the read-only connectivity check from cPanel Terminal using an available POP course and an Exam Summary catalogue ID. Keep the script outside `public_html`.

```bash
php /path/to/study-preflight.php /path/to/public_html MTH301 123
```

## Verify before rollout

| Feature | Expected result |
| --- | --- |
| Mock E-Exam | Search for a course, choose a practice or timed exam, resume an attempt, then see the result and history in the app. A smaller question bank is available in Practice Mode. |
| POP Exam Practice | Choose a course and difficulty, type answers, and submit. The app shows **Examination Submitted** with the percentage and marks out of 70. Confirm the signed-in student’s result reaches website history. |
| TMA Solver | Choose a course and assignment, enter a question, review the website price, and confirm. Open the result and **Saved answers** in the app. Confirm the wallet entry and reopen the answer without a second charge. |
| Exam Summaries | Quote one regular PDF and one Level 2 summary. Pay with a test wallet and open both in the app. Check **Website purchases** with the verified email used on the website. |
| Premium Past Questions | Buy reading access or open a prior website purchase. Read without a document password. Verify screenshot and screen recording protection on the target Android device. The reader displays watermarked pages without download, print, share, or copy controls. |
| Status Views | A text or photo update stays visible until the student moves on. A video can play through to the end. |
| Wallet funding | Fund through the configured payment provider and confirm the balance refreshes after verified payment. |
