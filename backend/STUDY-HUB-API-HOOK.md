# Website Study Hub API hook

Install `public_html/nu-mobile/study-hub/mobile.php`. In the live `public_html/study-hub-api.php`, insert the following block immediately before the existing `$action = $_GET['action'] ?? $_POST['action'] ?? '';` line. The website's original PHP includes, database connection, price setting, middleware and handlers continue to serve its existing pages.

```php
// NOUN Update mobile reader and membership bridge.
if (($_GET['action'] ?? null) === 'nounMobileStudyHub') {
    require_once __DIR__ . '/nu-mobile/study-hub/mobile.php';
    nu_mobile_study_hub($pdo, $geminiApiKeys);
}
```

The bridge uses the existing Study Hub connection. It checks the student's Central Account session, explicitly links their website Study Hub profile, and serves the approved app actions. Keep the website's Study Hub migrations, helper files, private configuration and Paystack callback in place.
