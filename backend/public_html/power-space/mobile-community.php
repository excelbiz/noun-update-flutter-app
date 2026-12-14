<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');

$root=dirname(__DIR__);
require_once $root.'/nu-mobile/admin-access.php';
$admin=nu_mobile_require_power_space_admin($root);
require_once $root.'/nu-mobile/bootstrap.php';
require_once $root.'/nu-mobile/community/service.php';

$escape=static fn($value)=>htmlspecialchars((string)$value,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8');
$csrf=nu_mobile_manager_csrf_token($admin);
$notice='';
$reports=[];
try {
    $community=new NuCommunity($nuConfig);
    if (($_SERVER['REQUEST_METHOD']??'GET')==='POST') {
        nu_mobile_manager_verify_csrf(is_string($_POST['csrf']??null)?$_POST['csrf']:'',$admin);
        $community->resolve(is_string($_POST['report']??null)?$_POST['report']:'',is_string($_POST['action']??null)?$_POST['action']:'');
        $notice='The community report was updated.';
    } elseif (isset($_GET['media']) && is_string($_GET['media'])) {
        $file=$community->reportedAttachment($_GET['media']);
        header('Content-Type: '.$file['mime']);
        header('Content-Length: '.$file['size']);
        fpassthru($file['stream']);
        fclose($file['stream']);
        exit;
    }
    $reports=$community->reports();
} catch (NuFailure|InvalidArgumentException $error) {
    http_response_code($error instanceof NuFailure?$error->status:403);
    if (isset($_GET['media'])) exit;
    $notice=$error->getMessage();
}
?><!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Student Community | Power Space</title>
<style>
body{margin:0;background:#f4f7f3;color:#173a2a;font:16px system-ui,sans-serif}
main{max-width:50rem;margin:auto;padding:1.4rem}
article{background:white;padding:1.1rem;border:1px solid #d9e4dc;border-radius:14px;margin:1rem 0;overflow-wrap:anywhere}
a{color:#005238}form{display:flex;gap:.55rem;flex-wrap:wrap}
button{border:0;border-radius:7px;background:#005238;color:white;padding:.65rem .9rem;font:inherit;cursor:pointer}
blockquote{margin:.8rem 0;white-space:pre-wrap}img,video{max-width:100%;max-height:300px}audio{max-width:100%}
</style>
<main>
<a href="/power-space/mobile-app-management.php">Mobile App Management</a>
<h1>Student Community</h1>
<p>Review reports from NOUN programme, course and study-centre groups.</p>
<?php if ($notice!==''): ?><p role="status"><?= $escape($notice) ?></p><?php endif; ?>
<?php if (!$reports && $notice===''): ?><p>No reports need review.</p><?php endif; ?>
<?php foreach ($reports as $report): ?>
<article>
    <strong><?= $escape($report['reason']) ?></strong>
    <p><?= $escape($report['room']) ?> · <?= $escape($report['sender']) ?> · <?= $escape(date('d M Y H:i', (int)$report['created_at'])) ?></p>
    <?php if ($report['text']!==''): ?><blockquote><?= $escape($report['text']) ?></blockquote><?php endif; ?>
    <?php $media='/power-space/mobile-community.php?media='.$escape($report['id']); ?>
    <?php if ($report['kind']==='image'): ?>
        <img src="<?= $media ?>" alt="Reported image" loading="lazy">
    <?php elseif ($report['kind']==='video'): ?>
        <video src="<?= $media ?>" controls preload="none"></video>
    <?php elseif (in_array($report['kind'],['audio','voice'],true)): ?>
        <audio src="<?= $media ?>" controls preload="none"></audio>
    <?php endif; ?>
    <form method="post">
        <input type="hidden" name="csrf" value="<?= $escape($csrf) ?>">
        <input type="hidden" name="report" value="<?= $escape($report['id']) ?>">
        <button name="action" value="hide">Hide message</button>
        <button name="action" value="suspend">Hide and suspend</button>
        <button name="action" value="dismiss">Dismiss</button>
    </form>
</article>
<?php endforeach; ?>
</main>
</html>
