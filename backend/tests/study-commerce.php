<?php
declare(strict_types=1);

// Isolated HTTP integration test. No production database or payment provider.
$base=dirname(__DIR__);
$password='test-only-password';
$port=(int)(getenv('TEST_DB_PORT')?:3306);
if($port!==3306)throw new RuntimeException('This fixture needs MySQL at port 3306.');
$pdo=new PDO('mysql:host=127.0.0.1;port=3306;charset=utf8mb4','root',$password,
    [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
$walletName='nu_mobile_study_wallet_test';$identityName='nu_mobile_study_auth_test';$contentName='nu_mobile_study_content_test';
foreach([$walletName,$identityName,$contentName] as $name){
    $pdo->exec("DROP DATABASE IF EXISTS `$name`");
    $pdo->exec("CREATE DATABASE `$name` CHARACTER SET utf8mb4");
}
function fixture(string $name): PDO
{
    if(!preg_match('/^nu_mobile_(study_(wallet|auth|content)|mock)_test$/D',$name))throw new RuntimeException('Expected test DB.');
    return new PDO("mysql:host=127.0.0.1;port=3306;dbname=$name;charset=utf8mb4",'root','test-only-password',
        [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC]);
}
$wallet=fixture($walletName);$auth=fixture($identityName);$content=fixture($contentName);
require __DIR__.'/fixtures/study-wallet.php';
require $base.'/public_html/nu-mobile/bootstrap.php';
require $base.'/public_html/nu-mobile/study-commerce/exams.php';
require $base.'/public_html/nu-mobile/pop-practice/grading.php';
$content->exec(file_get_contents($base.'/sql/academic-classification.sql'));
(new NuAcademicRulebook($content))->publish(1,12,'Fixture of the reviewed 2026_2 import',
    NuAcademicRulebook::readCsv($base.'/templates/academic-assessments-2026_2.csv'));
$wallet->exec('CREATE TABLE nu_cwallet_users (id BIGINT UNSIGNED PRIMARY KEY,status VARCHAR(16)) ENGINE=InnoDB');
$wallet->exec("INSERT INTO nu_cwallet_users VALUES (70,'active'),(90,'active')");
$wallet->exec("INSERT INTO nu_cwallet_accounts(wallet_user_id,balance_minor) VALUES(70,300000),(90,1)");
$wallet->exec(file_get_contents($base.'/sql/study-commerce.sql'));
$wallet->exec(file_get_contents($base.'/sql/study-commerce.sql'));
$auth->exec(file_get_contents($base.'/sql/companion.sql'));
$wallet->exec(file_get_contents($base.'/sql/premium-wallet.sql'));
$auth->exec('CREATE TABLE nu_accounts (id BIGINT UNSIGNED PRIMARY KEY,email VARCHAR(191),email_verified_at DATETIME) ENGINE=InnoDB');
$auth->exec("INSERT INTO nu_accounts VALUES (12,'verified@example.test',UTC_TIMESTAMP()),(14,'other@example.test',NULL)");
$auth->exec('CREATE TABLE nu_account_wallet_links (account_id BIGINT UNSIGNED PRIMARY KEY,wallet_user_id BIGINT UNSIGNED) ENGINE=InnoDB');
$auth->exec('INSERT INTO nu_account_wallet_links VALUES (12,70),(14,90)');
$content->exec('CREATE TABLE files (id INT PRIMARY KEY,name VARCHAR(255) NOT NULL,price DECIMAL(12,2),file_path VARCHAR(255)) ENGINE=InnoDB');
$content->exec("INSERT INTO files VALUES(3,'GST101 Exam Summary',1000,'http://www.nounupdate.com/file_storage/published.pdf'),
    (4,'Missing exam PDF',100,'../file_storage/missing.pdf'),
    (5,'Mapped exam PDF',100,'https://external.example/legacy.pdf')");
$content->exec('CREATE TABLE extracted_texts (course_code VARCHAR(20),extracted_text TEXT,title VARCHAR(255),units SMALLINT DEFAULT 3) ENGINE=InnoDB');
$content->prepare('INSERT INTO extracted_texts (course_code,extracted_text,title) VALUES (?,?,\'GST\'),(?,?,\'CIT\'),(\'JIL100\',\'Written source\',\'Law\'),(\'BIO411\',\'Written source\',\'Biology\'),(\'NOU807\',\'Excluded source\',\'Excluded\')')
    ->execute(['GST101',str_repeat('Fixture lesson. ',10),'CIT411',str_repeat('Second fixture lesson. ',10)]);
$content->exec('CREATE TABLE ai_question_cache (
    course_code VARCHAR(20) CHARACTER SET latin1,difficulty VARCHAR(10) CHARACTER SET latin1,question_text TEXT,model_answer TEXT,marking_scheme TEXT)');
$cached=$content->prepare('INSERT INTO ai_question_cache VALUES (?,?,?,?,?)');
foreach (['CIT411','JIL100','NOU807'] as $course) {
    for ($i=0;$i<6;$i++) {
        $storedCode=$course==='CIT411'&&$i%2===0?'cit 411':$course;
        $cached->execute([$storedCode,'moderate',"Prompt $i","Model answer $i",json_encode([
            '_format_version'=>'noun_pop_v2','_question_role'=>$i===0?'compulsory':'optional',
        ],JSON_THROW_ON_ERROR)]);
    }
}
$cached->execute(['JIL100','easy','Broken','Bad answer','invalid JSON']);
$content->exec(file_get_contents($base.'/sql/pop-mobile-grading.sql'));
$content->exec('CREATE TABLE user_exam_history (
  id INT AUTO_INCREMENT PRIMARY KEY,user_email VARCHAR(191),course_code VARCHAR(20),score SMALLINT,
  total_marks SMALLINT,difficulty VARCHAR(10),exam_details JSON,exam_date DATETIME DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB');
$content->exec('CREATE TABLE course_summaries_v2 (
    course_code VARCHAR(20),source_hash CHAR(64),prompt_version VARCHAR(50),section_index INT,
    module_title VARCHAR(255),unit_title VARCHAR(255),summary_json JSON,model VARCHAR(50),
    openai_response_id VARCHAR(50),created_at DATETIME,updated_at DATETIME,
    PRIMARY KEY(course_code,source_hash,prompt_version,section_index)) ENGINE=InnoDB');

$temp=sys_get_temp_dir().'/nu-study-check-'.bin2hex(random_bytes(7));
$root=$temp.'/public_html';
foreach(['api/v1','api/central','includes','course/lib','file_storage','files','nu-mobile'] as $dir)mkdir($root.'/'.$dir,0700,true);
$source=$base.'/public_html/nu-mobile';
$src=new RecursiveIteratorIterator(new RecursiveDirectoryIterator($source,FilesystemIterator::SKIP_DOTS),RecursiveIteratorIterator::SELF_FIRST);
foreach($src as $file){
    $to=$root.'/nu-mobile/'.substr($file->getPathname(),strlen($source)+1);
    if($file->isDir())mkdir($to,0700,true);else copy($file->getPathname(),$to);
}
foreach(['v1','central'] as $api)copy($base.'/public_html/api/'.$api.'/index.php',$root.'/api/'.$api.'/index.php');
file_put_contents($root.'/api/_bootstrap.php', <<<'PHP'
<?php
function db_connection(): mysqli {
    return new mysqli('127.0.0.1','root','test-only-password','nu_mobile_study_content_test');
}
function cfg(string $key, mixed $default = null): mixed { return $key==='AI_CACHE_TARGET_SETS' ? 1 : $default; }
function current_noun_session(): string { return '2026_2'; }
function noun_pop_duration_minutes(int $units): int { return $units*30; }
PHP);
file_put_contents($root.'/api/generate-exam.php', <<<'PHP'
<?php
if (!defined('NU_POP_GENERATOR_LIBRARY')) throw new RuntimeException('Mobile generation must call this library directly.');
function nu_generate_pop_paper(mysqli $db,string $code,string $difficulty,bool $mobile,?Closure $transport=null,bool $fresh=false,array $earlierPrompts=[]): array {
    if (!$mobile || $code!=='CIT411' || $difficulty!==($fresh?'moderate':'easy')) throw new RuntimeException('Unexpected fixture generation.');
    $prefix=$fresh?'Fresh scenario '.count($earlierPrompts):'Direct';
    return ['courseCode'=>$code,'courseTitle'=>'Written theory','difficulty'=>$difficulty,'durationMinutes'=>90,'source'=>'openai',
        'questions'=>array_map(static fn(int $i)=>['text'=>$prefix.' question '.$i,'answer'=>'Direct model answer '.$i,
            'compulsory'=>$i===0,'marks'=>$i===0?25:15,'marking_scheme'=>['_question_role'=>$i===0?'compulsory':'optional']],range(0,5))];
}
PHP);
file_put_contents($root.'/file_storage/published.pdf',"%PDF-1.4\nExam summary fixture\n");
file_put_contents($root.'/files/paper.pdf',"%PDF-1.4\nApproved past paper\n");
file_put_contents($temp.'/papers.json',json_encode(['papers'=>[
    ['published'=>true,'course_code'=>'GST101','filename'=>'paper.pdf','title'=>'GST101 published paper','exam'=>'E-Exam','period'=>'2026_2'],
    ['published'=>false,'course_code'=>'GST101','filename'=>'draft.pdf','title'=>'Draft'],
]],JSON_THROW_ON_ERROR));
$config=static fn(string $db)=>['host'=>'127.0.0.1','name'=>$db,'user'=>'root','pass'=>'test-only-password'];
$python=getenv('NU_TEST_PYTHON')?:'/usr/bin/python3';
file_put_contents($root.'/nu-mobile/config.local.php','<?php return '.var_export([
    'content_db'=>['host'=>false,'name'=>false,'user'=>false,'pass'=>false],
    'summary_db'=>$config($contentName),'mock_db'=>$config('nu_mobile_mock_test'),
    'academic_classification_enabled'=>true,'academic_timetable_semester'=>'2026_2',
    'exam_summary_local_files'=>[5=>'file_storage/published.pdf'],'wallet_db'=>$config('nu_unconfigured_legacy_test'),'past_questions_file'=>$temp.'/papers.json','course_summary_price'=>500,
    'study_pdf_python'=>$temp.'/example/bin/python','premium_paper_python'=>$python,
],true).';');
file_put_contents($root.'/includes/central-auth.php', <<<'PHP'
<?php
if (($_GET['fixture_buffered_pdf']??'')==='1') {
    ob_start();
    echo 'Unrelated website include output';
}
const NU_AUTH_COOKIE='nu_test_auth';
function nu_auth_pdo(): PDO {return new PDO('mysql:host=127.0.0.1;dbname=nu_mobile_study_auth_test','root','test-only-password');}
function nu_current_account(bool $touch): ?array {
    return match($_COOKIE[NU_AUTH_COOKIE]??''){
        str_repeat('a',64)=>['id'=>12],str_repeat('b',64)=>['id'=>14],default=>null,
    };
}
PHP);
file_put_contents($root.'/includes/central-wallet-bootstrap.php', <<<'PHP'
<?php
function nu_cwallet_pdo(): PDO {return new PDO('mysql:host=127.0.0.1;dbname=nu_mobile_study_wallet_test','root','test-only-password');}
PHP);
file_put_contents($root.'/course/lib/summary_engine.php', <<<'PHP'
<?php
const SUMMARY_PROMPT_VERSION='fixture-v1';
function get_course_text(PDO $db,string $code): ?array {
    $s=$db->prepare('SELECT extracted_text FROM extracted_texts WHERE course_code=?');$s->execute([$code]);
    $text=$s->fetchColumn();
    return $text?['text'=>$text,'source_hash'=>hash('sha256',$text)]:null;
}
function split_course_into_sections(string $text): array {
    return [
        ['index'=>0,'module_title'=>'Module one','unit_title'=>'Introduction','text'=>$text],
        ['index'=>1,'module_title'=>'Module one','unit_title'=>'Practice','text'=>$text],
    ];
}
function call_openai_for_summary(string $code,array $section): array {
    if($code==='CIT411')throw new RuntimeException('Fixture generation failure');
    return ['summary'=>['overview'=>'A completed fixture summary.'],'model'=>'fixture','response_id'=>null];
}
PHP);
$sock=stream_socket_server('tcp://127.0.0.1:0',$errno,$error);
if(!$sock)throw new RuntimeException($error);
$address=stream_socket_get_name($sock,false);fclose($sock);
$process=proc_open([PHP_BINARY,'-S',$address,'-t',$root],
    [0=>['pipe','r'],1=>['file',$temp.'/server.log','a'],2=>['file',$temp.'/server.log','a']],$pipes);
if(!is_resource($process))throw new RuntimeException('Test HTTP server unavailable.');
fclose($pipes[0]);
function check(bool $pass,string $label): void { if(!$pass)throw new RuntimeException($label);echo "PASS $label\n"; }
function request(string $route,?array $data=null,?string $token='a',array $query=[],bool $public=false): array
{
    global $address;
    $headers=['Content-Type: application/json','Idempotency-Key: study-test-123456789','Connection: close'];
    if($token!==null)$headers[]='Authorization: Bearer '.str_repeat($token,64);
    $ctx=stream_context_create(['http'=>['method'=>$data===null?'GET':'POST','ignore_errors'=>true,'timeout'=>8,
        'header'=>implode("\r\n",$headers),'content'=>$data===null?'':json_encode($data,JSON_THROW_ON_ERROR)]]);
    $res=file_get_contents('http://'.$address.'/api/'.($public?'v1':'central').'/index.php?'.http_build_query(['route'=>$route]+$query),false,$ctx);
    preg_match('/\s(\d{3})\s/',$http_response_header[0]??'',$matches);
    if(str_starts_with((string)$res,'%PDF-')||str_starts_with((string)$res,"\xff\xd8\xff"))return [(int)($matches[1]??0),$res,$http_response_header];
    return [(int)($matches[1]??0),json_decode((string)$res,true,32,JSON_THROW_ON_ERROR)];
}

try{
    for($i=0;$i<50;$i++){
        $ready=@stream_socket_client('tcp://'.$address,$errno,$error,.1);
        if($ready){fclose($ready);break;}usleep(100000);
    }
    $balance=static fn()=>(int)$wallet->query('SELECT balance_minor FROM nu_cwallet_accounts WHERE wallet_user_id=70')->fetchColumn();
    $debits=static fn()=>(int)$wallet->query("SELECT COUNT(*) FROM nu_cwallet_ledger WHERE entry_type='debit'")->fetchColumn();
    [$status,$json]=request('/exam-summaries',null,null,['q'=>'GST101'],true);
    check($status===200&&$json['data']['items'][0]['id']===3,'Empty content override reuses the configured site database for Exam Summaries');
    [$status,$json]=request('/course-summaries/catalogue',null,null,['q'=>'GST 101'],true);
    check($status===200&&$json['data']['items'][0]['course_code']==='GST101','Course catalogue reads the existing text database directly');
    [$status,$json]=request('/past-questions',null,null,['q'=>'GST 101'],true);
    check($status===200&&count($json['data']['items'])===1,'Past Questions returns published papers only');
    $qr=parse_url($json['data']['items'][0]['pdf_path']);
    parse_str($qr['query'],$q);
    [$status,$pdf]=request($qr['path'],null,null,$q,true);
    check($status===200&&str_starts_with($pdf,'%PDF-'),'Allowlisted past paper opens as a PDF via the native API');

    [$status,$json]=request('/academic/assessments',null,null,['courses'=>'CIT104,GST302,NOUN-CIT104'],true);
    $assessments=$json['data']['items']??[];
    check($status===200&&($assessments[0]['components'][0]['format']??null)==='e_exam'
        &&array_column($assessments[1]['components']??[],'format')===['presentation','e_exam']
        &&($assessments[2]['components'][0]['status']??null)==='pending',
        'Assessment API returns exact and mixed course formats from the published revision');

    [$status]=request('/pop-bank',null,null);
    check($status===401,'Website POP bank requires central sign-in');
    [$status]=request('/pop-bank/status',null,null);
    check($status===401,'POP readiness requires central sign-in');
    [$status,$json]=request('/pop-bank/status');
    check($status===200&&$json['data']===['question_bank'=>true,'preparation_storage'=>true,'grading_storage'=>true],
        'POP readiness checks website storage without loading the catalogue or starting generation');
    [$status,$json]=request('/pop-bank',null,'a',['difficulty'=>'moderate']);
    $pop=$json['data']['items'];
    check($status===200&&array_column($pop,'course_code')===['CIT411','JIL100']
        &&!isset($pop[0]['questions']),'Signed-in POP lists complete website papers and respects website exam types');
    [$status,$json]=request('/pop-bank',null,'a',['course'=>'CIT 411','difficulty'=>'moderate']);
    check($status===200&&array_column($json['data']['items'],'course_code')===['CIT411']
        &&$json['data']['items'][0]['title']==='CIT','POP search groups legacy course-code formatting and looks up its title');
    [$status,$json]=request('/pop-bank',null,'a',['course'=>'NOU807']);
    check($status===200&&$json['data']['exam_mode']==='e_exam'&&$json['data']['items']===[],
        'E-exam searches return a course format even when a legacy written cache exists');
    [$status,$json]=request('/pop-bank/prepare',['course_code'=>'NOU807','difficulty'=>'hard']);
    check($status===422&&$json['error']['code']==='POP_E_EXAM',
        'An e-exam request is routed away before any new paper can be generated');
    [$status,$json]=request('/pop-bank/prepare',['course_code'=>'CIT411','difficulty'=>'easy']);
    $directPaper=$json['data']??[];
    check($status===200&&$directPaper['difficulty']==='easy'&&count($directPaper['questions'])===6,
        'A missing paper is generated at the requested difficulty in the authenticated server process');
    [$status,$json]=request('/pop-bank/prepare',['course_code'=>'CIT411','difficulty'=>'easy']);
    check($status===200&&$json['data']==$directPaper,'The next request opens the prepared paper from storage');
    $freshKey=str_repeat('c',32);
    $freshBody=['course_code'=>'CIT411','difficulty'=>'moderate','request_key'=>$freshKey];
    [$status]=request('/pop-bank/generate',$freshBody,null);
    check($status===401,'Fresh POP generation requires a signed-in student');
    [$status]=request('/pop-bank/generate',['course_code'=>'CIT411','difficulty'=>'moderate'],'b');
    check($status===422,'Fresh POP requires a request key even when a saved paper exists');
    [$status,$json]=request('/pop-bank/generate',array_replace($freshBody,['course_code'=>'NOU807']),'b');
    check($status===422&&$json['error']['code']==='POP_E_EXAM','Fresh generation preserves e-exam routing');
    [$status,$json]=request('/pop-bank/generate',$freshBody,'b');
    $firstFresh=$json['data']??[];
    check($status===200&&str_starts_with($firstFresh['id'],'fresh-')&&$firstFresh['difficulty']==='moderate'
        &&count($firstFresh['questions'])===6&&$firstFresh['questions'][0]['prompt']==='Fresh scenario 0 question 0',
        'A fresh request generates six questions even when the same course and difficulty already have a complete cache');
    [$status,$json]=request('/pop-bank/generate',$freshBody,'b');
    check($status===200&&$json['data']==$firstFresh,'A retry with the same generation key returns the exact saved paper');
    $recovery=['course'=>'CIT411','difficulty'=>'moderate','request_key'=>$freshKey];
    [$status,$json]=request('/pop-bank/generate',null,'b',$recovery);
    check($status===200&&$json['data']==$firstFresh,'Read-only recovery opens the specific paper for the original generation request');
    [$status]=request('/pop-bank/generate',null,'a',$recovery);
    check($status===404,'A generation receipt is scoped to the signed-in account');
    [$status,$json]=request('/pop-bank/generate',array_replace($freshBody,['request_key'=>str_repeat('d',32)]),'b');
    check($status===200&&$json['data']['id']!==$firstFresh['id']
        &&$json['data']['questions'][0]['prompt']==='Fresh scenario 6 question 0',
        'A new generation request creates a distinct paper despite a recent mobile paper');
    [$status,$json]=request('/pop-bank/'.$firstFresh['id'],null,'b');
    check($status===200&&$json['data']==$firstFresh,'An earlier generated paper remains available after creating another');
    $generationCount=(int)$content->query('SELECT requests FROM nu_mobile_pop_preparation_limits WHERE account_id=14')->fetchColumn();
    check($generationCount===2,'Replaying and recovering a generation request does not spend another preparation allowance');
    [$status,$json]=request('/pop-bank/cache-jil100-moderate');
    check($status===200&&array_column($json['data']['questions'],'marks')===[25,15,15,15,15,15]
        &&is_string($json['data']['revision']),'Website POP paper uses the cached questions and original written marks');
    $paper=$json['data'];
    check($paper['duration_minutes']===90&&!isset($paper['questions'][0]['marking_scheme']),
        'Graded POP keeps website timing and server-owned marking schemes');
    [$status]=request('/pop-bank/cache-jil100-moderate/grade',['answers'=>[]],null);
    check($status===401,'POP grading requires central sign-in');
    $submissions=0;
    $bank=new NuWebsitePopBank(new mysqli('127.0.0.1','root','test-only-password',$contentName));
    $grade=new NuPopGrading($bank,static function(array $questions)use(&$submissions):array{
        $submissions++;
        if (count($questions)!==6||$questions[0]['marking_scheme']['_question_role']!=='compulsory')
            throw new RuntimeException('Expected server-owned POP marking scheme.');
        $scores=[25,14,14,13,0,0];
        $rows=[];
        foreach($scores as $i=>$score)$rows[]=['score'=>$score,'counted'=>$i<4,'feedback'=>'Fixture feedback'];
        return ['gradedAnswers'=>$rows,'totalScore'=>66,'totalMarksPossible'=>70];
    });
    $body=['request_key'=>str_repeat('9',32),'revision'=>$paper['revision'],
        'answers'=>['Written answer','Second answer','Third answer','Fourth answer','','']];
    $result=$grade->submit(12,'verified@example.test',$paper['id'],$body);
    check($result['score']===66&&$result['percentage']===94&&$result['history_saved']===true,
        'Website POP scores use the grading service and shared history');
    // MySQL JSON objects may be read back in a different key order.
    check($grade->submit(12,'verified@example.test',$paper['id'],$body)==$result&&$submissions===1,
        'The same POP submission returns its existing result and does not grade again');
    $saved=$content->query('SELECT user_email,exam_details FROM user_exam_history')->fetch();
    check($saved['user_email']==='verified@example.test'&&
        json_decode($saved['exam_details'],true)['userAnswers'][0]['answer']==='Written answer',
        'Mobile POP submissions use the existing website history payload');

    [$status]=request('/pop-bank/cache-jil100-easy');
    check($status===404,'An incomplete or invalid cached pool cannot be opened');
    [$status,$json]=request('/pop-bank/prepare',['course_code'=>'JIL100','difficulty'=>'moderate']);
    check($status===200&&$json['data']['revision']===$paper['revision'],'POP preparation reuses the complete website paper');
    $generated=0;
    $generate=static function(string $course,string $difficulty) use($cached,&$generated):void {
        $generated++;
        for ($i=0;$i<6;$i++) {
            $cached->execute([$course,$difficulty,"New prompt $i","New model answer $i",json_encode([
                '_format_version'=>'noun_pop_v2','_question_role'=>$i===0?'compulsory':'optional',
            ],JSON_THROW_ON_ERROR)]);
        }
    };
    $fresh=$bank->prepare(12,'JIL100','easy',$generate);
    check(count($fresh['questions'])===6&&$fresh['difficulty']==='easy'
        &&$bank->prepare(12,'JIL100','easy',$generate)===$fresh&&$generated===1,
        'POP prepares a missing paper once and reopens the website cache');
    $snapshotCalls=0;
    $fromGenerator=static function(string $code,string $difficulty)use(&$snapshotCalls):array {
        $snapshotCalls++;
        return ['courseCode'=>$code,'courseTitle'=>'Written theory','difficulty'=>$difficulty,'durationMinutes'=>90,
            'questions'=>array_map(static fn(int $i)=>['text'=>'Fresh website question '.$i,'answer'=>'Fresh model answer '.$i,
                'compulsory'=>$i===0,'marks'=>$i===0?25:15,'marking_scheme'=>['_question_role'=>$i===0?'compulsory':'optional']],range(0,5))];
    };
    $snapshot=$bank->prepare(12,'CIT411','hard',$fromGenerator);
    check(str_starts_with($snapshot['id'],'site-')&&$bank->paper($snapshot['id'])==$snapshot
        &&!isset($snapshot['questions'][0]['marking_scheme'])
        &&$bank->paper($snapshot['id'],true)['questions'][0]['marking_scheme']['_question_role']==='compulsory',
        'The app opens and grades the exact website paper even when the legacy cache was not filled');
    check(in_array($snapshot['id'],array_column($bank->catalogue('CIT411','hard')['items'],'id'),true)&&$snapshotCalls===1,
        'Generated website papers appear in mobile searches without another generation request');
    copy($base.'/public_html/api/generate-exam.php',$root.'/api/generator-test-library.php');
    define('NU_POP_GENERATOR_LIBRARY',true);
    require $root.'/api/generator-test-library.php';
    $fixtureQuestions=[];
    for ($i=0;$i<6;$i++) {
        $fixtureQuestions[]=['text'=>'Material question '.$i,'answer'=>'A material-based model answer.',
            'marking_points'=>[['criterion'=>'Explain the concept','marks'=>10],['criterion'=>'Apply the concept','marks'=>15]],
            'grading_guidance'=>['full_marks'=>'Complete','partial_marks'=>'Partially complete','low_marks'=>'Missing']];
    }
    $providerRequests=[];
    $materialPaper=nu_generate_pop_paper($bank->connection(),'BIO411','hard',true,
        static function(array $payload) use($fixtureQuestions,&$providerRequests): array {
            if (!str_contains($payload['input'],'DIFFICULTY: hard')||!str_contains($payload['input'],'Written source')) {
                throw new RuntimeException('The generator must use the requested difficulty and actual course material.');
            }
            $providerRequests[]=$payload;
            if (count($providerRequests)===1) {
                return ['http_code'=>404,'curl_errno'=>0,'request_id'=>'fixture-model-rejection',
                    'data'=>['error'=>['code'=>'model_not_found']]];
            }
            return ['http_code'=>200,'curl_errno'=>0,'request_id'=>'fixture-paper',
                'data'=>['output_text'=>json_encode(['questions'=>$fixtureQuestions],JSON_THROW_ON_ERROR)]];
        });
    check(array_column($materialPaper['questions'],'marks')===[25,15,15,15,15,15]
        &&$materialPaper['difficulty']==='hard'&&$materialPaper['cacheStatus']['savedThisRequest']===6,
        'The website engine generates the correct written exam from course text and saves each question');
    check(count($providerRequests)===2&&$providerRequests[0]['model']==='gpt-5.6-terra'
        &&$providerRequests[1]===array_replace($providerRequests[0],['model'=>'gpt-6-luna']),
        'The POP generator recovers from model_not_found with one available fallback and the same paper requirements');
    $prepared=nu_generate_pop_paper($bank->connection(),'BIO411','hard',true,
        static fn()=>throw new RuntimeException('A normal warmed paper should use its cache.'));
    check($prepared['source']==='cache','Normal website preparation still reuses a warmed cache');
    $newQuestions=array_map(static fn(array $question):array=>array_replace($question,
        ['text'=>'New application of '.$question['text']]),$fixtureQuestions);
    $freshFromMaterial=nu_generate_pop_paper($bank->connection(),'BIO411','hard',true,
        static function(array $payload) use($newQuestions):array {
            if (!str_contains($payload['input'],'DIFFICULTY: hard')||!str_contains($payload['input'],'Material question 0')
                ||!str_contains($payload['input'],'Older archived scenario')) {
                throw new RuntimeException('Fresh generation must preserve difficulty and avoid earlier prompts.');
            }
            return ['http_code'=>200,'curl_errno'=>0,'request_id'=>'fixture-fresh-paper',
                'data'=>['output_text'=>json_encode(['questions'=>$newQuestions],JSON_THROW_ON_ERROR)]];
        },fresh:true,earlierPrompts:['Older archived scenario']);
    check($freshFromMaterial['source']==='openai'&&$freshFromMaterial['cacheStatus']['savedThisRequest']===0
        &&array_column($freshFromMaterial['questions'],'text')===array_column($newQuestions,'text'),
        'Fresh POP produces six new prompts without changing the shared cache used by open papers');
    try {
        nu_generate_pop_paper($bank->connection(),'BIO411','hard',true,
            static fn():array=>['http_code'=>200,'curl_errno'=>0,'request_id'=>'fixture-repeated-paper',
                'data'=>['output_text'=>json_encode(['questions'=>$fixtureQuestions],JSON_THROW_ON_ERROR)]],fresh:true);
        throw new RuntimeException('Repeating known prompts must not count as a fresh paper.');
    } catch (NuFailure $error) {
        check($error->reason==='POP_GENERATOR_REPEAT','A repeated prompt is rejected before a fresh paper is saved');
    }
    $reasoningRequests=[];
    call_openai_responses($providerRequests[0],1,80,static function(array $request) use(&$reasoningRequests): array {
        $reasoningRequests[]=$request;
        return count($reasoningRequests)===1
            ? ['http_code'=>400,'curl_errno'=>0,'request_id'=>'fixture-reasoning-rejection',
                'data'=>['error'=>['code'=>'unsupported_parameter','param'=>'reasoning.effort']]]
            : ['http_code'=>200,'curl_errno'=>0,'request_id'=>'fixture-compatible','data'=>[]];
    },POP_GENERATION_FALLBACK_MODELS);
    $correctedRequest=$reasoningRequests[0];
    unset($correctedRequest['reasoning']);
    check(count($reasoningRequests)===2&&isset($reasoningRequests[0]['reasoning'])&&$reasoningRequests[1]===$correctedRequest,
        'POP retries a rejected optional reasoning setting once with the same model, context and schema');
    foreach ([[401,'invalid_api_key','POP_GENERATOR_AUTH'],[404,'model_not_found','POP_GENERATOR_MODEL'],
        [404,'resource_not_found','POP_GENERATOR_MODEL'],[403,'insufficient_permissions','POP_GENERATOR_PERMISSION'],
        [400,'invalid_json_schema','POP_GENERATOR_REQUEST'],[429,'insufficient_quota','POP_GENERATOR_QUOTA']] as [$http,$code,$expected]) {
        $attemptedModels=[];
        try {
            call_openai_responses(['model'=>'gpt-6-luna','reasoning'=>['effort'=>'low']],1,80,
                static function(array $request) use($http,$code,&$attemptedModels): array {
                    $attemptedModels[]=$request['model'];
                    return ['http_code'=>$http,'curl_errno'=>0,'request_id'=>'fixture-rejection','data'=>['error'=>['code'=>$code]]];
                },POP_GENERATION_FALLBACK_MODELS);
            throw new RuntimeException('A rejected provider request must not be treated as successful.');
        } catch (NuFailure $error) {
            $expectedModels=$code==='model_not_found'?['gpt-6-luna','gpt-5.6-luna']:['gpt-6-luna'];
            check($error->reason===$expected&&$attemptedModels===$expectedModels,
                'POP reports '.$expected.' with the expected model attempts for '.$code);
        }
    }
    try {
        decode_structured_output(['status'=>'incomplete','output_text'=>'{"questions":[]}']);
        throw new RuntimeException('An incomplete provider response must not be published.');
    } catch (NuFailure $error) {
        check($error->reason==='POP_GENERATOR_PAPER','An incomplete model response reports a generation failure before saving');
    }
    $content->exec('RENAME TABLE nu_mobile_pop_papers TO nu_mobile_pop_papers_fixture');
    [$status,$json]=request('/pop-bank/prepare',['course_code'=>'CIT411','difficulty'=>'hard']);
    check($status===503&&$json['error']['code']==='POP_PREPARATION_SETUP','Missing paper storage is detected before a paid generation request');
    $content->exec('RENAME TABLE nu_mobile_pop_papers_fixture TO nu_mobile_pop_papers');
    $content->exec('DROP TABLE nu_mobile_pop_preparation_limits');
    [$status,$json]=request('/pop-bank/status');
    check($status===503&&$json['error']['code']==='POP_PREPARATION_SETUP','POP readiness identifies missing grading setup');
    [$status,$json]=request('/pop-bank/prepare',['course_code'=>'JIL100','difficulty'=>'hard']);
    check($status===503&&$json['error']['code']==='POP_PREPARATION_SETUP','Missing POP preparation SQL reports the deployment issue before calling the website generator');
    $content->exec(file_get_contents($base.'/sql/pop-mobile-grading.sql'));
    [$status,$json]=request('/mock/status');
    check($status===200&&$json['data']===['question_bank'=>true,'attempt_storage'=>true],'Mock status probes question and attempt storage');
    [$status,$json]=request('/mock/courses',null,'a',['q'=>'GST101']);
    check($status===200&&$json['data']['items'][0]['available']===true,'Mock course bank is reachable from protected per-host configuration');
    [$status,$json]=request('/mock/start',['course_id'=>1,'mode'=>'timed']);
    check($status===200&&count($json['data']['questions'])===70,'Mock starts a full fixture exam through central authentication');

    [$status]=request('/exam-summaries/quote',['file_ids'=>[3]],null);
    check($status===401,'The Exam Summary quote requires central identity');
    [$status]=request('/exam-summaries/quote',['file_ids'=>[4]]);
    check($status===422&&$debits()===0,'A missing PDF prevents checkout before any debit');
    [$status,$json]=request('/exam-summaries/quote',['file_ids'=>[5]]);
    check($status===200&&!isset($json['data']['items'][0]['file_path'])&&$debits()===0,
        'An explicitly mapped legacy external URL quotes an approved local PDF without exposing the path');
    [$status,$json]=request('/exam-summaries/quote',['file_ids'=>[3]]);
    $quote=$json['data']['quote_id'];
    check($status===200&&$json['data']['total_kobo']===101500&&$debits()===0,'Quote includes the existing fee without deducting any money');
    [$status]=request('/exam-summaries/purchase',['quote_id'=>$quote],'b');
    check($status===409&&$debits()===0,'A quote belongs to the account and wallet that requested it');
    $content->exec('UPDATE files SET price=1010 WHERE id=3');
    [$status,$json]=request('/exam-summaries/purchase',['quote_id'=>$quote]);
    check($status===409&&$json['error']['code']==='PRICE_CHANGED'&&$debits()===0,'Changed catalogue prices cannot charge an old quote');
    $content->exec('UPDATE files SET price=1000 WHERE id=3');
    [$status,$json]=request('/exam-summaries/purchase',['quote_id'=>$quote]);
    $order=$json['data']['id'];$item=$json['data']['items'][0]['id'];
    check($status===200&&$balance()===198500&&$debits()===1,'Exam purchase commits the central debit and PDF access together');
    [$status,$json]=request('/exam-summaries/purchase',['quote_id'=>$quote]);
    check($status===200&&$json['data']['id']===$order&&$debits()===1,'Retry returns the same receipt without a second debit');
    [$status]=request('/exam-summaries/quote',['file_ids'=>[3]]);
    check($status===409&&$debits()===1,'Already purchased files cannot be bought again');
    [$status]=request('/orders/'.$order,null,'b');
    check($status===404,'Another account cannot read the order');
    [$status]=request('/downloads/'.$item.'/pdf',null,'b');
    check($status===404,'Another account cannot read a purchased PDF');
    [$status,$pdf]=request('/downloads/'.$item.'/pdf');
    check($status===200&&str_starts_with($pdf,'%PDF-'),'The buyer can open the PDF in the app');

    [$status,$json]=request('/course-summary',null,'a',['action'=>'check_access','course'=>'GST101']);
    check($status===200&&$json['data']===['has_access'=>false,'price'=>500],'Course Summary reports the server price and current access');
    [$status,$json]=request('/course-summary',['course_code'=>'CIT411','expected_price'=>500],'a',['action'=>'summarize_init']);
    check($status===503&&$json['error']['code']==='SUMMARY_GENERATION'&&$debits()===1,'No Course Summary debit when the first unit fails to generate');
    [$status,$json]=request('/course-summary',['course_code'=>'GST101','expected_price'=>500],'a',['action'=>'summarize_init']);
    check($status===200&&count($json['data']['sections'])===2&&$balance()===148500&&$debits()===2,'Course Summary opens after the first unit is cached and charges once');
    [$status,$json]=request('/course-summary',['course_code'=>'GST101','expected_price'=>500],'a',['action'=>'summarize_init']);
    check($status===200&&$json['data']['deducted']===false&&$debits()===2,'An unlocked course can reopen without another charge');
    [$status]=request('/course-summary',['course_code'=>'GST101','section_index'=>1],'a',['action'=>'summarize_section']);
    check($status===409,'Course Summary enforces unit order');
    [$status,$json]=request('/course-summary',['course_code'=>'GST101','section_index'=>0],'a',['action'=>'summarize_section']);
    check($status===200&&$json['data']['last_revealed_section']===0,'The authorized student can read the first unit');
    [$status]=request('/course-summary',['course_code'=>'GST101','section_index'=>0],'b',['action'=>'summarize_section']);
    check($status===403,'Course Summary content cannot be read by another account');

    $driveSource='https://drive.google.com/file/d/FixtureFile_123456/view?resourcekey=resource-123';
    $content->prepare('INSERT INTO files VALUES (6,?,?,?)')->execute(['Drive exam PDF',10,$driveSource]);
    $pdfBytes="%PDF-1.4\nDrive fixture\n%%EOF";
    $pulls=[];
    $catalogueConfig=['content_db'=>$config($contentName),'root'=>$root,'site_url'=>'https://nounupdate.com',
        'download_roots'=>[$root.'/file_storage']];
    $drive=new NuExamPdfs($catalogueConfig,static function(string $url,bool $probe)use(&$pulls,$pdfBytes):array{
        $pulls[]=[$url,$probe];
        $f=tmpfile();fwrite($f,$pdfBytes);rewind($f);
        return ['stream'=>$f,'size'=>strlen($pdfBytes)];
    });
    check(NuExamPdfs::driveUrl('https://drive.google.com.example.test/file/d/FixtureFile_123456/view')===null
        &&NuExamPdfs::driveUrl('https://drive.google.com/file/d/FixtureFile_123456/view')
            ==='https://drive.usercontent.google.com/download?id=FixtureFile_123456&export=download',
        'Only accepted Drive forms normalize into the approved HTTPS downloader');
    $driveBuyer=new NuCentralExamSummaries(new NuStudyWallet($wallet,12,70),$catalogueConfig,$drive);
    $driveQuote=$driveBuyer->quote([6],70);
    check($debits()===2&&!isset($driveQuote['items'][0]['file_path']),'Drive checkout verifies the PDF before debit and hides its link');
    $driveOrder=$driveBuyer->purchase($driveQuote['quote_id'],70,'study-drive-test-12345');
    $driveFile=$driveBuyer->document($driveOrder['items'][0]['id']);
    check($debits()===3&&$balance()===147485&&stream_get_contents($driveFile['stream'])===$pdfBytes
        &&count($pulls)===3&&str_contains($pulls[0][0],'resourcekey=resource-123')
        &&$pulls[0][1]&&$pulls[1][1]&&!$pulls[2][1],'Drive PDF bytes are fulfilled through the protected purchase');
    fclose($driveFile['stream']);

    $auth->exec('UPDATE nu_mobile_configuration SET new_subscriptions_enabled=1 WHERE id=1');
    [$status,$json]=request('/premium/config',null,null);
    check($status===200&&$json['data']['wallet_checkout_ready']===true,'Premium plans verify wallet schema across separate databases');
    $premium=['plan_id'=>'monthly','expected_price_minor'=>100000,'expected_currency'=>'NGN'];
    [$status,$json]=request('/premium/purchase',$premium);
    check($status===200&&$debits()===4&&$balance()===47485&&$json['data']['entitlement']['active']===true,
        'Premium debits the existing Central Wallet and activates a subscription in the same transaction');
    [$status,$json]=request('/premium/purchase',$premium);
    check($status===200&&$json['data']['duplicate']===true&&$debits()===4,
        'Retrying a Premium purchase preserves its original receipt across databases');
    [$status,$json]=request('/premium/status');
    check($status===200&&$json['data']['active']===true,'Premium entitlement reads the subscription saved in the wallet database');
    [$status,$json]=request('/premium/analytics/pop');
    check($status===200&&$json['data']['recent'][0]['score']===66,
        'Premium POP analytics reads the same history as the website grader');

    $master=str_repeat('a',48);
    mkdir($temp.'/private/masters',0700,true);
    $generator=proc_open([$python,'-c','import fitz, sys; d=fitz.open(); d.new_page(); d.save(sys.argv[1])',
        $temp.'/private/masters/'.$master.'.pdf'],[0=>['file','/dev/null','r'],1=>['file','/dev/null','w'],2=>['file',$temp.'/server.log','a']],$unused);
    check(is_resource($generator)&&proc_close($generator)===0,'Private catalogue has a real PDF master');
    file_put_contents($root.'/includes/summary-private-storage.php','<?php function nu_summary_private_root(): string { return '
        .var_export($temp.'/private',true).'; }');
    $content->exec("ALTER TABLE files ADD storage_type VARCHAR(20) NULL, ADD security_level INT NULL");
    $content->prepare("INSERT INTO files VALUES (7,'Private Exam Summary',100,?,'private_local',2)")->execute(['masters/'.$master.'.pdf']);
    [$status,$json]=request('/exam-summaries/quote',['file_ids'=>[7]]);
    check($status===200&&!str_contains(json_encode($json),$master)&&$debits()===4,
        'Protected summary quote skips a broken Python override and verifies the master before debit');
    $privateQuote=$json['data']['quote_id'];
    [$status,$json]=request('/exam-summaries/purchase',['quote_id'=>$privateQuote]);
    $reader=$json['data']['items'][0]['reader_path']??'';
    check($status===200&&str_starts_with($reader,'/downloads/')&&$debits()===5&&$balance()===37335,
        'Wallet checkout grants an in-app private reader in the same transaction');
    [$status,$json]=request($reader.'/read');
    $revision=$json['data']['revision'];
    check($status===200&&$json['data']['pages']===1,'The purchased private summary opens in the in-app reader');
    [$status,$bytes]=request($reader.'/page/1',null,'a',['revision'=>$revision]);
    check($status===200&&str_starts_with($bytes,"\xff\xd8\xff"),'The buyer receives a rendered page from the private master');
    [$status,$packet]=request($reader.'/page/1',null,'a',['revision'=>$revision,'format'=>'json']);
    check($status===200&&base64_decode($packet['data']['jpeg'],true)===$bytes,'Protected exam summaries also open over JSON');
    [$status,$secureCopy,$headers]=request($reader.'/export',['matric_number'=>'NOU233316694'],'a',['fixture_buffered_pdf'=>'1']);
    check($status===200&&str_starts_with($secureCopy,'%PDF-')&&str_contains($secureCopy,'/Encrypt')
        &&$debits()===5,'An existing summary purchase can save a password-protected PDF without a second debit');
    check(in_array('X-Noun-Pdf-Sha256: '.hash('sha256',$secureCopy),$headers,true)
        &&in_array('Content-Length: '.strlen($secureCopy),$headers,true)
        &&str_ends_with(rtrim($secureCopy),'%%EOF'),
        'The encrypted export discards buffered website output and sends the exact PDF length and checksum');
    [$status]=request($reader.'/export',['matric_number'=>'NOU233316694'],'b');
    check($status===404,'The encrypted export also checks the buyer’s entitlement');
    [$status]=request($reader.'/read',null,'b');
    check($status===404,'Another account cannot open the purchased private summary');
    [$status]=request($reader.'/pdf');
    check($status===409,'The original private PDF stays behind the reader');

    $anotherMaster=str_repeat('d',48);
    copy($temp.'/private/masters/'.$master.'.pdf',$temp.'/private/masters/'.$anotherMaster.'.pdf');
    $lockedMaster=str_repeat('e',48);
    $generator=proc_open([$python,'-c','import fitz, sys; d=fitz.open(); d.new_page(); d.save(sys.argv[1], encryption=fitz.PDF_ENCRYPT_AES_256, owner_pw="test-owner", user_pw="test-reader")',
        $temp.'/private/masters/'.$lockedMaster.'.pdf'],[0=>['file','/dev/null','r'],1=>['file','/dev/null','w'],2=>['file',$temp.'/server.log','a']],$unused);
    check(is_resource($generator)&&proc_close($generator)===0,'Password-protected test master exists');
    $products=$content->prepare("INSERT INTO files VALUES (?, ?,100,?,'private_local',2)");
    $products->execute([8,'Unlinked private summary','https://drive.google.com/file/d/OldCatalogueFixture/view']);
    $products->execute([9,'Missing private master',str_repeat('b',48)]);
    $products->execute([10,'Website wallet summary','summary-master:'.$anotherMaster]);
    $products->execute([11,'Licensed website summary',$anotherMaster]);
    $products->execute([12,'Locked summary master',$lockedMaster]);
    $products->execute([13,'Legacy absolute private master',$temp.'/private/masters/'.$anotherMaster.'.pdf']);
    [$status,$json]=request('/exam-summaries/quote',['file_ids'=>[8]]);
    check($status===422&&$json['error']['code']==='SUMMARY_MASTER_REFERENCE'&&str_contains($json['error']['message'],'#8')
        &&$debits()===5,'Checkout names an unlinked Level 2 catalogue item before creating any debit');
    [$status,$json]=request('/exam-summaries/quote',['file_ids'=>[9]]);
    check($status===422&&$json['error']['code']==='SUMMARY_MASTER_MISSING'&&str_contains($json['error']['message'],'#9')
        &&$debits()===5,'Checkout identifies a missing private master separately from an invalid reference');
    [$status,$json]=request('/exam-summaries/quote',['file_ids'=>[12]]);
    check($status===422&&$json['error']['code']==='READER_MASTER_PASSWORD'&&str_contains($json['error']['message'],'#12')
        &&$debits()===5,'A locked private PDF fails at Review without touching the wallet');
    [$status,$json]=request('/exam-summaries/quote',['file_ids'=>[13]]);
    check($status===200&&!str_contains(json_encode($json),$temp)&&$debits()===5,
        'A legacy catalogue path inside the private master directory is readable and stays private');

    $auth->exec('CREATE TABLE orders (id INT PRIMARY KEY, customer_email VARCHAR(191), amount_paid DECIMAL(10,2), purchased_files JSON)');
    $auth->exec('CREATE TABLE nu_summary_licenses (license_id VARCHAR(128) PRIMARY KEY, account_id INT, file_id INT, master_key CHAR(48), status VARCHAR(16))');
    $licence=str_repeat('c',32);
    $licenceLink='https://nounupdate.com/download-summary.php?license='.$licence;
    $auth->prepare("INSERT INTO nu_summary_licenses VALUES (?,12,11,?,'active')")->execute([$licence,$anotherMaster]);
    $insertReceipt=$auth->prepare("INSERT INTO orders VALUES (?, 'verified@example.test',100,?)");
    $insertReceipt->execute([21,json_encode([['file_name'=>'Licensed website summary','file_path'=>$licenceLink]],JSON_THROW_ON_ERROR)]);
    $websiteOrder=$wallet->prepare("INSERT INTO nu_cwallet_orders
        (order_reference,wallet_user_id,wallet_account_id,service_code,product_code,amount_minor,status,idempotency_key,metadata_json)
        VALUES (?,70,1,'exam_summary','exam_summary_cart',10000,?,?,?)");
    $walletItems=json_encode(['items'=>[['file_id'=>10,'file_name'=>'Website wallet summary','file_path'=>'https://example.test/old-storage.pdf']]],JSON_THROW_ON_ERROR);
    $websiteOrder->execute(['WEB-EXAM-FIXTURE','fulfilled','website-paid-example',$walletItems]);
    $websiteOrderId=(int)$wallet->lastInsertId();
    $websiteOrder->execute(['WEB-REFUNDED-FIXTURE','refunded','website-refunded-example',
        json_encode(['items'=>[['file_id'=>9,'file_name'=>'Refunded summary','file_path'=>$anotherMaster]]],JSON_THROW_ON_ERROR)]);
    $refundedOrderId=(int)$wallet->lastInsertId();

    [$status,$json]=request('/exam-summaries/website');
    $entries=array_column($json['data']['items'],'reader_path','name');
    $walletReader='/exam-summaries/website/'.$websiteOrderId.'/101';
    $licenceReader='/exam-summaries/website/21/1';
    check($status===200&&$entries===['Licensed website summary'=>$licenceReader,'Website wallet summary'=>$walletReader]
        &&!str_contains(json_encode($json),$licence)&&!str_contains(json_encode($json),$anotherMaster),
        'Website Purchases includes fulfilled wallet receipts and licensed items without exposing the licence or master');
    [$status,$json]=request('/exam-summaries/ownership',query:['ids'=>'7,9,10,11']);
    check($status===200&&array_column($json['data']['items'],'reader_path','file_id')===[7=>$reader,11=>$licenceReader,10=>$walletReader],
        'Purchase checks match app, website wallet and licensed summaries by file ID and exclude refunds');
    [$status,$json]=request('/exam-summaries/ownership',token:'b',query:['ids'=>'7,10,11']);
    check($status===200&&$json['data']['items']===[],'Purchase checks are isolated to the signed-in account');
    [$status,$json]=request('/orders');
    check($status===200&&in_array('Private Exam Summary',array_column($json['data']['files'],'name'),true),
        'The app bookshelf lists the purchased file names');
    foreach ([$walletReader,$licenceReader] as $websiteReader) {
        [$status,$json]=request($websiteReader.'/read');
        check($status===200&&$json['data']['pages']===1,'A paid website item opens in the private reader');
        [$status]=request($websiteReader.'/read',null,'b');
        check($status===404,'A different account cannot read the website purchase');
    }
    [$status]=request('/exam-summaries/website/'.$refundedOrderId.'/101/read');
    check($status===404,'A refunded wallet order does not grant Exam Summary access');
    foreach ([10,11] as $alreadyBought) {
        [$status,$json]=request('/exam-summaries/quote',['file_ids'=>[$alreadyBought]]);
        check($status===409&&$json['error']['code']==='ALREADY_OWNED'&&$debits()===5,
            'Wallet orders and private licences are recognised before a repeat purchase can be quoted');
    }
    [$status]=request($walletReader.'/pdf');
    check($status===409,'The wallet receipt cannot return the original protected PDF');

    $content->prepare('UPDATE files SET file_path=? WHERE id=7')->execute([$anotherMaster]);
    unlink($temp.'/private/masters/'.$master.'.pdf');
    [$status,$json]=request($reader.'/read');
    check($status===200&&$json['data']['pages']===1&&$json['data']['revision']!==$revision&&$debits()===5,
        'Replacing the missing master under the same catalogue ID restores an earlier paid mobile purchase');

} catch(Throwable $e){
    echo file_get_contents($temp.'/server.log');
    throw $e;
} finally{
    proc_terminate($process);proc_close($process);
    $entries=new RecursiveIteratorIterator(new RecursiveDirectoryIterator($temp,FilesystemIterator::SKIP_DOTS),RecursiveIteratorIterator::CHILD_FIRST);
    foreach($entries as $entry){$entry->isDir()?rmdir($entry->getPathname()):unlink($entry->getPathname());}
    rmdir($temp);
}
