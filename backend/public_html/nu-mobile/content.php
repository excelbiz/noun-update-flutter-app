<?php
declare(strict_types=1);

require_once __DIR__.'/academic/classification.php';

function nu_pas_label(mixed $label): bool {
    return is_string($label)&&(bool)preg_match('/\bpas\b/i',$label);
}

function nu_services(array $config): array {
    $items=json_decode((string)file_get_contents(__DIR__.'/services.json'),true,512,JSON_THROW_ON_ERROR);
    $enabled=[];$seen=[];
    foreach($items as $item){
        if(($item['enabled']??true)!==true)continue;
        $id=(string)($item['id']??'');
        if($id===''||isset($seen[$id])||preg_match('/^pas(?:$|[-_])/iD',$id))continue;
        $seen[$id]=true;
        $item['url']=$config['site_url'].$item['path'];
        $enabled[]=$item;
    }
    return $enabled;
}
function nu_content_map(): array {
    return [
        'news'=>['table'=>'news_upload','images'=>'/latestnews_images/','url'=>'/news/','id'=>'id'],
        'guides'=>['table'=>'guides_upload','images'=>'','url'=>'/guides/','id'=>'id'],
        'scholarships'=>['table'=>'scholarship_upload','images'=>'/scholarship_images/','url'=>'/scholarships?b=','id'=>'ref_id'],
        'career'=>['table'=>'career_posts','images'=>'/career_upload/','url'=>'/career-hub?b=','id'=>'ref_id'],
        'blog'=>['table'=>'blog_upload','images'=>'/blog_images/','url'=>'/blog?b=','id'=>'ref_id'],
    ];
}
function nu_text(string $html): string {
    $html=preg_replace('#<(script|style)\b[^>]*>.*?</\1>#is','',$html)??'';
    $html=preg_replace('#</t[dh]>#i',' ',$html)??'';
    $html=preg_replace('#</(?:p|div|h[1-6]|li|tr|caption)>|<br\s*/?>#i',"\n\n",$html)??'';
    return trim(html_entity_decode(strip_tags($html),ENT_QUOTES|ENT_HTML5,'UTF-8'));
}
function nu_post_image(string $source,string $site): ?string {
    $source=trim($source);
    if($source===''||str_starts_with($source,'//'))return null;
    if(!preg_match('#^https?://#i',$source)){
        if(str_contains($source,':'))return null;
        $source=$site.'/'.ltrim($source,'./');
    }
    $url=parse_url($source);
    $host=strtolower((string)($url['host']??''));
    $main=strtolower((string)parse_url($site,PHP_URL_HOST));
    if(!is_array($url)||$main===''||!in_array($host,[$main,'www.'.$main],true)
        ||isset($url['port'])||isset($url['user'])||isset($url['pass']))return null;
    return 'https://'.$host.($url['path']??'/').(isset($url['query'])?'?'.$url['query']:'');
}

function nu_post_href(string $value): ?string {
    $value=trim($value);
    if($value===''||strlen($value)>4096||preg_match('/[\x00-\x1F\x7F\\\\]/',$value))return null;
    $url=parse_url($value);
    if(!is_array($url)||isset($url['user'])||isset($url['pass']))return null;
    if(isset($url['scheme'])
        && (!in_array(strtolower($url['scheme']),['http','https'],true)||empty($url['host'])))return null;
    return $value;
}

