<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Content-Type: text/html; charset=utf-8');
header('Cache-Control: no-store');
header('X-Frame-Options: DENY');
header('X-Content-Type-Options: nosniff');

$root=dirname(__DIR__);
require_once $root.'/nu-mobile/admin-access.php';
$admin=nu_mobile_require_power_space_admin($root);
require_once $root.'/includes/central-auth.php';
require_once $root.'/nu-mobile/bootstrap.php';
require_once $root.'/nu-mobile/study-setup.php';
$setup=new NuMobileStudySetup($root,nu_auth_pdo(),$nuConfig);
$features=['mock'=>'Mock e-Exam','mock_sync'=>'Mock website result sync','pop'=>'POP Exam Practice'];
$csrf=nu_mobile_manager_csrf_token($admin);
$escape=static fn(string $text):string=>htmlspecialchars($text,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8');
$method=$_SERVER['REQUEST_METHOD']??'GET';
$message='';

if ($method==='POST') {
    $token=$_POST['csrf']??null;
    $feature=$_POST['feature']??null;
    try {
        nu_mobile_manager_verify_csrf(is_string($token)?$token:'',$admin);
    } catch (InvalidArgumentException $error) {
        nu_mobile_admin_page(403,'Reload Study setup','Your form expired. Reload Study setup to continue.',
            ['/power-space/mobile-study-setup.php'=>'Open Study setup']);
    }
    if (!is_string($feature)||!isset($features[$feature])) {
        nu_mobile_admin_page(422,'Choose an exam feature','Choose an exam storage setup option.',
            ['/power-space/mobile-study-setup.php'=>'Open Study setup']);
    }
    session_write_close();
    try {
        $state=$setup->install($feature);
        $message=$features[$feature].' storage is ready in '.$state['database'].'.';
        error_log('[MOBILE STUDY SETUP] Power Space admin '.$admin.' verified installed schema for '.$feature.'.');
    } catch (Throwable $error) {
        http_response_code(503);
        $message=NuMobileStudySetup::message($error);
        error_log('[MOBILE STUDY SETUP] '.$feature.' install failed: '.get_class($error).' '.$error->getCode());
    }
} elseif (!in_array($method,['GET','HEAD'],true)) {
    nu_mobile_admin_page(405,'Study setup','Open Study setup through Power Space.',
        ['/power-space/mobile-study-setup.php'=>'Open Study setup']);
}
if (session_status()===PHP_SESSION_ACTIVE) session_write_close();

$reports=[];
foreach ($features as $key=>$label) {
    try {
        $reports[$key]=$setup->check($key);
    } catch (Throwable $error) {
        $reports[$key]=['error'=>NuMobileStudySetup::message($error)];
        error_log('[MOBILE STUDY SETUP] '.$key.' check failed: '.get_class($error).' '.$error->getCode());
    }
}
?><!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Study setup | NOUN Update</title>
<style>
body{margin:0;background:#f4f7f2;color:#173a2a;font:16px system-ui,sans-serif}
main{max-width:46rem;margin:auto;padding:1.5rem}
section{background:#fff;border:1px solid #d9e4dc;border-radius:14px;margin:1rem 0;padding:1.25rem}
h1,h2{line-height:1.2}a{color:#005538;font-weight:600}code{overflow-wrap:anywhere}
button{font:inherit;background:#005538;color:#fff;border:0;border-radius:8px;padding:.75rem 1rem;cursor:pointer}
.notice{background:#fff0c0;padding:.75rem;border-radius:8px}
</style>
<main>
<a href="/power-space/mobile-app-management.php">Mobile App Management</a>
<?php if (is_readable(__DIR__.'/mobile-exam-summary-files.php')): ?> · <a href="/power-space/mobile-exam-summary-files.php">Exam Summary files</a><?php endif; ?>
<h1>Study setup</h1>
<p>Install missing mobile exam tables in the databases already used by the app.</p>
<?php if ($message!==''): ?><p class="notice" role="status"><?= $escape($message) ?></p><?php endif; ?>
<?php foreach ($features as $key=>$label): $report=$reports[$key]; ?>
<section>
<h2><?= $escape($label) ?></h2>
<?php if (isset($report['error'])): ?>
<p><?= $escape($report['error']) ?></p>
<?php else: ?>
<p>Database <code><?= $escape($report['database']) ?></code></p>
<?php if ($report['missing']): ?>
<p>Tables to install</p>
<ul><?php foreach ($report['missing'] as $table): ?><li><code><?= $escape($table) ?></code></li><?php endforeach; ?></ul>
<form method="post">
<input type="hidden" name="csrf" value="<?= $escape($csrf) ?>">
<input type="hidden" name="feature" value="<?= $escape($key) ?>">
<button type="submit">Install missing tables</button>
</form>
<?php else: ?><p>Exam storage is ready.</p><?php endif; ?>
<?php endif; ?>
</section>
<?php endforeach; ?>
</main>
</html>
