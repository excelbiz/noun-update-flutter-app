<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/content.php';
require_once dirname(__DIR__).'/core.php';

function nu_push_uuid(): string {
    $b=random_bytes(16);
    $b[6]=chr((ord($b[6]) & 0x0f) | 0x40);
    $b[8]=chr((ord($b[8]) & 0x3f) | 0x80);
    return vsprintf('%s%s-%s-%s-%s-%s%s%s',str_split(bin2hex($b),4));
}
function nu_push_clean(string $value,int $max): string {
    return mb_substr(trim(preg_replace('/\s+/u',' ',nu_text($value))??''),0,$max);
}
/** Trusted server-side publication hook. Call only after the public upload has committed.
 * Unknown/legacy publishing handlers must explicitly call this, never from browser input.
 */
function nu_push_enqueue(PDO $db,string $source,string $key,string $title,string $body,array $data,string $preference='general',bool $baseline=false): void {
    if (!preg_match('/^[a-z][a-z0-9_]{0,39}$/D',$source) || $key==='' || strlen($key)>128
        || !in_array($preference,['general','exams','tmas','results','fees'],true))
        throw new InvalidArgumentException('Invalid notification publication.');
    $title=nu_push_clean($title,180); $body=nu_push_clean($body,240);
    if ($title==='' || $body==='' || nu_pas_label($title) || nu_pas_label($body)) return;
    $target=$data['target']??'inbox';
    if (!in_array($target,['article','calendar','timetable','tma_archive','study_hub','inbox'],true)) throw new InvalidArgumentException('Invalid target.');
    if ($target==='article') {
        if (!in_array($data['source']??null,['news','guides','scholarships','career','blog','announcements','exams'],true)
            || !is_int($data['article_id']??null) || $data['article_id']<1) throw new InvalidArgumentException('Invalid article target.');
        $data=['target'=>$target,'source'=>$data['source'],'article_id'=>$data['article_id']];
    } else $data=['target'=>$target];
    $db->prepare('INSERT INTO nu_mobile_push_events(source,publication_key,title,body,data_json,preference,baseline,created_at)
        VALUES(?,?,?,?,?,?,?,UTC_TIMESTAMP()) ON DUPLICATE KEY UPDATE id=id')
        ->execute([$source,$key,$title,$body,json_encode($data,JSON_THROW_ON_ERROR),$preference,(int)$baseline]);
}
function nu_push_columns(PDO $db,string $table): array {
    if (!preg_match('/^[a-z_][a-z0-9_]*$/D',$table)) throw new InvalidArgumentException('Invalid source.');
    return $db->query('SHOW COLUMNS FROM `'.$table.'`')->fetchAll(PDO::FETCH_COLUMN);
}
/** Same publication conditions as the app's public article catalogue. */
function nu_push_visible(array $columns): string {
    $where=[];
    if (in_array('status',$columns,true)) $where[]="LOWER(status) IN ('published','publish','active','1')";
    if (in_array('is_published',$columns,true)) $where[]='is_published=1';
    if (in_array('published_at',$columns,true)) $where[]='published_at IS NOT NULL AND published_at<=NOW()';
    if (in_array('deleted_at',$columns,true)) $where[]='deleted_at IS NULL';
    return $where ? ' WHERE '.implode(' AND ',$where) : '';
}
/** First successful snapshot is silent. A newly published row is notified once. */
function nu_push_scan(PDO $db,string $source,callable $read,bool $baselineOnly): int {
    $q=$db->prepare('SELECT initialized_at FROM nu_mobile_push_sources WHERE source=?');$q->execute([$source]);
    $first=!$q->fetchColumn();
    $seen=$db->prepare('SELECT publication_key FROM nu_mobile_push_events WHERE source=?');
    $seen->execute([$source]);$known=array_fill_keys($seen->fetchAll(PDO::FETCH_COLUMN),true);
    $rows=$read();
    $db->beginTransaction();$added=0;
    try {
        foreach ($rows as $row) {
            $key=(string)$row['key'];
            if (isset($known[$key])) continue;
            nu_push_enqueue($db,$source,$key,$row['title'],$row['body'],$row['data'],$row['preference']??'general',$first||$baselineOnly);
            $added++;
        }
        $db->prepare('INSERT INTO nu_mobile_push_sources(source,initialized_at,checked_at,last_error)
            VALUES(?,UTC_TIMESTAMP(),UTC_TIMESTAMP(),NULL) ON DUPLICATE KEY UPDATE checked_at=UTC_TIMESTAMP(),last_error=NULL')->execute([$source]);
        $db->commit();
    } catch (Throwable $e) { if ($db->inTransaction()) $db->rollBack(); throw $e; }
    return $added;
}
function nu_push_article_rows(PDO $content,string $source,string $table): array {
    $cols=nu_push_columns($content,$table);
    $rows=$content->query('SELECT id,title FROM `'.$table.'`'.nu_push_visible($cols))->fetchAll(PDO::FETCH_ASSOC);
    return array_map(static fn($r)=>['key'=>(string)$r['id'],'title'=>'New '.($source==='news'?'news':rtrim($source,'s')).' on NOUN Update',
        'body'=>(string)$r['title'],'data'=>['target'=>'article','source'=>$source,'article_id'=>(int)$r['id']]],$rows);
}
function nu_push_private_config(string $root): array {
    $file=dirname($root).'/nounupdate-private/mobile-push.php';
    if (!is_readable($file)) return [];
    $config=require $file;
    return is_array($config)?$config:[];
}
function nu_push_projects(PDO $db,array $private): array {
    $features=json_decode((string)$db->query('SELECT features_json FROM nu_mobile_configuration WHERE id=1')->fetchColumn(),true);
    $projects=[];
    foreach (['direct','play'] as $edition) {
        $id=nu_mobile_push_id($features['push_android'][$edition]??null);
        $key=$private[$edition]['api_key']??null;
        if ($id===null || !is_string($key) || strlen($key)<16 || preg_match('/[\r\n]/',$key)) continue;
        $channel=$private[$edition]['android_channel_id']??null;
        $projects[$id]=['api_key'=>$key,'android_channel_id'=>nu_mobile_push_id($channel)];
    }
    return $projects;
}
function nu_push_payload(array $event,string $appId,string $requestId,?string $channel): array {
    $payload=['app_id'=>$appId,'target_channel'=>'push','headings'=>['en'=>$event['title']],
        'contents'=>['en'=>$event['body']],'data'=>json_decode($event['data_json'],true,16,JSON_THROW_ON_ERROR),
        'filters'=>[
            ['field'=>'tag','key'=>'nu_notifications','relation'=>'=','value'=>'1'],
            ['operator'=>'AND'],
            ['field'=>'tag','key'=>'nu_notify_'.$event['preference'],'relation'=>'=','value'=>'1'],
        ], 'isAndroid'=>true,'isIos'=>false,'isAnyWeb'=>false,'priority'=>10,'ttl'=>86400,
        'idempotency_key'=>$requestId];
    if ($channel!==null) $payload['android_channel_id']=$channel;
    return $payload;
}
function nu_push_send(array $payload,string $secret): array {
    $ch=curl_init('https://api.onesignal.com/notifications');
    curl_setopt_array($ch,[CURLOPT_POST=>true,CURLOPT_RETURNTRANSFER=>true,CURLOPT_CONNECTTIMEOUT=>5,CURLOPT_TIMEOUT=>15,
        CURLOPT_FOLLOWLOCATION=>false,CURLOPT_PROTOCOLS=>CURLPROTO_HTTPS,
        CURLOPT_HTTPHEADER=>['Content-Type: application/json','Authorization: Key '.$secret],
        CURLOPT_POSTFIELDS=>json_encode($payload,JSON_THROW_ON_ERROR)]);
    $response=curl_exec($ch);$http=(int)curl_getinfo($ch,CURLINFO_RESPONSE_CODE);curl_close($ch);
    $decoded=is_string($response)?json_decode($response,true):null;
    if ($http===200 && is_array($decoded)) {
        $id=$decoded['id']??null;
        if (is_string($id) && $id!=='') return ['accepted',substr($id,0,64),null];
        if (isset($decoded['errors'])) return ['retry',null,'Provider rejected request (HTTP 200)'];
        return ['no_recipients',null,null];
    }
    return ['retry',null,'OneSignal HTTP '.$http];
}
function nu_push_deliver(PDO $db,array $projects): array {
    $totals=['accepted'=>0,'no_recipients'=>0,'retry'=>0,'failed'=>0];
    $recent=$db->prepare("SELECT e.id FROM nu_mobile_push_events e LEFT JOIN nu_mobile_push_deliveries d
        ON d.event_id=e.id AND d.app_id=? WHERE d.event_id IS NULL AND e.baseline=0
        AND e.created_at>=UTC_TIMESTAMP()-INTERVAL 1 DAY ORDER BY e.id LIMIT 500");
    $queue=$db->prepare('INSERT INTO nu_mobile_push_deliveries(event_id,app_id,request_id,next_attempt)
        VALUES(?,?,?,UTC_TIMESTAMP()) ON DUPLICATE KEY UPDATE event_id=event_id');
    foreach ($projects as $appId=>$config) {
        $recent->execute([$appId]);
        foreach ($recent->fetchAll(PDO::FETCH_COLUMN) as $id) $queue->execute([$id,$appId,nu_push_uuid()]);
    }
    $db->exec("UPDATE nu_mobile_push_deliveries d JOIN nu_mobile_push_events e ON e.id=d.event_id
        SET d.status='failed',d.last_error='Notification expired' WHERE d.status='pending' AND e.created_at<UTC_TIMESTAMP()-INTERVAL 1 DAY");
    $q=$db->query("SELECT e.title,e.body,e.data_json,e.preference,d.* FROM nu_mobile_push_deliveries d JOIN nu_mobile_push_events e ON e.id=d.event_id
        WHERE d.status='pending' AND d.next_attempt<=UTC_TIMESTAMP() AND e.created_at>=UTC_TIMESTAMP()-INTERVAL 1 DAY ORDER BY e.id LIMIT 12");
    $save=$db->prepare('UPDATE nu_mobile_push_deliveries SET status=?,attempts=?,next_attempt=?,provider_id=?,last_error=? WHERE event_id=? AND app_id=?');
    foreach ($q->fetchAll(PDO::FETCH_ASSOC) as $event) {
        $appId=$event['app_id']; if (!isset($projects[$appId])) continue;
        $cfg=$projects[$appId];$attempt=(int)$event['attempts']+1;
        [$status,$provider,$error]=nu_push_send(nu_push_payload($event,$appId,$event['request_id'],$cfg['android_channel_id']),$cfg['api_key']);
        if ($status==='retry' && $attempt>=8) $status='failed';
        $totals[$status]++;
        $save->execute([$status==='retry'?'pending':$status,$attempt,gmdate('Y-m-d H:i:s',time()+min(7200,60*2**$attempt)),
            $provider,$error,$event['event_id'],$appId]);
    }
    return $totals;
}