function nu_post_blocks(string $html,string $site): array {
    if($html===''||strlen($html)>400000||!class_exists(DOMDocument::class))return [];
    $doc=new DOMDocument();
    if(!@$doc->loadHTML('<?xml encoding="UTF-8">'.$html,LIBXML_NONET|LIBXML_NOERROR|LIBXML_NOWARNING))return [];
    $root=$doc->getElementsByTagName('body')->item(0);
    if(!$root)return [];
    $blocks=[];
    $runs=[];
    $append=static function(string $text,array $format)use(&$runs):void{
        $text=preg_replace('/[\x{00a0}\t\r\n ]+/u',' ',$text)??$text;
        if($text==='')return;
        $last=array_key_last($runs);
        if($last!==null&&str_ends_with($runs[$last]['text'],' '))$text=ltrim($text,' ');
        if($text==='')return;
        if($last!==null&&array_diff_key($runs[$last],['text'=>true])===$format){
            $runs[$last]['text'].=$text;
        }else{
            $runs[]=['text'=>$text]+$format;
        }
    };
    $takeRuns=static function()use(&$runs):array{
        while($runs&&trim($runs[0]['text'])==='')array_shift($runs);
        while($runs&&trim($runs[array_key_last($runs)]['text'])==='')array_pop($runs);
        if($runs){
            $runs[0]['text']=ltrim($runs[0]['text']);
            $last=array_key_last($runs);
            $runs[$last]['text']=rtrim($runs[$last]['text']);
        }
        $result=$runs;
        $runs=[];
        return $result;
    };
    $flush=static function(string $type='paragraph')use(&$blocks,$takeRuns):void{
        $runs=$takeRuns();
        if($runs&&count($blocks)<120){
            $legacyText=($type==='bullet'?'• ':'').implode('',array_column($runs,'text'));
            $blocks[]=['type'=>$type,'text'=>$legacyText,'runs'=>$runs];
        }
    };
    $walk=static function(DOMNode $node,array $format=[],string $block='paragraph',bool $inCell=false)
        use(&$walk,&$blocks,&$runs,$site,$append,$flush,$takeRuns):void{
        if(!$inCell&&count($blocks)>=120)return;
        if($node instanceof DOMText){$append($node->nodeValue??'',$format);return;}
        if(!$node instanceof DOMElement)return;
        $tag=strtolower($node->tagName);
        if(in_array($tag,['script','style','iframe','object','noscript','template'],true))return;
        if($tag==='br'){$runs[]=['text'=>"\n"]+$format;return;}
        if($tag==='table'&&!$inCell){
            $flush($block);
            if(count($blocks)<120){
                $table=nu_post_table($node,static function(DOMElement $cell)use(&$walk,$takeRuns,$format):array{
                    foreach($cell->childNodes as $child)$walk($child,$format,'paragraph',true);
                    $runs=$takeRuns();
                    return ['text'=>implode('',array_column($runs,'text')),'runs'=>$runs];
                });
                if($table!==null)$blocks[]=$table;
            }
            return;
        }
        if($tag==='img'){
            if($inCell){$append($node->getAttribute('alt'),$format);return;}
            $image=nu_post_image($node->getAttribute('src')?:$node->getAttribute('data-src'),$site);
            if($image!==null){
                $flush($block);
                if(count($blocks)<120)$blocks[]=['type'=>'image','url'=>$image,
                    'text'=>trim($node->getAttribute('alt'))]+array_intersect_key($format,['href'=>true]);
            }
            return;
        }
        if($tag==='a'&&($href=nu_post_href($node->getAttribute('href')))!==null)$format['href']=$href;
        if(in_array($tag,['strong','b'],true))$format['bold']=true;
        if(in_array($tag,['em','i'],true))$format['italic']=true;
        $type=match($tag){
            'h1','h2','h3','h4','h5','h6'=>'heading',
            'li'=>'bullet','blockquote'=>'quote','figcaption'=>'caption',
            'p','div','article','section','figure','ol','ul'=>$block,
            default=>null,
        };
        if($inCell){
            if($type!==null&&$runs)$runs[]=['text'=>"\n"]+$format;
            foreach($node->childNodes as $child)$walk($child,$format,$block,true);
            if($type!==null||in_array($tag,['td','th','tr'],true))$runs[]=['text'=>"\n"]+$format;
            return;
        }
        if($type!==null)$flush($block);
        foreach($node->childNodes as $child)$walk($child,$format,$type??$block);
        if($type!==null)$flush($type);
    };
    foreach($root->childNodes as $child)$walk($child);
    $flush();
    return $blocks;
}

function nu_post_table(DOMElement $table,Closure $content): ?array {
    $caption=[];
    foreach($table->childNodes as $child){
        if($child instanceof DOMElement&&$child->tagName==='caption'){
            $caption=$content($child);
            break;
        }
    }

    $rows=[];
    foreach($table->getElementsByTagName('tr') as $row){
        $parent=$row->parentNode;
        $inHeader=$parent instanceof DOMElement&&$parent->tagName==='thead';
        if($parent instanceof DOMElement&&in_array($parent->tagName,['thead','tbody','tfoot'],true))$parent=$parent->parentNode;
        if(!$parent?->isSameNode($table))continue;
        $cells=[];
        foreach($row->childNodes as $cell){
            if(!$cell instanceof DOMElement||!in_array($cell->tagName,['th','td'],true))continue;
            $cells[]=$content($cell)+[
                'header'=>$inHeader||$cell->tagName==='th',
                'colspan'=>max(1,min(30,(int)$cell->getAttribute('colspan'))),
                'rowspan'=>max(1,min(400,(int)$cell->getAttribute('rowspan'))),
            ];
        }
        if($cells)$rows[]=$cells;
    }
    if(!$rows)return null;
    $lines=array_map(static fn(array $row):string=>implode(' | ',array_column($row,'text')),$rows);
    return ['type'=>'table','caption'=>$caption,'rows'=>$rows,
        'text'=>trim(($caption['text']??'')."\n".implode("\n",$lines))];
}

