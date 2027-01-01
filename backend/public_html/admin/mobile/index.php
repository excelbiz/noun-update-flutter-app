<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Cache-Control: no-store');
header('X-Frame-Options: DENY');
header('X-Content-Type-Options: nosniff');
$root=dirname(__DIR__,2);
require_once $root.'/nu-mobile/admin-access.php';
$powerSpaceId=null;
$returnPage='/admin/mobile/';
if(defined('NU_MOBILE_MANAGEMENT_IN_POWER_SPACE') && NU_MOBILE_MANAGEMENT_IN_POWER_SPACE === true){
 $powerSpaceId=nu_mobile_require_power_space_admin($root);
 $actor='power-space:'.$powerSpaceId;
 $returnPage='/power-space/mobile-app-management.php';
 require_once $root.'/includes/central-auth.php';
}else{
 require_once $root.'/includes/central-wallet-auth.php';
 $account=nu_mobile_require_central_admin($returnPage);
 $actor=(string)$account['id'];
}
require_once $root.'/nu-mobile/companion/service.php';
require_once $root.'/nu-mobile/editorial.php';
$pdo=nu_auth_pdo();$service=new NuCompanion($pdo);
$supportPath=$root.'/nu-mobile/support/service.php';
$support=null;
if(is_readable($supportPath)){
 require_once $supportPath;
 $support=new NuMobileSupport($pdo);
}
$editorial=new NuMobileEditorial($pdo,rtrim(getenv('NU_SITE_URL')?:'https://nounupdate.com','/'));
function h(mixed $v):string{return htmlspecialchars((string)$v,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8');}
function textInput(string $key,int $max=500):string{$v=$_POST[$key]??'';if(!is_string($v)||mb_strlen($v)>$max)throw new InvalidArgumentException('Invalid '.$key);return trim($v);}
function moneyInput(string $key):int{$v=textInput($key,16);if(!preg_match('/^\d{1,9}(?:\.\d{1,2})?$/D',$v))throw new InvalidArgumentException('Enter a valid price.');$p=explode('.',$v);return (int)$p[0]*100+(int)str_pad($p[1]??'',2,'0');}
function dateInput(string $key,bool $dateOnly=false):?string{$v=textInput($key,25);if($v==='')return null;$format=$dateOnly?'Y-m-d':'Y-m-d\TH:i';$d=DateTimeImmutable::createFromFormat('!'.$format,$v,new DateTimeZone('UTC'));if(!$d||$d->format($format)!==$v)throw new InvalidArgumentException('Enter a valid date.');return $d->format($dateOnly?'Y-m-d':'Y-m-d H:i:s');}
function row(PDO $db,string $sql,array $args=[]):array{$s=$db->prepare($sql);$s->execute($args);return $s->fetch(PDO::FETCH_ASSOC)?:[];}
$releaseOptions=['moderated_posts'=>'Enable public posts and group statuses with active moderation',
 'pause_general_chat'=>'Pause Update Room (emergency moderation control)','pause_mock'=>'Pause new mock starts','pause_pop'=>'Pause new POP generation','pause_solver'=>'Pause new TMA answers'];
$message='';
if(($_SERVER['REQUEST_METHOD']??'GET')==='POST'){
 try{
  nu_mobile_manager_verify_csrf(textInput('csrf',100),$powerSpaceId);
  $reason=textInput('reason');if($reason==='')throw new InvalidArgumentException('Enter an audit reason.');
  $action=textInput('action',50);$target=null;$old=[];$new=[];
  $pdo->beginTransaction();
  if($action==='release_controls'){
   if($powerSpaceId===null)throw new InvalidArgumentException('Use Power Space for release controls.');
   $row=row($pdo,'SELECT features_json FROM nu_mobile_configuration WHERE id=1 FOR UPDATE');
   if(!$row)throw new InvalidArgumentException('Missing mobile configuration.');
   $features=json_decode($row['features_json'],true,512,JSON_THROW_ON_ERROR);
   $old=$features['mobile_release']??[];
   foreach($releaseOptions as $key=>$label)$new[$key]=isset($_POST[$key]);
   if($new['moderated_posts']&&!is_readable($root.'/power-space/mobile-community.php'))throw new InvalidArgumentException('Install the moderation dashboard first.');
   $features['mobile_release']=$new;
   $pdo->prepare('UPDATE nu_mobile_configuration SET features_json=? WHERE id=1')->execute([json_encode($features,JSON_THROW_ON_ERROR)]);
  }elseif($action==='configuration'){
   $old=row($pdo,'SELECT * FROM nu_mobile_configuration WHERE id=1 FOR UPDATE');
   $features=json_decode($old['features_json']??'{}',true)?:[];
   // Only implemented benefits may currently be enabled in this administrator UI.
   foreach(['ad_free','premium_skins'] as $feature)$features[$feature]=isset($_POST[$feature]);
   $new=['premium_enabled'=>isset($_POST['premium_enabled']),'new_subscriptions_enabled'=>isset($_POST['new_subscriptions_enabled']),'renewals_enabled'=>isset($_POST['renewals_enabled']),'features'=>$features];
   $pdo->prepare('UPDATE nu_mobile_configuration SET premium_enabled=?,new_subscriptions_enabled=?,renewals_enabled=?,features_json=? WHERE id=1')->execute([(int)$new['premium_enabled'],(int)$new['new_subscriptions_enabled'],(int)$new['renewals_enabled'],json_encode($features)]);
  }elseif($action==='support'&&$support!==null){
   $row=row($pdo,'SELECT features_json FROM nu_mobile_configuration WHERE id=1 FOR UPDATE');
   if(!$row)throw new InvalidArgumentException('Install the mobile configuration tables first.');
   $features=json_decode($row['features_json'],true,32,JSON_THROW_ON_ERROR)?:[];
   $old=$features['app_support']??[];
   $new=NuMobileSupport::settings([
    'whatsapp_number'=>textInput('whatsapp_number',15),
    'support_hours'=>textInput('support_hours',120),
    'response_time'=>textInput('response_time',120),
   ]);
   $features['app_support']=$new;
   $pdo->prepare('UPDATE nu_mobile_configuration SET features_json=? WHERE id=1')->execute([json_encode($features,JSON_THROW_ON_ERROR)]);
  }elseif($action==='device_notifications'){
   require_once $root.'/nu-mobile/core.php';
   $row=row($pdo,'SELECT features_json FROM nu_mobile_configuration WHERE id=1 FOR UPDATE');
   if(!$row)throw new InvalidArgumentException('Install the mobile configuration tables first.');
   $features=json_decode($row['features_json'],true,32,JSON_THROW_ON_ERROR)?:[];
   $old=$features['push_android']??[];
   foreach(['direct','play'] as $edition){
    $value=textInput('push_'.$edition,36);
    $id=nu_mobile_push_id($value);
    if($value!==''&&$id===null)throw new InvalidArgumentException('Enter a valid OneSignal App ID.');
    $new[$edition]=$id;
   }
   $features['push_android']=$new;
   $pdo->prepare('UPDATE nu_mobile_configuration SET features_json=? WHERE id=1')->execute([json_encode($features,JSON_THROW_ON_ERROR)]);
  }elseif($action==='plan'){
   $id=textInput('plan_id',50);$old=row($pdo,'SELECT * FROM nu_mobile_premium_plans WHERE id=? FOR UPDATE',[$id]);if(!$old)throw new InvalidArgumentException('Plan not found.');
   $regular=moneyInput('regular_price');$promo=textInput('promo_price',16)===''?null:moneyInput('promo_price');
   $start=dateInput('promo_starts_at');$end=dateInput('promo_ends_at');$promoEnabled=isset($_POST['promo_enabled']);
   $duration=filter_var($_POST['duration_months']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1,'max_range'=>24]]);
   $sort=filter_var($_POST['sort_order']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>0,'max_range'=>999]]);
   if(!$duration||$sort===false||$regular<1||($promoEnabled&&($promo===null||$promo<1||$promo>=$regular||!$start||!$end||$end<=$start)))throw new InvalidArgumentException('Check duration, price and promotion dates.');
   $new=['enabled'=>(int)isset($_POST['enabled']),'regular_price_minor'=>$regular,'promo_price_minor'=>$promo,'promo_enabled'=>(int)$promoEnabled,'promo_starts_at'=>$start,'promo_ends_at'=>$end,'promo_name'=>textInput('promo_name',100),'promo_text'=>textInput('promo_text',250),'badge'=>textInput('badge',100),'duration_months'=>$duration,'sort_order'=>$sort];
   $pdo->prepare('UPDATE nu_mobile_premium_plans SET enabled=?,regular_price_minor=?,promo_price_minor=?,promo_enabled=?,promo_starts_at=?,promo_ends_at=?,promo_name=?,promo_text=?,badge=?,duration_months=?,sort_order=? WHERE id=?')->execute([...array_values($new),$id]);
  }elseif($action==='paper_catalogue'){
   $row=row($pdo,'SELECT features_json FROM nu_mobile_configuration WHERE id=1 FOR UPDATE');
   if(!$row)throw new InvalidArgumentException('Install the mobile configuration tables first.');
   $features=json_decode($row['features_json'],true,512,JSON_THROW_ON_ERROR);
   $old=['premium_papers_browse'=>($features['premium_papers_browse']??false)===true];
   $new=['premium_papers_browse'=>isset($_POST['premium_papers_browse'])];
   if($new['premium_papers_browse']&&!is_file(dirname(__DIR__,2).'/includes/premium-pq-core.php')){
    throw new InvalidArgumentException('Install the existing website Premium Past Questions service first.');
   }
   $pdo->prepare('UPDATE nu_mobile_configuration SET features_json=? WHERE id=1')->execute([json_encode($new+$features,JSON_THROW_ON_ERROR)]);
  }elseif($action==='editorial_post'){
   $id=filter_var($_POST['post_id']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>0]]);
   $revision=filter_var($_POST['revision']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>0]]);
   if($id===false||$revision===false||($id===0&&$revision!==0))throw new InvalidArgumentException('Reload the post editor.');
   [$old,$new]=$editorial->save($id,$revision,textInput('channel',20),textInput('title',180),
    textInput('body',12000),textInput('source_url',2048)?:null,textInput('image_url',1024)?:null,isset($_POST['published']));
  }elseif($action==='quote'){
   $id=(int)textInput('quote_id',20);$old=$id?row($pdo,'SELECT * FROM nu_mobile_motivation WHERE id=? FOR UPDATE',[$id]):[];
   if($id&&!$old)throw new InvalidArgumentException('Quote not found.');
   $quote=textInput('quote',2000);$author=textInput('author',150);if($quote==='')throw new InvalidArgumentException('Enter quote text.');
   $category=textInput('category',50);if(!preg_match('/^[a-z_]{1,50}$/D',$category))throw new InvalidArgumentException('Use a lowercase category.');
   $start=dateInput('starts_at');$end=dateInput('ends_at');if($start&&$end&&$end<=$start)throw new InvalidArgumentException('End must follow start.');
   $new=['quote'=>$quote,'author'=>$author?:'NOUN Update','category'=>$category,'active'=>(int)isset($_POST['active']),'featured'=>(int)isset($_POST['featured']),'schedule_date'=>dateInput('schedule_date',true),'starts_at'=>$start,'ends_at'=>$end];
   if($id)$pdo->prepare('UPDATE nu_mobile_motivation SET quote=?,author=?,category=?,active=?,featured=?,schedule_date=?,starts_at=?,ends_at=? WHERE id=?')->execute([...array_values($new),$id]);
   else {$pdo->prepare('INSERT INTO nu_mobile_motivation(quote,author,category,active,featured,schedule_date,starts_at,ends_at) VALUES(?,?,?,?,?,?,?,?)')->execute(array_values($new));$id=(int)$pdo->lastInsertId();}
   $new['id']=$id;
  }elseif($action==='access'){
   $target=filter_var($_POST['account_id']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
   if(!$target||!row($pdo,'SELECT id FROM nu_accounts WHERE id=?',[$target]))throw new InvalidArgumentException('Central account not found.');
   row($pdo,'SELECT id FROM nu_accounts WHERE id=? FOR UPDATE',[$target]);
   $old=$service->entitlement($target);$mode=textInput('mode',30);
   if($mode==='expire'){
    $pdo->prepare("UPDATE nu_mobile_premium_subscriptions SET status='cancelled' WHERE account_id=? AND status='active'")->execute([$target]);
   }elseif($mode==='grant'){
    $plan=textInput('plan_id',50);if(!row($pdo,'SELECT id FROM nu_mobile_premium_plans WHERE id=?',[$plan]))throw new InvalidArgumentException('Plan not found.');
    $expires=dateInput('expires_at');$now=gmdate('Y-m-d H:i:s');if(!$expires||$expires<=$now)throw new InvalidArgumentException('Expiry must be in the future.');
    $pdo->prepare("INSERT INTO nu_mobile_premium_subscriptions(account_id,plan_id,status,started_at,expires_at,regular_price_minor,amount_paid_minor,payment_provider,payment_reference) VALUES(?,?,'active',?,?,0,0,'complimentary',?)")->execute([$target,$plan,$now,$expires,'admin-'.bin2hex(random_bytes(16))]);
   }else throw new InvalidArgumentException('Invalid access action.');
   $new=$service->entitlement($target);
  }else throw new InvalidArgumentException('Invalid action.');
  $pdo->prepare('INSERT INTO nu_mobile_admin_audit(admin_id,account_id,action,old_value,new_value,reason) VALUES(?,?,?,?,?,?)')->execute([$actor,$target,$action,json_encode($old),json_encode($new),$reason]);
  $fragment=match($action){'editorial_post'=>'#posts','quote'=>'#quotes','paper_catalogue'=>'#papers','support'=>'#support',default=>''};
  $pdo->commit();header('Location: '.$returnPage.'?saved=1'.$fragment,true,303);exit;
 }catch(Throwable $e){if($pdo->inTransaction())$pdo->rollBack();error_log('[MOBILE ADMIN] '.$e->getMessage());$message=$e instanceof InvalidArgumentException?$e->getMessage():'The change could not be saved. Reload and try again.';}
}
$csrf=nu_mobile_manager_csrf_token($powerSpaceId);
$config=$service->configuration();$plans=$pdo->query('SELECT * FROM nu_mobile_premium_plans ORDER BY sort_order')->fetchAll(PDO::FETCH_ASSOC);
$quotes=$pdo->query('SELECT * FROM nu_mobile_motivation ORDER BY id DESC LIMIT 100')->fetchAll(PDO::FETCH_ASSOC);
try{$editorialPosts=$editorial->recent();}
catch(PDOException $e){$editorialPosts=null;error_log('[MOBILE EDITORIAL ADMIN] Posts unavailable: '.$e->getCode());}

