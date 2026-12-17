# NOUN Update 0.10.29 Study Hub

## App preview

Extract and install the signed preview APK on Android. This edition installs alongside the previous preview. Students can open Study Hub and try the first warm-up at any time. A regular course can use the new native study paths without a published pilot recording.

## cPanel update

For a server already on Study Hub 0.10.28, back up and replace only:

`public_html/nu-mobile/study-hub/mobile.php`

Upload using the same path inside this ZIP. The update needs no additional SQL migration and no provider credentials. The original study site, Power Space controls and website files from the earlier update continue to supply the same accounts and course content. If the site still has the 0.10.27 Study Hub bridge, install the already supplied 0.10.28 Study Hub files and migrations first. This delta expects the existing coach service beside the bridge.

The updated bridge provides the detailed in-app progress report and recognises usable answer keys in older knowledge checks. Previously completed activities and purchases use the existing records. Incomplete marking keys are marked for review so the next eligible activity can open. They earn zero XP. The app can show the existing course progress if the newer report cannot load.

## Reading and speaking

Android's device reader prefers an installed offline Nigerian English voice, with an installed English device voice available for general read-aloud. The app labels that voice as the device reader. It can move between passages, pause and restart the current passage, replay, and adjust speed. Timi's prompt audio requires an installed offline Nigerian English voice. The prompts and lesson remain readable without it. Reviewed Nigerian English recordings continue to play from the existing protected Study Coach service, with seeking, replay and speed controls in the app. The preview contains no production voice credential and launches no provider job from student playback.

GST111 and any other recorded pilot course still need approved source material, reviewed course questions, and one selected Nigerian English narrator before publication. The included two-minute warm-up teaches a general study technique. It is available offline and earns no account XP.

## Check on staging

1. Open Study Hub and tap Timi. Try a prompt and the warm-up. Choose the wrong answer, retry, and finish the activity.
2. Open a registered course with an existing NOUN Study Hub membership. Finish a lesson and answer a knowledge check. Watch for the saved completion, the earned XP, then the next unlocked activity.
3. Open Study progress, choose a day and expand a named course. Compare weekly completions, quiz accuracy and recent activity with the website for the same student. A course with no recorded quiz attempts shows guidance rather than a made-up accuracy figure.
4. Check an older question with a letter-based answer, and a question missing a marking key. Continue through the next eligible activity.
5. Test the reader with a real Android device voice. Check playback controls, backgrounding, reduced motion and the low-speed setting. Check an approved Nigerian English recording when available.

For rollback, restore the backed-up mobile bridge file and install the previous preview if desired. Course progress, purchases and reviewed recordings remain stored in the existing backend. Publishing to production and activating paid voice generation use the site owner's approval.
