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

probe('POP grading storage',static function() use($root): string {
    $db=NuWebsitePopBank::connect($root)->connection();
    if (!$db->query('SELECT account_id,request_key,result_json FROM nu_mobile_pop_submissions LIMIT 0')
        || !$db->query('SELECT account_id,window_hour,requests FROM nu_mobile_pop_preparation_limits LIMIT 0')
        || !$db->query('SELECT user_email,score,total_marks,exam_details FROM user_exam_history LIMIT 0'))
        throw new RuntimeException('POP history storage is unavailable.');
    return 'website history, paper preparation and grading storage are readable';
});

require_once $root.'/nu-mobile/bootstrap.php';
require_once $root.'/nu-mobile/companion/analytics.php';
require_once $root.'/nu-mobile/mock/service.php';
require_once $root.'/nu-mobile/paper-reader.php';
require_once $root.'/nu-mobile/past-questions/service.php';
require_once $root.'/nu-mobile/tma/solver.php';
probe('Protected PDF reader', static function() use($nuConfig): string {
    if (!(new NuMobilePdfRenderer($nuConfig))->available()) throw new RuntimeException('No usable PDF interpreter.');
    return 'an executable interpreter is available';
});
probe('TMA Solver', static function() use($root,$nuConfig): string {
    if (($nuConfig['tma_solver_enabled']??true)!==true) return 'disabled in mobile configuration';
    $price=isset($nuConfig['tma_expected_price_minor'])?(int)$nuConfig['tma_expected_price_minor']:null;
    $result=(new NuMobileTmaSolver($root,$price))->configuration();
    return 'website core ready at '.$result['amount_minor'].' kobo per new successful answer';
});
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
probe('Mock attempt storage', static function() use (&$mock,$nuConfig,$root): string {
    if (!$mock) throw new RuntimeException('Mock question bank unavailable.');
    require_once $root.'/includes/central-auth.php';
    $attempts=NuMobileMock::attemptDatabase($mock,nu_auth_pdo(),$nuConfig);
    $attempts->query('SELECT id,account_id,active_account_id,questions_json,answers_json,visited_json,current_index,
        started_at,deadline,finished_at,score,question_count FROM nu_mobile_mock_runs LIMIT 0')->closeCursor();
    NuMobileMock::checkAttemptWrites($attempts);
    return 'connection, schema and write permissions available';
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
        $statement=$content->prepare('SELECT * FROM files WHERE id=?');
        $statement->execute([$fileId]);
        $row=$statement->fetch(PDO::FETCH_ASSOC);
        if (!$row) throw new RuntimeException('Catalogue entry is missing.');
        require_once $nuConfig['root'].'/nu-mobile/study-commerce/pdfs.php';
        if (($row['storage_type']??null)==='private_local'||(int)($row['security_level']??0)>=2) {
            require_once $nuConfig['root'].'/nu-mobile/study-commerce/summary-reader.php';
            $reader=new NuSummaryReader($nuConfig);
            $result=$reader->read(NuSummaryReader::source((string)$row['file_path']),0);
            return 'private master readable ('.$result['pages'].' pages)';
        }
        $pdfs=new NuExamPdfs($nuConfig);
        $pdf=$pdfs->open((string)($nuConfig['exam_summary_local_files'][(int)$fileId]??$row['file_path']),true);
        fclose($pdf['stream']);
        return 'catalogue PDF is accessible to the mobile API';
    });
}

exit($failed?1:0);
