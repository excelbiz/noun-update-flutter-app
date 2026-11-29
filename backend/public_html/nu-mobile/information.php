<?php
declare(strict_types=1);

/** Native screens, with an optional operator-approved private override. */
function nu_native_information(array $config, string $id): array {
    $allowed=['about','about-noun','support','faqs','privacy-policy','terms-of-use','editorial-policy','corrections','sources','advertising'];
    if(!in_array($id,$allowed,true))throw new NuFailure(404,'NOT_FOUND','This information page does not exist.');
    $path=$config['native_information_file']??null;
    $web=realpath($config['root']??'') ?: null;
    $private=is_string($path)?realpath($path):false;
    $paths=[];
    if($private&&(!$web||!str_starts_with($private,$web.DIRECTORY_SEPARATOR)))$paths[]=$private;
    $paths[]=__DIR__.'/information.default.json';
    // A source checkout has the same canonical copy in the Flutter bundle.
    $paths[]=dirname(__DIR__,3).'/assets/data/information.json';
    foreach ($paths as $file) {
        if (!is_file($file)||!is_readable($file)) continue;
        $raw=file_get_contents($file,false,null,0,524289);
        if($raw===false||strlen($raw)>524288)continue;
        try{$pages=json_decode($raw,true,16,JSON_THROW_ON_ERROR);}catch(JsonException){continue;}
        $doc=$pages[$id]??null;
        if(!is_array($doc)||!is_string($doc['title']??null)||trim($doc['title'])===''||
            !is_array($doc['sections']??null)||$doc['sections']===[])continue;
        $sections=[];
        foreach($doc['sections'] as $section){
            if(!is_array($section)||!is_string($section['text']??null)||trim($section['text'])==='')continue 2;
            $sections[]=['heading'=>is_string($section['heading']??null)?$section['heading']:'','text'=>$section['text']];
        }
        return ['title'=>$doc['title'],'updated_at'=>is_string($doc['updated_at']??null)?$doc['updated_at']:null,
            'source_url'=>is_string($doc['source_url']??null)?$doc['source_url']:null,'sections'=>$sections];
    }
    throw new NuFailure(503,'NATIVE_CONTENT_UNAVAILABLE','This page has not yet been published for the app.');
}
