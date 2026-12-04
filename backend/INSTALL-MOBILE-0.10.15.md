# NOUN Update 0.10.15 website update

This update adds Announcement Posts and Exam Posts to Mobile App Management. It uses the existing Central Account login and Quote Dashboard. The web designer or cPanel operator can install it alongside the existing mobile website API.

## cPanel installation

1. Back up the central account database and the two existing PHP files listed below.
2. In phpMyAdmin, select the **Central Account database** used by `/admin/mobile/`. Look for the `nu_mobile_motivation` and `nu_mobile_admin_audit` tables. Import `sql/mobile-editorial.sql` into that database.
3. In File Manager, upload the following files to their matching locations. The package uses paths relative to the account's home directory.

   | File | Destination in cPanel |
   | --- | --- |
   | `index.php` for the central API | `public_html/api/central/index.php` |
   | `editorial.php` | `public_html/nu-mobile/editorial.php` |
   | `index.php` for Mobile App Management | `public_html/admin/mobile/index.php` |

4. Sign in with your existing mobile administrator account. Open [Mobile App Management](https://nounupdate.com/admin/mobile/#posts). Use **Write a post** and choose **Announcement Posts** or **Exam Posts**. Enter a title, the post text and an audit reason. Select **Published** when the post is ready. Clear **Published** and save to withdraw a post.

This update assumes the existing mobile API installation includes `public_html/nu-mobile/content.php` and `public_html/nu-mobile/academic/classification.php`. The existing `NU_MOBILE_ADMIN_ACCOUNT_IDS` allowlist controls access to the admin forms.

## Home feeds

| Home shortcut | Source |
| --- | --- |
| Announcement Posts | Published Announcement Posts in Mobile App Management |
| Exam Posts | Published Exam Posts and exam-related articles from the existing website news and blog |
| General News | The general website news feed |
| Status Views | The existing website status uploader and `/fetch_statuses.php` feed |
| Reminders | Upcoming academic calendar dates, the student's next exam when available, and personal reminders on that device |
| Quote of the Day | The [Quote Dashboard](https://nounupdate.com/admin/mobile/#quotes) and its existing Power Space quote source |

The Quote Dashboard supports active, featured and scheduled quotes. The quote is selected for the Nigerian calendar day. An eligible quote selected earlier that day stays in place. You can edit its text in the dashboard to update it. Personal reminders appear inside the app.

## Verify and restore

Publish one approved announcement and one exam post. Pull down to refresh Home and open each shortcut. Confirm that the full text opens, the source link works when supplied, and withdrawing a post removes it after refresh. Open Status Views and check the most recent website status. Confirm that the selected daily quote appears under **General News** on Home.

To restore the previous website version, put back the two backed-up PHP files. Keep `nu_mobile_editorial_posts` if you want to retain drafts and publication history.
