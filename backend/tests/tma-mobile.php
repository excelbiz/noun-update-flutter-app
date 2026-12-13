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

$request=['course_code'=>'GST101','tma'=>'2','question'=>'What is this example question?',
    'question_type'=>'auto','options'=>"First choice\nSecond choice",'expected_price_minor'=>3000];
NuMobileTmaSolver::validateSubmission($request,3000);
rejectsTma(fn()=>NuMobileTmaSolver::validateSubmission($request,4000),'TMA_PRICE_CHANGED');
rejectsTma(fn()=>NuMobileTmaSolver::validateSubmission(array_replace($request,['tma'=>'']),3000),'TMA_ASSIGNMENT');
rejectsTma(fn()=>NuMobileTmaSolver::validateSubmission(array_replace($request,['options'=>'Single choice']),3000),'TMA_OPTIONS');
rejectsTma(fn()=>NuMobileTmaSolver::result(409,'{"ok":false,"code":"price_changed"}',3000),'TMA_PRICE_CHANGED');
$siteResult=['ok'=>true,'already_paid'=>false,'charged_minor'=>3000,
    'answer'=>['answer_label'=>'B','answer_text'=>'Example answer','explanation'=>'Explanation',
        'confidence_score'=>91,'material_page'=>12,'material_line'=>42]];
$result=NuMobileTmaSolver::result(200,json_encode($siteResult),3000);
checkTma($result['charged_minor']===3000,'Return only a confirmed answer and charge.');
checkTma($result['answer']['confidence_score']===91&&$result['answer']['material_page']===12
    &&$result['answer']['material_line']===42,'Return the website’s evidence location and confidence.');
$siteResult['already_paid']=true;
$siteResult['charged_minor']=0;
checkTma(NuMobileTmaSolver::result(200,json_encode($siteResult),3000)['already_paid']===true,
    'The existing website purchase can be returned without another charge.');
$siteResult['charged_minor']=4000;
rejectsTma(fn()=>NuMobileTmaSolver::result(200,json_encode($siteResult),3000),'TMA_CHECK_RESULT');
echo "TMA archive and mobile solver checks passed.\n";
