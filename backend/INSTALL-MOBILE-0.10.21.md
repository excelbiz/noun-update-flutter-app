# NOUN Update 0.10.21

## Install the cPanel update

1. Use this update on a server with the 0.10.20 mobile API. In cPanel File Manager, upload and extract the ZIP into a temporary directory. Merge its `public_html` files into your existing `public_html`, preserving the paths. The package uses your existing `nu-mobile/config.local.php`, `includes/mock-wallet-adapter.php` and `includes/summary-private-storage.php`.
2. In **Power Space → Mobile App Management → Study setup**, open **Mock website result sync** and click **Install missing tables**. The migration adds a mapping table beside the website's existing Mock `attempts` table in its question bank database. If cPanel requires a database administrator, use phpMyAdmin to import `public_html/nu-mobile/migrations/mock-website-sync.sql` into the Mock question bank database shown on that card.
3. Extract the Android preview ZIP and install its APK. Open **Mock e-Exam → Mock dashboard** with the Central Account that matches an existing website Mock registration. The preview has its own sign-in because it installs alongside older builds.

## Check Mock e-Exam

- A website-linked account should show its current-semester activation, selected courses and past attempts immediately. When the app asks to connect an older unlinked account, enter its website Mock password once.
- An inactive account can see the website's current price and confirm activation using the Central Wallet when wallet payment is enabled for Mock. An existing activation already covers up to 13 departmental course selections for the semester. GST courses remain free.
- Open one of the registered courses. A new completed timed attempt in the app should appear in the website's history and dashboard alongside earlier site attempts. The app also displays its untimed practice history. Quizzes in progress stay on the device or website where they started.

## Check Exam Summaries

- Open an existing protected purchase and turn to the next page if it has multiple pages. The app should render the watermarked PDF pages.
- Select a new summary, then tap **Review**. A successful quote shows **Pay from wallet** and the total. Opening Review checks access and the PDF without charging.
- A checkout error names the affected summary and its listing ID. Open **Power Space → Mobile App Management → Study setup → Exam Summary files** and use the page check to see whether the master is missing, password-protected or unreadable.
- For a missing master, use the website's protected summary uploader to restore the original PDF to the same catalogue item. The reader uses the website's configured interpreter or a working `study_pdf_python` or `premium_paper_python` in the existing mobile configuration.
- If the check says PyMuPDF is missing, run `/path/to/the/configured/python -m pip install PyMuPDF` in cPanel Terminal with the actual executable from the configuration, then run the file check again. The website's existing PDF worker has its own dependencies. If PHP process access is disabled, have the host enable `proc_open` for the site.
