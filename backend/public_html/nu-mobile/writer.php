<?php
declare(strict_types=1);

/** Present the existing website inquiry form and its current estimate inputs. */
function nu_writer_config(): array {
    if (!function_exists('curl_init') || !class_exists(DOMDocument::class)) {
        throw new NuFailure(503,'WRITER_UNAVAILABLE','Project support could not load.');
    }
    $html='';
    $handle=curl_init('https://nounupdate.com/hire-project-writer.php');
    curl_setopt_array($handle,[
        CURLOPT_FOLLOWLOCATION=>false,CURLOPT_PROTOCOLS=>CURLPROTO_HTTPS,
        CURLOPT_CONNECTTIMEOUT=>3,CURLOPT_TIMEOUT=>7,
        CURLOPT_WRITEFUNCTION=>static function($curl,string $part)use(&$html):int{
            if(strlen($html)+strlen($part)>180000)return 0;
            $html.=$part;
            return strlen($part);
        },
    ]);
    $ok=curl_exec($handle);
    $status=(int)curl_getinfo($handle,CURLINFO_RESPONSE_CODE);
    curl_close($handle);
    if($ok!==true||$status!==200)throw new NuFailure(503,'WRITER_UNAVAILABLE','Project support could not load. Try again shortly.');
    return nu_writer_parse($html);
}

function nu_writer_parse(string $html): array {
    $doc=new DOMDocument();
    if(!@$doc->loadHTML('<?xml encoding="UTF-8">'.$html,LIBXML_NONET|LIBXML_NOERROR|LIBXML_NOWARNING)){
        throw new NuFailure(503,'WRITER_UNAVAILABLE','Project support could not load.');
    }
    $data=json_decode($doc->getElementById('nu-funnel-config')?->textContent??'',true,16);
    $contact=$data['whatsAppNumber']??null;
    if(!is_string($contact)||!preg_match('/^[1-9][0-9]{9,14}$/D',$contact)||($data['service']??null)!=='project'){
        throw new NuFailure(503,'WRITER_UNAVAILABLE','Project support details are temporarily unavailable.');
    }
    $pricing=[];
    foreach(['undergraduate','postgraduate'] as $level){
        $local=$data['local'][$level]??0;
        $rate=$data['international'][$level]['rate']??0;
        $minimum=$data['international'][$level]['minimum']??0;
        if(!is_int($local)||$local<1||!is_numeric($rate)||$rate<=0||!is_int($minimum)||$minimum<1){
            throw new NuFailure(503,'WRITER_UNAVAILABLE','Project support pricing is temporarily unavailable.');
        }
        $pricing[$level]=['local'=>$local,'rate'=>(float)$rate,'minimum'=>$minimum];
    }
    $lists=[];
    foreach(['faculty','support_scope'] as $select){
        $field=$doc->getElementById($select);
        if(!$field)throw new NuFailure(503,'WRITER_UNAVAILABLE','Project support options are temporarily unavailable.');
        $choices=[];
        foreach($field->getElementsByTagName('option') as $option){
            $key=trim($option->getAttribute('value'));
            $label=trim($option->textContent);
            if($key!==''&&$label!=='')$choices[]=['id'=>$key,'label'=>$label];
        }
        $lists[$select]=$choices;
    }
    return ['whatsapp'=>$contact,'pricing'=>$pricing,'faculties'=>$lists['faculty'],'scopes'=>$lists['support_scope']];
}
