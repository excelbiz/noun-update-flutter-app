# NOUN Update 0.10.39 — semester learning refinement

Apply on top of 0.10.38. Back up the Central Account database and the replaced PHP files first.

1. Verify the existing 0.10.38 semester-learning and companion database migrations have already been applied. Import **sql/workspace-semesters-0.10.39.sql** into the Central Account database (not the Mock or Central Wallet database).
2. Upload the files under public_html/ to their matching cPanel destinations. Leave the private existing configuration and video directory untouched.
3. Verify the Mock admin current semester setting (e.g. 2027_1). This remains the sole semester controller; do not change it merely to test production. Use a staging account/database to exercise rollover.
4. Test the public /api/v1/index.php?route=/academic/semester endpoint. Sign in, select courses in My Courses, and verify they appear in Study Hub and Lecture Centre. Unactivated accounts cannot list or play lectures. Activation remains ₦7,000 per semester in the private APK; Play edition uses existing account access.
5. Advance the semester in staging. The previous registered list is archived and the current list is empty (unless courses were already selected for that term). Profile and pinned tools remain. Growth Analytics lets students report results; repeat registration alone is not proof of failure.
6. Smart Voice Reader uses Android's installed non-network Nigerian English voice. Download compatible voice data in Android settings if unavailable. It reads selectable PDF text; scanned page OCR is not included.
7. News covers load automatically; inline article images require a tap. Existing offline-video, push, and video-upload configuration from 0.10.38 is unchanged.
