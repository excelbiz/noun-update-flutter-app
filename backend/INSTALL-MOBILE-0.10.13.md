# NOUN Update 0.10.13 review release

This release adds per-course assessment rules and exact course variants to My Courses and the existing timetable. It also restores access to explicitly published lower-level POP practice papers and routes supported OneSignal notification taps to native screens. Use a staging installation first.

## Website update

1. Take a copy of the paths in the release ZIP. Start with the 0.10.11 full website integration and the 0.10.12 post and status update. The package uses the existing central login, Central Wallet, released resources, POP question cache and timetable database. Keep the host's private configuration and merge site-specific changes in the two API routers and Mobile App Management page.
2. Run **sql/academic-classification.sql** against the existing database named in **public_html/nu-mobile/config.local.php** under **content_db**. It creates three tables for published rule revisions and seeds the requested exceptions as configured rules awaiting semester verification. The migration can be rerun. Existing users, balances, attempt histories, course lists and purchases stay in their current databases.
3. Upload the files under **public_html/** to their matching paths. In particular, include **nu-mobile/academic/** and retain the existing **nu-mobile/.htaccess** protections.
4. Add **academic_classification_enabled** with the Boolean value **true** in **nu-mobile/config.local.php**. Set **academic_timetable_semester** to the current official semester when a verified active semester is available. The live calendar feed currently supplies a generic semester label in settings, so enter the reviewed identifier in this configuration. For the legacy 2026_2 timetable, keep its A/B transport mapping when using the same import. Use **academic_timetable_legacy_batch_aliases** set to **false** if the import uses those markers as genuine variant codes.
5. Open **/admin/mobile/academics.php** from the existing Mobile App Management page. The existing central admin sign-in and **NU_MOBILE_ADMIN_ACCOUNT_IDS** allowlist govern access. Link that page from Power Space if your installation has a customised navigation menu. On a new rules installation, preview and approve **templates/academic-assessments-2026_2.csv**. If your administrators have already published rules, merge the CSV with their current export first.
6. Load My Courses in the preview. Check mixed formats, a registered variant and a published lower-level POP paper. Recheck the existing authenticated website services with a dedicated test account before rolling out the preview to students.

## Course and assessment administration

