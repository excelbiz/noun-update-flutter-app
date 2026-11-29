<?php
declare(strict_types=1);
require __DIR__.'/../public_html/nu-mobile/core.php';
require __DIR__.'/../public_html/nu-mobile/pop-practice/service.php';
require __DIR__.'/../tools/export-pop-papers.php';

function check_pop(bool $condition, string $message): void {
    if (!$condition) throw new RuntimeException($message);
}
function reject_pop(callable $action, string $reason): void {
    try { $action(); }
    catch (NuFailure $failure) { check_pop($failure->reason === $reason, 'Unexpected rejection.'); return; }
    throw new RuntimeException('Expected '.$reason);
}

$root = sys_get_temp_dir().'/nu-pop-web-'.bin2hex(random_bytes(8));
mkdir($root, 0700);
$export = tempnam(sys_get_temp_dir(),'nu-pop-');
$fileInWebRoot = $root.'/public.json';
try {
    $row = ['id'=>'mth301-r1','published'=>true,'exam_mode'=>'pop','level'=>300,
        'course_code'=>'MTH301','title'=>'A test paper','difficulty'=>'moderate',
        'questions'=>[['prompt'=>'Explain the method.','model_answer'=>'Test-only answer.','marks'=>10]]];
    file_put_contents($export,json_encode(['schema_version'=>1,'papers'=>[
        $row,
        array_replace($row,['id'=>'draft-r1','published'=>false]),
        array_replace($row,['id'=>'eexam-r1','exam_mode'=>'eexam']),
        array_replace($row,['id'=>'cll203-r1','level'=>200,'course_code'=>'CLL203']),
        array_replace($row,['id'=>'cit411-r1','course_code'=>'CIT411','level'=>400,'difficulty'=>'hard']),
    ]],JSON_THROW_ON_ERROR));
    copy($export,$fileInWebRoot);
    reject_pop(fn()=>(new NuPublishedPopPapers($root,$fileInWebRoot))->catalogue('',''), 'POP_NOT_PUBLISHED');
    reject_pop(fn()=>(new NuPublishedPopPapers($root,null))->catalogue('',''), 'POP_NOT_PUBLISHED');
    $api = new NuPublishedPopPapers($root,$export);
    $catalogue = $api->catalogue('','')['items'];
    check_pop(count($catalogue) === 3, 'Includes explicitly published lower-level POP papers.');
    check_pop(!array_key_exists('questions',$catalogue[0]), 'Catalogue must omit question and answer bodies.');
    check_pop($api->catalogue('mth301','moderate')['items'][0]['id'] === 'mth301-r1','Course and difficulty filtering failed.');
    check_pop($api->catalogue('MTH301','hard')['items'] === [],'Difficulty filtering failed.');
    reject_pop(fn()=>$api->paper('draft-r1'),'POP_PAPER_NOT_FOUND');
    reject_pop(fn()=>$api->paper('eexam-r1'),'POP_PAPER_NOT_FOUND');
    check_pop($api->paper('cll203-r1')['course_code']==='CLL203','Reads a published lower-level POP paper.');
    reject_pop(fn()=>$api->catalogue('not a code',''),'INVALID_COURSE');
    check_pop($api->paper('mth301-r1')['questions'][0]['model_answer'] === 'Test-only answer.','Published paper is not readable.');
    $cache = [];
    for ($i=0; $i<6; $i++) {
        $cache[]=['question_text'=>"Prompt $i",'model_answer'=>"Answer $i",
            'marking_scheme'=>json_encode(['_format_version'=>'noun_pop_v2',
                '_question_role'=>$i===0?'compulsory':'optional'])];
    }
    $draft=mobilePopExportPaper(['course_code'=>'MTH301','level'=>300],'moderate',$cache);
    check_pop($draft!==null&&$draft['published']===false&&count($draft['questions'])===6,'Export a complete draft from approved cache format.');
    check_pop(array_column($draft['questions'],'marks')===[25,15,15,15,15,15],'Preserve compulsory and optional mark format.');
    check_pop(mobilePopExportPaper(['course_code'=>'MTH301','level'=>300],'moderate',array_slice($cache,1))===null,'Reject incomplete cached paper.');
    echo "POP catalogue, paper and website cache export checks passed.\n";
} finally {
    unlink($fileInWebRoot);
    unlink($export);
    rmdir($root);
}
