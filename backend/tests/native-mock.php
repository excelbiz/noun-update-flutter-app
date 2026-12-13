<?php
declare(strict_types=1);

require_once __DIR__.'/../public_html/nu-mobile/mock/service.php';
$pdo=new PDO('mysql:host=127.0.0.1;port=3306;charset=utf8mb4','root','test-only-password',
    [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,PDO::ATTR_EMULATE_PREPARES=>false]);
$pdo->exec('CREATE DATABASE IF NOT EXISTS nu_mobile_mock_test CHARACTER SET utf8mb4');
$pdo->exec('USE nu_mobile_mock_test');
foreach(['nu_mobile_mock_runs','courses','questions','mock_users','settings','user_semester_courses'] as $table)$pdo->exec("DROP TABLE IF EXISTS $table");
$pdo->exec(file_get_contents(__DIR__.'/../sql/mock-native.sql'));
$pdo->exec("CREATE TABLE courses(id INT PRIMARY KEY,name VARCHAR(64),title VARCHAR(100),units INT)");
$pdo->exec("CREATE TABLE questions(id INT AUTO_INCREMENT PRIMARY KEY,course_id INT,question_type VARCHAR(20),
    question_text TEXT,options TEXT,answer VARCHAR(20),explanation TEXT)");
$pdo->exec("CREATE TABLE settings(setting_key VARCHAR(60),setting_value VARCHAR(60))");
$pdo->exec("CREATE TABLE mock_users(id INT PRIMARY KEY,email VARCHAR(128),is_premium INT,activated_semester VARCHAR(60))");
$pdo->exec("CREATE TABLE user_semester_courses(user_id INT,course_id INT,semester_id VARCHAR(60))");
$pdo->exec("INSERT INTO courses VALUES(1,'GST101','Free GST example',2),(2,'CIT842',NULL,3),(3,'GST201','Incomplete bank',2)");
$pdo->exec("INSERT INTO settings VALUES('current_semester','2026_2')");
$pdo->exec("INSERT INTO mock_users VALUES(12,' Verified@example.test ',1,'2026_2'),(13,'ambiguous@example.test',1,'2026_2'),(14,'ambiguous@example.test',1,'2026_2')");
$pdo->exec("INSERT INTO user_semester_courses VALUES(12,2,'2026_2'),(13,2,'2026_2')");
$q=$pdo->prepare('INSERT INTO questions(course_id,question_type,question_text,options,answer,explanation) VALUES(?,?,?,?,?,?)');
foreach([[1,70],[2,100],[3,5]] as [$course,$count])for($i=1;$i<=$count;$i++){
    $fill=$i%2===0;
    $q->execute([$course,$fill?'fill_in_the_blank':'mcq',"Question $i", $fill?null:'["First","Second","Third","Fourth"]',
        $fill?'Green':'B','Worked explanation']);
}
$checks=0;
function ok(bool $result,string $message):void{global $checks;if(!$result)throw new RuntimeException($message);$checks++;echo "PASS: $message\n";}
function rejects(callable $call,int $status):bool{try{$call();return false;}catch(NuMockFailure $e){return $e->status===$status;}}
$me=new NuMobileMock($pdo,41,'verified@example.test');
$other=new NuMobileMock($pdo,52,null);
$ambiguous=new NuMobileMock($pdo,63,'ambiguous@example.test');
ok($me->courses('CIT842')[0]['available']===true&&$other->courses('CIT842')[0]['available']===false,'Course activation is checked against the verified site identity');
ok($me->courses('CIT842')[0]['access']==='activated'&&$other->courses('CIT842')[0]['access']==='verify_email'
    &&$ambiguous->courses('CIT842')[0]['access']==='match_mock_account','The catalogue distinguishes existing activation from email or account-match requirements');
ok($other->status()['attempt_storage']&&$other->active()===null
    &&(int)$pdo->query('SELECT COUNT(*) FROM nu_mobile_mock_runs')->fetchColumn()===0,
    'Mock readiness checks the write permissions without creating an attempt');
ok(rejects(fn()=>$other->start(2,'timed'),403)&&rejects(fn()=>$ambiguous->start(2,'timed'),403),'Unverified and ambiguous identities cannot start a paid course');
ok(rejects(fn()=>$other->start(3,'timed'),409),'Too few verified questions prevents a shortened timed attempt');
$short=$other->start(3,'practice');
ok($short['total']===5&&$short['deadline']===null&&in_array('fill-in',array_column($short['questions'],'type'),true),
    'Practice can use a shorter bank with the website fill-in labels');
$other->change($short['id'],'finish',[]);
$start=$other->start(1,'timed');$id=$start['id'];
ok($start['total']===70&&$start['deadline']-$start['server_now']===3600,'Two-unit course uses 70 questions and a 60-minute server deadline');
ok(!array_key_exists('answer',$start['questions'][0])&&!array_key_exists('explanation',$start['questions'][0]),'Active question payload gives no answer key or explanation');
ok(rejects(fn()=>$me->get($id),404),'Another account cannot read the attempt');
ok(rejects(fn()=>$me->change($id,'finish',[]),404),'Another account cannot complete the attempt');
ok($other->start(1,'practice')['id']===$id,'Starting again resumes the single active attempt');
$answer=$start['questions'][0]['type']==='mcq'?'b':' gReEn ';
$save=$other->change($id,'save',['index'=>0,'answer'=>$answer,'next'=>1]);
ok($save['status']==='active'&&$other->active()['current']===1
    &&$other->active()['answers']->{'0'}===trim($answer),'Answer, visited questions and position survive a fresh request');
$result=$other->change($id,'finish',[]);
ok($result['score']===1&&$result['skipped']===69&&$result['review'][0]['status']==='correct',
    'Existing grading handles option keys and case-normalised fill-in responses');
ok($other->change($id,'finish',[])['score']===1&&count($other->history())===2,'Repeated finish requests do not create duplicate results');
$long=$me->start(2,'timed');
ok($long['total']===100&&$long['deadline']-$long['server_now']===5400,'Three-unit course uses 100 questions and 90 minutes');
ok($long['course_title']==='CIT842','A course with no website title still starts and stores its code as the title');
$pdo->prepare('UPDATE nu_mobile_mock_runs SET deadline=? WHERE id=?')->execute([time()-1,$long['id']]);
$expired=$me->change($long['id'],'finish',['index'=>0,'answer'=>$answer]);
ok($expired['status']==='finished'&&$expired['score']===0,'The server deadline prevents late answers');
$practice=$me->start(2,'practice');
ok($practice['deadline']===null&&$practice['mode']==='practice','Practice mode has no clock deadline');
$separate=new PDO('mysql:host=127.0.0.1;port=3306;dbname=information_schema','root','test-only-password',
    [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
$duplicate=['host'=>'127.0.0.1','name'=>'information_schema','user'=>'root','pass'=>'test-only-password'];
ok(NuMobileMock::attemptDatabase($separate,$pdo,['mock_db'=>$duplicate,'mock_attempt_db'=>$duplicate])===$pdo,
    'A duplicated question-bank override still discovers the existing Central Account attempt table');
$split=new NuMobileMock($pdo,72,null,$separate);
ok($split->courses('GST101')[0]['available']===true,'Question bank works with a separate attempt connection');
try {
    $split->active();
    throw new RuntimeException('Expected a storage error.');
} catch(NuMockFailure $e) {
    ok($e->reason==='MOCK_STORAGE_SETUP','Missing separate attempt table has a distinct error code');
}
echo "$checks native mock checks passed.\n";
