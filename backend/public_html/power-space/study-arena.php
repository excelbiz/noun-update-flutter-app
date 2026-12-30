<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Cache-Control: no-store');
header('X-Frame-Options: DENY');
header('X-Content-Type-Options: nosniff');
$root=dirname(__DIR__);
require_once $root.'/nu-mobile/admin-access.php';
$admin=nu_mobile_require_power_space_admin($root);
require_once $root.'/includes/central-auth.php';
require_once $root.'/includes/central-wallet-bootstrap.php';
require_once $root.'/nu-mobile/bootstrap.php';
require_once $root.'/nu-mobile/companion/analytics.php';
require_once $root.'/nu-mobile/mock/service.php';
require_once $root.'/nu-mobile/semester-learning/service.php';
require_once $root.'/nu-mobile/arena/service.php';
$esc=static fn(mixed $v):string=>htmlspecialchars((string)$v,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8');
$notice='';$term='';$claims=[];$budget=['enabled'=>0,'budget_minor'=>0];$ready=false;$csrf=nu_mobile_manager_csrf_token($admin);
try{
 $db=nu_auth_pdo();$bank=NuMobileMock::questionBank($nuConfig);
 if(!$bank)throw new NuFailure(503,'ARENA_SETUP','The question bank is unavailable.');
 $term=(new NuSemesterLearning($db,$bank,0))->current();
 $arena=new NuStudyArena($db,nu_cwallet_pdo(),$bank,0,$term);
 if(($_SERVER['REQUEST_METHOD']??'GET')==='POST'){
  nu_mobile_manager_verify_csrf(is_string($_POST['csrf']??null)?$_POST['csrf']:'',$admin);
  if(($_POST['semester']??null)!==$term)throw new InvalidArgumentException('Semester changed. Reload the page.');
  $action=$_POST['action']??'';
  if($action==='budget'){
   $value=$_POST['budget']??'';
   if(!is_string($value)||!preg_match('/^\d{1,7}(?:\.\d{1,2})?$/D',$value))throw new InvalidArgumentException('Enter a valid semester budget.');
   $parts=explode('.',$value);$amount=(int)$parts[0]*100+(int)str_pad($parts[1]??'',2,'0');
   if(isset($_POST['enabled'])&&($_POST['confirm']??'')!=='yes')throw new InvalidArgumentException('Confirm reward-program and publication-policy review before enabling.');
   $arena->setBudget($amount,isset($_POST['enabled']),'power-space:'.$admin);
   $notice='Semester budget saved.';
  }elseif(in_array($action,['approve','decline'],true)){
   $id=is_string($_POST['claim']??null)?$_POST['claim']:'';
   $reason=is_string($_POST['reason']??null)?trim($_POST['reason']):'';
   if($action==='approve'&&($_POST['confirm']??'')!=='yes')throw new InvalidArgumentException('Confirm the completed-game evidence before approving.');
   $ref=$arena->review($id,$action==='approve','power-space:'.$admin,$reason);$notice='Claim result: '.$ref;
  }else throw new InvalidArgumentException('Unknown action.');
 }
 $budget=$arena->budget();$claims=$arena->claims();$ready=true;
}catch(Throwable $e){
 $notice=$e instanceof NuFailure||$e instanceof InvalidArgumentException?$e->getMessage():'Study Arena is not available. Verify the migration and database connections.';
 if(!$e instanceof NuFailure&&!$e instanceof InvalidArgumentException)error_log('[STUDY ARENA ADMIN] '.get_class($e).' '.$e->getCode());
 try{if(isset($arena)){$budget=$arena->budget();$claims=$arena->claims();$ready=true;}}catch(Throwable){}
}
?><!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Study Arena | Power Space</title>
<style>body{margin:0;background:#f2f6f4;color:#173a2c;font:16px/1.5 system-ui,sans-serif}main{max-width:780px;margin:auto;padding:18px}a{color:#06734c}section,article{background:#fff;border:1px solid #dce6e1;border-radius:14px;padding:18px;margin:12px 0}label{display:block;margin:9px 0}input,button,textarea{font:inherit;max-width:100%;padding:9px}button{background:#076841;color:white;border:0;border-radius:8px;cursor:pointer}p{overflow-wrap:anywhere}.muted{color:#53655d}</style>
<main><a href="/power-space/mobile-app-management.php">Mobile App Management</a><h1>Study Arena rewards</h1><p>Active semester: <strong><?= $esc($term) ?></strong></p>
<p>Only verified game XP is redeemable. 1,000 eligible XP = ₦50. Maximum total credit per student per semester: ₦500. Claims reserve the budget; credits are manually reviewed and recorded in the central wallet. The Play edition is rank-only.</p>
<?php if($notice!==''): ?><section role="status"><?= $esc($notice) ?></section><?php endif; ?>
<?php if($ready): ?>
<section><h2>Semester reward budget</h2><form method="post">
<input type="hidden" name="csrf" value="<?= $esc($csrf) ?>"><input type="hidden" name="semester" value="<?= $esc($term) ?>">
<label>Budget (₦) <input type="number" min="0" max="1000000" step="0.01" name="budget" value="<?= $esc(number_format((int)$budget['budget_minor']/100,2,'.','')) ?>" required></label>
<label><input type="checkbox" name="enabled" <?= (int)$budget['enabled']===1?'checked':'' ?>> Open reward claims</label>
<label><input type="checkbox" name="confirm" value="yes"> Reward programme, terms and applicable policy reviewed</label>
<button name="action" value="budget">Save budget</button></form></section>
<h2>Wallet reward requests</h2><p class="muted">Check player identity, distinct opponents, completed quizzes, score and abnormal repeated matches before crediting. Declined claims forfeit the requested reward XP; no funds are credited.</p>
<?php if(!$claims): ?><p>No outstanding claims.</p><?php endif; ?>
<?php foreach($claims as $claim): ?>
<article><strong>Account #<?= $esc($claim['account_id']) ?> · <?= $esc($claim['semester_key']) ?></strong>
<p>1,000 XP · ₦50 · <?= $esc($claim['state']) ?> · <?= $esc($claim['created_at']) ?></p>
<details><summary>Review earned XP: <?= $esc($claim['earned']) ?> (most recent 80 reward games)</summary>
<ul><?php foreach($claim['evidence'] as $game): $first=(int)$game['challenger']===(int)$claim['account_id']; ?><li><?= $esc($game['day_key']) ?> · <?= $esc($game['course_code']) ?> · Rival #<?= $esc($game['rival_id']) ?> · <?= $esc($first?$game['score_a']:$game['score_b']) ?>/10 vs <?= $esc($first?$game['score_b']:$game['score_a']) ?>/10 · +<?= $esc($game['reward_xp']) ?> XP</li><?php endforeach; ?></ul></details>
<form method="post"><input type="hidden" name="csrf" value="<?= $esc($csrf) ?>"><input type="hidden" name="semester" value="<?= $esc($term) ?>"><input type="hidden" name="claim" value="<?= $esc($claim['id']) ?>">
<label>Review reason <textarea name="reason" maxlength="240" required></textarea></label>
<label><input type="checkbox" name="confirm" value="yes"> I have reviewed the earned game points and account eligibility</label>
<button name="action" value="approve"><?= $claim['state']==='approved'?'Retry confirmed credit':'Approve ₦50 credit' ?></button>
<?php if($claim['state']==='pending'): ?><button name="action" value="decline">Decline</button><?php endif; ?>
</form></article><?php endforeach; ?>
<?php endif; ?></main></html>
