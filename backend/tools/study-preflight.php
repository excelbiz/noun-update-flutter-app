<?php
declare(strict_types=1);

if (PHP_SAPI !== 'cli') { http_response_code(404); exit; }

$root=realpath($argv[1]??'');
$course=strtoupper($argv[2]??'MTH301');
$fileId=$argv[3]??'';
if (!$root||!is_readable($root.'/nu-mobile/bootstrap.php')||!preg_match('/^[A-Z]{2,5}[0-9]{3}$/D',$course)
    ||($fileId!==''&&!preg_match('/^[1-9][0-9]{0,17}$/D',$fileId))) {
    fwrite(STDERR,"Usage: php study-preflight.php /path/to/public_html [POP-course] [exam-summary-ID]\n");
    exit(2);
}

ini_set('display_errors','0');
ini_set('log_errors','0');
$failed=false;
function probe(string $label, Closure $check): void {
    global $failed;
    try {
        echo $label.': '.$check().PHP_EOL;
    } catch (Throwable $error) {
        $failed=true;
        $database=$error instanceof PDOException?' (SQLSTATE '.$error->getCode().', driver '.(int)($error->errorInfo[1]??0).')':'';
        echo $label.': check failed'.$database.PHP_EOL;
    }
}

require_once $root.'/nu-mobile/core.php';
require_once $root.'/nu-mobile/pop-practice/cache.php';
probe('POP '.$course, static function() use ($root,$course): string {
    if (!NuWebsitePopBank::eligible($course)) return 'classified as e-exam by the website';
    $bank=NuWebsitePopBank::connect($root);
    $ready=[];
    foreach (['easy','moderate','hard'] as $difficulty) {
        try {
            $bank->paper('cache-'.strtolower($course).'-'.$difficulty);
            $ready[]=$difficulty;
        } catch (NuFailure $error) {
            if ($error->status!==404) throw $error;
        }
    }
    return $ready ? 'complete saved papers for '.implode(', ',$ready) : 'no complete saved paper for this course';
});

require_once $root.'/nu-mobile/bootstrap.php';
require_once $root.'/nu-mobile/companion/analytics.php';
require_once $root.'/nu-mobile/past-questions/service.php';
$mock=null;
probe('Mock question bank', static function() use (&$mock,$nuConfig): string {
    $mock=isset($nuConfig['mock_db'])?nu_connect($nuConfig['mock_db']):NuPremiumAnalytics::mockPdoFromEnvironment();
    if (!$mock) throw new RuntimeException();
    foreach ([
        'courses'=>'id,name,title,units',
        'questions'=>'id,course_id,question_type,question_text,options,answer,explanation',
        'settings'=>'setting_key,setting_value',
        'mock_users'=>'id,email,is_premium,activated_semester',
        'user_semester_courses'=>'user_id,course_id,semester_id',
    ] as $table=>$columns) {
        $mock->query("SELECT $columns FROM $table LIMIT 0")->closeCursor();
    }
    return 'readable';
});
probe('Mock attempt storage', static function() use (&$mock,$nuConfig): string {
    $attempts=isset($nuConfig['mock_attempt_db'])?nu_connect($nuConfig['mock_attempt_db']):$mock;
    if (!$attempts) throw new RuntimeException();
    $attempts->query('SELECT id,account_id,active_account_id,questions_json,answers_json,visited_json,current_index,
        started_at,deadline,finished_at,score,question_count FROM nu_mobile_mock_runs LIMIT 0')->closeCursor();
    return 'readable (write access still requires an app test)';
});
probe('Past Questions source', static function() use ($nuConfig): string {
    $source=nu_past_source($nuConfig);
    if ($source===null) return 'public website catalogue';
    nu_past_catalogue($nuConfig['root'],$source,'GST101');
    return 'private manifest is readable';
});
if ($fileId!=='') {
    probe('Exam Summary #'.$fileId, static function() use ($nuConfig,$fileId): string {
        $content=nu_connect($nuConfig['content_db']);
        $statement=$content->prepare('SELECT file_path FROM files WHERE id=?');
        $statement->execute([$fileId]);
        $stored=$statement->fetchColumn();
        if (!is_string($stored)) return 'catalogue entry is missing';
        try {
            $pdf=nu_local_purchase_file($nuConfig,(string)($nuConfig['exam_summary_local_files'][(int)$fileId]??$stored));
        } catch (NuFailure) {
            return 'no usable local mapping';
        }
        return filesize($pdf)<=50000000&&file_get_contents($pdf,false,null,0,5)==='%PDF-'
            ? 'local PDF is readable' : 'local file is not a valid supported PDF';
    });
}

exit($failed?1:0);
