<?php
declare(strict_types=1);

function nu_past_source(array $config): ?string {
    $mode = $config['past_questions_source'] ?? null;
    if ($mode === 'website') return null;
    $file = $config['past_questions_file'] ?? getenv('NU_PAST_QUESTIONS_FILE');
    if (is_string($file) && trim($file) !== '') return $file;
    if ($mode === 'manifest') {
        throw new NuFailure(503,'PAST_CATALOGUE_SETUP','The published past-question list is temporarily unavailable.');
    }
    return null;
}


/** Adapter for the site's existing public, read-only course-code search. */
function nu_past_query(mixed $raw): string
{
    $code = is_string($raw) ? strtoupper(preg_replace('/\s+/','',trim($raw))??'') : '';
    if (!preg_match('/^[A-Z0-9-]{3,20}$/D',$code)) {
        throw new NuFailure(422,'PAST_CODE','Enter at least three characters of the course code.');
    }
    return $code;
}

function nu_past_parse(string $html,string $code): array
{
    if (!class_exists(DOMDocument::class)) throw new NuFailure(503,'PAST_UNAVAILABLE','The past-question catalogue is temporarily unavailable.');
    $dom = new DOMDocument();
    if (!@$dom->loadHTML('<?xml encoding="UTF-8">'. $html, LIBXML_NONET|LIBXML_NOERROR|LIBXML_NOWARNING)) return [];
    $x = new DOMXPath($dom);
    $items = [];
    foreach ($x->query('//tr[td and .//a[@data-download-link]]') as $row) {
        $cells = $x->query('./td',$row);
        $link = $x->query('.//a[@data-download-link]',$row)->item(0);
        if ($cells->length < 6 || !$link instanceof DOMElement) continue;
        $url = $link->getAttribute('href');
        if (!preg_match('~^(?:https://(?:www\.)?nounupdate\.com/|/)?files/([^/?#]+)$~iD',$url,$m)) continue;
        $file = rawurldecode($m[1]);
        if (!preg_match('/^[A-Za-z0-9][A-Za-z0-9 ._()&,+-]{0,175}\.pdf$/iD',$file)) continue;
        $ticket = rtrim(strtr(base64_encode($file),'+/','-_'),'=');
        $label = static fn(int $i):string=>trim($cells->item($i)->textContent);
        $items[$ticket] = ['title'=>$label(1),'exam'=>$label(2),'period'=>$label(3),
            'pdf_path'=>'/past-questions/pdf?q='.rawurlencode($code).'&document='.$ticket];
        if (count($items)>=75) break;
    }
    return $items;
}

function nu_past_search(string $code): array
{
    if (!function_exists('curl_init')) throw new NuFailure(503,'PAST_UNAVAILABLE','The past-question catalogue is temporarily unavailable.');
    // No configurable user URL, redirect, cookie or account token is sent upstream.
    $ch = curl_init('https://nounupdate.com/past_question.php');
    $html = '';
    curl_setopt_array($ch,[
        CURLOPT_POST=>true,CURLOPT_POSTFIELDS=>http_build_query(['input'=>$code]),
        CURLOPT_HTTPHEADER=>['X-Requested-With: XMLHttpRequest','Content-Type: application/x-www-form-urlencoded'],
        CURLOPT_USERAGENT=>'NOUNUpdateMobile/Catalogue',
        CURLOPT_CONNECTTIMEOUT=>4,CURLOPT_TIMEOUT=>8,CURLOPT_FOLLOWLOCATION=>false,
        CURLOPT_WRITEFUNCTION=>static function($ch,string $part)use(&$html):int{
            if(strlen($html)+strlen($part)>300000)return 0;
            $html.=$part;return strlen($part);
        },
    ]);
    $ok = curl_exec($ch);
    $http = (int)curl_getinfo($ch,CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    if (!$ok || $http !== 200 || trim($html)==='') {
        throw new NuFailure(503,'PAST_UNAVAILABLE','The past-question catalogue could not be reached. Please try again.');
    }
    return nu_past_parse($html,$code);
}

/** The optional private manifest is authoritative when configured. It only
 * contains papers the operator has approved for public access. */
function nu_past_catalogue(string $root,?string $source,string $code): array
{
    if($source===null)return nu_past_search($code);
    $real=realpath($source);$web=realpath($root);
    if(!$real||!$web||str_starts_with($real,$web.DIRECTORY_SEPARATOR)||!is_file($real)||!is_readable($real)
        ||filesize($real)>4000000){
        throw new NuFailure(503,'PAST_CATALOGUE_SETUP','The published past-question list is temporarily unavailable.');
    }
    try{$list=json_decode((string)file_get_contents($real),true,32,JSON_THROW_ON_ERROR)['papers']??null;}
    catch(JsonException){$list=null;}
    if(!is_array($list)||!array_is_list($list))throw new NuFailure(503,'PAST_CATALOGUE_SETUP','The published past-question list is not ready.');
    $items=[];
    foreach($list as $row){
        if(!is_array($row)||($row['published']??null)!==true)continue;
        $course=$row['course_code']??null;$file=$row['filename']??null;$title=$row['title']??null;
        if(!is_string($course)||!preg_match('/^[A-Z0-9-]{3,20}$/D',$course)||!str_contains($course,$code)
            ||!is_string($file)||!preg_match('/^[A-Za-z0-9][A-Za-z0-9 ._()&,+-]{0,175}\.pdf$/iD',$file)
            ||!is_string($title)||trim($title)==='')continue;
        $ticket=rtrim(strtr(base64_encode($file),'+/','-_'),'=');
        $items[$ticket]=['title'=>mb_substr(trim($title),0,180),
            'exam'=>is_string($row['exam']??null)?mb_substr($row['exam'],0,50):'',
            'period'=>is_string($row['period']??null)?mb_substr($row['period'],0,50):'',
            'pdf_path'=>'/past-questions/pdf?q='.rawurlencode($code).'&document='.$ticket];
        if(count($items)>=75)break;
    }
    return $items;
}

function nu_past_pdf(string $root, string $code, mixed $ticket,?string $source=null): string
{
    if (!is_string($ticket) || !preg_match('/^[A-Za-z0-9_-]{5,250}$/D',$ticket)
        || !isset(nu_past_catalogue($root,$source,$code)[$ticket])) {
        throw new NuFailure(404,'PAST_NOT_FOUND','This past question is not published.');
    }
    $file = base64_decode(strtr($ticket,'-_','+/'),true);
    $directory = realpath($root.'/files');
    $path = $directory&&is_string($file) ? realpath($directory.DIRECTORY_SEPARATOR.$file) : false;
    if (!$path || !$directory || !str_starts_with($path,$directory.DIRECTORY_SEPARATOR)||!is_file($path)
        || filesize($path)>50000000 || file_get_contents($path,false,null,0,5)!=='%PDF-') {
        throw new NuFailure(404,'PAST_PDF_MISSING','This past-question PDF is unavailable.');
    }
    return $path;
}