function nu_posts(PDO $db,array $config,string $category,int $page=1,?int $id=null): array {
    $map=nu_content_map();
    if(!isset($map[$category]))throw new NuFailure(404,'NOT_FOUND','Content category not found.');
    $m=$map[$category]; $table=$m['table'];
    $columns=$db->query('SHOW COLUMNS FROM `'.$table.'`')->fetchAll(PDO::FETCH_COLUMN);
    // Suppress announcements titled as PAS updates in the mobile feeds and detail route.
    $where=["LOWER(COALESCE(title,'')) NOT REGEXP '(^|[^[:alnum:]])pas([^[:alnum:]]|$)'"];
    $args=[];
    // Legacy Power Space inserts publish immediately. If a publication control
    // exists, honour it; NEVER expose a draft merely because it has a row ID.
    if(in_array('status',$columns,true))$where[]="LOWER(status) IN ('published','publish','active','1')";
    if(in_array('is_published',$columns,true))$where[]='is_published=1';
    if(in_array('published_at',$columns,true))$where[]='published_at IS NOT NULL AND published_at<=NOW()';
    if(in_array('deleted_at',$columns,true))$where[]='deleted_at IS NULL';
    if($id!==null){$where[]='id=?';$args[]=$id;}
    $page=max(1,min(10000,$page));$limit=$id===null?21:1;$offset=$id===null?($page-1)*20:0;
    $s=$db->prepare('SELECT * FROM `'.$table.'` WHERE '.implode(' AND ',$where).' ORDER BY id DESC LIMIT '.$limit.' OFFSET '.$offset);
    $s->execute($args);$rows=$s->fetchAll();$more=count($rows)>20;$items=[];
    foreach(array_slice($rows,0,20) as $r){
        $html=(string)($r['message']??'');$text=nu_text($html);$image=null;
        if($m['images']!==''&&!empty($r['imagepath']))$image=$config['site_url'].$m['images'].rawurlencode(basename($r['imagepath']));
        $items[]=['id'=>(int)$r['id'],'category'=>$category,'title'=>nu_text((string)$r['title']),
            'excerpt'=>mb_substr($text,0,220),'content_text'=>$id===null?null:$text,'image_url'=>$image,
            'published_at'=>(string)($r['published_at']??$r['upload_date']??''),
            'url'=>$config['site_url'].$m['url'].rawurlencode((string)$r[$m['id']])];
        if($id!==null)$items[array_key_last($items)]['body_blocks']=nu_post_blocks($html,$config['site_url']);
    }
    if($id!==null){if(!$items)throw new NuFailure(404,'NOT_FOUND','This article is unavailable.');return $items[0];}
    return ['items'=>$items,'page'=>$page,'has_more'=>$more];
}
function nu_exam_catalogue(PDO $db,string $q,int $page): array {
    $page=max(1,min(10000,$page));$q=mb_substr($q,0,100);
    $s=$db->prepare('SELECT id,name,price FROM files WHERE name LIKE ? ORDER BY id DESC LIMIT 21 OFFSET '.(($page-1)*20));
    $s->execute(['%'.$q.'%']);$rows=$s->fetchAll();$items=[];
    foreach(array_slice($rows,0,20) as $r){
        $items[]=['id'=>(int)$r['id'],'name'=>$r['name'],'price_kobo'=>nu_money_to_kobo($r['price'])];
    }
    return ['items'=>$items,'page'=>$page,'has_more'=>count($rows)>20,'service'=>'exam-summary'];
}

