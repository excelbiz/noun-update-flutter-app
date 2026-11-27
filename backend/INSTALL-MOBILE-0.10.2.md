# NOUN Update 0.10.2 preview: connect to your website

The app already points to `https://nounupdate.com/api/v1` for public data
and `/api/central/index.php` for the Central Account. On the checked live
site, the mobile service directory and central bootstrap PHP entry points
returned website 404 pages. Install the server files before expecting live
content in the APK.

## Deploy on staging first

1. Back up the target folders. Upload only `public_html/api/v1/`,
   `public_html/api/central/` and `public_html/nu-mobile/` from this ZIP
   into their corresponding folders. Keep hidden `.htaccess` files. Do not
   replace the parent `api` directory or other routes. If there are newer
   hosted mobile files, compare and merge rather than overwriting them.
2. Preserve the site's existing `includes/central-auth.php`,
   `includes/central-wallet-bootstrap.php`, authentication and payment code,
   `course/` and `academic-calendar-core/`. These are site dependencies,
   not replacements included in the ZIP. The central endpoint must be
   able to receive an HTTPS Authorization bearer header. The protected
   `nu-mobile/` directory must return 403 or 404 to direct HTTP requests.
3. Configure the real Power Space content connection in protected
   `nu-mobile/config.local.php` or the PHP environment. See
   `nu-mobile/config.example.php`. Start with no payment configuration changes.
   Keep existing gateway keys and wallet balances in place.
4. For a first installation, review the two supplied additive SQL files and
   existing database versions. `sql/install.sql` belongs on the database
   used by the existing Course Summary mobile adapters;
   `sql/companion.sql` belongs on the central account database returned by
   `nu_auth_pdo()`. Review against the host's existing workspace, tap-to-save,
   settings and Premium tables before importing. POP introduces no SQL
   migration. Do not migrate, copy or combine wallet balances.
5. Verify `/api/v1/services` returns a JSON list, then independently verify
   `/api/v1/posts/news`, `/api/v1/materials` and `/api/v1/calendar` return
   actual content from the site. Use `backend/tools/verify_live_api.py` from
   the repository if desired. A successful services response alone does not
   prove DB access. Public news, materials, calendar and POP do not need
   the wallet database to be reachable.
6. The central bootstrap URL without a bearer should respond with JSON
   `401 LOGIN_REQUIRED`. In a protected test environment, use a test
   account to verify native sign-in and compare its wallet and purchases
   with the website. Verify before enabling financial routes for students.
7. Open the preview APK, pull down on Home, and compare its Latest Updates
   to a known published Power Space post. Course Materials and Academic
   Calendar should read actual site content. No APK rebuild is required
   for subsequent posts.

## Publish POP papers

The free native POP screen uses approved written practice papers. It can
reuse your existing site questions, without running the site's AI generator
or reading students' answers and history. To prepare a draft export:

1. Fill in `templates/pop-eligible-courses.csv` using your verified list of
   eligible POP courses and their levels. The exporter does not infer a
   course's exam format or level from its code.
2. Run this command with the host's PHP CLI. The existing
   `api/_bootstrap.php` provides the site's database connection.

   ```sh
   php tools/export-pop-papers.php /absolute/path/to/public_html pop-eligible-courses.csv > pop-review.json
   ```

3. The exporter reads `extracted_texts` and `ai_question_cache`, selecting
   the site's `noun_pop_v2` cache with one compulsory and five optional
   questions per paper. It reads no student records and makes no writes.
   Every result starts with `published: false`. Review the questions,
   answers, and paper title, then approve only the intended papers.
4. To publish a reviewed export or hand-authored question sets:

- Copy `templates/mobile-pop-papers.json` outside `public_html`, for example
  into `nounupdate-private/`. Set `NU_POP_PAPERS_FILE` in PHP or
  `pop_papers_file` in `nu-mobile/config.local.php` to that absolute path.
- Each object in `papers` has:
  - `id`: a stable slug like `mth301-practice-r1`. Create a new ID when
    changing question order/content so saved attempt marks remain correct.
  - `published`: true only for operator-reviewed public material.
  - `exam_mode`: `pop`, based on authoritative course/exam classification,
    not inferred from the digits in the course code.
  - `level`: an integer 300 through 900 in increments of 100.
  - `course_code`, `title`, `difficulty` (`easy`, `moderate`, `hard`),
    and optional `instructions`.
  - `questions`: 1–30 objects with `prompt`, optional integer `marks`,
    and optional `model_answer`. Use plain text throughout.
- Publish only content approved for general student access. Do not include
  user history, personally identifiable data, restricted exam material, or
  drafts in the export. Replace the export atomically after validation.
- `GET /api/v1/pop-practice` lists published 300+ POP papers. It accepts
  optional `course` and `difficulty` filters. The detail endpoint
  `GET /api/v1/pop-practice/{id}` returns a single approved paper.
- Practice progress stays on the device, separate per signed-in account or
  guest. The app supports writing in a notebook, tracking attempted questions
  and reviewing model answers. It does not award a score for subjective answers
  and does not mix this progress with the website's POP history.

Restore the original files from backup if needed. Do not restore stale wallet
balances or reverse any real ledger transactions as part of an app rollback.
