# NOUN Update 0.10.9 — app and cPanel setup

The preview app can already search the public Past Questions and TMA Archive
forms on nounupdate.com and open their supported files in Flutter. It does not
need a new wallet or sign-in to browse those archives. This package updates the
mobile API and prepares the remaining account services for cPanel verification.
It has not been applied to the production website.

## 1. Update the mobile API

1. Back up the existing contents of `public_html/api/central/`,
   `public_html/api/v1/` and `public_html/nu-mobile/`. Merge the package's
   `public_html/` contents into the existing web root. Preserve the live
   `nu-mobile/config.local.php`, `.env` files, SSL, central auth and wallet
   includes, database credentials, and existing web pages. Do not upload the
   archive with an extra nested `public_html` directory.
2. In phpMyAdmin, select the **existing Central Wallet database**
   (`nu_cwallet_pdo()`) and import `sql/study-commerce.sql` if not installed.
   It adds mobile checkout tables without changing old balances or orders. In
   the **existing Mock database**, import `sql/mock-native.sql` if
   `nu_mobile_mock_runs` is missing. See `INSTALL-MOBILE-0.10.8.md` for the
   connection values and account test sequence.
3. Keep `content_db` pointed to the existing catalogue behind Course
   Materials and Exam Summaries. For Smart Course Summary, point `summary_db`
   at the existing `extracted_texts` and summary cache database if it is
   different. Verify the website's summary engine and existing price are
   available. For Mock, point `mock_db` to the website question bank (or retain
   its existing `NU_MOCK_DB_*` settings).
4. Retain the allowed private `download_roots` for purchased Exam Summary
   PDFs. The checkout validates the file before confirming the order. A
   public catalogue response only proves the list works, not a purchase.

The active policy text is bundled in the app and in the package under
`public_html/nu-mobile/information.default.json`. An optional
`native_information_file` can override individual sections/pages using the
same structure and an updated date. It is not required for the pages to work.
Review and approve the edited terms and data disclosures before public release.

## 2. Publish the written POP practice papers

The live testing catalogue responded successfully but returned no papers.
Configure `pop_papers_file` to an actual reviewed JSON file outside
`public_html`, not the empty template. The optional CLI exporter reads the site's
existing cached written questions; it neither generates questions nor writes the
database. Review proposed papers and set `published: true` only on records
approved for the eligible 300-level-and-above POP courses. Instructions and the
course CSV format are in `INSTALL-MOBILE-0.10.4.md`. Keep regular university
past papers and structured mock practice distinct.

## 3. Turn on the mobile TMA Solver using the existing checkout

The public archive stays free. The paid solver uses the website's existing
`/premium-tma-portal` form and `/api/premium-tma/answer.php` processor. It does
not duplicate the model, billing ledger, verified answer source or purchase
history. The website continues to authenticate the central session, validate its
CSRF token, decide whether an answer was already purchased, and post any debit.

The existing website answer controller needs a small change to quote and
verify the price. Install the mobile API files before enabling this connection.

- In the existing `public_html/api/premium-tma/answer.php`, include
  the v16 changes from `templates/premium-tma-v16-mobile.patch` or use the
  optional pre-patched controller if included. The original v16 controller
  has SHA-256 `17b49b0a1ca60613fc4e018148f3f5075e8aaddbcf6f32ee4d5492f43f286fea`.
  Back up and check the live file before replacing it. If it differs, merge
  the relevant lines so you keep any later site changes.
- For a customised controller, allow only a GET with `mobile_quote=1` through
  the POST-only gate. After normal website login is verified, include
  `public_html/nu-mobile/tma/portal-price.php` and call
  `nu_tma_mobile_price_guard($currentPriceMinor)`. For a mobile POST, run the
  same guard after the existing CSRF check and before processing or charging.
  Both calls need the exact kobo amount used for the debit. The v16 core uses
  `NUTMA_PRICE_MINOR` for that amount.
- The November 26 portal displays ₦30. Confirm the private billing core also
  uses `3000` kobo before enabling mobile purchases. Some older v16 copies
  contain `1000` kobo. Correct the authoritative amount in the private core
  if your current installation still uses the old value.
- With cPanel backup and a test account, verify the price-only GET charges
  nothing. Confirm a stale price is rejected before charging. Start one
  approved TMA 1, 2 or 3 test question and confirm the app and website show
  the same answer, wallet entry and repeat-answer recovery. Ensure PHP cURL
  and DOM are available and the site can call its own HTTPS domain.
- Finally set `'tma_solver_enabled' => true` in the protected
  `public_html/nu-mobile/config.local.php`. Keep it disabled if the quote
  handshake isn't verified. The app never uses an amount copied from a website
  marketing banner for checkout.

If assistance is needed to place the two calls correctly, share the current
`api/premium-tma/answer.php` with secrets removed. Do not share credentials,
session cookies, API keys or customer data.

## 4. Optional AdMob banner

The APK preview is shipped with ads off. Google AdMob accounts can use test ads
to check a placement before submitting a release for Google's review.

- Register the production package in AdMob and create one **Banner** unit per
  platform. Add your Android app ID (contains `~`) as the GitHub Actions
  variable `ADMOB_ANDROID_APP_ID` and Android banner unit ID (contains `/`) as
  `ADMOB_ANDROID_BANNER_ID`. Use production IDs only on the production
  application. Google may limit serving pending app verification and supported
  store review. Configure Privacy & messaging for any regions that need it.
- This app requests non-personalised ads and uses Google's general audience
  rating. Use AdMob's Blocking controls and Ad review center to block unsuitable
  categories and creatives; filtering cannot guarantee every ad is suitable.
  Keep the feed placement and Premium ad exclusion when configuring the unit.
- After verifying the store disclosures and the placement with test ads, enable
  `'mobile_news_ads_enabled' => true` in `public_html/nu-mobile/config.local.php`.
  This setting can turn the banner off without rebuilding. Only signed-in Free
  users with confirmed entitlement status can receive it. Users in Data Saver
  mode or on narrow screens with insufficient room see no banner.
- Local preview testing: run `python tools/configure_admob.py android` in
  the Flutter project after platform generation, with no production app ID, and
  build with `--dart-define=ADMOB_TEST_ADS=true`. It uses Google's test banner
  ID. iOS requires `python tools/configure_admob.py ios` and the iOS AdMob
  values, SDK build/disclosures and applicable Google attribution setup on
  macOS. iOS was not built for this Android preview.

## 5. Check it on a device

Open **Account → App Settings → Study connections**. The checks read public
catalogues; after signing in they also check Mock, published POP papers, summary
checkout readiness and the solver quote. No check spends money. Next use a
dedicated test account to verify a free GST Mock, a published POP paper and one
controlled order with a known available summary PDF. If a connection fails,
send the feature name and exact message without sending passwords or payment
details.

Users set their visual preference under **Account → App Settings →
Transparent bottom menu**. It is saved per device and is off by default.
