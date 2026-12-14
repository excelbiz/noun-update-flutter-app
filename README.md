# NOUN Update Student App

Flutter student app with live Power Space feeds, a shared Course Summary wallet,
separate Exam Summary checkout, and native student screens.
Quizly is excluded from this release.

See [the 0.10.13 review setup](backend/INSTALL-MOBILE-0.10.13.md) for the classification API, Power Space and push configuration.
See **backend/DEPLOY.md** for the website upload and SQL installation steps.
See **docs/mobile_api_v1.md** for the original API and **docs/NATIVE-APP.md** for the native revision, added routes and remaining backend requirements.

## Build

```sh
flutter create --platforms=android,ios --org com.nounupdate .
python -m pip install Pillow
python tools/prepare_brand_assets.py
flutter pub get
dart run flutter_launcher_icons
dart run flutter_native_splash:create
python tools/configure_admob.py android
flutter run --dart-define=NOUN_API_BASE_URL=https://nounupdate.com/api/v1
```

The GitHub APK workflow downloads the current `https://nounupdate.com/images/logo.webp`,
prepares the app header/launcher/splash assets, checks the code and builds Android
preview APKs. It fails if the current logo cannot be fetched; it does not silently
substitute the old logo. A stable private signing key is needed before production
store publication and subsequent production updates.

The UI uses glossy rounded icon tiles inspired by the supplied references. News and wallet screens read
real API responses; no demo financial or academic data is shown. Services without
native adapters display an in-app unavailable state; the app does not open website pages. The existing foundation screens
remain in the repository for later development but are not the active app shell.

The server package keeps secrets on the server, preserves existing `/api/` endpoints,
and adds `/api/v1/`. The central wallet shares the existing Course Summary account
and balance, rather than copying or merging money from unverified legacy accounts.
Other service wallets require separate adapters before joining the central balance.

Public archives, the protected TMA Solver setup, and site integration checks are documented in [the 0.10.9 setup guide](backend/INSTALL-MOBILE-0.10.9.md).

## Android native ads

The Android runner uses AdMob app ID `ca-app-pub-9566024781213403~1450346170`.
Production builds use native unit `ca-app-pub-9566024781213403/7273372702`.
Preview APKs use Google's native test unit. To see the placement, sign in as a
free member and scroll past the fourth story in **News & Posts**. Keep **Data
Saver** off for this check.

The app checks consent before requesting an ad. Production requests use the
existing `mobile_news_ads_enabled` setting in `public_html/nu-mobile/config.local.php`.
The feed collapses the slot if it cannot load an ad.
