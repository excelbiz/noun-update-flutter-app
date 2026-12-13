# NOUN Update 0.10.19 Android preview

1. In cPanel, copy the contents of this update’s `public_html/` into the existing `public_html/` and replace the matching files. Pay particular attention to `api/central/index.php`, `nu-mobile/bootstrap.php`, and `nu-mobile/pop-practice/cache.php`. Keep your own `nu-mobile/config.local.php`.
2. Use the database shown for Mock attempt storage in [Power Space Study setup](https://nounupdate.com/power-space/mobile-study-setup.php) for `mock_attempt_db`. In the reported setup, that database is `nounphfa_nounupdate`. The Mock question bank uses `mock_db` and remains in `nounphfa_quiz_system`. Use the existing database credentials that have access to each database.
3. Verify POP’s preparation and grading tables in Study setup. Import the matching SQL from the package if the setup page reports missing tables.
4. Extract the signed 0.10.19 preview APK, install it alongside your current app, and sign in. Open **Study connections**. The POP check reads the question and grading storage through its own endpoint. Test POP separately by choosing a published written course and submitting an answer. Test Mock by opening **GST101** in **Practice Mode** and completing an attempt.

The website’s `api/generate-exam.php` supplies POP papers and grading. The readiness check verifies the required files and database tables. A real paper and submission verify the website generator and grader.

See [the website setup guide](INSTALL-MOBILE-0.10.18.md) for wallet, reader, and TMA settings.
