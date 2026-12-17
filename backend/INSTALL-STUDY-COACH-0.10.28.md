# NOUN Update 0.10.28 Study Coach deployment

Use a staging copy of the website and existing Study Hub database to validate this release. The pilot is disabled after migration and contains no example lessons. The website still sets membership and course progress. Existing subscriptions, Central Wallet history and permissions carry over.

An established Study Hub link opens with the student's existing NOUN Update session. A signed-in student linking an existing website profile for the first time uses its Study Hub password. Email confirmation applies when creating a new Study Hub profile. Existing links and contradictory email changes are checked server-side.

## Install on staging

1. Back up the current files listed in CHANGES.csv and the Study Hub database. Verify the 0.10.27 mobile bridge and `study-hub-mobile-0.10.27.sql` are already installed in the Study Hub database. Run `sql/study-hub-coach-0.10.28.sql` in that same database. It adds five tables and a disabled settings row. It is safe to re-run.
2. Transfer the new `public_html/nu-mobile/study-hub/coach*.php` files and `public_html/power-space/study-coach.php`. Then replace the modified `nu-mobile/study-hub/mobile.php` and `admin/mobile/index.php` with the supplied copies. Keep the Power Space session and admin allowlist used by your existing Mobile App Management.
3. Apply the small hooks to **current** copies of `public_html/study-hub-api.php` and `public_html/course_view.php`. Use the patch tool locally, save its outputs as new files, and lint those outputs with PHP 8.2 or later before upload.

   ```sh
   python3 patch_study_coach.py api original/study-hub-api.php staged/study-hub-api.php
   python3 patch_study_coach.py course original/course_view.php staged/course_view.php
   php -l staged/study-hub-api.php
   php -l staged/course_view.php
   ```

   The ZIP may include private copies under `website-base-matched/` prepared from earlier source supplied by the site owner. Use those replacement copies only after matching the original site revisions. The patch tool refuses missing or already patched markers. The website hooks add a sample and coached module navigation to the existing course view. Website and app completions take the same Study Hub user lock before recording XP.
4. In the existing private Study Hub environment file, keep `STUDY_HUB_PREMIUM_AMOUNT_KOBO=200000` and `STUDY_HUB_PREMIUM_DAYS=30`. Create a private directory outside `public_html`, accessible only to the PHP web and cron user, for example `/home/ACCOUNT/nounupdate-private/coach-audio` with mode 0700. Set `NU_STUDY_COACH_AUDIO_DIR` to its absolute path. Check that PHP uses the same environment from the web and CLI. Use native MySQL PDO, mbstring, and cURL for synthesis. The student clip path does not require FFmpeg.
5. In Power Space → Mobile App Management → Nigerian Study Coach, find GST111 or the course you have approved. Each short draft attaches to a real existing lesson module ID. Write the concept, actual NOUN source and example, script, matching transcript, practice question, two to four options, feedback for each choice, and recap. Review and approve 10–15 lessons. Choose one published lesson with a ready recording as the free sample. Attach approved recordings or activate the reviewed generation workflow below. Enable the pilot only after the staging walkthrough.

## Voice and recording workflow

Use one `NU_STUDY_COACH_VOICE_PROFILE` identifier for the reviewed Nigerian English voice and its version, such as `ng-english-v1` once review is complete. The identifier applies to uploads as well as generated audio. Sources, questions, feedback, narration and transcripts are written in English. A fluent Nigerian English reviewer should listen to a real NOUN lesson and check course codes, acronyms, names, numbers, technical terms, the match to the transcript, and intelligibility on a phone speaker. Keep the review and reuse permission with the approved master.

Approved recordings can be uploaded as 32, 40 or 48 kbps mono MP3, up to 1 MiB. To convert an approved master on a development machine:

```sh
ffmpeg -i approved-master.wav -map_metadata -1 -ac 1 -ar 24000 -codec:a libmp3lame -b:a 48k approved-coach-clip.mp3
```

Azure Speech paid-tier prebuilt Nigerian English voices are supported as candidates. Microsoft lists Ezinne and Abeo as en-NG voices and grants commercial output rights for paid-tier prebuilt neural voices under its product terms. The actual deployment rate depends on your endpoint, region and agreement. Review one voice and verify the exact regional paid-tier rate in your Azure account before setting the approval value. Generation stays disabled until this is configured. No vendor account or credits come with the release.

