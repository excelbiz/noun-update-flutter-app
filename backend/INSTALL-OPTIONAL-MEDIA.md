# Optional private media and mobile pictures — reference instructions

**Start with INSTALL.md.** This document preserves instructions for the optional Cloudflare/private-media and image features of the earlier package. YouTube publishing does not require Cloudflare Stream and is managed by the new shared catalogue. The primary installation guide supersedes any old Flutter dependency and file list below.
Deployment package for the 0.10.42 mobile app / 30 Dec 2026 Central Account Sign-in hotfix.

## What this adds
- Replaces the existing Power Space YouTube Uploads page at the same URL. Website YouTube/podcast publishing continues to use the three original tables. The form accepts watch/share/Shorts/embed URLs and normalises YouTube links to embed URLs.
- Official dashboard pictures (JPG, PNG, WebP) with title, caption, preview, draft and publish/unpublish.
- Cloudflare Stream direct resumable video uploads or links to already-hosted videos. Preview, refresh encoding state, publish/unpublish and discard draft. No YouTube for new Study Hub hosted lectures.
- Existing semester Study Hub access, enrolment, lesson checks and existing membership pricing remain in place; existing local MP4 videos continue working, including the existing offline-save path.
- Hosted videos appear only on app clients requesting the hosted list. The updated app gets short-lived HLS playback links after the existing central API verifies the student's membership and semester courses.

## 1 — Backup and database
1. Back up `public_html/power-space/youtube_uploads.php`, `public_html/power-space/semester-learning.php`, `public_html/nu-mobile/semester-learning/service.php`, and `public_html/api/central/index.php`.
2. Back up the central-account DB. In phpMyAdmin, identify the database used by `nu_auth_pdo()` in `includes/central-auth.php`. **Import `sql/media-manager.sql` into that database**, not the legacy site or wallet database. It creates two new tables only. The existing semester-learning tables must already exist.
3. Do not remove existing video files, enrolments, payments, original YouTube or podcast tables. This migration does not alter them.

## 2 — Configure storage and Cloudflare
- In Cloudflare Dashboard, open Stream and activate a Stream plan. Use the account ID, its own Stream customer hostname (e.g. `customer-xxxx.cloudflarestream.com`), and a restricted account API token with Stream read/edit access for this account.
- In cPanel File Manager, go one level **above** `public_html`. Create an image directory (for example `/home/CPANEL_USERNAME/noun-mobile-images`) writable by PHP and inaccessible directly over the web. The recommended permissions are 0700 for the directory and 0600 for files.
- Copy `private-examples/noun-media-config.example.php` to this same parent directory as `noun-media-config.php`. Fill in the four fields. Keep it out of `public_html`. Do not expose the API token. If your document root layout differs, configure `NU_MEDIA_CONFIG_FILE` with the absolute private file path.
- Enable PHP 8.1+ (consistent with existing mobile services), cURL, PDO MySQL, MySQLi and Fileinfo. For photos use at least 8 MB upload_max_filesize and 12 MB post_max_size and adequate storage space. Cloudflare video uploads go from the admin browser to Stream and do not need a multi-GB cPanel POST limit.
- Cloudflare Stream is paid. Storage and delivery charges accrue based on video minutes. The system intentionally does not enable MP4 downloads for new hosted videos; existing local MP4 offline downloads are retained.

## 3 — Deploy cPanel changes
Upload the contents of the package's `public_html/` into your existing `public_html/`, retaining folder structure. Do NOT replace entire folders.
The four changed/new PHP files plus the replacement semester admin page are:
- `power-space/youtube_uploads.php`
- `power-space/semester-learning.php`
- `nu-mobile/media/service.php`
- `nu-mobile/semester-learning/service.php`
- `api/central/index.php`

The API replacement is based on your **0.10.42 Account SignIn Hotfix**, not the older 0.10.42 source snapshot. If your live PHP is newer, merge the included `diffs/central-index.patch` and relevant service/manager patches instead of overwriting newer features. Apply these exact patches only to matching versions. The backend uses your existing Power Space admin check and mobile CSRF helper.

Open https://nounupdate.com/power-space/youtube_uploads.php. The old navigation URL `youtube_uploads` remains valid if your normal Power Space rewrite rule is active. Optionally rename the sidebar label from "YouTube Uploads" to "Media Manager"; keep its original link.

## 4 — Rebuild the mobile app
Copy the contents of `flutter-patch/lib/` into the 0.10.42 Flutter source project's existing `lib/`, retaining the relative paths. For the YouTube feature, merge the dependency additions from the new pubspec.yaml as described in INSTALL.md.
Changed files:
- `lib/core/api_client.dart`
- `lib/screens/semester_learning.dart`
- `lib/screens/live_portal.dart`
- new `lib/widgets/mobile_media_gallery.dart`

