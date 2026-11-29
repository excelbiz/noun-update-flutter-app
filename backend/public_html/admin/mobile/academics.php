<?php
declare(strict_types=1);

ini_set('display_errors', '0');
header('Cache-Control: no-store');
header('X-Frame-Options: DENY');
header('X-Content-Type-Options: nosniff');

$root = dirname(__DIR__, 2);
require_once $root.'/includes/central-wallet-auth.php';
$account = nu_current_account(true);
$allowed = array_map('trim', explode(',', (string)getenv('NU_MOBILE_ADMIN_ACCOUNT_IDS')));
if (!$account || !in_array((string)$account['id'], $allowed, true)) {
    http_response_code(403);
    exit('Authorised mobile administrators only.');
}
require_once $root.'/nu-mobile/bootstrap.php';
require_once $root.'/nu-mobile/academic/classification.php';

try {
    $rulebook = new NuAcademicRulebook(nu_connect($nuConfig['content_db']));
    $published = $rulebook->active();
    $history = $rulebook->revisions();
} catch (Throwable $e) {
    error_log('[MOBILE ACADEMICS] Rules storage unavailable: '.get_class($e));
    http_response_code(503);
    exit('Install the mobile academic classification migration in the content database.');
}

function academicEscape(mixed $value): string
{
    return htmlspecialchars((string)$value, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
}

function academicCsv(): string
{
    $upload = $_FILES['rules'] ?? [];
    if (($upload['error']??null)!==UPLOAD_ERR_OK || !is_string($upload['tmp_name']??null)
        || !is_uploaded_file($upload['tmp_name'])) {
        throw new InvalidArgumentException('Choose the CSV file you want to review.');
    }
    return $upload['tmp_name'];
}

if (isset($_GET['export'])) {
    header('Content-Type: text/csv; charset=utf-8');
    header('Content-Disposition: attachment; filename="noun-update-assessment-rules.csv"');
    $out = fopen('php://output', 'wb');
    fputcsv($out, NuAcademicRulebook::COLUMNS, ',', '"', '');
    if ($_GET['export']==='current') {
        foreach ($rulebook->export() as $row) fputcsv($out, $row, ',', '"', '');
    }
    fclose($out);
    exit;
}

$csrf = nu_wallet_csrf_token('mobile-academics');
$message = null;
$preview = null;
$inspection = null;
if (($_SERVER['REQUEST_METHOD']??'GET')==='POST') {
    try {
        nu_wallet_verify_csrf((string)($_POST['csrf']??''), 'mobile-academics');
        $action = $_POST['action']??'';
        if ($action==='preview') {
            $file = academicCsv();
            $preview = NuAcademicRulebook::readCsv($file);
            $_SESSION['nu_mobile_academic_preview'] = [
                'sha'=>hash_file('sha256', $file), 'expires'=>time()+900,
                'revision'=>$published['revision'], 'admin'=>(int)$account['id'],
            ];
        } else {
            $reason = trim((string)($_POST['reason']??''));
            if ($reason==='' || mb_strlen($reason)>250 || !isset($_POST['approve'])) {
                throw new InvalidArgumentException('Confirm approval and include a reason of up to 250 characters.');
            }
            $base = filter_var($_POST['revision']??null, FILTER_VALIDATE_INT, ['options'=>['min_range'=>1]]);
            if (!$base) throw new InvalidArgumentException('Reload the current publication and try again.');
            if ($action==='publish') {
                $file = academicCsv();
                $check = $_SESSION['nu_mobile_academic_preview']??[];
                if (($check['admin']??null)!==(int)$account['id'] || ($check['expires']??0)<time()
                    || ($check['revision']??null)!==$base
                    || !hash_equals((string)($check['sha']??''), (string)hash_file('sha256', $file))) {
                    throw new InvalidArgumentException('Preview this exact file again before publishing.');
                }
                $rulebook->publish($base, (int)$account['id'], $reason, NuAcademicRulebook::readCsv($file));
                unset($_SESSION['nu_mobile_academic_preview']);
            } elseif ($action==='restore') {
                $restore = filter_var($_POST['restore']??null, FILTER_VALIDATE_INT, ['options'=>['min_range'=>1]]);
                if (!$restore) throw new InvalidArgumentException('Choose a publication to restore.');
                $rulebook->publish($base, (int)$account['id'], $reason, null, $restore);
            } else {
                throw new InvalidArgumentException('Choose a supported action.');
            }
            header('Location: academics.php?published=1', true, 303);
            exit;
        }
    } catch (Throwable $e) {
        $message = $e instanceof InvalidArgumentException ? $e->getMessage() : 'The change could not be saved.';
        if (!$e instanceof InvalidArgumentException) error_log('[MOBILE ACADEMICS] Publish failed: '.get_class($e));
    }
}
if (isset($_GET['course'])) {
    try {
        $course = nu_exact_course_code($_GET['course']);
        if ($course===null) throw new InvalidArgumentException('Enter an exact course code.');
        $inspection = $rulebook->lookup([$course],
            NuAssessmentClassifier::semester($_GET['semester']??''),
            NuAssessmentClassifier::context($_GET['programme']??''),
            NuAssessmentClassifier::context($_GET['faculty']??''));
    } catch (InvalidArgumentException $e) {
        $message = $e->getMessage();
    }
}
?><!doctype html>
<html lang="en">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Course and Examination Management | NOUN Update</title>
<style>
body{margin:0;background:#f4f7f2;color:#173a2a;font:16px/1.5 system-ui}main{margin:auto;max-width:1050px;padding:24px}
section{background:white;border:1px solid #d9e4dc;border-radius:14px;margin:18px 0;padding:20px}h1,h2{line-height:1.2}
a{color:#005538}label{display:block;margin:12px 0}input:not([type=checkbox]),select{display:block;max-width:100%;padding:8px;font:inherit}
button{background:#005538;color:white;border:0;border-radius:8px;padding:9px 15px;font:inherit;cursor:pointer}
table{width:100%;border-collapse:collapse}th,td{text-align:left;padding:7px;border-bottom:1px solid #ddd}.scroll{overflow:auto}
</style>
</head>
<body><main>
<p><a href="./">Mobile App Management</a></p>
<h1>Course and Examination Management</h1>
<p>Published revision <?=academicEscape($published['revision'])?> from <?=academicEscape($published['published_at'])?>.</p>
<?php if ($message!==null): ?><p role="alert"><?=academicEscape($message)?></p><?php endif; ?>
<?php if (isset($_GET['published'])): ?><p role="status">The new revision is available to the mobile API.</p><?php endif; ?>
<section>
<h2>Review a course</h2>
<form method="get">
<label>Exact course code <input name="course" required maxlength="32" value="<?=academicEscape($_GET['course']??'')?>"></label>
<label>Semester <input name="semester" placeholder="2026_2" maxlength="6" value="<?=academicEscape($_GET['semester']??'')?>"></label>
<label>Programme <input name="programme" maxlength="120" value="<?=academicEscape($_GET['programme']??'')?>"></label>
<label>Faculty <input name="faculty" maxlength="120" value="<?=academicEscape($_GET['faculty']??'')?>"></label>
<button>Check published rules</button>
</form>
<?php if ($inspection!==null): ?>
<ul>
<?php foreach ($inspection['items'][0]['components'] as $component): ?>
<li><?=academicEscape($component['component_key'])?> · <?=academicEscape($component['format'])?> · <?=academicEscape($component['status'])?>
<?php foreach ($component['source_urls'] as $source): ?> <a href="<?=academicEscape($source)?>" rel="noreferrer">Source</a><?php endforeach; ?></li>
<?php endforeach; ?>
</ul>
<?php endif; ?>
</section>
<section>
<h2>Preview and publish rules</h2>
<p><a href="?export=current">Download current rules</a> · <a href="?export=template">Download CSV template</a></p>
<p>Edit the full rules file. Publishing replaces the active set of rules. A row needs an exact course code and an assessment component. Use the official source for verified rules.</p>
<form method="post" enctype="multipart/form-data">
<input type="hidden" name="csrf" value="<?=academicEscape($csrf)?>">
<input type="hidden" name="action" value="preview">
<label>Rules CSV <input type="file" name="rules" accept=".csv,text/csv" required></label>
<button>Preview</button>
</form>
<?php if ($preview!==null): ?>
<h3><?=count($preview)?> valid rows</h3>
<p>Review the first <?=min(40,count($preview))?> rows below. Upload the same file to approve this revision.</p>
<div class="scroll"><table>
<thead><tr><?php foreach (NuAcademicRulebook::COLUMNS as $column): ?><th><?=academicEscape(str_replace('_',' ',$column))?></th><?php endforeach; ?></tr></thead>
<tbody><?php foreach (array_slice($preview,0,40) as $row): ?><tr>
<?php foreach (NuAcademicRulebook::COLUMNS as $column): ?><td><?=academicEscape($row[$column])?></td><?php endforeach; ?>
</tr><?php endforeach; ?></tbody></table></div>
<form method="post" enctype="multipart/form-data">
<input type="hidden" name="csrf" value="<?=academicEscape($csrf)?>">
<input type="hidden" name="action" value="publish">
<input type="hidden" name="revision" value="<?=academicEscape($published['revision'])?>">
<label>Reviewed rules CSV <input type="file" name="rules" accept=".csv,text/csv" required></label>
<label>Reason <input name="reason" required maxlength="250"></label>
<label><input type="checkbox" name="approve" required> Approve this ruleset for publication</label>
<button>Publish</button>
</form>
<?php endif; ?>
</section>
<section>
<h2>Publication history</h2>
<div class="scroll"><table><thead><tr><th>Revision</th><th>Published UTC</th><th>Administrator</th><th>Reason</th><th>Restored from</th></tr></thead><tbody>
<?php foreach ($history as $entry): ?>
<tr><td><?=academicEscape($entry['id'])?></td><td><?=academicEscape($entry['published_at'])?></td>
<td><?=academicEscape($entry['admin_id']??'Initial rules')?></td><td><?=academicEscape($entry['reason'])?></td><td><?=academicEscape($entry['restored_from'])?></td></tr>
<?php endforeach; ?>
</tbody></table></div>
<?php if (count($history)>1): ?>
<form method="post">
<input type="hidden" name="csrf" value="<?=academicEscape($csrf)?>">
<input type="hidden" name="action" value="restore">
<input type="hidden" name="revision" value="<?=academicEscape($published['revision'])?>">
<label>Earlier revision <select name="restore" required>
<option value="">Choose a revision</option>
<?php foreach (array_slice($history,1) as $entry): ?>
<option value="<?=academicEscape($entry['id'])?>"><?=academicEscape($entry['id'].' · '.$entry['published_at'])?></option>
<?php endforeach; ?>
</select></label>
<label>Reason <input name="reason" required maxlength="250"></label>
<label><input type="checkbox" name="approve" required> Approve restoring this ruleset as a new revision</label>
<button>Restore</button>
</form>
<?php endif; ?>
</section>
</main></body></html>