function nu_academic_period(?DateTimeInterface $date=null): string {
    $when=$date??new DateTimeImmutable('now',new DateTimeZone('Africa/Lagos'));
    return $when->format('Y').'_'.(((int)$when->format('n')<=6)?'1':'2');
}
function nu_timetable_code(string $value): string {
    return strtoupper(str_replace(' ','',trim($value)));
}
function nu_timetable_assessment(array $components): array {
    $resolved=array_values(array_filter($components,static fn($c)=>$c['format']!=='pending'));
    // The legacy register does not identify the component for a course with
    // several assessments. A row must not be labelled as one of them by guess.
    $component=count($components)===1?($resolved[0]??null):null;
    $format=$component['format']??'pending';
    return ['exam_type'=>match($format){
        'e_exam'=>'CBT','pop'=>'POP','laboratory_practical','computer_practical','field_practical','clinical_practical'=>'Practical',
        default=>'Pending verification',
    },'assessment_format'=>$format,
        'classification_status'=>$component['status']??(
            in_array('conflict',array_column($components,'status'),true)?'conflict':'pending'),
        'schedule_scope'=>'general'];
}
function nu_timetable_datetime(string $rawDate,string $rawTime): ?DateTimeImmutable {
    if(trim($rawDate)===''||trim($rawTime)==='')return null;
    $zone=new DateTimeZone('Africa/Lagos');
    $date=trim(preg_replace('/(\d+)(st|nd|rd|th)\b/i','$1',$rawDate)??$rawDate);
    $date=preg_replace('/,\s*(?=\d{4})/',' ',$date)??$date;
    $weekday=null;
    if(preg_match('/^([a-z]+),?\s+(?=\d)/i',$date,$match)){
        $weekday=strtolower($match[1]);$date=substr($date,strlen($match[0]));
    }
    $time=strtolower(str_replace('.',':',trim($rawTime)));
    $time=preg_replace('/\s+/','',$time)??$time;
    $time=preg_replace('/^(\d{1,2})(am|pm)$/D','$1:00 $2',$time)??$time;
    $time=preg_replace('/^(\d{1,2}:\d{2})(am|pm)$/D','$1 $2',$time)??$time;
    foreach(['Y-m-d','j F Y','j M Y'] as $dateFormat){
        foreach(['g:i a','H:i:s','H:i'] as $timeFormat){
            $dt=DateTimeImmutable::createFromFormat('!'.$dateFormat.' '.$timeFormat,$date.' '.$time,$zone);
            $errors=DateTimeImmutable::getLastErrors();
            if(!$dt||$errors!==false)continue;
            if($weekday!==null&&!in_array($weekday,[strtolower($dt->format('l')),strtolower($dt->format('D'))],true))return null;
            return $dt;
        }
    }
    return null;
}
function nu_timetable_faculties(string $period): array {
    // Source: NOUN Update's approved 2026_2 faculty batch timetable package.
    // No mapping is inferred for any other semester.
    if($period!=='2026_2')return [];
    return [
        'arts'=>['label'=>'Faculty of Arts','batch'=>'A'],
        'computing'=>['label'=>'Faculty of Computing','batch'=>'A'],
        'education'=>['label'=>'Faculty of Education','batch'=>'A'],
        'management'=>['label'=>'Faculty of Management Sciences','batch'=>'A'],
        'agriculture'=>['label'=>'Faculty of Agricultural Sciences','batch'=>'B'],
        'health'=>['label'=>'Faculty of Health Sciences','batch'=>'B'],
        'law'=>['label'=>'Faculty of Law','batch'=>'B'],
        'sciences'=>['label'=>'Faculty of Sciences','batch'=>'B'],
        'social'=>['label'=>'Faculty of Social Sciences','batch'=>'B'],
    ];
}

