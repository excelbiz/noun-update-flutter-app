<?php
declare(strict_types=1);

/** Shared public catalogue. No remote fetch, media URL extraction or credentials. */
function nu_yt_categories(): array {
    return ['coursevideo'=>'Course lectures', 'nounyoutube'=>'NOUN Update videos', 'podcast'=>'Video podcasts'];
}
function nu_yt_id(mixed $raw): string {
    if (!is_string($raw) || strlen($raw)>5000) throw new InvalidArgumentException('Paste a YouTube video URL, video ID or iframe embed.');
    $url=trim($raw);
    if (preg_match('/^[A-Za-z0-9_-]{11}$/D',$url)) return $url;
    // Accept a pasted iframe only as an input format. It is never rendered or stored.
    if (preg_match('/<iframe\b[^>]*\s+src\s*=\s*(["\x27])([^"\x27]+)\1/i',$url,$m))
        $url=html_entity_decode($m[2],ENT_QUOTES|ENT_HTML5,'UTF-8');
    $url=trim($url);
    if (str_starts_with($url,'//')) $url='https:'.$url;
    $p=parse_url($url);
    if (!is_array($p) || !in_array(strtolower((string)($p['scheme']??'')),['https','http'],true)
        || isset($p['user']) || isset($p['pass']) || isset($p['port'])) throw new InvalidArgumentException('Use an official YouTube video or embed URL.');
    $host=strtolower((string)($p['host']??''));$path=trim((string)($p['path']??''),'/');$id=null;
    if ($host==='youtu.be' && preg_match('/^[A-Za-z0-9_-]{11}$/D',$path)) $id=$path;
    elseif (in_array($host,['youtube.com','www.youtube.com','m.youtube.com','youtube-nocookie.com','www.youtube-nocookie.com'],true)) {
        if ($path==='watch' && in_array($host,['youtube.com','www.youtube.com','m.youtube.com'],true)) {
            parse_str((string)($p['query']??''),$query);$id=$query['v']??null;
        } elseif (preg_match('#^(?:embed|shorts|live)/([A-Za-z0-9_-]{11})$#D',$path,$m)) $id=$m[1];
    }
    if (!is_string($id)||!preg_match('/^[A-Za-z0-9_-]{11}$/D',$id))
        throw new InvalidArgumentException('A valid individual YouTube video is required, not a channel or playlist.');
    return $id;
}
function nu_yt_embed(string $id): string {
    if (!preg_match('/^[A-Za-z0-9_-]{11}$/D',$id)) throw new InvalidArgumentException('Invalid video ID.');
    return 'https://www.youtube.com/embed/'.$id.'?playsinline=1&autoplay=0';
}
function nu_yt_watch(string $id): string {
    if (!preg_match('/^[A-Za-z0-9_-]{11}$/D',$id)) throw new InvalidArgumentException('Invalid video ID.');
    return 'https://www.youtube.com/watch?v='.$id;
}
function nu_yt_thumb(string $id): string {
    if (!preg_match('/^[A-Za-z0-9_-]{11}$/D',$id)) throw new InvalidArgumentException('Invalid video ID.');
    return 'https://i.ytimg.com/vi/'.$id.'/mqdefault.jpg';
}
function nu_yt_stmt(PDO $db,string $sql,array $args=[]): PDOStatement {
    $s=$db->prepare($sql);if(!$s||!$s->execute($args)) throw new RuntimeException('Catalogue query failed.');return $s;
}
function nu_yt_text(mixed $v,int $max,bool $required=false): string {
    if (!is_string($v)) throw new InvalidArgumentException('Invalid text field.');
    $v=trim($v);
    if (($required&&$v==='')||strlen($v)>$max||!preg_match('//u',$v)) throw new InvalidArgumentException('Check the title, description or course code length.');
    return $v;
}
function nu_yt_int(mixed $v,int $min=1,int $max=999999999): int {
    if (!is_int($v)&&!is_string($v)) throw new InvalidArgumentException('Invalid number.');
    $i=filter_var($v,FILTER_VALIDATE_INT,['options'=>['min_range'=>$min,'max_range'=>$max]]);
    if ($i===false) throw new InvalidArgumentException('Enter a valid number.');
    return $i;
}
function nu_yt_course(mixed $raw,bool $required=false): ?string {
    $course=strtoupper(nu_yt_text($raw??'',16,$required));
    if ($course==='') return null;
    if (!preg_match('/^[A-Z]{2,8}[0-9]{3,4}$/D',$course)) throw new InvalidArgumentException('Enter a valid course code, e.g. PHS401.');
    return $course;
}
function nu_yt_select(PDO $db,int $id): ?array {
    $r=nu_yt_stmt($db,'SELECT * FROM nu_youtube_catalog WHERE id=?',[$id])->fetch(PDO::FETCH_ASSOC);
    return $r?:null;
}
function nu_yt_save(PDO $db,array $values,string $actor,?int $editId): int {
    $id=nu_yt_id($values['youtube_link']??null);
    $cat=$values['category']??null;
    if (!is_string($cat)||!array_key_exists($cat,nu_yt_categories())) throw new InvalidArgumentException('Choose a valid category.');
    $title=nu_yt_text($values['title']??'',240,true);
    $caption=nu_yt_text($values['caption']??'',1000);
    $course=nu_yt_course($values['course_code']??'', $cat==='coursevideo');
    $mod=null;$unit=null;
    if ($cat==='coursevideo') {
        $mod=nu_yt_int($values['module_number']??'',1,999);
        $unit=nu_yt_int($values['unit_number']??'',1,999);
    } else $course=null;
    // Explicit flags: publication is independent of membership or account status.
    $published=($values['published']??'')==='1'?1:0;
    $web=($values['website_enabled']??'')==='1'?1:0;
    $mobile=($values['mobile_enabled']??'')==='1'?1:0;
    if ($published&&!$web&&!$mobile) throw new InvalidArgumentException('Select Website, Mobile app, or both before publishing.');
    $actor=substr($actor,0,80);
    $db->beginTransaction();
    try {
        $existing=nu_yt_stmt($db,'SELECT id FROM nu_youtube_catalog WHERE youtube_id=?',[$id])->fetchColumn();
        if ($existing!==false && (int)$existing!==$editId) throw new InvalidArgumentException('This YouTube video is already in the catalogue (ID '.(int)$existing.'). Edit its existing entry.');
        $args=[$id,$cat,$course,$mod,$unit,$title,$caption,$web,$mobile,$published];
        if ($editId!==null) {
            if (!nu_yt_select($db,$editId)) throw new InvalidArgumentException('Video entry not found.');
            nu_yt_stmt($db,'UPDATE nu_youtube_catalog SET youtube_id=?,category=?,course_code=?,module_number=?,unit_number=?,title=?,caption=?,website_enabled=?,mobile_enabled=?,published=?,updated_by=?,updated_at=UTC_TIMESTAMP() WHERE id=?',
                [...$args,$actor,$editId]);
            $result=$editId;
        } else {
            nu_yt_stmt($db,'INSERT INTO nu_youtube_catalog(youtube_id,category,course_code,module_number,unit_number,title,caption,website_enabled,mobile_enabled,published,created_by,updated_by) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)',
                [...$args,$actor,$actor]);
            $result=(int)$db->lastInsertId();
        }
        $db->commit();return $result;
    } catch(Throwable $e) {
        if ($db->inTransaction()) $db->rollBack();
        if ($e instanceof PDOException && (int)($e->errorInfo[1]??0)===1062) throw new InvalidArgumentException('This YouTube video already exists. Search and edit its entry.');
        throw $e;
    }
}
function nu_yt_publish(PDO $db,int $id,bool $visible,string $actor): void {
    // Recheck flags in the UPDATE so concurrent edits cannot publish to neither surface.
    $s=nu_yt_stmt($db,'UPDATE nu_youtube_catalog SET published=?,updated_by=?,updated_at=UTC_TIMESTAMP() WHERE id=?'.($visible?' AND (website_enabled=1 OR mobile_enabled=1)':''),
      [(int)$visible,substr($actor,0,80),$id]);
    if (!$s->rowCount()) {
        $r=nu_yt_select($db,$id);
        if (!$r) throw new InvalidArgumentException('Video not found.');
        if ($visible && !(int)$r['website_enabled'] && !(int)$r['mobile_enabled']) throw new InvalidArgumentException('Edit this draft and select a destination first.');
    }
}
function nu_yt_filter(array $input): array {
    $category=is_string($input['category']??null)?$input['category']:'';
    if ($category!==''&&!array_key_exists($category,nu_yt_categories())) throw new InvalidArgumentException('Invalid category.');
    $course=nu_yt_course($input['course']??'');
    $q=nu_yt_text($input['q']??'',100);
    $page=nu_yt_int($input['page']??'1',1,10000);
    return ['category'=>$category,'course'=>$course??'','q'=>$q,'page'=>$page];
}
function nu_yt_surface(string $surface): string {
    // SQL identifiers are hardcoded, never from request text.
    return match($surface){
        'website'=>'published=1 AND website_enabled=1',
        'mobile'=>'published=1 AND mobile_enabled=1',
        'admin'=>'1=1',
        default=>throw new InvalidArgumentException('Invalid catalogue destination.')
    };
}
function nu_yt_list(PDO $db,string $surface,array $input,int $limit=24): array {
    $f=nu_yt_filter($input);
    $where=[nu_yt_surface($surface)];$args=[];
    if ($f['category']!=='') {$where[]='category=?';$args[]=$f['category'];}
    if ($f['course']!=='') {$where[]='course_code=?';$args[]=$f['course'];}
    if ($f['q']!=='') {
        $needle='%'.str_replace(['!','%','_'],['!!','!%','!_'],$f['q']).'%';
        $where[]="(title LIKE ? ESCAPE '!' OR course_code LIKE ? ESCAPE '!' OR youtube_id=?)";array_push($args,$needle,$needle,$f['q']);
    }
    $limit=max(1,min(48,$limit));$offset=($f['page']-1)*$limit;
    $columns='id,youtube_id,category,course_code,module_number,unit_number,title,caption';
    if ($surface==='admin') $columns.=',published,website_enabled,mobile_enabled,updated_at';
    $order=$f['course']!==''?'module_number ASC,unit_number ASC,id ASC':'id DESC';
    $rows=nu_yt_stmt($db,'SELECT '.$columns.' FROM nu_youtube_catalog WHERE '.implode(' AND ',$where).' ORDER BY '.$order.' LIMIT '.($limit+1).' OFFSET '.$offset,$args)->fetchAll(PDO::FETCH_ASSOC);
    $more=count($rows)>$limit;
    if ($more) array_pop($rows);
    return ['items'=>$rows,'page'=>$f['page'],'has_more'=>$more && $f['page']<10000,'filters'=>$f];
}
function nu_yt_public_item(PDO $db,int $id,string $surface): ?array {
    if ($surface==='admin') throw new InvalidArgumentException('Public surface required.');
    $row=nu_yt_stmt($db,'SELECT id,youtube_id,category,course_code,module_number,unit_number,title,caption FROM nu_youtube_catalog WHERE id=? AND '.nu_yt_surface($surface),[$id])->fetch(PDO::FETCH_ASSOC);
    return $row?:null;
}
function nu_yt_label(array $r): string {
    if ($r['category']==='coursevideo') return $r['course_code'].' · Module '.$r['module_number'].' · Unit '.$r['unit_number'];
    return nu_yt_categories()[$r['category']]??'Video';
}
function nu_yt_e(mixed $v): string {return htmlspecialchars((string)$v,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8');}
