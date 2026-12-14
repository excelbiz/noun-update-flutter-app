<?php
// Optional: copy to config.local.php INSIDE this protected directory.
// Wallet credentials default to the EXISTING course/.noun-summary.env settings.
// Never point the wallet connection at a new/empty database.
return [
    'site_url' => 'https://nounupdate.com',
    // Import sql/academic-classification.sql into content_db before enabling.
    // 'academic_classification_enabled' => true,
    // Set only if the site's active academic semester differs from the civil half-year.
    // 'academic_timetable_semester' => '2026_2',
    // Set false if a new 2026_2 import uses the legacy markers as true variant codes.
    // 'academic_timetable_legacy_batch_aliases' => false,
    // Private, reviewed export of publishable Pen-on-Paper practice questions.
    // 'pop_papers_file' => '/home/your-account/nounupdate-private/mobile-pop-papers.json',
    // Optional operator-approved JSON outside the public web root.
    // 'native_information_file' => '/home/your-account/private/mobile-information.json',
    // 'past_questions_source' => 'website', // Use the public website Past Questions list.
    // Optional approved PDF index if the public website catalogue is unavailable.
    // 'past_questions_file' => '/home/your-account/private/mobile-past-questions.json',
    // Set this only if Mock credentials are not already supplied as NU_MOCK_DB_*.
    // 'mock_db' => ['host'=>'localhost', 'name'=>'existing_mock_database', 'user'=>'existing_mock_user', 'pass'=>'...'],
    // Keep the existing attempt database once mobile attempts have been recorded.
    // 'mock_attempt_db' => ['host'=>'localhost', 'name'=>'existing_attempt_database', 'user'=>'existing_attempt_user', 'pass'=>'...'],
    // Reuse the website's Course Summary text/cache database if different from wallet_db.
    // 'summary_db' => ['host'=>'localhost', 'name'=>'existing_summary_database', 'user'=>'existing_summary_user', 'pass'=>'...'],
    // Set only when the website catalogue uses a different database from the defaults.
    // 'content_db' => ['host'=>'localhost','name'=>'existing_content_database','user'=>'existing_content_user','pass'=>'...'],
    // Retains the existing Exam Summary checkout's 1.5% service charge.
    'exam_fee_basis_points' => 150,
    // Existing files.id => PDF path relative to public_html, inside download_roots.
    // 'exam_summary_local_files' => [123 => 'file_storage/course-summary.pdf'],
    // Both readers can use the interpreter in the existing summary-private-storage.php.
    // Set this only when you have a separate tested executable with PyMuPDF and Pillow.
    // 'premium_paper_python' => '/absolute/path/to/the/verified/virtualenv/bin/python',
    // The app uses the live TMA core's price. A false value disables app requests.
    // 'tma_solver_enabled' => false,
    // Optional Android/iOS News & Posts banner; leave off before AdMob review.
    // 'mobile_news_ads_enabled' => true,
    // Optional override. The delivery relay requires a private directory with mode 0700.
    // 'community_relay_dir' => '/home/your-account/nounupdate-private/mobile-community',
    // 'mobile_community_enabled' => false,
    // Legacy locked masters only. Keys are the private source's 48-character identifier.
    // 'study_pdf_master_passwords' => ['your_master_identifier'=>'the_known_publisher_password'],
    // Local purchased files may ONLY be streamed from these directories.
    'download_roots' => [dirname(__DIR__) . '/file_storage'],
];

