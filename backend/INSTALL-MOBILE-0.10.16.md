# NOUN Update Mobile 0.10.16 preview

The Android preview improves Status Views, adds a course-based Home suggestion and study streak, and groups future study tools under Coming Soon. The client reuses the app's Flutter components and the website status feed. Study activity and the preview pages run locally.

## cPanel installation for Premium Papers

1. Back up the current central API entry point and Mobile App Management page.
2. If the Central Account database has no `nu_mobile_editorial_posts` table, import the bundled `sql/mobile-editorial.sql` there. The earlier guide explains this migration. It creates the announcement and exam post table.
3. Upload the matching files from this package into your cPanel account.

   | Path in the package | Purpose |
   | --- | --- |
   | `public_html/api/central/index.php` | Central bearer-authenticated API |
   | `public_html/nu-mobile/premium-papers.php` | Read-only Premium Past Questions adapter |
   | `public_html/nu-mobile/editorial.php` | Announcement and exam post service |
   | `public_html/admin/mobile/index.php` | Mobile App Management and Premium Papers switch |

4. Confirm the website already runs `public_html/includes/premium-pq-core.php` with the live Premium Past Questions tables and protected delivery service. Use existing approved deployment credentials. The mobile adapter uses the canonical Central Account and wallet mapping.
5. Open **Premium Papers** in Mobile App Management. Enable browsing and purchased PDFs on staging with an audit reason. Check the catalog and search, open one previously purchased protected PDF, and verify that a second account receives no access to that PDF. Then enable it for students when ready. [Mobile App Management](https://nounupdate.com/admin/mobile/#papers)

For access through the Power Space admin login and sidebar, also install the [Power Space files](INSTALL-MOBILE-POWER-SPACE.md).

The switch starts off. Turn it off again to roll back the native catalog and downloads. Restore the backed-up website entry point and admin page to roll back the upload. The adapter reads the existing catalog and purchase records.

## API contract

Use the existing `/api/central/index.php?route=…` router with a Central Account Bearer token. These routes use HTTP GET.

| Route | Response |
| --- | --- |
| `/premium-papers/catalog` | Published active papers from eligible POP courses, with server prices and the signed-in student's purchase status. Accepts `semester`, `q` and `page`. |
| `/premium-papers/purchases` | Purchased papers belonging to the requesting wallet account. Accepts `page`. |
| `/premium-papers/{id}/pdf` | The website's encrypted PDF after checking the buyer, active paper and protected delivery record. Stateless and served for this authorised request. |

Catalog responses list configured semesters, capped at 12, with up to 24 results per page. The adapter returns 401 when sign-in is required, 404 for an unavailable protected copy, and 503 when the website service is unavailable. The PDF viewer asks for the lowercase matriculation number. An explicit download saves the encrypted copy.

## Feature status

Student Community, lectures, the Smart Voice Reader and other future study tools have native Coming Soon screens. Referral rewards, app offers, native paper checkout and native contributions need the production website's registration, wallet and signed payment/refund hooks and its private Premium Past Questions core. The existing website's paper checkout and contributions continue to run through that site.

Study activity is recorded when students open real course units or mark a unit as read. The app stores the recent course and reading dates separately for each account on the device, and clears this activity on sign-out. The app uses existing cached unit progress. Statuses load one media item at a time. The motion settings respect reduced motion for the navigation dock, animated card presses, and available route transitions.
