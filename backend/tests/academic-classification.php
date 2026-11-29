<?php
declare(strict_types=1);

require_once __DIR__.'/../public_html/nu-mobile/core.php';
require_once __DIR__.'/../public_html/nu-mobile/content.php';

function academicCheck(bool $ok, string $message): void
{
    if (!$ok) throw new RuntimeException($message);
    echo "PASS $message\n";
}

function academicRule(array $values): array
{
    $defaults = ['course_code'=>'TST201','component_key'=>'theory','format'=>'pop','scope'=>'course',
        'semester'=>'','programme'=>'','faculty'=>'','course_level'=>'','source_url'=>'https://docs.example.test/exams'];
    return NuAcademicRulebook::validate(array_replace($defaults,$values));
}

function academicFormat(array $rows, string $semester='', string $programme='', string $faculty=''): array
{
    $resolved = NuAssessmentClassifier::resolve($rows,$semester,$programme,$faculty);
    return array_column($resolved,'format','component_key');
}

academicCheck(nu_exact_course_code(' noun-tst201_v2 ') === 'NOUN-TST201_V2', 'Preserves exact variant markers');
academicCheck(nu_exact_course_code('TST201/OTHER') === null, 'Rejects characters unsafe for course routes');
academicCheck(academicFormat([])===['assessment'=>'pending'], 'Unknown course has no inferred examination format');

$undergrad=academicRule(['format'=>'ordinary_theory','scope'=>'default','course_level'=>'100']);
$senior=academicRule(['format'=>'ordinary_theory','scope'=>'default','course_level'=>'300']);
academicCheck(academicFormat([$undergrad])['theory']==='e_exam', 'Known lower-level theory defaults to E-Examination');
academicCheck(academicFormat([$senior])['theory']==='pop', 'Known higher-level theory defaults to POP');
$exception=academicRule(['scope'=>'exception','format'=>'pop','source_url'=>'']);
academicCheck(academicFormat([$undergrad,$exception])['theory']==='pop', 'Lower-level POP exception precedes the ordinary theory default');

$course=academicRule(['format'=>'e_exam']);
$faculty=academicRule(['scope'=>'programme','faculty'=>'Computing']);
$programme=academicRule(['scope'=>'programme','programme'=>'B.Sc. Test','format'=>'e_exam']);
$variant=academicRule(['scope'=>'variant','format'=>'pop']);
$semester=academicRule(['scope'=>'semester','semester'=>'2026_2','format'=>'e_exam']);
$lab=academicRule(['component_key'=>'lab','format'=>'laboratory_practical']);
academicCheck(academicFormat([$course,$faculty], '2026_2','','computing')['theory']==='pop', 'Applicable faculty rule precedes course rule');
$conflict=NuAssessmentClassifier::resolve([$faculty,$programme],'2026_2','b.sc. test','computing')[0];
academicCheck($conflict['format']==='pending'&&$conflict['status']==='conflict', 'Equally applicable conflicting rules require review');
academicCheck(academicFormat([$course,$faculty,$programme,$variant],'2026_2','b.sc. test','computing')['theory']==='pop', 'Verified variant rule precedes programme scope');
academicCheck(academicFormat([$variant,$lab,$semester], '2026_2')===['lab'=>'laboratory_practical','theory'=>'e_exam'], 'Semester rule changes theory and preserves the practical component');
academicCheck(academicFormat([$variant,$semester], '2027_1')['theory']==='pop', 'Semester rule never leaks into another semester');
academicCheck(nu_timetable_assessment(NuAssessmentClassifier::resolve([$course,$lab],'','',''))['assessment_format']==='pending',
    'Timetable rows without component metadata stay ambiguous for mixed assessments');
academicCheck(nu_timetable_datetime('2026-12-08','')===null&&nu_timetable_datetime('2026-02-31','11 am')===null,
    'Rejects missing times and invalid dates');
academicCheck(nu_timetable_datetime('Tuesday, 8th December 2026','6 pm')?->format('Y-m-d H:i P')==='2026-12-08 18:00 +01:00',
    'Parses a published Nigerian sitting in Lagos time');

