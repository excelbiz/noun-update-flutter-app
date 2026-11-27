# Green Glass Lite handoff: NOUN Update 0.10.4

The November 27 approved board was the visual source. In the light tiles and
course backgrounds, sampled whites clustered around #FCFCFC and #F4FCFC; mint
came from the lower and edge surfaces. In the night panels near #04140C and
#041C0C the green is visible without relying on grey. Colours in the app also
allow for contrast and the JPEG's low-resolution text/colour sampling. The
Flutter layout does not contain phone frames, captions, sample percentages or
student records. There is no backdrop blur in the Green Glass Lite surfaces.

| Screen | Implementation and limitations |
| --- | --- |
| Splash / login | Official site logo, native layered waves, recreated campus illustration, responsive full-bleed splash and sign-in handoff. Existing central login and explicit guest access. Registration/reset continue to depend on the corresponding installed server auth routes. |
| Home / drawer | Three by three ordered quick actions, matching icon families, books/cap artwork, five native destinations, authentic greeting, student metadata and shared avatar. |
| My Courses / course hub | Existing workspace and catalogue, local and synced progress, segmented views, genuine course metadata, material reader, separate Course Summary and Exam Summary, and course-specific Past Questions. Academic attributes are shown only if supplied by the source. |
| PDF reader | Native PDF renderer, pinch zoom, page finder, page scrub, full-screen, resume/bookmarks and offline access for public course material. No full-text search with the current renderer. Paid content does not acquire new download permissions. |
| Mock E-Exam | Native setup, course lookup, timed/untimed attempt, autosave, five-column navigator, score and filtered answer review. App history stores native attempts; website history, paid activation and leaderboards are unchanged. Requires the Mock backend migration/configuration. |
| Timetable / calendar | My Timetable preserves batch selection and offline timetable; General lists the real imported records. Calendar uses current past/ongoing/upcoming statuses. |
| Study Hub / POP | New student artwork and compact rows for revision, daily plan and tips. Existing native News, materials, timer and published POP for 300 level and above. Webinars require a structured feed and are not represented by fake sessions. |
| Wallet / account | Central ledger and purchases retained. Visibility control, credit/debit filters, transaction details and references; funding remains server-gated. Photo editing, permissions, compression and central account persistence. No new wallet or payment data. |
| Other screens | Working Fees, CGPA, course resources, notifications, Premium, support and information screens use the shared design. Live individual PAS/result lookup, Hire a Writer intake, referral and other previously unconnected services still need their matching verified server contract. The app does not show HTML as a fallback. |

The approved reference is a flattened comparison board. The campus and Study Hub
artwork were reconstructed as compact WebP assets; the original layered artwork,
precise typefaces and sample portrait were not supplied. Flutter renders with the
existing NOUN fonts and genuine profile photos or initials. Responsive positions
may change at large accessibility sizes to keep text and actions usable.

## Build and install

- Use current stable Flutter. In an existing checkout with no platform runner,
  run `flutter create --platforms=android,ios --org com.nounupdate --project-name noun_update_student_app .`.
- Use `python3 tools/prepare_brand_assets.py` with Pillow to fetch the official
  logo, then run `flutter pub get`, `dart run flutter_launcher_icons` and
  `dart run flutter_native_splash:create`.
- For iOS, on a Mac run `python3 tools/configure_ios_profile_photo.py`, open
  `ios/Runner.xcworkspace`, configure the existing production signing team
  and provisioning and run `flutter build ipa`. Hardware is needed for an
  end-to-end camera test.
- For Android test builds, the repository workflow builds an installable
  preview variant. Production upgrades require the existing package ID
  `com.nounupdate.noun_update_student_app` and the existing release signing key.
  A versioned preview installs alongside production; it does not migrate
  your production app's device-local files.
- The screenshot captures are Flutter screen renders with controlled test data.
  No screenshot is used as a user-facing screen or included in the APK.

Backend installation and verification: [INSTALL-MOBILE-0.10.4.md](../backend/INSTALL-MOBILE-0.10.4.md).
