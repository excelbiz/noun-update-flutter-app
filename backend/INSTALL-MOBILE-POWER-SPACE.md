# Mobile App Management in Power Space

This update opens Mobile App Management under your existing Power Space admin login. The page verifies the signed-in administrator against `admin_login` through the existing `public_html/power-space/connection-string.php`. Posts, quotes, Premium Papers and Premium settings use the existing Central Account database tables.

## Install in cPanel

1. Back up the current `public_html/admin/mobile/index.php`, `public_html/admin/mobile/academics.php` and your shared Power Space sidebar in File Manager.
2. Extract the ZIP into a temporary folder and copy these files to the matching paths in your hosting account.

   | Path | Purpose |
   | --- | --- |
   | `public_html/power-space/mobile-app-management.php` | Entry point for verified Power Space administrators |
   | `public_html/admin/mobile/index.php` | Shared mobile management page |
   | `public_html/admin/mobile/academics.php` | Course and Examination Management with its Central Account permission |
   | `public_html/nu-mobile/admin-access.php` | Admin session checks and form protection |

3. Sign in to Power Space. Open **Mobile App Management** and check that **Premium Papers**, **Posts** and **Quotes** load. [Mobile App Management](https://nounupdate.com/power-space/mobile-app-management.php)
4. Open the shared sidebar used by your Power Space dashboard, commonly `public_html/power-space/notification-logout-sidebar.php`. Find `<ul class="sidebar-menu">` and paste the contents of `templates/power-space-mobile-admin-menu.html` after the Dashboard item's closing `</li>`. Refresh Power Space to see **Mobile App Management** in the sidebar.
5. Open the new management link in a private browser window. It should send you to the Power Space sign-in page. This update requires only the website files above.

## Direct Central Account access

The direct `/admin/mobile/` and `/admin/mobile/academics.php` pages use the Central Account sign-in and the `NU_MOBILE_ADMIN_ACCOUNT_IDS` allowlist. If the environment variable is unset, you can copy `public_html/nu-mobile/mobile-admin.local.example.php` to `public_html/nu-mobile/mobile-admin.local.php` and add the approved Central Account IDs to the returned array. Keep the local file inside the protected `nu-mobile` directory. A signed-in Central Account user can see their own account ID on the access page.