function nu_timetable(PDO $db,string $rawCourses,string $faculty='',?DateTimeImmutable $now=null,
    ?NuAcademicRulebook $rulebook=null,string $programme='',string $semester='',
    bool $legacyBatchAliases=true): array {
    $now=$now??new DateTimeImmutable('now',new DateTimeZone('Africa/Lagos'));
    $currentPeriod=$semester!==''?$semester:nu_academic_period($now);
    // Only rows explicitly labelled Batch A or Batch B in this old import
    // can match a registered code without the timetable's batch suffix.
    $legacyBatchAliases=$legacyBatchAliases&&$currentPeriod==='2026_2';
    $faculties=$legacyBatchAliases?nu_timetable_faculties($currentPeriod):[];
    $faculty=strtolower(trim($faculty));
    $facultyId=null;
    foreach($faculties as $id=>$option){
        if($faculty===$id||$faculty===strtolower($option['label'])||$faculty===strtolower(substr($option['label'],11))){
            $facultyId=$id;break;
        }
    }
    $batch=$facultyId===null?null:$faculties[$facultyId]['batch'];
    $pieces=preg_split('/[,\s]+/',strtoupper($rawCourses),-1,PREG_SPLIT_NO_EMPTY)?:[];
    $codes=[];
    foreach($pieces as $piece){
        $code=nu_exact_course_code($piece);
        if($code===null)throw new NuFailure(422,'INVALID_COURSE','Use valid course codes such as CIT411.');
        if(!in_array($code,$codes,true))$codes[]=$code;
        if(count($codes)>60)throw new NuFailure(422,'TOO_MANY_COURSES','A maximum of 60 registered courses can be checked at once.');
    }
    if(!$codes)throw new NuFailure(422,'COURSES_REQUIRED','Add at least one registered course to generate your timetable.');

    $candidates=array_fill_keys($codes,true);
    if($legacyBatchAliases){
        foreach($codes as $code){
            if(preg_match('/-[AB]$/D',$code))continue;
            $candidates[$code.'-A']=true;
            $candidates[$code.'-B']=true;
        }
    }
    $components=[];
    if($rulebook!==null){
        $lookup=$rulebook->lookup(array_keys($candidates),$currentPeriod,$programme,$facultyId===null?$faculty:
            NuAssessmentClassifier::context($faculties[$facultyId]['label']));
        foreach($lookup['items'] as $item)$components[$item['course_code']]=$item['components'];
    }
    $placeholders=implode(',',array_fill(0,count($candidates),'?'));
    $sql="SELECT `day`,`course_code`,`course_title`,`date`,`time`,
              CASE
                WHEN `day` REGEXP '^Day[[:space:]]+[0-9]+$' THEN CAST(SUBSTRING_INDEX(`day`, ' ', -1) AS UNSIGNED)
                WHEN `day` REGEXP '^[0-9]+$' THEN CAST(`day` AS UNSIGNED)
                ELSE 9999
              END AS sortable_day
          FROM personalized_timetable
          WHERE UPPER(REPLACE(`course_code`, ' ', '')) IN ($placeholders)
          ORDER BY sortable_day ASC, course_code ASC";
    $stmt=$db->prepare($sql);$stmt->execute(array_keys($candidates));$rows=$stmt->fetchAll();

    $items=[];$sourcePeriods=[];$next=null;$matched=[];$batchRequired=[];$seen=[];
    foreach($rows as $row){
        $stored=nu_timetable_code((string)$row['course_code']);
        $dt=nu_timetable_datetime((string)($row['date']??''),(string)($row['time']??''));
        $period=$dt?nu_academic_period($dt):null;
        $title=trim((string)$row['course_title']);
        $isBatch=$legacyBatchAliases&&preg_match('/^(.+)-([AB])$/D',$stored,$batchCode)
            &&preg_match('/\bBatch\s+'.$batchCode[2].'\s*$/iD',$title);
        $registered=null;
        foreach($codes as $code){
            if($stored!==$code&&(!$isBatch||$batchCode[1]!==$code))continue;
            if($isBatch){
                if($batch===null||$period!==$currentPeriod){$batchRequired[$code]=true;continue;}
                if($batchCode[2]!==$batch)continue;
            }
            if($code===$stored||$registered===null)$registered=$code;
            $matched[$code]=true;
        }
        if($registered===null)continue;
        $matched[$registered]=true;
        $rowKey=json_encode([$stored,$row['date'],$row['time'],$row['day']]);
        if(isset($seen[$rowKey]))continue;
        $seen[$rowKey]=true;
        if($period!==null)$sourcePeriods[$period]=($sourcePeriods[$period]??0)+1;
        $item=[
            'course_code'=>$stored,
            'registered_course_code'=>$registered,
            'course_title'=>$title,
            'day'=>trim((string)($row['day']??'')),
            'date'=>trim((string)($row['date']??'')),
            'time'=>trim((string)($row['time']??'')),
            ...nu_timetable_assessment($period===$currentPeriod?($components[$isBatch?$stored:$registered]??[]):[]),
            'exam_datetime'=>$dt? $dt->format(DATE_ATOM):null,
            'is_past'=>$dt? $dt<$now:false,
        ];
        $items[]=$item;
        if($dt!==null&&$dt>=$now){
            if($next===null||$dt<new DateTimeImmutable((string)$next['exam_datetime']))$next=$item;
        }
    }
    usort($items,function(array $a,array $b):int{
        if($a['exam_datetime']===null&&$b['exam_datetime']===null)return strcmp($a['course_code'],$b['course_code']);
        if($a['exam_datetime']===null)return 1;
        if($b['exam_datetime']===null)return -1;
        return strcmp($a['exam_datetime'],$b['exam_datetime']);
    });
    if($next===null){foreach($items as $item){if($item['exam_datetime']!==null&&!$item['is_past']){$next=$item;break;}}}
    $missing=array_values(array_filter($codes,fn(string $code):bool=>!isset($matched[$code])));
    arsort($sourcePeriods);$sourcePeriod=$sourcePeriods?array_key_first($sourcePeriods):null;
    $periodMismatch=(bool)array_diff(array_keys($sourcePeriods),[$currentPeriod]);
    if($periodMismatch)$next=null;
    return [
        'current_period'=>$currentPeriod,
        'source_period'=>$sourcePeriod,
        'period_mismatch'=>$periodMismatch,
        'faculty_options'=>array_map(fn($id,$entry)=>['id'=>$id,'label'=>$entry['label']],array_keys($faculties),$faculties),
        'faculty_id'=>$facultyId,
        'exam_batch'=>$batch,
        'batch_unresolved_courses'=>array_values(array_filter($missing,fn($code)=>isset($batchRequired[$code]))),
        'items'=>$items,
        'missing_courses'=>$missing,
        'next_exam'=>$next,
        'generated_at'=>$now->format(DATE_ATOM),
    ];
}