$pushFeatures=json_decode((string)$pdo->query('SELECT features_json FROM nu_mobile_configuration WHERE id=1')->fetchColumn(),true);
$pushConfig=$pushFeatures['push_android']??[];
$supportConfig=$support?->config();
$supportEvents=$support?->latest();
$active=(int)$pdo->query("SELECT COUNT(DISTINCT account_id) FROM nu_mobile_premium_subscriptions WHERE status='active' AND started_at<=UTC_TIMESTAMP() AND expires_at>UTC_TIMESTAMP()")->fetchColumn();
function hiddenFields(string $action):void{global $csrf;echo '<input type="hidden" name="csrf" value="'.h($csrf).'"><input type="hidden" name="action" value="'.h($action).'">';}
function reason():void{echo '<label>Reason for this change<input name="reason" required maxlength="500"></label><button>Save changes</button>';}
function dateValue(?string $v):string{return $v?substr(str_replace(' ','T',$v),0,16):'';}
?><!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Mobile App Management | NOUN Update</title><style>
body{font:16px system-ui;background:#f4f7f2;color:#173a2a;margin:0}main{max-width:1000px;margin:auto;padding:24px}section,details{background:white;padding:22px;border:1px solid #d9e4dc;border-radius:14px;margin:16px 0}h1,h2{line-height:1.2}label{display:block;margin:12px 0}input,textarea,select{display:block;padding:10px;border:1px solid #a7bbb0;border-radius:6px;width:100%;box-sizing:border-box;font:inherit}input[type=checkbox]{display:inline;width:auto}button{background:#005538;color:white;border:0;border-radius:8px;padding:12px 20px;cursor:pointer}small{color:#53685e}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:16px}.notice{padding:15px;background:#fff0c0}table{width:100%;border-collapse:collapse}td,th{text-align:left;padding:10px;border-bottom:1px solid #ddd}</style></head><body><main>
<h1>Mobile App Management</h1>
<?php if($powerSpaceId!==null): ?><p><a href="/power-space/semester-learning.php">Semester Study Hub and private videos</a> · <a href="/power-space/youtube_uploads.php">Free YouTube publishing</a></p><?php endif ?>
<?php if($powerSpaceId!==null&&is_readable($root.'/power-space/study-arena.php')): ?><p><a href="/power-space/study-arena.php">Study Arena · reward budget and claims</a></p><?php endif ?>
<?php if($powerSpaceId!==null):
$release=$pushFeatures['mobile_release']??[];
$pending='Unavailable';
try{
 require_once $root.'/nu-mobile/bootstrap.php';
 require_once $root.'/nu-mobile/community/service.php';
 $count=count((new NuCommunity($nuConfig))->reports());$pending=$count===100?'100+':(string)$count;
}catch(Throwable $e){error_log('[mobile] Community queue unavailable');}
$lessons='Unavailable';
try{$lessons=(string)$pdo->query('SELECT COUNT(*) FROM study_hub_coach_publication')->fetchColumn();}catch(Throwable $e){}
?>
<section><h2>Mobile release · 0.10.36 preview</h2>
<p>Open community reports <strong><?=h($pending)?></strong> · Published coach modules <strong><?=h($lessons)?></strong></p>
<p>Notification registration · Direct <?=empty($pushConfig['direct'])?'missing':'configured'?> · Play <?=empty($pushConfig['play'])?'missing':'configured'?></p>
<p>Installed components only. Run staging checks to verify service responses.</p>
<ul><?php foreach(['Community'=>'community/service.php','Mock'=>'mock/service.php','POP'=>'pop-practice/website-engine.php','Study Hub'=>'study-hub/mobile.php','TMA'=>'tma/solver.php'] as $label=>$file):?>
<li><?=h($label)?> · <?=is_readable($root.'/nu-mobile/'.$file)?'present':'missing'?></li><?php endforeach;?></ul>
<p>Tutor, Summarize &amp; Explain and Scan-to-Solve spend unavailable until usage is metered.</p>
<form method="post"><?php hiddenFields('release_controls');foreach($releaseOptions as $key=>$label):?>
<label><input type="checkbox" name="<?=h($key)?>" <?=!empty($release[$key])?'checked':''?>> <?=h($label)?></label><br>
<?php endforeach;reason();?></form></section><?php endif;?>
<nav><?php if($powerSpaceId!==null):?><a href="/power-space/">Power Space</a> · <?php if(is_readable($root.'/power-space/mobile-study-setup.php')):?><a href="/power-space/mobile-study-setup.php">Study setup</a> · <?php endif;?><?php endif;?><?php if($powerSpaceId!==null && is_readable($root.'/power-space/mobile-account-requests.php')):?><a href="/power-space/mobile-account-requests.php">Referrals and account requests</a> · <?php endif;?><a href="#posts">Announcement and Exam Posts</a> · <a href="#quotes">Quote Dashboard</a> · <a href="#papers">Premium Papers</a> · <a href="/admin/mobile/academics.php">Course and Examination Management</a></nav>
<?php if($powerSpaceId!==null&&is_readable($root.'/power-space/mobile-community.php')):?><p><a href="/power-space/mobile-community.php">Student Community reports</a></p><?php endif;?>
<?php if($powerSpaceId!==null&&is_readable($root.'/power-space/study-coach.php')):?><p><a href="/power-space/study-coach.php">Nigerian Study Coach</a></p><?php endif;?>
<?php if($message):?><p class="notice"><?=h($message)?></p><?php endif;?><?php if(isset($_GET['saved'])):?><p class="notice">Changes saved and audited.</p><?php endif;?>
<p><strong><?=$active?></strong> active Premium accounts. Dates and promotion times below use UTC. Quotes use the Nigerian calendar date.</p>
<section><h2>Premium master control</h2><form method="post"><?php hiddenFields('configuration');?><label><input type="checkbox" name="premium_enabled" <?=$config['premium_enabled']?'checked':''?>> Premium system enabled</label><label><input type="checkbox" name="new_subscriptions_enabled" <?=$config['new_subscriptions_enabled']?'checked':''?>> Allow new Premium purchases from the central wallet</label><label><input type="checkbox" name="renewals_enabled" <?=$config['renewals_enabled']?'checked':''?>> Allow Premium renewals/extensions from the central wallet</label><?php foreach(['ad_free'=>'Ad-free','premium_skins'=>'Premium skins'] as $k=>$label):?><label><input type="checkbox" name="<?=h($k)?>" <?=!empty($config['premium_features'][$k])?'checked':''?>> <?=h($label)?></label><?php endforeach;?><p>Wallet purchase switches are OFF by default. Enable them only after the latest mobile Premium backend is deployed and a real low-value test account has passed purchase, duplicate retry, insufficient balance and recovery checks.</p><?php reason();?></form></section>
<section id="device-notifications"><h2>Device notifications</h2>
<p>Enter the public OneSignal App ID for each Android edition. Configure Android Firebase Cloud Messaging in the matching OneSignal project. Send announcements from OneSignal to the appropriate NOUN notification category.</p>
<form method="post"><?php hiddenFields('device_notifications');?>
<label>Direct-install Android App ID<input name="push_direct" maxlength="36" value="<?=h($pushConfig['direct']??'')?>"></label>
<label>Play Store Android App ID<input name="push_play" maxlength="36" value="<?=h($pushConfig['play']??'')?>"></label>
<?php reason();?></form></section>
<?php if($supportConfig!==null):?>
<section id="support"><h2>Mobile App Support</h2>
<form method="post"><?php hiddenFields('support');?>
<label>WhatsApp number in international digits<input name="whatsapp_number" required inputmode="numeric" maxlength="15" value="<?=h($supportConfig['whatsapp_number'])?>"></label>
<label>Support availability<input name="support_hours" maxlength="120" value="<?=h($supportConfig['support_hours'])?>"></label>
<label>Expected response time<input name="response_time" maxlength="120" value="<?=h($supportConfig['response_time'])?>"></label>
<?php reason();?></form>
<h3>WhatsApp support initiations</h3>
<p>These records show where the student opened WhatsApp from the app. Message delivery is handled in WhatsApp.</p>
<?php if($supportEvents===null):?><p>Import the mobile support migration to record signed-in requests.</p>
<?php elseif(!$supportEvents):?><p>No mobile app support initiations recorded.</p>
<?php else:?><div style="overflow:auto"><table><thead><tr>
<th>Reference</th><th>Account ID</th><th>Category</th><th>Screen</th><th>Version</th><th>UTC</th>
</tr></thead><tbody><?php foreach($supportEvents as $entry):?><tr>
<?php foreach(['reference','account_id','category','screen','app_version','initiated_at'] as $field):?><td><?=h($entry[$field])?></td><?php endforeach;?>
</tr><?php endforeach;?></tbody></table></div><?php endif;?>
</section>
<?php endif;?>
<h2>Plans and promotions</h2><div class="grid"><?php foreach($plans as $p):?><section><h3><?=h($p['name'])?></h3><form method="post"><?php hiddenFields('plan');?><input type="hidden" name="plan_id" value="<?=h($p['id'])?>"><label><input type="checkbox" name="enabled" <?=$p['enabled']?'checked':''?>> Enabled</label><label>Regular price (NGN)<input name="regular_price" value="<?=h(number_format((int)$p['regular_price_minor']/100,2,'.',''))?>" required></label><label>Duration (calendar months)<input type="number" name="duration_months" min="1" max="24" value="<?=h($p['duration_months'])?>"></label><label>Display order<input type="number" name="sort_order" min="0" max="999" value="<?=h($p['sort_order'])?>"></label><label>Badge<input name="badge" value="<?=h($p['badge'])?>" maxlength="100"></label><label><input type="checkbox" name="promo_enabled" <?=$p['promo_enabled']?'checked':''?>> Promotion enabled</label><label>Promo price (NGN)<input name="promo_price" value="<?=$p['promo_price_minor']===null?'':h(number_format((int)$p['promo_price_minor']/100,2,'.',''))?>"></label><label>Promotion name<input name="promo_name" value="<?=h($p['promo_name'])?>" maxlength="100"></label><label>Promotion text<input name="promo_text" value="<?=h($p['promo_text'])?>" maxlength="250"></label><label>Starts (UTC)<input type="datetime-local" name="promo_starts_at" value="<?=h(dateValue($p['promo_starts_at']))?>"></label><label>Ends (UTC)<input type="datetime-local" name="promo_ends_at" value="<?=h(dateValue($p['promo_ends_at']))?>"></label><?php reason();?></form></section><?php endforeach;?></div>
<section><h2>Complimentary access / payment reconciliation</h2><p>Never records a new payment or changes wallet balances. Use a verified central account ID.</p><form method="post"><?php hiddenFields('access');?><label>Central account ID<input type="number" min="1" name="account_id" required></label><label>Action<select name="mode"><option value="grant">Grant / extend complimentary access</option><option value="expire">Expire active access</option></select></label><label>Plan<select name="plan_id"><?php foreach($plans as $p):?><option value="<?=h($p['id'])?>"><?=h($p['name'])?></option><?php endforeach;?></select></label><label>Access expires (UTC)<input type="datetime-local" name="expires_at"></label><?php reason();?></form></section>
<section id="papers">
<h2>Premium Papers</h2>
<p>Show verified papers and let signed-in students open already-purchased protected copies.</p>
<form method="post">
<?php hiddenFields('paper_catalogue');?>
<label><input type="checkbox" name="premium_papers_browse" <?=($config['premium_features']['premium_papers_browse']??false)===true?'checked':''?>> Enable the Premium Papers catalogue and reading access</label>
<?php reason();?>
</form>
</section>
<section id="posts">
<h2>Announcement and Exam Posts</h2>
<p>Choose the Home shortcut where the post should appear. Turn off Published to save a draft or remove a post from the app.</p>
<?php if($editorialPosts===null):?>
<p class="notice">Install mobile-editorial.sql in the central account database to enable the post editor.</p>
<?php else:
 array_unshift($editorialPosts,['id'=>0,'revision'=>0,'title'=>'','body'=>'','channel'=>'announcements','source_url'=>null,'image_url'=>null,'published_at'=>null]);
 foreach($editorialPosts as $post):?>
<details>
<summary><?= $post['id']?h(NuMobileEditorial::CHANNELS[$post['channel']].' · '.$post['title'].($post['published_at']?' · Published':' · Draft')):'Write a post' ?></summary>
<form method="post">
<?php hiddenFields('editorial_post');?>
<input type="hidden" name="post_id" value="<?=h($post['id'])?>">
<input type="hidden" name="revision" value="<?=h($post['revision'])?>">
<label>App section<select name="channel"><?php foreach(NuMobileEditorial::CHANNELS as $value=>$label):?>
<option value="<?=h($value)?>" <?=$post['channel']===$value?'selected':''?>><?=h($label)?></option>
<?php endforeach;?></select></label>
<label>Title<input name="title" required maxlength="180" value="<?=h($post['title'])?>"></label>
<label>Post<textarea name="body" required rows="6" maxlength="12000"><?=h($post['body'])?></textarea></label>
<label>Source link (optional)<input type="url" name="source_url" maxlength="2048" value="<?=h($post['source_url'])?>"></label>
<label>Website image URL or path (optional)<input name="image_url" maxlength="1024" value="<?=h($post['image_url'])?>"></label>
<label><input type="checkbox" name="published" <?=$post['published_at']?'checked':''?>> Published</label>
<?php reason();?>
</form>
</details>
<?php endforeach;endif;?>
</section>
<h2 id="quotes">Quote Dashboard</h2><p>The mobile daily selection can import the existing power-space/quote.json automatically. A scheduled or featured active quote takes priority when the next daily selection is made. No sample quotes are seeded.</p>
<?php array_unshift($quotes,['id'=>0,'quote'=>'','author'=>'NOUN Update','category'=>'general','active'=>1,'featured'=>0,'schedule_date'=>null,'starts_at'=>null,'ends_at'=>null]);foreach($quotes as $q):?><details><summary><?= $q['id']?h(mb_substr($q['quote'],0,90)):'Add a new quote'?></summary><form method="post"><?php hiddenFields('quote');?><input type="hidden" name="quote_id" value="<?=h($q['id'])?>"><label>Quote<textarea name="quote" required maxlength="2000" rows="4"><?=h($q['quote'])?></textarea></label><label>Author / source<input name="author" value="<?=h($q['author'])?>" maxlength="150"></label><label>Category<input name="category" value="<?=h($q['category'])?>" pattern="[a-z_]{1,50}" required></label><label><input type="checkbox" name="active" <?=$q['active']?'checked':''?>> Active</label><label><input type="checkbox" name="featured" <?=$q['featured']?'checked':''?>> Featured</label><label>Schedule date (Nigeria)<input type="date" name="schedule_date" value="<?=h($q['schedule_date'])?>"></label><label>Starts (UTC)<input type="datetime-local" name="starts_at" value="<?=h(dateValue($q['starts_at']))?>"></label><label>Ends (UTC)<input type="datetime-local" name="ends_at" value="<?=h(dateValue($q['ends_at']))?>"></label><?php reason();?></form></details><?php endforeach;?>
<section><h2>Recent administration changes</h2><div style="overflow:auto"><table><tr><th>When</th><th>Admin</th><th>Action</th><th>Account</th><th>Reason</th></tr><?php foreach($pdo->query('SELECT admin_id,account_id,action,reason,created_at FROM nu_mobile_admin_audit ORDER BY id DESC LIMIT 50') as $a):?><tr><?php foreach(['created_at','admin_id','action','account_id','reason'] as $k):?><td><?=h($a[$k])?></td><?php endforeach;?></tr><?php endforeach;?></table></div></section>
</main></body></html>
