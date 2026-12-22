# NOUN Update 0.10.31

## Website update in cPanel

Back up the six PHP files listed in `CHANGES.csv`. Copy the files inside `public_html/` from this ZIP to the same paths on the website. Replace `public_html/api/generate-exam.php` first, since the mobile adapter calls the updated generator. The CHANGE manifest and this guide are for your reference.

This release uses the existing POP grading tables, website AI configuration and private PDF masters. If an earlier POP setup is incomplete, use **Power Space → Mobile App Management → Study Setup** to check the bank. New questions need extracted text for the course and a working key for the website’s existing question-generation service. The selected difficulty controls generation and reuse. A paper contains one compulsory question and five optional questions.

## Android preview

Extract the Android preview ZIP and install its signed APK. Open the app labelled **NOUN Update Preview 0.10.31**.

1. Open **Profile → Refer & Earn** after signing in. Your invite code should load in the same session.
2. In POP Exam Practice, choose a written course with extracted material and a difficulty without a saved paper. Tap **Start written practice**, then open the same course and difficulty again to check reuse.
3. Search a course marked e-exam in the current course rules. **Open Mock E-Exam** should open the corresponding course in Mock practice.
4. Open a purchased protected summary or a past question with download access. Tap the download icon and confirm the matric number. Android 10 or later normally saves the PDF in **Downloads/NOUN Update**. The app uses the device’s save picker when a direct save fails. The saved copy uses your uppercase matric number without spaces or slashes as its password. Past questions bought with in-app reading access use the protected reader.
5. Answer a Study Sprint question correctly. Timi should celebrate on his own.

For rollback, restore the six backed-up PHP files and use the prior Android preview. The APK archive includes the build checksum.
