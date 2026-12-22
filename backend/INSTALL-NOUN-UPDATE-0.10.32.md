# NOUN Update 0.10.32

## cPanel update after 0.10.31

Back up the three PHP files in `CHANGES.csv`. Upload the matching copies from this ZIP to the same paths in cPanel File Manager. Replace `public_html/api/generate-exam.php` first. The update uses the existing POP tables and question-generation settings. The installation guide and CSV are for your reference.

## Verify on Android

Extract the Android preview ZIP and install the signed APK. The preview has its own first sign-in.

1. Open a purchased protected summary and a premium past question that includes download access. Save each PDF. It should appear in **Downloads/NOUN Update** or the folder you pick. Open the saved copy using the existing matric-number password.
2. Bookmark a page, move to a different page, and reopen the document. Use **Page bookmark → Go to page** to return to the saved page. Bookmarks are saved on the device for each signed-in account.
3. In POP Exam Practice, choose a written course and a difficulty without a saved paper. Start written practice. New papers use the website's existing generator and extracted course text. After a dropped response, the app checks the website bank for the completed paper before you try again.
4. Search for a course marked e-exam. Confirm that **Open Mock E-Exam** opens Mock with that course selected.

If POP reports a setup error, check **Power Space → Mobile App Management → Study Setup** for the required tables. A question service configuration error points to the existing provider key or model settings on the website. Error entries beginning with `[NOUN POP]` identify the website request outcome.

To roll back, restore the backed-up copies of the three PHP files and open the previous Android preview.
