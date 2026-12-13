# NOUN Update 0.10.17 Android preview

## Install the website update

1. Back up the files being replaced in cPanel. Copy the `public_html` files from the update into their matching paths. Keep your existing `nu-mobile/config.local.php` and website payment credentials.
2. In phpMyAdmin, import `sql/mobile-wallet-funding.sql` into the existing Central Wallet database used by `nu_cwallet_pdo()`. The website's `wallet_payment_intents` table and provider verification must already be operational. If it is a fresh mobile commerce installation, also import `sql/study-commerce.sql` there.
3. Import `sql/mobile-paper-access.sql` into the database used by `ppq_db()`. Premium Paper reader orders use the Central Wallet tables in this same database. The reader also uses `nu_mobile_study_rate` from `sql/study-commerce.sql`.
4. Set `premium_paper_python` in `public_html/nu-mobile/config.local.php` to the absolute path of the existing cPanel Python executable that has PyMuPDF and Pillow. The PHP user needs `proc_open` and read access to the private, reviewed PDF files. Enable the Premium Papers catalogue in **Mobile App Management** after installing the reader. [Power Space](https://nounupdate.com/power-space/mobile-app-management.php#papers)
5. Keep `premium_paper_pdf_sale_ids` as an array of published paper IDs approved for portable sale. Each allowed PDF uses the price already published by the website and requires its own website purchase. A student who previously paid for a portable PDF can still download it through their existing entitlement. Review redistribution rights before offering portable copies.

The app displays only live gateways eligible in the website wallet. Hosted checkout opens in the system browser. The website's verified provider callbacks post wallet credits. The app rechecks the same intent and refreshes the balance when the student returns.

## Verify on staging

| Feature | Expected result |
| --- | --- |
| Central Account | A valid mobile session renews during use. Sign-out revokes it. A session already revoked by the earlier TMA issue needs a fresh sign-in. |
| Wallet | Select a live method and check that the provider opens. Verify one legitimate test payment through the existing website provider setup. A second tap or retry should show the same reference. |
| Premium Past Questions | Buy reading access with a staging wallet, then reopen without a password. A second attempt to buy the same reading access should show the existing purchase. Confirm screenshot and recording behavior on an Android phone. |
| PDF delivery | An in-app reading purchase grants watermarked pages. Confirm that a previously purchased website PDF appears under My Purchases. For a separately approved paid download, confirm that the website order grants the portable PDF. |
| Exam Summaries | Verify the account email used for a previously paid website order. Open **My Exam Summaries → Website purchases** to see the owned PDFs. Add the relevant private storage directory to `download_roots` if the website's protected copy moved. |
| POP Exam Practice | Select a course with a complete cached paper and submit typed answers. The website grader and POP database must be working and `sql/pop-mobile-grading.sql` must be installed there. Confirm the final percentage and marks. |
| Mock E-Exam | Check that `mock_db` points to the website question bank. Keep the existing attempt database and ensure `sql/mock-native.sql` is installed there. Start, resume and finish an attempt using the matching account. |
| TMA Solver | With `tma_solver_enabled` set in the protected app configuration, check the website's price response, check one permitted question, then verify it matches the wallet record. The website controller needs the price guard supplied in `templates/premium-tma-v16-mobile.patch`. |

Protected in-app reading is available in this Android preview. Its reader activates Android screen capture protection before fetching pages. The website's own checkout, signed provider callbacks and storage remain the source of payment and delivery status.
