<?php
declare(strict_types=1);
require dirname(__DIR__).'/public_html/nu-mobile/core.php';
require dirname(__DIR__).'/public_html/nu-mobile/tma/archive.php';
require dirname(__DIR__).'/public_html/nu-mobile/tma/solver.php';

function checkTma(bool $result, string $msg): void { if(!$result) throw new RuntimeException($msg); }
function rejectsTma(callable $work,string $code):void {
    try{$work();}catch(NuFailure $e){checkTma($e->reason===$code,'Unexpected failure: '.$e->reason);return;}
    throw new RuntimeException('Expected '.$code);
}

$archive = <<<'HTML'
<table><tbody>
<tr><td>1</td><td>GST101 22_2</td><td><a href="#" onclick="downloadFile('GST101 22_2.txt')" class="download-link">Download</a></td></tr>
<tr><td>2</td><td>Off site</td><td><a href="https://other.invalid/file-tma-archive/unapproved.txt" class="download-link">Download</a></td></tr>
<tr><td>3</td><td>Traversal</td><td><a href="#" onclick="downloadFile('x/../private.txt')" class="download-link">Download</a></td></tr>
</tbody></table>
HTML;
checkTma(array_column(nu_archive_parse($archive,true),'document_url')===['https://nounupdate.com/file-tma-archive/GST101%2022_2.txt'],'Read the real archive row contract without routing student to website.');
checkTma(nu_archive_parse('<p>Sorry Not Available!</p>',true)===[],'Recognise a real empty result.');
rejectsTma(fn()=>nu_archive_parse('<h1>Service unavailable</h1>',true),'ARCHIVE_UNAVAILABLE');

$posts=0;
$quote=3000;
$guard=1;
$csrfToken='csrf-token-from-normal-web-portal';
$status=200;
$charged=3000;
$paid=false;
$service=new NuMobileTmaSolver(function($action,$body=null,$csrf='', $price=0)use(&$posts,&$quote,&$guard,$csrfToken,&$status,&$charged,&$paid){
    if($action==='quote')return [200,json_encode(['ok'=>true,'mobile_price_guard'=>$guard,'currency'=>'NGN','amount_minor'=>$quote])];
    if($action==='portal')return [200,'<form id="tma-solver-form" data-csrf="'.$csrfToken.'"></form>'];
    $posts++;
    checkTma($csrf===$csrfToken&&$price===$quote,'The relay must use the portal CSRF and confirmed unit price.');
    checkTma($body['course_code']==='GST101'&&$body['tma']==='2'&&!isset($body['user_id']),'Use the website assignment and derive the account from its session.');
    if($status!==200)return [$status,'{"ok":false,"code":"price_changed"}'];
    return [200,json_encode(['ok'=>true,'already_paid'=>$paid,'charged_minor'=>$charged,
        'answer'=>['answer_label'=>'B','answer_text'=>'Example answer','explanation'=>'Explanation',
            'confidence_score'=>91,'material_page'=>12,'material_line'=>42]])];
});
$request=['course_code'=>'GST101','tma'=>'2','question'=>'What is this example question?','question_type'=>'auto','options'=>"First choice\nSecond choice",'expected_price_minor'=>3000];
checkTma($service->configuration()['amount_minor']===3000&&$posts===0,'Quote never asks for an answer or spends money.');
$guard=0;
rejectsTma(fn()=>$service->answer($request),'TMA_SOLVER_SETUP');
checkTma($posts===0,'Do not send a purchase to an older controller without the price guard.');
$guard=1;
$quote=4000;
rejectsTma(fn()=>$service->answer($request),'TMA_PRICE_CHANGED');
checkTma($posts===0,'A stale quote cannot be sent upstream for debit.');
$quote=3000;
rejectsTma(fn()=>$service->answer(array_replace($request,['tma'=>''])),'TMA_ASSIGNMENT');
rejectsTma(fn()=>$service->answer(array_replace($request,['options'=>'Single choice'])),'TMA_OPTIONS');
checkTma($posts===0,'Invalid input cannot trigger a purchase.');
$status=409;
rejectsTma(fn()=>$service->answer($request),'TMA_PRICE_CHANGED');
$status=200;
$result=$service->answer($request);
checkTma($result['charged_minor']===3000,'Return only a confirmed answer and charge.');
checkTma($result['answer']['confidence_score']===91&&$result['answer']['material_page']===12
    &&$result['answer']['material_line']===42,'Return the website’s evidence location and confidence.');
$paid=true;
$charged=0;
checkTma($service->answer($request)['already_paid']===true,'The existing website purchase can be recovered without another charge.');
$charged=4000;
rejectsTma(fn()=>$service->answer($request),'TMA_CHECK_RESULT');
checkTma(NuMobileTmaSolver::extractCsrf('<form id="login"><input name="password"></form>')===null,'Never continue without the real solver form.');
echo "TMA archive and mobile solver checks passed.\n";
