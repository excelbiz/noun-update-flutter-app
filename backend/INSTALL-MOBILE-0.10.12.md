# NOUN Update 0.10.12

For an installation that already uses 0.10.11, back up the existing
public_html/nu-mobile/content.php and upload the supplied file to that
same cPanel path. The file preserves each published article's link
destinations and inline formatting in the existing mobile posts API.
This update requires no migration.

Install the 0.10.12 Android preview. In Updates, open a post containing
linked words and a visible web address. Check that both are underlined
and open their published destinations. Relative links use the original
article URL.

Open a previously purchased Exam Summary with PDF links. Tap an
internal table-of-contents link and a website link. The reader follows
page destinations within the PDF and opens web links in the device's
browser. Download PDF and Print PDF are available from the reader menu.

The Home screen reads the site's public fetch_statuses.php feed. Publish
an image, video or text update through the existing website uploader and
pull down on app Home. When the website feed has active updates, the app
shows the same sequence. Unpublished or expired updates should be omitted
by the website feed. Check media on an Android device using the same
uploaded files students will see.

For a fresh mobile API setup, use INSTALL-MOBILE-0.10.11.md with the
current full website API archive.
