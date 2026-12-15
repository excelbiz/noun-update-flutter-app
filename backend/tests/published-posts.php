<?php
declare(strict_types=1);
require dirname(__DIR__).'/public_html/nu-mobile/content.php';

function check(bool $condition,string $message): void {
    if(!$condition)throw new RuntimeException($message);
    echo "PASS: $message\n";
}

$site='https://nounupdate.com';
$blocks=nu_post_blocks(<<<'HTML'
    <h2>Study &amp; registration</h2>
    <p>Read <strong><a href="../guides/12?term=1&amp;sort=recent#steps">the guide</a></strong>
    or visit <a href="https://www.nou.edu.ng/admissions">NOUN Admissions</a>.<br>Keep a copy.</p>
    <ol><li>Check the dates</li></ol>
    <blockquote><p><em>Check your fees.</em></p></blockquote>
    <figure><a href="/news/42"><img src="/latestnews_images/students.jpg" alt="Students"></a><figcaption>Study centre</figcaption></figure>
    <p><a href="javascript:example()">Plain label</a><a href="data:text/html,test"> also plain</a>
    <script>hidden</script></p>
    HTML,$site);
check(array_column($blocks,'type')===['heading','paragraph','bullet','quote','image','caption','paragraph'],
    'Article headings, lists, quotes and image captions retain their layout');
check($blocks[1]['text']==="Read the guide or visit NOUN Admissions.\nKeep a copy.",
    'Legacy clients receive the complete readable plain text');
$guides=array_values(array_filter($blocks[1]['runs'],static fn(array $run):bool=>isset($run['href'])));
check($guides==[
    ['text'=>'the guide','href'=>'../guides/12?term=1&sort=recent#steps','bold'=>true],
    ['text'=>'NOUN Admissions','href'=>'https://www.nou.edu.ng/admissions'],
], 'Relative and external destinations keep their label, query and fragment');
check($blocks[4]['url']===$site.'/latestnews_images/students.jpg'&&$blocks[4]['href']==='/news/42',
    'Linked images keep the approved image URL and destination');
check($blocks[6]['runs']===[['text'=>'Plain label also plain']],
    'Unsafe protocols and executable markup are excluded from article runs');

$blocks=nu_post_blocks(<<<'HTML'
    <p>Fees for this semester</p>
    <table><caption>Undergraduate fees</caption>
    <thead><tr><th rowspan="2">Programme</th><th colspan="2">Amount</th></tr>
    <tr><th>New</th><th>Returning</th></tr></thead>
    <tbody><tr><td>Science</td><td><a href="/fees">₦30,000</a></td><td>₦20,000<br>Per semester</td></tr></tbody></table>
    <p>Check your study centre for more information.</p>
    HTML,$site);
$table=$blocks[1];
check(array_column($blocks,'type')===['paragraph','table','paragraph']
    &&$table['caption']['text']==='Undergraduate fees'
    &&$table['rows'][0][0]['rowspan']===2&&$table['rows'][0][1]['colspan']===2,
    'Tables stay between the surrounding paragraphs with cell spans, headers and captions');
check($table['rows'][2][1]['runs']===[['text'=>'₦30,000','href'=>'/fees']]
    &&$table['rows'][2][2]['text']==="₦20,000\nPer semester"
    &&str_contains($table['text'],'Science | ₦30,000 | ₦20,000'),
    'Table cells preserve formatted links and readable text for older clients');
