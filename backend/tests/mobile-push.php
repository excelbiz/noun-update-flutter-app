<?php
declare(strict_types=1);
require_once dirname(__DIR__).'/public_html/nu-mobile/push/service.php';
function verify(bool $condition,string $message): void {
    if (!$condition) throw new RuntimeException($message);
    echo "PASS: ".$message."\n";
}
$uuid=nu_push_uuid();
verify(preg_match('/^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/D',$uuid)===1,'Request key is a v4 UUID');
verify($uuid!==nu_push_uuid(),'Request keys unique');
$event=['title'=>'New lecture','body'=>'PHS401','data_json'=>'{"target":"study_hub"}','preference'=>'general'];
$p=nu_push_payload($event,'00000000-0000-4000-8000-000000000000',$uuid,null);
verify($p['target_channel']==='push' && $p['priority']===10,'Android push priority');
verify($p['filters'][0]['key']==='nu_notifications' && $p['filters'][2]['key']==='nu_notify_general','Opt-in and category filters');
verify($p['idempotency_key']===$uuid && $p['data']['target']==='study_hub','Idempotency and app destination');
verify(str_contains(nu_push_visible(['status','published_at','deleted_at']),'published_at<=NOW()'),'Scheduled and deleted content excluded');
verify(nu_push_clean('<b>Study Hub</b>',180)==='Study Hub','Plain text notification');
