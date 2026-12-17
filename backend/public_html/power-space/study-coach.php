<?php
declare(strict_types=1);
ini_set('display_errors', '0');
header('Cache-Control: private, no-store');
header('X-Content-Type-Options: nosniff');
header('X-Frame-Options: DENY');
$root = dirname(__DIR__);
require_once $root.'/nu-mobile/admin-access.php';
$admin = nu_mobile_require_power_space_admin($root);
require_once $root.'/nu-mobile/study-hub/coach-editor.php';

$escape = static fn(mixed $value): string => htmlspecialchars((string)$value, ENT_QUOTES|ENT_SUBSTITUTE, 'UTF-8');
$id = static fn(mixed $value): int => (int)filter_var($value, FILTER_VALIDATE_INT, ['options'=>['min_range'=>1]]);
$module = $id($_GET['module'] ?? null);
$selected = $id($_GET['revision'] ?? null);
$course = strtoupper(trim(is_string($_GET['course'] ?? null) ? $_GET['course'] : 'GST111'));
if (!preg_match('/\A[A-Z]{2,8}[0-9]{3,4}\z/D', $course)) $course = 'GST111';
$notice = $_SESSION['nu_study_coach_notice'] ?? '';
unset($_SESSION['nu_study_coach_notice']);
$csrf = nu_mobile_manager_csrf_token($admin);
$nonce = base64_encode(random_bytes(18));
header("Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-{$nonce}'; media-src 'self' blob:; form-action 'self'; base-uri 'none'; frame-ancestors 'none'");
$settings = $lessons = $revisions = $editing = $stats = $spend = [];
$ready = $generation = false;
try {
    $db = NuStudyCoachEditor::db($root);
    $coach = new NuStudyCoach($db);
    $editor = new NuStudyCoachEditor($db);
    if (isset($_GET['preview'])) {
        $preview = $coach->query("SELECT c.clip_key FROM study_hub_coach_revisions r JOIN study_hub_coach_clips c
            ON c.clip_key=r.clip_key WHERE r.id=? AND c.state='ready'", [$id($_GET['preview'])])->fetchColumn();
        if (!$preview || !($file = NuStudyCoach::audioFile($preview))) {
            throw new NuFailure(404, 'COACH_AUDIO', 'This revision has no recording ready to preview.');
        }
        NuStudyCoach::stream($file);
    }
    $settings = $coach->settings();
    if (!$settings) throw new RuntimeException('Study Coach migration missing.');
    $ready = true;
    $generation = NuStudyCoachEditor::azure() !== null && NuStudyCoach::storage() !== null;
    if (($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'POST') {
        nu_mobile_manager_verify_csrf(is_string($_POST['csrf'] ?? null) ? $_POST['csrf'] : '', $admin);
        $operation = $_POST['operation'] ?? null;
        $module = $id($_POST['module'] ?? null);
        $selected = $id($_POST['revision'] ?? null);
        if ($operation === 'settings') {
            $code = strtoupper(trim(is_string($_POST['pilot'] ?? null) ? $_POST['pilot'] : ''));
            $input = is_string($_POST['cap'] ?? null) ? trim($_POST['cap']) : '';
            if (!preg_match('/\A[0-9]{1,4}(?:\.[0-9]{1,6})?\z/D', $input)) {
                throw new InvalidArgumentException('Enter the monthly cap in US dollars, such as 3.50 or 0.');
            }
            $parts = explode('.', $input, 2);
            $cap = (int)$parts[0]*1000000+(int)str_pad($parts[1]??'',6,'0');
            $editor->configure($code, $id($_POST['sample'] ?? null), isset($_POST['enabled']), $cap);
            $notice = 'Pilot and generation settings saved.';
        } elseif ($operation === 'draft') {
            $selected = $editor->saveDraft($module, $_POST, (int)$admin);
            $notice = 'Draft saved. Review the source, script, transcript and feedback before approving it.';
        } elseif ($operation === 'approve') {
            if (($_POST['reviewed'] ?? null) !== 'yes') {
                throw new InvalidArgumentException('Confirm the source, English transcript, choices and feedback before approval.');
            }
            $mode = is_string($_POST['mode'] ?? null) ? $_POST['mode'] : '';
            $audio = null;
            if ($mode === 'recording') {
                $upload = $_FILES['audio'] ?? [];
                if (($_POST['recording_rights'] ?? null) !== 'yes' || ($upload['error'] ?? 1) !== UPLOAD_ERR_OK ||
                    ($upload['size'] ?? 0) > NuStudyCoach::AUDIO_LIMIT || !is_uploaded_file($upload['tmp_name'] ?? '')) {
                    throw new InvalidArgumentException('Choose an approved mono MP3 and confirm its commercial reuse rights.');
                }
                $audio = file_get_contents($upload['tmp_name'], false, null, 0, NuStudyCoach::AUDIO_LIMIT+1);
                if ($audio === false) throw new InvalidArgumentException('The recording could not be read.');
            }
            $module = $editor->approve($selected, (int)$admin, $mode, $audio);
            $notice = $mode === 'generate'
                ? 'Script approved. Review the clip status below, then preview and activate the revision when ready.'
                : 'Reviewed revision published. Course visibility follows the pilot settings.';
        } elseif ($operation === 'activate') {
            $module = $editor->rollback($selected, (int)$admin);
            $notice = 'The selected approved revision is now published.';
        } else {
            throw new InvalidArgumentException('Choose a Study Coach action.');
        }
        $_SESSION['nu_study_coach_notice'] = $notice;
        header('Location: /power-space/study-coach.php?'.http_build_query(['course'=>$course,'module'=>$module,'revision'=>$selected]), true, 303);
        exit;
    }
} catch (Throwable $error) {
    if (isset($_GET['preview'])) {
        http_response_code($error instanceof NuFailure ? $error->status : 503);
        header('Content-Type: text/plain; charset=utf-8');
        echo 'The recording is unavailable.';
        exit;
    }
    $notice = $error instanceof InvalidArgumentException ? $error->getMessage() : 'Study Coach is unavailable. Verify the Study Hub database and migration.';
    if (!$error instanceof InvalidArgumentException) error_log('[POWER SPACE STUDY COACH] '.get_class($error).' '.$error->getCode());
}

if ($ready) {
    try {
        $lessons = $coach->query("SELECT m.id,m.module_title,p.revision_id FROM learning_modules m
            LEFT JOIN study_hub_coach_publication p ON p.module_id=m.id
            WHERE m.course_code=? AND m.module_type='lesson' ORDER BY m.id LIMIT 400", [$course])->fetchAll();
        if (!in_array($module, array_map('intval',array_column($lessons,'id')), true)) $module = 0;
        if ($module) {
            $revisions = $coach->query('SELECT r.*,c.state FROM study_hub_coach_revisions r
                LEFT JOIN study_hub_coach_clips c ON c.clip_key=r.clip_key WHERE r.module_id=? ORDER BY r.id DESC LIMIT 25',
                [$module])->fetchAll();
            $selectedRows = array_filter($revisions, static fn(array $row): bool => (int)$row['id'] === $selected);
            $editing = $selectedRows ? $coach->content(reset($selectedRows)) : [];
        }
        $stats = $coach->query('SELECT * FROM study_hub_coach_events WHERE course_code=? ORDER BY event_date DESC LIMIT 31', [$course])->fetchAll();
        $spend = $coach->query("SELECT state,COUNT(*) jobs,SUM(cost_microusd) amount FROM study_hub_coach_clips
            WHERE source='azure' AND budget_month=? GROUP BY state", [gmdate('Y-m')])->fetchAll();
    } catch (Throwable $error) {
        error_log('[POWER SPACE STUDY COACH] '.get_class($error).' '.$error->getCode());
        $notice = 'Some Study Coach records could not load.';
    }
}
$url = '/power-space/study-coach.php?course='.rawurlencode($course);
?><!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Nigerian Study Coach | Power Space</title>
<style>
body{margin:0;background:#f4f8f3;color:#173a2a;font:16px/1.5 system-ui,sans-serif}main{max-width:66rem;margin:auto;padding:1.25rem}
a{color:#005d3c}section,article{background:white;padding:1rem;border-radius:14px;margin:1rem 0}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(18rem,100%),1fr));gap:1rem}
label{display:block;margin:0.65rem 0}input,textarea,select,button{font:inherit}textarea,input:not([type=checkbox]):not([type=radio]),select{display:block;width:100%;max-width:100%;box-sizing:border-box;padding:0.5rem}
button{padding:.55rem .85rem;background:#07593e;color:white;border:0;border-radius:8px;margin:.3rem 0}
audio{width:100%} .scroll{overflow:auto} table{border-collapse:collapse}th,td{text-align:left;padding:.35rem .6rem;border-bottom:1px solid #dbe6de}
small{color:#465950}.notice{background:#fff2c9;padding:.8rem;border-radius:.5rem}
</style>
<main>
<a href="/power-space/mobile-app-management.php">Mobile App Management</a>
<h1>Nigerian Study Coach</h1>
<?php if ($notice !== ''): ?><p class="notice" role="status"><?= $escape($notice) ?></p><?php endif; ?>
<?php if ($ready): ?>
<div class="grid">
<section><h2>Pilot settings</h2>
<form method="post" action="<?= $escape($url) ?>">
<input type="hidden" name="csrf" value="<?= $escape($csrf) ?>"><input type="hidden" name="operation" value="settings">
<label>Course code <input name="pilot" maxlength="12" value="<?= $escape($settings['course_code']) ?>"></label>
<label>Free sample module ID <input name="sample" type="number" min="1" value="<?= $escape($settings['sample_module_id']) ?>"></label>
<label>Monthly generation cap in USD <input name="cap" type="number" min="0" max="1000" step="0.000001" required value="<?= $escape(number_format((int)$settings['monthly_cap_microusd']/1000000,6,'.','')) ?>"></label>
<label><input type="checkbox" name="enabled" <?= $settings['enabled'] ? 'checked' : '' ?>> Enable this pilot course</label>
<p>Enable after 10–15 lessons are reviewed and the free sample has an approved recording.</p>
<button>Save pilot settings</button></form></section>
<section><h2>Generation this month</h2>
<p><?= $generation ? 'Server configuration permits approved generation.' : 'Generation is disabled. Approved recordings can be uploaded with the configured voice profile.' ?></p>
<?php if (!$spend): ?><p>No reserved or estimated synthesis spend this month.</p><?php endif; ?>
<?php foreach ($spend as $row): ?>
<p><?= $escape(ucfirst($row['state'])) ?> · <?= $escape($row['jobs']) ?> · USD <?= $escape(number_format((int)$row['amount']/1000000,6)) ?></p>
<?php endforeach; ?>
<small>Queued and interrupted requests reserve their estimated cost. Reconcile interrupted jobs with the provider before changing the voice profile or budget.</small>
</section></div>
<section><h2>Course lessons</h2><form method="get">
<label>Browse course <input name="course" maxlength="12" required value="<?= $escape($course) ?>"></label><button>See website lessons</button>
</form>
<?php if (!$lessons): ?><p>No existing learning-path lessons found for this course.</p><?php endif; ?>
<?php foreach ($lessons as $lesson): ?>
<p><a href="<?= $escape($url.'&module='.(int)$lesson['id']) ?>"><?= $escape($lesson['module_title']) ?></a>
<small> · Module <?= (int)$lesson['id'] ?> · <?= $lesson['revision_id'] ? 'Published revision '.(int)$lesson['revision_id'] : 'No coached revision' ?></small></p>
<?php endforeach; ?></section>
<?php if ($module): ?>
<section><h2>New draft for module <?= $module ?></h2>
<form method="post" action="<?= $escape($url.'&module='.$module.'&revision='.$selected) ?>">
<input type="hidden" name="csrf" value="<?= $escape($csrf) ?>"><input type="hidden" name="operation" value="draft">
<input type="hidden" name="module" value="<?= $module ?>">
<div class="grid">
<?php foreach (['source'=>['Official course source, unit and page',300],'introduction'=>['Introduction',340],
    'explanation'=>['Concept and course example',1800],'script'=>['Narration script',1800],
    'transcript'=>['Matching transcript',1950],'question'=>['Practice question',460],'recap'=>['Recap and next step',450]] as $key=>[$label,$max]): ?>
<label><?= $escape($label) ?><textarea name="<?= $escape($key) ?>" rows="<?= $max>500 ? 5 : 2 ?>" required maxlength="<?= $max ?>"><?= $escape($editing[$key]??'') ?></textarea></label>
<?php endforeach; ?>
</div>
<div class="grid">
<?php for ($i=0; $i<4; $i++): ?><div>
<label>Choice <?= $i+1 ?> <input name="options[]" maxlength="260" value="<?= $escape($editing['options'][$i]??'') ?>"></label>
<label>Feedback for choice <?= $i+1 ?><textarea name="feedback[]" rows="3" maxlength="540"><?= $escape($editing['feedback'][$i]??'') ?></textarea></label>
<label><input type="radio" name="correct_index" value="<?= $i ?>" <?= ($editing['correct_index']??null)===$i ? 'checked' : '' ?> required> Correct answer</label>
</div><?php endfor; ?></div>
<button>Save a new draft revision</button></form></section>
<section><h2>Review and publish</h2>
<?php foreach ($revisions as $revision): $rid=(int)$revision['id']; ?>
<article><h3>Revision <?= $rid ?> · <?= $revision['approved_at'] ? 'Approved' : 'Draft' ?></h3>
<p><?= $escape($revision['created_at']) ?> UTC · <?= $escape($revision['state'] ?? 'Transcript only') ?> ·
<a href="<?= $escape($url.'&module='.$module.'&revision='.$rid) ?>">Open content as an editable draft</a></p>
<?php if ($rid===$selected): ?>
<details open><summary>Review the saved script and transcript</summary><p style="white-space:pre-wrap"><?= $escape($editing['script']??'') ?></p>
<p style="white-space:pre-wrap"><?= $escape($editing['transcript']??'') ?></p></details>
<?php endif; ?>
<?php if ($revision['state']==='ready'): ?><audio controls preload="none" src="/power-space/study-coach.php?preview=<?= $rid ?>"></audio><?php endif; ?>
<form method="post" enctype="multipart/form-data" action="<?= $escape($url.'&module='.$module.'&revision='.$rid) ?>">
<input type="hidden" name="csrf" value="<?= $escape($csrf) ?>"><input type="hidden" name="revision" value="<?= $rid ?>">
<?php if ($revision['approved_at']): ?>
<?php if ($revision['state']===null || $revision['state']==='ready'): ?>
<button name="operation" value="activate">Activate this approved revision</button>
<?php endif; ?>
<?php else: ?>
<label><input type="checkbox" name="reviewed" value="yes" required> I verified the English script, transcript, source, practice question and feedback.</label>
<label>Publication option <select name="mode">
<option value="transcript">Publish reviewed text</option><option value="recording">Publish with the approved recording</option>
<?php if ($generation): ?><option value="generate">Approve script and queue one recording for preview</option><?php endif; ?>
</select></label>
<label>Approved MP3 <input type="file" name="audio" accept="audio/mpeg,.mp3"></label><audio controls hidden preload="none"></audio>
<label><input type="checkbox" name="recording_rights" value="yes"> This Nigerian English recording uses the approved voice and we have commercial reuse rights.</label>
<button name="operation" value="approve">Approve revision</button>
<?php endif; ?></form></article>
<?php endforeach; ?></section>
<?php endif; ?>
<section><h2><?= $escape($course) ?> pilot activity</h2>
<div class="scroll"><table><thead><tr><th>UTC day</th><th>Sample starts</th><th>Completions</th><th>Audio requests</th><th>App plays</th><th>Return visits</th></tr></thead>
<tbody><?php foreach ($stats as $row): ?><tr><?php foreach (['event_date','sample_starts','completions','audio_downloads','app_plays','return_visits'] as $name): ?><td><?= $escape($row[$name]) ?></td><?php endforeach; ?></tr><?php endforeach; ?></tbody></table></div>
</section>
<?php endif; ?>
<script nonce="<?= $escape($nonce) ?>">
for (const input of document.querySelectorAll('input[type=file]')) {
  const player=input.closest('form').querySelector('audio');
  let source;
  input.addEventListener('change', () => {
    if (source) URL.revokeObjectURL(source);
    player.pause();
    player.removeAttribute('src');
    player.hidden=!input.files.length;
    if (input.files.length) player.src=source=URL.createObjectURL(input.files[0]);
  });
}
</script>
</main></html>