- [Microsoft voice availability](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/language-support)
- [Microsoft paid-tier output rights](https://www.microsoft.com/licensing/terms/product/MicrosoftAzure/all)
- [Speech text-to-speech rates](https://azure.microsoft.com/en-us/pricing/details/speech/)
- [REST API and 48 kbps mono format](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/rest-text-to-speech)

## Optional generation after review

Set these privately on the server. Keep secrets out of Git, cPanel public folders and the APK.

| Setting | Value |
|---|---|
| `NU_STUDY_COACH_AZURE_VOICE` | One approved voice, either `en-NG-EzinneNeural` or `en-NG-AbeoNeural` |
| `NU_STUDY_COACH_AZURE_REGION` | Azure Speech resource region |
| `NU_STUDY_COACH_AZURE_KEY` | Key for that resource |
| `NU_STUDY_COACH_AZURE_MICROUSD_PER_MILLION` | Exact agreed USD per million billable characters, multiplied by 1,000,000 |
| `NU_STUDY_COACH_AZURE_APPROVED_PROFILE` | `en-NG:<voice-profile>:<voice-id>:<region>:S0` after audition, price and rights review |

Set a monthly USD cap in Power Space. A cap of 0 stops new generation. Upload `private-tools/study-coach-generate.php` to a private directory and run it from cPanel Cron Jobs using the existing PHP CLI with the real site root argument.

```sh
/usr/local/bin/php /home/ACCOUNT/nounupdate-private/study-coach-generate.php /home/ACCOUNT/public_html
```

An admin approval is required before the worker has a job. The worker runs at most one approved job per invocation. Identical scripts for the same approved voice and version reuse the clip. Budget reservations are counted in UTC, including uncertain requests that may have been billed. Check uncertain or stuck running jobs against the provider before intervening. There is no automatic retry after sending a synthesis request. Preview ready audio before activating a generated revision. The student plays the privately stored file, including when the cap has been reached. App replay and feedback use no provider calls.

## Staging checks before enabling

- With a website-paid account and previously completed activity, connect the same account on the preview APK. Reopen Study Hub with the same signed-in account and confirm its membership opens without an email prompt. Complete a coached module in the app, refresh the website path, then complete another from the website and check the app. Verify the wallet has no new charge.
- With an expired account, try the sample and verify the paid module remains closed. Check direct-install Central Wallet and Play existing-access behaviour using a staging account.
- Play an approved clip for the first time on a low-end Android phone on a slow connection. Check the English voice, transcript, pause/resume, replay, mute, reduced motion, and no preload before tapping Play. Turn connectivity off and replay a saved clip. Clear downloaded audio and confirm the transcript remains.
- Save an answer during a dropped connection. Reconnect and verify its feedback, the original module completion, one XP award, and the existing Mistake Notebook. Repeat the request after the first response is lost. Confirm a stale attempt for a replaced revision is prompted to reopen the lesson.
- Check sample starts, paid completions, audio usage and return visits in Power Space. The figures are aggregate activity counters. App play counters count the first play in a lesson view, and server audio requests measure deliveries.

Offline access lasts at most 24 hours and ends sooner when a membership expires. Previously opened coaching text and downloaded audio use private, session-bound app storage. Answers can be queued with a stable request ID. The app shows reviewed feedback once it reaches the server. After sign-out, expired access, or an incompatible lesson revision, students must reconnect to reopen the current lesson. The standard Study Hub flashcard and Mistake Notebook flows continue to share the website database.

## Rollback

Switch the pilot off in Power Space and stop the generation cron. Existing ready recordings are retained for later review. For a single lesson rollback, activate the previous approved revision from Power Space. For a code rollback, restore the backed-up website API, course view, mobile bridge and admin index. Leave the additive tables and private recordings in place so that reviewed drafts and usage records survive. Existing website module completions, XP and memberships belong to the normal Study Hub tables. Keep those records through rollback. Previously authorised offline copies can last until their bounded lease expires.