$csv=tempnam(sys_get_temp_dir(),'nu-rules-');
try {
    $header=implode(',',NuAcademicRulebook::COLUMNS);
    $line='TEST-CIT104-V2,theory,e_exam,variant,,,,100,https://docs.example.test/variants';
    file_put_contents($csv,"\xEF\xBB\xBF".$header."\n".$line."\n");
    $rows=NuAcademicRulebook::readCsv($csv);
    academicCheck(count($rows)===1&&$rows[0]['course_code']==='TEST-CIT104-V2', 'Validates a CSV with a byte-order mark');
    file_put_contents($csv,$header."\n".$line."\n".$line."\n");
    try {
        NuAcademicRulebook::readCsv($csv);
        throw new RuntimeException('Duplicate CSV row was accepted.');
    } catch (InvalidArgumentException $e) {
        academicCheck(str_contains($e->getMessage(),'Duplicates row'), 'Rejects duplicate import scopes');
    }
} finally {
    unlink($csv);
}

$official=NuAcademicRulebook::readCsv(__DIR__.'/../templates/academic-assessments-2026_2.csv');
$publishedGroups=[];
foreach($official as $entry)$publishedGroups[$entry['course_code']][]=$entry;
academicCheck(count($official)===2686,'The reviewed 2026_2 starter rules pass the same import validation');
academicCheck(academicFormat($publishedGroups['CIT104'],'2026_2')['theory']==='e_exam'
    && !isset($publishedGroups['NOUN-CIT104']), 'CIT104 uses the published E-Examination format for its exact code');
academicCheck(academicFormat($publishedGroups['GST302'],'2026_2')===
    ['entrepreneurship_practical'=>'presentation','theory'=>'e_exam'],'The GST302 teaching source and timetable describe two components');
academicCheck(NuAssessmentClassifier::resolve($publishedGroups['CLL231'],'2026_2','','')[0]['status']==='configured',
    'An exception absent from the published timetable remains configured');

if (getenv('NU_ACADEMIC_UNIT_ONLY')==='1') exit;

$db=new PDO('mysql:host=127.0.0.1;port='.(getenv('TEST_DB_PORT')?:'3306').';dbname=nu_mobile_test;charset=utf8mb4',
    'root',getenv('TEST_DB_PASSWORD')?:'test-only-password',[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
if ($db->query('SELECT DATABASE()')->fetchColumn()!=='nu_mobile_test') throw new RuntimeException('Test DB required.');
foreach (['rules','head','revisions'] as $table) $db->exec("DROP TABLE IF EXISTS nu_mobile_academic_$table");
$migration=file_get_contents(__DIR__.'/../sql/academic-classification.sql');
$db->exec($migration);
$db->exec($migration);
$office=new NuAcademicRulebook($db);
$delivery=$office->lookup(['GST302','NOU707','NOU807','JIL111','CLL203','NOUN-GST302','GST302-A'],'2026_2','','');
academicCheck($delivery['revision']===1, 'Migration can be run twice');
academicCheck(array_column(array_column($delivery['items'],'components'),0)[0]['status']==='configured','Seed exceptions await semester verification');
academicCheck(array_map(static fn($item)=>$item['components'][0]['format'],$delivery['items'])===
    ['e_exam','e_exam','e_exam','pop','pop','pending','pending'], 'Higher- and lower-level exceptions apply only to their exact code');
$revision=$office->publish(1,11,'Verified test variant',$rows);
$after=$office->lookup(['TST201','TEST-CIT104-V2','CIT104'],'2026_2','','');
academicCheck($after['revision']===$revision
    && array_map(static fn($item)=>$item['components'][0]['format'],$after['items'])===['pending','e_exam','pending'],
    'A published variant becomes available without overwriting another course');
try {
    $office->publish(1,12,'Stale preview',$rows);
    throw new RuntimeException('Stale revision was accepted.');
} catch (InvalidArgumentException $e) {
    academicCheck(str_contains($e->getMessage(),'rules changed'), 'Rejects stale approvals');
}
$rollback=$office->publish($revision,11,'Revert test import',null,1);
academicCheck($office->active()['revision']===$rollback&&$rollback>$revision, 'Rollback is a new auditable publication');
academicCheck(count($office->export())===12, 'Restores the complete original rule set');
