<?php
declare(strict_types=1);
require_once __DIR__.'/../public_html/nu-mobile/semester-learning/service.php';
function expectLearning(bool $ok,string $message): void {
    if (!$ok) throw new RuntimeException($message);
}
expectLearning(NuSemesterLearning::semester('2027_1')==='2027_1','Semester key');
expectLearning(NuSemesterLearning::code(' phs401 ')==='PHS401','Course normalisation');
expectLearning(NuSemesterLearning::PRICE===200000,'Semester price');
foreach (['2027_3','2027_1 OR 1=1','',null] as $invalid) {
    try { NuSemesterLearning::semester($invalid); throw new RuntimeException('Accepted invalid semester'); }
    catch (NuFailure $e) { expectLearning($e->reason==='SEMESTER_UNAVAILABLE','Semester rejection'); }
}
foreach (['../PHS401','PHS','PHS401;DROP',null] as $invalid) {
    try { NuSemesterLearning::code($invalid); throw new RuntimeException('Accepted invalid course'); }
    catch (NuFailure $e) { expectLearning($e->reason==='COURSE_CODE','Course rejection'); }
}
echo "Semester learning validation passed.\n";
