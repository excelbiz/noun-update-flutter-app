<?php
declare(strict_types=1);
// CLI only. No public trigger, credentials or unrestricted broadcast endpoint.
if (PHP_SAPI!=='cli') { http_response_code(404); exit; }
$root=dirname(__DIR__,2);
require_once $root.'/includes/central-auth.php';
require_once $root.'/nu-mobile/bootstrap.php';
require_once __DIR__.'/service.php';
$db=nu_auth_pdo();
$private=nu_push_private_config($root);
$baseline=in_array('--baseline',$argv,true);
if (!$baseline && ($private['enabled']??false)!==true) { echo "Push disabled; configure private credentials and run --baseline first.\n"; exit; }
if ((int)$db->query("SELECT GET_LOCK('nu_mobile_push_worker_v1',0)")->fetchColumn()!==1) exit;
try {
    $sources=[];
    try {
        $content=nu_connect($nuConfig['content_db']);
        foreach (nu_content_map() as $source=>$map) {
            $sources[$source]=static fn()=>nu_push_article_rows($content,$source,$map['table']);
        }
        $sources['materials']=static function() use($content) {
            $cols=nu_push_columns($content,'pdf_upload_cm');
            $title=in_array('course_title',$cols,true)?'course_title':'course_code';
            $rows=$content->query('SELECT id,course_code,`'.$title.'` AS title FROM pdf_upload_cm'.nu_push_visible($cols))->fetchAll(PDO::FETCH_ASSOC);
            return array_map(static fn($r)=>['key'=>(string)$r['id'],'title'=>'New course material: '.$r['course_code'],'body'=>(string)$r['title'],'data'=>['target'=>'study_hub']],$rows);
        };
    } catch (Throwable $e) { echo "Content database connection unavailable.\n"; }
    try {
        $summary=nu_connect($nuConfig['summary_db']??$nuConfig['content_db']);
        $sources['summaries']=static function() use($summary) {
            $cols=nu_push_columns($summary,'files');
            $rows=$summary->query('SELECT id,name FROM files'.nu_push_visible($cols))->fetchAll(PDO::FETCH_ASSOC);
            return array_map(static fn($r)=>['key'=>(string)$r['id'],'title'=>'New study resource','body'=>(string)$r['name'],'data'=>['target'=>'study_hub']],$rows);
        };
    } catch (Throwable $e) { echo "Summary database connection unavailable.\n"; }
    foreach (['announcements','exams'] as $channel) {
        $sources[$channel]=static function() use($db,$channel) {
            $q=$db->prepare('SELECT id,title FROM nu_mobile_editorial_posts WHERE channel=? AND published_at<=UTC_TIMESTAMP()');$q->execute([$channel]);
            return array_map(static fn($r)=>['key'=>(string)$r['id'],'title'=>$channel==='exams'?'New examination update':'New announcement',
                'body'=>(string)$r['title'],'preference'=>$channel==='exams'?'exams':'general',
                'data'=>['target'=>'article','source'=>$channel,'article_id'=>(int)$r['id']]],$q->fetchAll(PDO::FETCH_ASSOC));
        };
    }
    $sources['lectures']=static function() use($db) {
        $rows=$db->query('SELECT id,course_code,title,asset_key FROM nu_learning_videos WHERE published=1')->fetchAll(PDO::FETCH_ASSOC);
        return array_map(static fn($r)=>['key'=>$r['id'].':'.$r['asset_key'],'title'=>'New lecture: '.$r['course_code'],
            'body'=>(string)$r['title'],'data'=>['target'=>'study_hub']],$rows);
    };
    // Premium paper catalogue must be enabled, and papers must be public and eligible.
    $features=json_decode((string)$db->query('SELECT features_json FROM nu_mobile_configuration WHERE id=1')->fetchColumn(),true);
    if (($features['premium_papers_browse']??false)===true && is_file($root.'/includes/premium-pq-core.php')) {
        try {
            require_once $root.'/includes/central-wallet-bootstrap.php';
            require_once $root.'/includes/premium-pq-core.php';
            $papers=ppq_db();
            $sources['premium_papers']=static function() use($papers) {
                $rows=$papers->query('SELECT a.id,a.course_code,a.semester FROM nu_ppq_papers a JOIN nu_ppq_courses c ON c.semester=a.semester AND c.course_code=a.course_code WHERE a.active=1 AND c.eligible=1')->fetchAll(PDO::FETCH_ASSOC);
                return array_map(static fn($r)=>['key'=>(string)$r['id'],'title'=>'New premium past question: '.$r['course_code'],'body'=>$r['semester'].' paper is available in NOUN Update.',
                    'data'=>['target'=>'inbox'],'preference'=>'exams'],$rows);
            };
        } catch (Throwable $e) { echo "Premium papers unavailable.\n"; }
    }
    foreach ($sources as $source=>$read) {
        try { printf("%s: %d new/initial rows\n",$source,nu_push_scan($db,$source,$read,$baseline)); }
        catch (Throwable $e) {
            // Do not initialize a failed source, reveal SQL or expose secrets in cron output.
            $db->prepare('UPDATE nu_mobile_push_sources SET checked_at=UTC_TIMESTAMP(),last_error=? WHERE source=?')->execute(['Source query failed',$source]);
            echo $source.": source query failed\n";
        }
    }
    if (!$baseline) {
        $projects=nu_push_projects($db,$private);
        if (!$projects) echo "No valid OneSignal project credentials; nothing sent.\n";
        else echo json_encode(nu_push_deliver($db,$projects),JSON_THROW_ON_ERROR)."\n";
    } else echo "Baseline complete; no notifications sent.\n";
} finally { $db->query("SELECT RELEASE_LOCK('nu_mobile_push_worker_v1')")->closeCursor(); }