Use your established Flutter build workflow and signing key. Run `flutter pub get`, `flutter analyze`, the existing relevant tests, and your usual APK/AAB builds with the correct distribution flags. Bump the app version/build number for release. The existing installed app can continue viewing legacy local lecture files, but it will not show the new dashboard picture gallery or Cloudflare lessons until rebuilt and installed.

## 5 — Publish content
- Mobile picture: enter a title, caption, select an image, leave Publish checked (or save as draft). It appears in the dashboard's Official updates picture strip on next refresh/open. Unpublishing stops it being returned by the feed and image endpoint; briefly cached copies can persist.
- Mobile lecture: select an existing course from the Semester Learning catalogue (type its code), module, unit, title and video file. Upload directly to Stream. Refresh video state when the upload finishes. Once ready, preview, then Publish. New hosted lectures are streaming-only. The active semester and membership determine who can play them.
- If connection is interrupted, reload the page, choose Resume upload beside the draft and select the **same original file**. The upload session can expire; if it cannot resume, discard the draft, and remove unneeded assets from Stream after checking they are not used elsewhere.
- If you upload a video in the Cloudflare dashboard instead, enable Require signed URLs there and copy its video UID into Link a video already uploaded. Refresh and publish once ready.
- Duplicate course/module/unit entries are intentionally blocked to avoid replacing a legacy lecture or its checks. Move an existing lesson to Stream only through a deliberate migration; no automatic replacement.
- Website YouTube: publish normal links in the website-only section. Successful insertion does not override YouTube privacy, embedding, region or age restrictions. The existing page is a link publisher, not a video-to-YouTube uploader.
- Podcast: enter valid HTTPS URL or iframe source. Only an embed URL is stored; no pasted executable HTML.

## 6 — Production smoke test (before rolling out)
1. Visit the media manager as a logged-out visitor. It must deny access. Try logged-in Power Space as admin.
2. Publish a known working, embeddable YouTube share link in a test category. Check the legacy website reader, not just the insertion message. Verify each category existing schema if a failure is logged.
3. Upload a valid JPG, verify it is visible with caption in the rebuilt app. Unpublish and refresh; verify the feed and image endpoints no longer expose it. Try a non-image file; it must fail.
4. Upload a short test MP4; verify Cloudflare encodes it, signed URLs are required, draft stays hidden, and publish only works when ready. Test interrupted upload/resume and dashboard UID import.
5. On rebuilt Android and iOS, test with a paid, enrolled current-semester student, then an unpaid student, a non-enrolled course and a logged-out student. Check that the latter three cannot obtain a signed HLS URL. Play the hosted lecture using native HLS on both devices; verify API bearer credentials are never sent to the CDN.
6. Confirm old app still lists and plays previously published local lessons, updated app displays both, and local offline saving plus existing lesson checks still work. Watch video after its signed URL expires; reopen to request a fresh URL.
7. Review PHP error logs and Cloudflare analytics. Run PHP lint on the deployed files, `flutter analyze`, and test production account access before releasing.

## Rollback
Restore the backed-up PHP and previous Flutter release files. Do not drop the new tables; keep any media metadata and storage while diagnosing. Before restoring the old semester service, unpublish hosted lessons so old clients do not try to use their placeholder local asset keys. Existing local assets were not moved.

## Known limits and test status
- The source was checked against the saved app 0.10.42 source and sign-in hotfix. Static contract/lesson-visibility checks and upload JavaScript syntax check passed in the workspace. PHP and Flutter SDKs and live Cloudflare credentials were not available here; no PHP lint, real database migration, app compile or device playback test was performed.
- Signed URLs restrict link sharing but are not DRM, and issued links remain valid for their short lifetime (2 hours). Unpublishing prevents new links; it cannot immediately invalidate already-issued links. For high usage, use Cloudflare signing keys locally rather than issuing API token requests per playback, with monitoring and quota controls.
- Cloudflare-hosted lessons are online streaming only in this patch. Existing offline local video saves continue working. An offline-hosted-video download feature needs its own authorised download and expiry design.
- The dashboard picture feed is deliberately public official marketing/editorial material, not room-restricted student statuses, not course-restricted photos. Do not upload confidential images. Recent 20 published pictures appear in the strip; the manager lists 100 recent items.
- Direct upload URLs provide upload capability for a single draft; they are available only to administrators and not exposed in public mobile responses. Images are served by the site from private file storage.
- Cloudflare credential setup, actual website embed rendering, deployment and app signing remain on your server and build environment.
