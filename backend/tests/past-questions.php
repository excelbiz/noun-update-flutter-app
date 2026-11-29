<?php
declare(strict_types=1);
require_once __DIR__.'/../public_html/nu-mobile/core.php';
require_once __DIR__.'/../public_html/nu-mobile/past-questions/service.php';
if (nu_past_source(['past_questions_source'=>'website','past_questions_file'=>'/stale/index.json'])!==null
    ||nu_past_source(['past_questions_file'=>'/approved/index.json'])!=='/approved/index.json') {
    throw new RuntimeException('Website and manifest source selection failed.');
}
$html=<<<HTML
<table><tr><td>1</td><td>CIT411 — 2026</td><td>POP</td><td>2026_2</td><td>PDF</td><td><a data-download-link href="files/CIT411%20POP.pdf">Download</a></td></tr>
<tr><td>2</td><td>Invalid</td><td>POP</td><td></td><td>PDF</td><td><a data-download-link href="files/%2e%2e%2fsecret.pdf">Download</a></td></tr>
<tr><td>3</td><td>External</td><td>POP</td><td></td><td>PDF</td><td><a data-download-link href="https://example.test/other.pdf">Download</a></td></tr></table>
HTML;
$items=nu_past_parse($html,'CIT411');
if(count($items)!==1||array_values($items)[0]['title']!=='CIT411 — 2026'
    ||!str_starts_with(array_values($items)[0]['pdf_path'],'/past-questions/pdf?q=CIT411&document=')){
    throw new RuntimeException('The adapter must expose one internal path, never raw external URLs or traversal.');
}
try{nu_past_query('https://example.test');throw new RuntimeException('Invalid course accepted.');}
catch(NuFailure $e){if($e->status!==422)throw $e;}
echo "Past-question parser and course validation checks passed.\n";
