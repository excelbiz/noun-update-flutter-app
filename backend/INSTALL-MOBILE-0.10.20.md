# NOUN Update 0.10.20 Mock e-Exam repair

1. With 0.10.19 installed on the server, replace `public_html/nu-mobile/mock/service.php` and `public_html/nu-mobile/study-setup.php` with the files from this update. For an earlier server version, follow [the 0.10.19 setup guide](INSTALL-MOBILE-0.10.19.md) first.
2. Open **Power Space → Mobile App Management → Study setup**. Mock checks both the attempt table and its write permissions. If the database user lacks access, use cPanel to grant `SELECT`, `INSERT` and `UPDATE` on `nu_mobile_mock_runs` in the configured attempt database. Keep using the database that holds your existing attempts.
3. Install the signed Android 0.10.20 preview and sign in. Select an available course and **Timed (Exam Mode)**. Resume and finish any existing attempt first. The countdown starts at 60 minutes for one or two units, and 90 minutes for three or more units. Open a fill-in question and type through an autosave, then move to the next question and resume the attempt to confirm the answer was saved.
4. For a locked course, check the access message. A paid course uses the activation for the current Mock semester under the same verified email as the NOUN Update account. When activation is available, tap **Check access again**.

If a start or save still fails, find `Mock attempt SQLSTATE` in the cPanel PHP error log. The entry includes the database error code and the failed operation so the administrator can identify the next repair.