/** General register of imported dates. Unlike the personalised view, no batch is inferred. */
function nu_general_timetable(PDO $db, string $query, int $page,
    ?NuAcademicRulebook $rulebook=null,string $semester=''): array {
    $page=max(1,min(100,$page));
    $query=strtoupper(trim($query));
    if($query!==''&&!preg_match('/^[A-Z0-9_-]{1,32}$/D',$query))
        throw new NuFailure(422,'INVALID_COURSE','Search by course code.');
    $stmt=$db->prepare("SELECT day,course_code,course_title,date,time FROM personalized_timetable
        WHERE UPPER(REPLACE(course_code,' ','')) LIKE ? ESCAPE '!'
        ORDER BY CASE WHEN day REGEXP '^Day[[:space:]]+[0-9]+$' THEN CAST(SUBSTRING_INDEX(day,' ', -1) AS UNSIGNED)
            WHEN day REGEXP '^[0-9]+$' THEN CAST(day AS UNSIGNED) ELSE 9999 END,course_code,date,time
        LIMIT 51 OFFSET ".(($page-1)*50));
    $stmt->execute(['%'.str_replace('_','!_',$query).'%']);
    $rows=$stmt->fetchAll(PDO::FETCH_ASSOC);
    $now=new DateTimeImmutable('now',new DateTimeZone('Africa/Lagos'));
    $items=[];$components=[];
    $activeSemester=$semester!==''?$semester:nu_academic_period($now);
    if($rulebook!==null){
        $codes=array_values(array_unique(array_map('nu_timetable_code',array_column($rows,'course_code'))));
        foreach($rulebook->lookup($codes,$activeSemester,'','')['items'] as $item)$components[$item['course_code']]=$item['components'];
    }
    foreach(array_slice($rows,0,50) as $row){
        $code=nu_timetable_code((string)$row['course_code']);
        $date=nu_timetable_datetime((string)$row['date'],(string)$row['time']);
        $items[]=['course_code'=>$code,'course_title'=>(string)$row['course_title'],
            'day'=>(string)$row['day'],'date'=>(string)$row['date'],'time'=>(string)$row['time'],
            ...nu_timetable_assessment($date&&nu_academic_period($date)===$activeSemester?($components[$code]??[]):[]),
            'exam_datetime'=>$date?$date->format(DATE_ATOM):null,
            'is_past'=>$date!==null&&$date<$now];
    }
    return ['items'=>$items,'page'=>$page,'has_more'=>count($rows)>50&&$page<100,
        'note'=>'Imported general timetable. Confirm your individual E-Examination assignment with NOUN.'];
}
