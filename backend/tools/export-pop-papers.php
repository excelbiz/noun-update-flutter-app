<?php
declare(strict_types=1);

/**
 * CLI-only draft export from the existing site's ai_question_cache.
 * Usage: php export-pop-papers.php /absolute/public_html eligibility.csv > pop-review.json
 * Makes no database writes and does not call the AI generator.
 */
if (PHP_SAPI !== 'cli') { http_response_code(404); exit; }

function mobilePopExportPaper(array $course, string $difficulty, array $cached): ?array
{
    $roles = ['compulsory'=>[], 'optional'=>[]];
    $seen = [];
    foreach ($cached as $row) {
        $scheme = json_decode((string)$row['marking_scheme'], true);
        $role = $scheme['_question_role'] ?? null;
        if (($scheme['_format_version'] ?? null) !== 'noun_pop_v2' || !in_array($role,['compulsory','optional'],true)) continue;
        $prompt = trim((string)$row['question_text']);
        $answer = trim((string)$row['model_answer']);
        if ($prompt === '' || $answer === '' || strlen($prompt)>5000 || strlen($answer)>10000) continue;
        $fingerprint = hash('sha256', preg_replace('/\s+/u',' ',mb_strtolower($prompt,'UTF-8')) ?: $prompt);
        if (isset($seen[$fingerprint])) continue;
        $seen[$fingerprint] = true;
        $roles[$role][] = ['prompt'=>$prompt,'model_answer'=>$answer,'marks'=>$role==='compulsory'?25:15];
    }
    if (!$roles['compulsory'] || count($roles['optional']) < 5) return null;

    $questions = array_merge(array_slice($roles['compulsory'],0,1), array_slice($roles['optional'],0,5));
    $code = $course['course_code'];
    $hash = substr(hash('sha256',json_encode($questions,JSON_UNESCAPED_UNICODE|JSON_THROW_ON_ERROR)),0,12);
    return ['id'=>strtolower($code).'-'.$difficulty.'-'.$hash,'published'=>false,
        'exam_mode'=>'pop','level'=>$course['level'],'course_code'=>$code,'title'=>'Written practice',
        'difficulty'=>$difficulty,
        'instructions'=>'Answer Question 1 and any other three questions. Question 1 is compulsory and carries 25 marks. Each other question carries 15 marks.',
        'questions'=>$questions];
}

if (realpath($_SERVER['SCRIPT_FILENAME'] ?? '') !== __FILE__) return;

try {
    if ($argc !== 3) throw new InvalidArgumentException('Usage: export-pop-papers.php /absolute/public_html eligibility.csv');
    $docRoot = realpath($argv[1]);
    $csvPath = realpath($argv[2]);
    if (!$docRoot || !is_file($docRoot.'/api/_bootstrap.php') || !$csvPath || !is_file($csvPath)) {
        throw new InvalidArgumentException('The website API bootstrap or approved course CSV is missing.');
    }
    $fh = fopen($csvPath,'r');
    if (!$fh || fgetcsv($fh, 1024, ',', '"', '') !== ['course_code','level','exam_mode']) {
        throw new InvalidArgumentException('CSV header must be course_code,level,exam_mode.');
    }
    $courses = [];
    while (($row=fgetcsv($fh,1024,',','"',''))!==false) {
        if ($row===[null]) continue;
        [$code,$level,$mode]=array_pad($row,3,'');
        if (count($row)!==3 || !preg_match('/^[A-Z]{2,5}[0-9]{3}$/D',(string)$code)
            || !preg_match('/^[3-9]00$/D',(string)$level) || $mode!=='pop' || isset($courses[$code])) {
            throw new InvalidArgumentException('CSV contains an invalid or duplicate 300+ POP course.');
        }
        $courses[$code]=['course_code'=>$code,'level'=>(int)$level];
        if (count($courses)>160) throw new InvalidArgumentException('Export at most 160 approved courses at once.');
    }
    fclose($fh);
    if (!$courses) throw new InvalidArgumentException('Supply at least one approved POP course.');

    require_once $docRoot.'/api/_bootstrap.php';
    $mysqli = db_connection();
    $lookup = $mysqli->prepare('SELECT 1 FROM extracted_texts WHERE course_code = ? LIMIT 1');
    $read = $mysqli->prepare('SELECT question_text, model_answer, marking_scheme FROM ai_question_cache
        WHERE course_code = ? AND difficulty = ?
        ORDER BY SHA2(question_text,256), SHA2(model_answer,256), SHA2(marking_scheme,256) LIMIT 300');
    $papers = [];
    foreach ($courses as $code=>$course) {
        $lookup->bind_param('s',$code);
        $lookup->execute();
        if (!$lookup->get_result()->fetch_row()) { fwrite(STDERR,"No course source for $code.\n"); continue; }
        foreach (['easy','moderate','hard'] as $difficulty) {
            $read->bind_param('ss',$code,$difficulty);
            $read->execute();
            $paper = mobilePopExportPaper($course,$difficulty,$read->get_result()->fetch_all(MYSQLI_ASSOC));
            if ($paper!==null) $papers[]=$paper;
            else fwrite(STDERR,"Not enough cached questions: $code / $difficulty.\n");
        }
    }
    $mysqli->close();
    $json=json_encode(['schema_version'=>1,'papers'=>$papers], JSON_PRETTY_PRINT|JSON_UNESCAPED_UNICODE|JSON_THROW_ON_ERROR);
    if (strlen($json)>4_000_000) throw new RuntimeException('Export exceeds the app limit. Select fewer courses.');
    fwrite(STDOUT,$json.PHP_EOL);
    fwrite(STDERR,count($papers)." draft papers exported. Review and approve before publishing.\n");
} catch (InvalidArgumentException $e) {
    fwrite(STDERR,$e->getMessage().PHP_EOL);
    exit(2);
} catch (Throwable $e) {
    fwrite(STDERR,"Could not read the existing website POP cache. Check the site's CLI/PHP database configuration.\n");
    exit(1);
}
