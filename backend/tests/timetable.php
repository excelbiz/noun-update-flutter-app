<?php
declare(strict_types=1);
require_once __DIR__.'/../public_html/nu-mobile/core.php';
require_once __DIR__.'/../public_html/nu-mobile/content.php';
$pdo=new PDO('mysql:host=127.0.0.1;port='.(getenv('TEST_DB_PORT')?:'3306').';dbname=nu_mobile_test;charset=utf8mb4','root',getenv('TEST_DB_PASSWORD')?:'test-only-password',[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC]);
if($pdo->query('SELECT DATABASE()')->fetchColumn()!=='nu_mobile_test')throw new RuntimeException('Test DB required');
function timetableOk(bool $value,string $name):void{if(!$value)throw new RuntimeException('FAILED '.$name);echo "PASS $name\n";}
$pdo->exec('DROP TABLE IF EXISTS personalized_timetable');
$pdo->exec("CREATE TABLE personalized_timetable(id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,day VARCHAR(40) NOT NULL,course_code VARCHAR(20) NOT NULL,course_title VARCHAR(255) NOT NULL,date VARCHAR(120) NOT NULL,time VARCHAR(80) NOT NULL) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
$year=(int)date('Y');$month=(int)date('n');$futureMonth=$month<=6?6:12;
$future=sprintf('%04d-%02d-28',$year,$futureMonth);
$past=sprintf('%04d-%02d-01',$year,$month<=6?1:7);
$stmt=$pdo->prepare('INSERT INTO personalized_timetable(day,course_code,course_title,date,time) VALUES(?,?,?,?,?)');
$stmt->execute(['Day 2','CIT411','Internet Programming',$future,'9:00 am']);
$stmt->execute(['Day 1','GST302','Business Creation and Growth',$past,'8:00 am']);
$stmt->execute(['Day 3','CHM192','Chemistry Practical',$future,'1:00 pm']);
$data=nu_timetable($pdo,' cit411, GST302 CHM192, CIT411 ');
timetableOk(count($data['items'])===3,'deduplicates submitted courses');
timetableOk($data['items'][0]['course_code']==='GST302','sorts by parsed exam datetime');
timetableOk($data['items'][0]['exam_type']==='Pending verification','without rules a general timetable date does not imply GST302 classification');
timetableOk(array_values(array_filter($data['items'],fn($r)=>$r['course_code']==='CHM192'))[0]['exam_type']==='Pending verification','a course title alone is not a verified practical classification');
timetableOk(array_values(array_filter($data['items'],fn($r)=>$r['course_code']==='CIT411'))[0]['exam_type']==='Pending verification','does not infer classification from the course code');
timetableOk($data['current_period']===nu_academic_period(),'returns automatic current period');
timetableOk($data['source_period']===nu_academic_period(new DateTimeImmutable($future,new DateTimeZone('Africa/Lagos'))),'infers source period from timetable dates');
$missing=nu_timetable($pdo,'CIT411,CIT999');
timetableOk($missing['missing_courses']===['CIT999'],'returns missing registered course codes');
try{nu_timetable($pdo,'BAD!');throw new RuntimeException('Expected invalid course rejection');}catch(NuFailure $e){timetableOk($e->reason==='INVALID_COURSE','rejects invalid course codes');}
try{nu_timetable($pdo,'');throw new RuntimeException('Expected empty course rejection');}catch(NuFailure $e){timetableOk($e->reason==='COURSES_REQUIRED','requires registered courses');}


// Fixed dates make batch behaviour deterministic across CI runs.
$wat=new DateTimeZone('Africa/Lagos');
$batchNow=new DateTimeImmutable('2026-11-19 08:00:00',$wat);
$stmt->execute(['Day 2','GST111-A','GST example - Batch A','2026-11-20','9:00 am']);
$stmt->execute(['Day 10','GST111-B','GST example - Batch B','2026-12-02','9:00 am']);
$stmt->execute(['Day 3','NOUN-CRD108','Exact prefixed variant','2026-11-21','9:00 am']);
$stmt->execute(['Day 4','GST111-A','Older sitting - Batch A','2026-04-20','9:00 am']);
$a=nu_timetable($pdo,'GST111,CRD108','Faculty of Computing',$batchNow);
timetableOk($a['missing_courses']===['CRD108'],'A prefixed row does not substitute for the unprefixed registration');
timetableOk($a['exam_batch']==='A'&&array_column($a['items'],'course_code')===['GST111-A'],'Computing resolves Batch A and keeps a prefixed sibling distinct');
$b=nu_timetable($pdo,'GST111','Health Sciences',$batchNow);
timetableOk($b['exam_batch']==='B'&&array_column($b['items'],'course_code')===['GST111-B'],'Health Sciences resolves B and excludes A');
$unknown=nu_timetable($pdo,'GST111','Unknown faculty',$batchNow);
timetableOk($unknown['exam_batch']===null&&$unknown['items']===[]&&$unknown['batch_unresolved_courses']===['GST111'],'Unknown faculty never selects a batch');
$explicitWrong=nu_timetable($pdo,'GST111-A','health',$batchNow);
timetableOk($explicitWrong['items']===[]&&$explicitWrong['missing_courses']===['GST111-A'],'An explicit opposite-batch code does not override faculty mapping');
$future=nu_timetable($pdo,'GST111','computing',new DateTimeImmutable('2027-01-01 08:00:00',$wat));
timetableOk($future['exam_batch']===null&&$future['items']===[]&&$future['faculty_options']===[],'No 2026_2 batch mapping is applied to another period');

$stmt->execute(['Day 12','CIT104-A','An exact variant','2026-12-03','']);
$stmt->execute(['Day 12','CIT104','Exact base course','2026-12-03','8:30 am']);
$variant=nu_timetable($pdo,'CIT104-A','health',$batchNow,null,'','2026_2',false);
timetableOk(count($variant['items'])===1&&$variant['items'][0]['course_code']==='CIT104-A','Exact import retains the variant and never substitutes the base code');
timetableOk($variant['next_exam']===null&&$variant['items'][0]['exam_datetime']===null,'A record with an absent time cannot become a countdown');
timetableOk($variant['items'][0]['schedule_scope']==='general','Marks a timetable match as a general sitting');