The supplied 2026_2 file records 1,079 E-Examination rules, 1,594 POP rules, the verified GST302 practical presentation, and 12 configured exceptions. The E-Examination entries include exact codes printed in the timetable and 20 base codes whose A and B sittings are both explicitly identified. The file supplies assessment formats and source links. It contains no individual examination assignments or student data. [NOUN E-Examination timetable](https://www.nouonline.nou.edu.ng/rs/2026_2EExamFinalTimetable.pdf) · [NOUN POP timetable](https://nou.edu.ng/wp-content/uploads/2026/10/2026_2-POP-EXAM-FINAL-TIMETABLE.pdf) · [NOUN GST course descriptions](https://deags.nou.edu.ng/gst-courses-and-descriptions/)

Download the current CSV to retain rules that still apply. Add rows for new courses or exact variants. The template uses the following columns in order.

| Column | Accepted value |
| --- | --- |
| course_code | Exact registered code, up to 32 characters. Case and embedded spaces are normalised. Prefixes and suffixes are retained. |
| component_key | Lowercase identifier, such as theory, laboratory or fieldwork. Use theory for E-Examination and POP. |
| format | e_exam, pop, laboratory_practical, computer_practical, field_practical, clinical_practical, teaching_practice, siwes, project, presentation, defence, coursework, combined, other, pending or ordinary_theory. Use a separate row for each known component. |
| scope | semester, variant, programme, course, exception or default. |
| semester | Official YYYY_1 or YYYY_2 for a semester rule. Leave blank for other scopes. |
| programme | Match the programme name shown in the student's workspace. Programme and faculty fields are optional for semester and variant rules. At least one is required for the programme scope. |
| faculty | Match the faculty name shown in the student's workspace. The comparison ignores case and repeated spaces. |
| course_level | Registered course level from 100 through 900. Required for ordinary_theory under the default scope. |
| source_url | HTTPS reference for the rule and its academic scope. The initial configured exception rows can have a blank source. |

Applicable semester rules take priority, followed by exact-variant, programme or faculty, course, exception and ordinary-theory defaults. A faculty-and-programme rule takes priority over a one-field rule in the same scope. Equally applicable rules that disagree on a component return a conflict for review. A course with multiple assessments keeps each one. An unknown code or unidentified timetable component appears as pending.

A carryover course uses the level recorded on that course. Register a new variant with its full code and add its own rules. Direct resource mappings for each variant remain a separate integration.

Choose **Preview**, check the scope and row count, then approve by uploading the same file and recording a reason. The preview checks the entire CSV for invalid and duplicate rows. Use **Review a course** with the intended programme, faculty and semester to check the actual resolution. Each publish updates the API revision. To restore an older rule set, select it from Publication history and approve the restoration. The restored set gets a new revision number.

## API

`GET /api/v1/index.php?route=/academic/assessments&courses=GST302,CLL203`

Optional parameters are **semester**, **programme** and **faculty**. Without a semester parameter the server uses the configured active academic semester if present. The endpoint accepts up to 60 exact course codes per request and returns public classification metadata without an account identifier.

The `data` envelope contains `revision`, `published_at`, `semester`, and `items`. Each item includes `course_code` and `components`. Components include `component_key`, `format`, `status`, `rule_scope`, and `source_urls`. Status values are `verified`, `configured`, `fallback`, `pending` and `conflict`. The API returns 422 for invalid query input and 503 when the migration or feature flag is unavailable.

The existing timetable API now also includes `registered_course_code`, `assessment_format`, `classification_status` and `schedule_scope` on applicable entries. The current import produces general sittings. A legacy batch suffix only matches a base registration when the timetable row title identifies the same batch. Prefixed codes remain separate. Rows with absent or invalid start times have a null `exam_datetime`. Individual E-Examination assignments require an authorised separate data source.

## Phone notifications

The application reuses the existing OneSignal Flutter SDK. Set **ONESIGNAL_APP_ID** in the Android build for the project whose Android package is being installed. For iOS, configure APNs and the matching bundle identifier in OneSignal and enable the Push Notifications capability in the generated Runner project. Configure FCM in the Android OneSignal project. Provider credentials belong in the provider dashboard. [OneSignal Flutter setup](https://documentation.onesignal.com/docs/en/flutter-sdk-setup)

OneSignal Additional Data can specify `target=calendar`, `timetable`, `tma_archive`, or `study_hub`. To open an article, use `target=article`, `source=news`, and `article_id` set to its public API ID. Valid sources are `news`, `blog`, `guides`, `scholarships` and `career`. Other values open the inbox. Use Additional Data for these destinations and leave the launch URL empty.

Send a provider test to an authorised test device. Check foreground, background, normal closure, locked screen, permission denied, connectivity loss and tap routing. Use a release build for closure tests. Android force-stop and OS battery policies can delay or prevent notifications. Disable PAS-specific campaigns in the existing website or OneSignal publisher to stop background delivery there. The app excludes those notices in its UI and foreground handler.

The existing Power Space sender, individual reminders, server scheduling and course-specific audience processing still need their production integration. This release accepts and routes supported pushes through OneSignal.

## Validation and rollback

The build and deployment run should exercise PHP lint, the academic classification and timetable suites, and Flutter tests. Use staging to verify sign-in, wallet balance and retry, previously purchased PDFs, Mock attempt recovery, POP grading, TMA pricing, calendar and OneSignal delivery. Earlier guest Paystack purchases require a reviewed receipt-to-account mapping before they can grant access through Central Wallet.

Disable **academic_classification_enabled** to pause the new rules endpoint. Restore the backed-up site files to roll back the code. Keep the new tables for publication history and restore rules through the admin page when needed.

## Build

Run the existing Flutter build workflow from this review branch. It uses the established generated Android runner. For a local build, follow **README.md**, use the locked dependencies, run **flutter analyze --no-fatal-infos** and **flutter test**, then build the APK as documented in **.github/workflows/build-android-apk.yml**. Use separate review and release signing arrangements.

Scholar AI, conversational onboarding, the academic planner and the later learning and student-success modules remain pending. Store distribution needs a separate billing implementation or a documented applicable exception for paid digital services. [Google Play payments policy](https://support.google.com/googleplay/android-developer/answer/9858738) · [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/#payments)
