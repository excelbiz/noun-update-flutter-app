# NOUN Update 0.10.33

## cPanel update after 0.10.32

Back up the four PHP files in `CHANGES.csv`. Upload their matching copies from the ZIP to the same cPanel paths in the order shown in the CSV. Upload `public_html/api/central/index.php` last so the new route can call the updated generator. The update uses the existing POP exam tables and website AI settings.

## Generate a paper in the app

Install the signed 0.10.33 Android preview and sign in. Open **POP Exam Practice**, select a written course and difficulty, and tap **Generate new paper**. A new paper uses Moderate when Any difficulty is selected. The existing website generator writes six new questions from the course material, opens the paper in the app, and saves that exact set and marking scheme for grading. The app checks for that specific paper if a connection drops. **Find saved POP papers** lists prepared papers for revision. E-exam courses still open Mock E-Exam.

To verify generation, use a course and difficulty that already has a saved paper. Generate a new set and compare it with the saved questions. After completing it, generate again to verify that a second set opens. Each generation uses the website AI service and counts toward the existing hourly preparation allowance. Opening a saved paper uses the question bank.

The preview installs alongside earlier previews. To roll back, restore the four backed-up PHP files and open the previous Android app.
