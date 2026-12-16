<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');
$root=dirname(__DIR__);
require_once $root.'/nu-mobile/admin-access.php';
$admin=(int)nu_mobile_require_power_space_admin($root);
require_once $root.'/includes/central-auth.php';
require_once $root.'/nu-mobile/mobile-accounts.php';

$accounts=new NuMobileAccounts(nu_auth_pdo());
$csrf=nu_mobile_manager_csrf_token((string)$admin);
$escape=static fn(mixed $value): string=>htmlspecialchars((string)$value,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8');
$notice=null;
$referrals=$deletions=[];
try {
    if (($_SERVER['REQUEST_METHOD']??'GET')==='POST') {
        nu_mobile_manager_verify_csrf(is_string($_POST['csrf']??null)?$_POST['csrf']:'',(string)$admin);
        $account=filter_input(INPUT_POST,'account',FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
        if (!$account) throw new InvalidArgumentException('Select a valid account.');
        $action=$_POST['action']??null;
        if ($action==='approve') {
            require_once $root.'/includes/central-wallet-bootstrap.php';
            $reference=$accounts->approveReferral(nu_cwallet_pdo(),$account,$admin,$_POST['reward']??null);
            $notice='Referral credit confirmed. Reference '.$reference.'.';
        } elseif ($action==='decline') {
            $accounts->declineReferral($account,$admin);
            $notice='The referral was declined.';
        } elseif ($action==='processing' || ($action==='completed' && ($_POST['confirm']??null)==='yes')) {
            $accounts->reviewDeletion($account,$admin,$action);
            $notice='The deletion request status was updated.';
        } else {
            throw new InvalidArgumentException('Choose an action and confirm it where required.');
        }
    }
    $referrals=$accounts->pendingReferrals();
    $deletions=$accounts->pendingDeletions();
} catch (Throwable $error) {
    $notice=$error instanceof NuFailure || $error instanceof InvalidArgumentException
        ? $error->getMessage() : 'The request could not be processed. Check the account setup and try again.';
    if (!$error instanceof NuFailure && !$error instanceof InvalidArgumentException) {
        error_log('[MOBILE ACCOUNT REQUESTS] '.get_class($error).' '.$error->getCode());
    }
    try {
        $referrals=$accounts->pendingReferrals();
        $deletions=$accounts->pendingDeletions();
    } catch (Throwable) {}
}

?><!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Mobile account requests | Power Space</title>
<style>
body{background:#f5f8f4;color:#163a2a;font:16px/1.5 system-ui,sans-serif}
main{max-width:50rem;margin:auto;padding:1.4rem}article{background:white;padding:1rem;border-radius:12px;margin-bottom:.75rem}
a{color:#006140}form{display:flex;gap:.6rem;flex-wrap:wrap;align-items:center}button,input{font:inherit}
</style>
<main>
<a href="/power-space/mobile-app-management.php">Mobile App Management</a>
<h1>Mobile account requests</h1>
<?php if ($notice!==null): ?><p role="status"><?= $escape($notice) ?></p><?php endif; ?>
<h2>Referral rewards</h2>
<p>Confirm eligibility before setting an amount. Both students need separate linked wallets and verified accounts. Credits appear in the inviter’s Central Wallet.</p>
<?php if (!$referrals): ?><p>No referrals to review.</p><?php endif; ?>
<?php foreach ($referrals as $row): ?>
<article>
<p>Inviter #<?= $escape($row['inviter_id']) ?> · invited student #<?= $escape($row['invited_id']) ?> · <?= $escape($row['created_at']) ?></p>
<p><?= $row['inviter_verified'] && $row['invited_verified'] ? 'Both emails verified' : 'Email verification pending' ?></p>
<form method="post">
<input type="hidden" name="csrf" value="<?= $escape($csrf) ?>">
<input type="hidden" name="account" value="<?= $escape($row['invited_id']) ?>">
<?php if ($row['status']==='pending'): ?>
<label>Approved reward (₦) <input name="reward" inputmode="decimal" type="number" min="0.01" max="10000" step="0.01"></label>
<button name="action" value="approve">Approve and credit</button>
<button name="action" value="decline">Decline</button>
<?php else: ?>
<p>Approved reward ₦<?= $escape(nu_decimal((int)$row['reward_minor'])) ?></p>
<button name="action" value="approve">Retry wallet credit</button>
<?php endif; ?>
</form>
</article>
<?php endforeach; ?>
<h2>Account deletion requests</h2>
<p>Review the account and associated data across the website and app. Mark a request complete after the deletion work is finished and the student has received confirmation.</p>
<?php if (!$deletions): ?><p>No deletion requests to review.</p><?php endif; ?>
<?php foreach ($deletions as $row): ?>
<article>
<p>Account #<?= $escape($row['account_id']) ?> · <?= $escape($row['email']??'') ?> · <?= $escape($row['created_at']) ?></p>
<form method="post">
<input type="hidden" name="csrf" value="<?= $escape($csrf) ?>">
<input type="hidden" name="account" value="<?= $escape($row['account_id']) ?>">
<?php if ($row['status']==='requested'): ?>
<button name="action" value="processing">Start review</button>
<?php else: ?>
<label><input type="checkbox" name="confirm" value="yes" required> Deletion has been completed and confirmed</label>
<button name="action" value="completed">Record completion</button>
<?php endif; ?>
</form>
</article>
<?php endforeach; ?>
</main>
</html>
