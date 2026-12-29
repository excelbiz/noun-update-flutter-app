<?php
declare(strict_types=1);
require_once __DIR__.'/../public_html/nu-mobile/workspace/service.php';
$pdo=new PDO('mysql:host=127.0.0.1;port='.(getenv('TEST_DB_PORT')?:'3306').';dbname=nu_mobile_test;charset=utf8mb4','root',getenv('TEST_DB_PASSWORD')?:'test-only-password',[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
if($pdo->query('SELECT DATABASE()')->fetchColumn()!=='nu_mobile_test')throw new RuntimeException('Test DB required');
function wok(bool $value,string $name):void{if(!$value)throw new RuntimeException('FAILED '.$name);echo "PASS $name\n";}
function invalid(callable $fn,string $name):void{try{$fn();}catch(InvalidArgumentException $e){echo "PASS $name\n";return;}throw new RuntimeException('FAILED '.$name);}
$sql=file_get_contents(__DIR__.'/../sql/companion.sql');$pdo->exec($sql);$pdo->exec($sql);
$pdo->exec('DELETE FROM nu_mobile_student_workspaces WHERE account_id IN (9700,9701)');
$service=new NuStudentWorkspace($pdo);
$empty=$service->get(9700);
wok($empty['exists']===false&&$empty['revision']===0,'new account has empty workspace');
$first=$service->save(9700,[
 'details'=>['Name'=>'Test Student','Programme'=>'B.Sc Chemistry','Level'=>'300 Level','Study centre'=>'Abeokuta'],
 'courses'=>['CHM301','chm303','CHM301'],
 'pins'=>['fees','calendar'],
 'base_revision'=>0,
]);
wok($first['exists']===true&&$first['revision']===1,'first save creates revision one');
wok($first['courses']===['CHM301','CHM303'],'courses are normalised and deduplicated');
wok($first['details']->Programme==='B.Sc Chemistry','student details round trip');
wok($service->get(9701)['exists']===false,'workspace is isolated by account');
$second=$service->save(9700,[
 'details'=>['Name'=>'Test Student','Programme'=>'B.Sc Chemistry','Level'=>'300 Level'],
 'courses'=>['CHM301','CHM303','CHM305'],
 'pins'=>['fees'],
 'base_revision'=>1,
]);
wok($second['revision']===2&&count($second['courses'])===3,'matching revision updates workspace');
try{
 $service->save(9700,['details'=>[],'courses'=>['CHM401'],'pins'=>[],'base_revision'=>1]);
 throw new RuntimeException('FAILED stale revision rejected');
}catch(RuntimeException $e){
 if($e->getMessage()!=='WORKSPACE_CONFLICT')throw $e;
 echo "PASS stale revision rejected\n";
}
wok($service->get(9700)['courses']===['CHM301','CHM303','CHM305'],'stale write cannot overwrite newer workspace');
invalid(fn()=>$service->save(9701,['details'=>[],'courses'=>['not-a-course'],'pins'=>[],'base_revision'=>0]),'invalid course rejected');
invalid(fn()=>$service->save(9701,['details'=>[],'courses'=>[],'pins'=>['Bad Pin!'],'base_revision'=>0]),'invalid pin rejected');
invalid(fn()=>$service->save(9701,['details'=>['Name'=>str_repeat('x',121)],'courses'=>[],'pins'=>[],'base_revision'=>0]),'oversized detail rejected');
echo "All workspace tests passed.\n";

wok(json_encode($empty['details'])==='{}','empty workspace details serialize as an object');
invalid(fn()=>$service->save(9701,['account_id'=>'9700','details'=>[],'courses'=>[],'pins'=>[],'base_revision'=>0]),'switched account write rejected');
$cleared=$service->save(9700,['account_id'=>'9700','details'=>[],'courses'=>[],'pins'=>[],'base_revision'=>2]);
wok(json_encode($cleared['details'])==='{}','courses-only workspace is readable by mobile clients');

// Semester rollover (first migration, cross-semester history, shared video enrolment).
$pdo->exec(file_get_contents(__DIR__.'/../sql/semester-learning.sql'));
$pdo->exec(file_get_contents(__DIR__.'/../sql/workspace-semesters-0.10.39.sql'));
$id=98731;
foreach(['nu_mobile_student_workspaces','nu_mobile_workspace_periods','nu_learning_enrolments'] as $table)$pdo->exec("DELETE FROM $table WHERE account_id=$id");
$old=new NuStudentWorkspace($pdo,'2026_2');
$prior=$old->get($id);
$prior=$old->save($id,['semester'=>'2026_2','details'=>['Name'=>'Semester Test'],'courses'=>['PHS401','PHS403'],'pins'=>['fees'],'base_revision'=>$prior['revision']]);
wok(count($prior['courses'])===2,'current courses synchronise');
wok((int)$pdo->query("SELECT COUNT(*) FROM nu_learning_enrolments WHERE account_id=$id AND semester_key='2026_2'")->fetchColumn()===2,'lecture enrolment shares workspace');
$new=new NuStudentWorkspace($pdo,'2027_1');$fresh=$new->get($id);
wok($fresh['courses']===[]&&$fresh['details']->Name==='Semester Test'&&$fresh['pins']===['fees'],'rollover resets courses but retains profile and pins');
wok($fresh['history'][0]['semester']==='2026_2'&&count($fresh['history'][0]['courses'])===2,'previous course list retained');
$retried=false;try{$new->save($id,['semester'=>'2026_2','details'=>[],'courses'=>['PHS401'],'pins'=>[],'base_revision'=>$prior['revision']]);}catch(RuntimeException $e){$retried=$e->getMessage()==='WORKSPACE_CONFLICT';}
wok($retried,'stale semester write rejected');
$reported=$new->outcome($id,['semester'=>'2026_2','course'=>'PHS401','outcome'=>'passed']);
wok($reported['history'][0]['outcomes']->PHS401==='passed','self-reported result stored');
$current=$new->save($id,['semester'=>'2027_1','details'=>(array)$reported['details'],'courses'=>['PHS405'],'pins'=>['fees'],'base_revision'=>$reported['revision']]);
$pdo->exec("INSERT INTO nu_learning_enrolments(account_id,semester_key,course_code) VALUES($id,'2027_1','PHS401')");
$clean=$new->get($id);
wok($clean['courses']===['PHS405'],'stale enrolment cannot re-add removed course');
wok((int)$pdo->query("SELECT COUNT(*) FROM nu_learning_enrolments WHERE account_id=$id AND semester_key='2027_1'")->fetchColumn()===1,'stale lecture enrolments are reconciled');
wok($new->communityScopes([$id])[$id]['courses']===['PHS405'],'community scope contains only current selection');
$cleared=$new->save($id,['semester'=>'2027_1','details'=>(array)$clean['details'],'courses'=>[],'pins'=>['fees'],'base_revision'=>$clean['revision']]);
wok($cleared['courses']===[]&&$cleared['history'][0]['courses']===['PHS401','PHS403'],'clearing current selection preserves previous semester archive');
// The other router tests use the legacy fixture without a configured Mock semester.
$pdo->exec('DROP TABLE nu_mobile_workspace_periods');
