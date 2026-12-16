<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');
header('Content-Security-Policy: frame-ancestors \'none\'; form-action \'self\'; base-uri \'none\'');
header('Referrer-Policy: no-referrer');

$root=dirname(__DIR__);
require_once $root.'/includes/central-auth.php';
require_once $root.'/nu-mobile/mobile-accounts.php';
$account=nu_current_account(true);
$message=null;
$request=null;
$escape=static fn(string $value): string=>htmlspecialchars($value,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8');
if ($account) {
    if (session_status()!==PHP_SESSION_ACTIVE) session_start();
    $id=(int)$account['id'];
    if (($_SESSION['nu_delete_account']??null)!==$id || empty($_SESSION['nu_delete_csrf'])) {
        $_SESSION['nu_delete_account']=$id;
        $_SESSION['nu_delete_csrf']=bin2hex(random_bytes(32));
    }
    $csrf=(string)$_SESSION['nu_delete_csrf'];
    $service=new NuMobileAccounts(nu_auth_pdo());
    try {
        if (($_SERVER['REQUEST_METHOD']??'GET')==='POST') {
            if (!is_string($_POST['csrf']??null) || !hash_equals($csrf,$_POST['csrf'])
                || ($_POST['confirm']??null)!=='yes') {
                http_response_code(422);
                $message='Confirm the request and try again.';
            } else {
                $service->requestDeletion($id);
                header('Location: /account/delete-request.php',true,303);
                exit;
            }
        }
        $request=$service->deletionStatus($id);
    } catch (Throwable $error) {
        http_response_code(503);
        error_log('[ACCOUNT DELETION] '.get_class($error));
        $message='Account deletion requests are temporarily unavailable. Please try again shortly.';
    }
}
?><!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Account deletion request | NOUN Update</title>
<style>
body{background:#f5f8f4;color:#163a2a;font:16px/1.55 system-ui,sans-serif}
main{max-width:39rem;padding:1.4rem;margin:6vh auto;background:white;border-radius:16px}
a{color:#006140}button{padding:.75rem 1rem;background:#704039;color:white;border:0;border-radius:8px;font:inherit}
</style>
<main>
<h1>Request NOUN Update account deletion</h1>
<p>This request covers your NOUN Update Central Account and the app data associated with it. Deletion may remove access to your saved work, purchases, and wallet. NOUN Update will review the request. Records required for legal, accounting, or fraud-prevention purposes may be retained.</p>
<?php if ($message!==null): ?><p role="status"><?= $escape($message) ?></p><?php endif; ?>
<?php if (!$account): ?>
<p><a href="/account/login.php?return=%2Faccount%2Fdelete-request.php">Sign in to request account deletion</a></p>
<?php elseif ($request!==null): ?>
<p role="status">Request status <strong><?= $escape($request['status']) ?></strong></p>
<?php elseif ($message===null || http_response_code()===422): ?>
<form method="post">
<input type="hidden" name="csrf" value="<?= $escape($csrf) ?>">
<p><label><input type="checkbox" name="confirm" value="yes" required> I want NOUN Update to review deletion of my account and associated data.</label></p>
<button type="submit">Submit deletion request</button>
</form>
<?php endif; ?>
<p><a href="https://nounupdate.com">NOUN Update home</a></p>
</main>
</html>
