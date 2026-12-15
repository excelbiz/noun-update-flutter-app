# NOUN Update 0.10.25

## Install on cPanel

Extract the ZIP and copy these updated files into the corresponding `public_html` directories on nounupdate.com. Keep your existing `nu-mobile/config.local.php` and the private PDF masters. This update uses the existing wallet and study tables.

| cPanel path under `public_html` | Change |
| --- | --- |
| `api/central/index.php` | Account-specific Exam Summary purchase checks |
| `nu-mobile/content.php` | Article tables and formatted cell links |
| `nu-mobile/paper-reader.php`, `nu-mobile/render-paper.py` | Readable watermarked pages for both protected readers |
| `nu-mobile/study-commerce/exams.php`, `nu-mobile/study-commerce/website-orders.php`, `nu-mobile/study-commerce/summary-reader.php` | Purchased PDF names, website receipt matching and protected summary reading |
| `nu-mobile/community/service.php` | Student post and status reactions |

Use the earlier installation guides packaged here for a first-time setup or if your server is missing the earlier study updates.

## Verify from an Android device

1. Install the 0.10.25 preview. Open a news or scholarship post with a table. Swipe across a wide table and tap a link inside a cell.
2. Open Course Materials, choose **Open this tool**, then revisit it. The question-mark button opens the guide again when needed.
3. In Community, allow microphone access. Hold the mic and release to send. Repeat and slide left to discard. Slide up to lock, then use the stop control to preview before sending. Press and hold a student post to pick an emoji.
4. With an account that owns both document types, open a Premium Past Question and an Exam Summary. Turn to the next page. Android should block screen capture while the protected reader is open. An eligible export still uses a matric-number password.
5. Open the Exam Summary catalogue. An owned title should show **Already purchased** and open from its own row. The cart opens the bookshelf with the names of purchased files.

If one PDF fails, check **Power Space → Mobile App Management → Exam Summary file check** for its master and renderer status. Capture the title, page number and on-screen message when reporting a reader issue. Keep passwords and complete private paths out of support messages.
