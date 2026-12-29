<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Cache-Control: no-store');
header('X-Frame-Options: DENY');
header('X-Content-Type-Options: nosniff');
$root=dirname(__DIR__);
require_once $root.'/nu-mobile/admin-access.php';
nu_mobile_require_power_space_admin($root);
require_once $root.'/includes/central-auth.php';
require_once $root.'/nu-mobile/bootstrap.php';
require_once $root.'/nu-mobile/push/service.php';
$db=nu_auth_pdo();
$private=nu_push_private_config($root);
$projects=nu_push_projects($db,$private);
$sources=[];$deliveries=[];$recent=[];$error='';
try {
    $sources=$db->query('SELECT source,initialized_at,checked_at,last_error FROM nu_mobile_push_sources ORDER BY source')->fetchAll(PDO::FETCH_ASSOC);
    $deliveries=$db->query('SELECT status,COUNT(*) AS total FROM nu_mobile_push_deliveries GROUP BY status')->fetchAll(PDO::FETCH_ASSOC);
    $recent=$db->query('SELECT title,body,source,created_at FROM nu_mobile_push_events WHERE baseline=0 ORDER BY id DESC LIMIT 30')->fetchAll(PDO::FETCH_ASSOC);
} catch (Throwable $e) { $error='Import mobile-push-0.10.38.sql into Central Accounts before using this page.'; }
function nph(mixed $s): string { return htmlspecialchars((string)$s,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8'); }
?>
<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Mobile Push Notifications | Power Space</title>
<style>body{margin:0;background:#f3f7f1;color:#19392b;font:16px system-ui}main{max-width:960px;margin:auto;padding:20px}section{background:#fff;border-radius:14px;padding:18px;margin:14px 0;overflow-x:auto}table{width:100%;border-collapse:collapse}td,th{text-align:left;padding:9px;border-bottom:1px solid #d9e3dc}a{color:#00613a}code{overflow-wrap:anywhere}.ok{color:#08733c}.warn{color:#a75800}</style>
<main><a href="/power-space/mobile-app-management.php">Mobile App Management</a> · <a href="/power-space/semester-learning.php">Semester Learning</a>
<h1>Mobile Push Notifications</h1>
<section><h2>Connection</h2><p>Automatic sending: <strong class="<?= ($private['enabled']??false)===true?'ok':'warn' ?>"><?= ($private['enabled']??false)===true?'Enabled':'Disabled' ?></strong></p>
<p>OneSignal projects configured with private credentials: <?= count($projects) ?></p>
<p>Configure public app IDs under Mobile App Management. Set the matching REST API keys in the private server configuration and run the scheduled worker every minute. No keys are displayed here.</p>
<p>Android users must grant notification permission. Only subscribed users with matching notification preferences are targeted.</p></section>
<?php if($error!==''):?><section role="alert"><?= nph($error) ?></section><?php endif; ?>
<section><h2>Publication sources</h2><p>Initial snapshots do not notify students. A source's last scan should update every minute while the worker is running.</p>
<table><thead><tr><th>Source</th><th>First scan (UTC)</th><th>Last scan (UTC)</th><th>Status</th></tr></thead><tbody>
<?php foreach($sources as $s):?><tr><td><?= nph($s['source']) ?></td><td><?= nph($s['initialized_at']) ?></td><td><?= nph($s['checked_at']) ?></td><td><?= nph($s['last_error']??'Scanned') ?></td></tr><?php endforeach; ?>
</tbody></table><?php if(!$sources):?><p>No successful baseline yet.</p><?php endif;?></section>
<section><h2>Delivery queue</h2><p>Provider acceptance is not proof that a student's device displayed the notification.</p><table><tr><th>Status</th><th>Count</th></tr>
<?php foreach($deliveries as $d):?><tr><td><?= nph($d['status']) ?></td><td><?= (int)$d['total'] ?></td></tr><?php endforeach;?></table></section>
<section><h2>Recent new publications</h2><table><tr><th>Event</th><th>Source</th><th>Queued (UTC)</th></tr>
<?php foreach($recent as $r):?><tr><td><?= nph($r['title']) ?><br><small><?= nph($r['body']) ?></small></td><td><?= nph($r['source']) ?></td><td><?= nph($r['created_at']) ?></td></tr><?php endforeach;?></table></section>
</main></html>
