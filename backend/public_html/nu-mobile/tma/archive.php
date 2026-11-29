<?php
declare(strict_types=1);

/** Read-only adapters for the two existing public course-code forms. */
function nu_archive_parse(string $html, bool $tma): array {
    if (!class_exists(DOMDocument::class)) throw new NuFailure(503,'ARCHIVE_UNAVAILABLE','The document catalogue is temporarily unavailable.');
    $dom=new DOMDocument();
    if (!@$dom->loadHTML('<?xml encoding="UTF-8">'.$html, LIBXML_NONET|LIBXML_NOERROR|LIBXML_NOWARNING)) {
        throw new NuFailure(503,'ARCHIVE_UNAVAILABLE','The document catalogue could not be read.');
    }
    $xpath=new DOMXPath($dom);
    $rows=$xpath->query('//tbody/tr[td]');
    if ($rows->length===0 && !preg_match('/no (results|records|resources|past)|not (available|found)|uploading soon/i',$dom->textContent)) {
        throw new NuFailure(503,'ARCHIVE_UNAVAILABLE','The website document catalogue did not return results.');
    }
    $directory=$tma?'file-tma-archive':'files';
    $items=[];
    foreach ($rows as $row) {
        $cells=$xpath->query('./td',$row);
        $link=$xpath->query($tma?".//a[contains(concat(' ', normalize-space(@class), ' '), ' download-link ')]":'.//a[@data-download-link]',$row)->item(0);
        if ($cells->length<($tma?3:6) || !$link instanceof DOMElement) continue;
        $href=$link->getAttribute('href');
        $file=null;
        if ($tma&&($href===''||$href==='#')&&preg_match('/^\s*downloadFile\(\s*([\x27\x22])([^\x27\x22]+)\1\s*\)\s*;?\s*$/D',$link->getAttribute('onclick'),$m)) {
            $file=$m[2];
        } elseif(preg_match('~^(?:https://nounupdate\.com/|/)?'.$directory.'/([^/?#]+)$~iD',$href,$m)) {
            $file=rawurldecode($m[1]);
        }
        if ($file===null||!preg_match("~^[A-Za-z0-9][A-Za-z0-9 ._()&,+’'\x2d]{0,175}\.(pdf|txt|htm|html|xml|docx)$~iuD",$file)) continue;
        $label=static fn(int $i):string=>mb_substr(trim($cells->item($i)->textContent),0,180);
        if ($label(1)==='') continue;
        $items[$file]=['title'=>$label(1),'document_url'=>'https://nounupdate.com/'.$directory.'/'.rawurlencode($file),
            'exam'=>$tma?'':$label(2),'period'=>$tma?'':$label(3)];
        if (count($items)>=100) break;
    }
    return array_values($items);
}

function nu_archive_search(string $code, bool $tma): array {
    if (!function_exists('curl_init')) throw new NuFailure(503,'ARCHIVE_UNAVAILABLE','The document catalogue is temporarily unavailable.');
    $url='https://nounupdate.com/'.($tma?'tma-archives.php':'past_question.php');
    $ch=curl_init($url);
    $body='';
    curl_setopt_array($ch,[
        CURLOPT_POST=>true,CURLOPT_POSTFIELDS=>http_build_query(['input'=>$code]),
        CURLOPT_HTTPHEADER=>['X-Requested-With: XMLHttpRequest','Content-Type: application/x-www-form-urlencoded'],
        CURLOPT_USERAGENT=>'NOUNUpdateMobile/Catalogue',
        CURLOPT_CONNECTTIMEOUT=>3,CURLOPT_TIMEOUT=>7,CURLOPT_FOLLOWLOCATION=>false,CURLOPT_PROTOCOLS=>CURLPROTO_HTTPS,
        CURLOPT_WRITEFUNCTION=>static function($ch,string $part) use (&$body): int {
            if (strlen($body)+strlen($part)>350000) return 0;
            $body.=$part;
            return strlen($part);
        },
    ]);
    $ok=curl_exec($ch);
    $status=(int)curl_getinfo($ch,CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    if ($ok!==true||$status!==200||trim($body)==='') {
        throw new NuFailure(503,'ARCHIVE_UNAVAILABLE','The website document catalogue could not be reached.');
    }
    return nu_archive_parse($body,$tma);
}
