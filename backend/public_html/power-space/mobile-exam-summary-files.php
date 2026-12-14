<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Content-Type: text/html; charset=utf-8');
header('Cache-Control: no-store');
header('X-Frame-Options: DENY');
header('X-Content-Type-Options: nosniff');

$root = dirname(__DIR__);
require_once $root.'/nu-mobile/admin-access.php';
$admin = nu_mobile_require_power_space_admin($root);
require_once $root.'/nu-mobile/bootstrap.php';
require_once $root.'/nu-mobile/study-commerce/exam-catalogue.php';

$page = '/power-space/mobile-exam-summary-files.php';
$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
$csrf = nu_mobile_manager_csrf_token($admin);
$escape = static fn(string $value):string => htmlspecialchars($value,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8');
$revision = static fn(array $row):string => hash('sha256',serialize([
    $row['id'], $row['file_path'], $row['storage_type'] ?? null, $row['security_level'] ?? null,
]));
$catalogue = new NuExamSummaryCatalogue($nuConfig);
$reader = new NuSummaryReader($nuConfig);

if (!in_array($method,['GET','HEAD','POST'],true)) {
    nu_mobile_admin_page(405,'Open Exam Summary files','Open this page through Power Space.',[$page=>'Exam Summary files']);
}
if ($method==='POST') {
    try {
        nu_mobile_manager_verify_csrf(is_string($_POST['csrf'] ?? null) ? $_POST['csrf'] : '',$admin);
    } catch (InvalidArgumentException) {
        nu_mobile_admin_page(403,'Reload Exam Summary files','Your form expired. Reload the page and try again.',[$page=>'Exam Summary files']);
    }
}
session_write_close();

$query = is_string($_GET['q'] ?? null) ? mb_substr(trim($_GET['q']),0,100) : '';
$id = filter_var(($method==='POST' ? $_POST : $_GET)['file_id'] ?? null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
$notice = '';
$details = '';
$results = [];
$selected = null;
$publisherAllowed = false;

try {
    $selected = $id ? ($catalogue->rows([$id])[$id] ?? null) : null;
    $results = $catalogue->search($query);
    if ($id && $selected===null) $notice = 'This Exam Summary ID is unavailable.';
    if ($selected!==null) {
        $helper = $root.'/includes/summary-private-storage.php';
        if (is_readable($helper)) {
            require_once $helper;
            $publisher = function_exists('nu_summary_private_config') ? nu_summary_private_config() : [];
            $publisherAllowed = !empty($publisher['enabled'])
                && in_array((int)$admin,(array)($publisher['admin_ids'] ?? []),true)
                && function_exists('nu_summary_store_master')
                && count($catalogue->storageColumns())===2;
        }
    }
    if ($method==='POST') {
        if ($selected===null || !$publisherAllowed) {
            throw new NuFailure(403,'SUMMARY_PUBLISHER_SETUP','Use the authorised Exam Summary publisher account with private uploads enabled.');
        }
        $expected = $_POST['revision'] ?? null;
        if (!is_string($expected) || !hash_equals($revision($selected),$expected)) {
            throw new NuFailure(409,'SUMMARY_UPDATED','The catalogue entry changed. Check the current link before attaching a PDF.');
        }

        $stored = null;
        $discard = true;
        try {
            $upload = $_FILES['master'] ?? [];
            if (!is_array($upload) || ($upload['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_OK) {
                throw new NuFailure(422,'SUMMARY_UPLOAD','Choose the original master PDF and check the hosting upload limit.');
            }
            $stored = nu_summary_store_master($upload);
            $source = NuSummaryReader::source((string)$stored['key']);
            if (function_exists('nu_summary_worker')) nu_summary_worker(['mode'=>'validate','master'=>$stored['path']]);
            $reader->read($source,0);
            $statement = $catalogue->connection()->prepare("UPDATE files SET file_path=?, storage_type='private_local',
                security_level=GREATEST(COALESCE(security_level,0),2)
                WHERE id=? AND file_path <=> ? AND storage_type <=> ? AND security_level <=> ?");
            // Retain the upload if the database connection drops during the update.
            $discard = false;
            $statement->execute([(string)$stored['key'],$id,$selected['file_path'],$selected['storage_type'],$selected['security_level']]);
            if ($statement->rowCount()!==1) {
                $discard = true;
                throw new NuFailure(409,'SUMMARY_UPDATED','The catalogue entry changed. Check the current link before attaching a PDF.');
            }
        } finally {
            if ($discard && is_string($stored['path'] ?? null)) @unlink($stored['path']);
        }
        error_log('[MOBILE SUMMARY] Power Space admin '.$admin.' linked private master for file #'.$id);
        header('Location: '.$page.'?file_id='.$id.'&saved=1',true,303);
        exit;
    }
} catch (Throwable $error) {
    http_response_code($error instanceof NuFailure ? $error->status : 503);
    $notice = $error instanceof NuFailure ? $error->getMessage() : 'The file check could not finish. See the PHP error log.';
    error_log('[MOBILE SUMMARY] Power Space file check failed: '.get_class($error).' '.$error->getCode()
        .($id ? ' for file #'.$id : ''));
}

if ($selected!==null) {
    if (!NuSummaryReader::protectedRecord($selected)) {
        $details = 'This catalogue entry uses a legacy PDF link.';
    } else {
        try {
            $ready = $reader->read($catalogue->checkoutSource($selected),0);
            $details = 'Private master is ready in the app ('.$ready['pages'].' pages).';
        } catch (NuFailure $error) {
            $details = $error->getMessage();
        }
    }
    if ($notice==='' && ($_GET['saved'] ?? null)==='1') {
        $notice = 'The selected Exam Summary now points to the uploaded private master.';
    }
}
?><!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Exam Summary files | NOUN Update</title>
<style>
body{margin:0;background:#f4f7f2;color:#173a2a;font:16px system-ui,sans-serif}
main{max-width:46rem;margin:auto;padding:1.5rem}
section{background:#fff;border:1px solid #d9e4dc;border-radius:14px;margin:1rem 0;padding:1.25rem}
label{display:block;margin:.5rem 0}a{color:#005538;font-weight:600}
input,button{font:inherit;padding:.5rem;max-width:100%;box-sizing:border-box}
button{background:#005538;color:#fff;border:0;border-radius:8px;margin:.5rem 0}
.notice{background:#fff0c0;padding:.75rem;border-radius:8px}
</style>
<main>
<a href="/power-space/mobile-study-setup.php">Study setup</a>
<h1>Exam Summary files</h1>
<p>Check the catalogue used by the mobile checkout and attach a private master to an existing summary.</p>
<?php if ($notice!==''): ?><p class="notice" role="status"><?= $escape($notice) ?></p><?php endif; ?>
<section>
<form method="get" action="<?= $escape($page) ?>">
<label for="q">Course code, summary title or file ID</label>
<input id="q" name="q" type="search" value="<?= $escape($query) ?>" maxlength="100" required>
<button type="submit">Find summary</button>
</form>
<?php if ($query!=='' && !$results): ?><p>No summaries match.</p><?php endif; ?>
<?php if ($results): ?><ul>
<?php foreach ($results as $result): ?>
<li><a href="<?= $escape($page.'?file_id='.(int)$result['id'].'&q='.rawurlencode($query)) ?>"><?= $escape('#'.$result['id'].' '.$result['name']) ?></a></li>
<?php endforeach; ?>
</ul><?php endif; ?>
</section>
<?php if ($selected!==null): ?>
<section>
<h2><?= $escape('#'.$selected['id'].' '.$selected['name']) ?></h2>
<p><?= $escape($details) ?></p>
<?php if ($publisherAllowed): ?>
<form method="post" enctype="multipart/form-data" action="<?= $escape($page) ?>">
<input type="hidden" name="csrf" value="<?= $escape($csrf) ?>">
<input type="hidden" name="file_id" value="<?= (int)$selected['id'] ?>">
<input type="hidden" name="revision" value="<?= $escape($revision($selected)) ?>">
<label for="master">Original master PDF for this summary</label>
<input id="master" name="master" type="file" accept="application/pdf,.pdf" required>
<button type="submit">Attach private master</button>
</form>
<?php else: ?><p>Private upload access follows the existing website publisher settings.</p><?php endif; ?>
</section>
<?php endif; ?>
</main>
</html>
