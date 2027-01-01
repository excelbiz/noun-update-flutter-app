<?php
declare(strict_types=1);
require_once dirname(__DIR__).'/core.php';

function nu_media_config(): array {
    $file = getenv('NU_MEDIA_CONFIG_FILE') ?: dirname(__DIR__,3).'/noun-media-config.php';
    $real = realpath($file);
    $web = realpath(dirname(__DIR__,2));
    if (!$real) return [];
    if (!$web || $real === $web || str_starts_with($real,$web.DIRECTORY_SEPARATOR))
        throw new NuFailure(503,'MEDIA_CONFIG','Move the media configuration outside public_html.');
    $config = require $real;
    return is_array($config)?$config:[];
}
function nu_media_store(): string {
    $setting=(string)(nu_media_config()['image_dir']??'');
    $root=$setting!==''?realpath($setting):false;
    $web = realpath(dirname(__DIR__,2));
    if (!$root || !$web || !is_dir($root) || $root===$web || str_starts_with($root,$web.DIRECTORY_SEPARATOR))
        throw new NuFailure(503,'IMAGE_STORAGE','Configure the private mobile image directory.');
    return $root;
}
function nu_media_stmt(PDO $db,string $sql,array $args=[]): PDOStatement {
    $s=$db->prepare($sql);$s->execute($args);return $s;
}
function nu_media_text(mixed $value,int $limit,bool $required=true): string {
    $v=is_string($value)?trim($value):'';
    if (($required && $v==='') || strlen($v)>$limit || !preg_match('//u',$v))
        throw new InvalidArgumentException('Check the title or caption length.');
    return $v;
}
function nu_media_uid(mixed $uid): string {
    if (!is_string($uid)||!preg_match('/^[a-f0-9]{32}$/D',$uid))
        throw new InvalidArgumentException('Enter a valid Cloudflare Stream video UID.');
    return $uid;
}
function nu_media_id(mixed $id): int {
    $value=filter_var($id,FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
    if (!$value) throw new InvalidArgumentException('Invalid media ID.');
    return $value;
}
function nu_media_cf_config(): array {
    $c=nu_media_config();
    if (!preg_match('/^[a-f0-9]{32}$/D',(string)($c['cloudflare_account_id']??''))
        || !preg_match('/^[A-Za-z0-9_-]{10,200}$/D',(string)($c['cloudflare_api_token']??''))
        || !preg_match('/^customer-[a-z0-9-]+\.cloudflarestream\.com$/D',(string)($c['cloudflare_customer_host']??'')))
        throw new NuFailure(503,'STREAM_CONFIG','Configure Cloudflare Stream first.');
    return $c;
}
function nu_media_cf(string $method,string $path,?array $body=null,array $extra=[]): array {
    $c=nu_media_cf_config();
    if (!function_exists('curl_init')) throw new NuFailure(503,'STREAM_CONFIG','Enable the PHP cURL extension.');
    $headers=[];$ch=curl_init('https://api.cloudflare.com/client/v4/accounts/'.$c['cloudflare_account_id'].'/stream'.$path);
    $request=['Authorization: Bearer '.$c['cloudflare_api_token'],'Accept: application/json'];
    if ($body!==null) {$request[]='Content-Type: application/json';curl_setopt($ch,CURLOPT_POSTFIELDS,json_encode($body,JSON_THROW_ON_ERROR));}
    curl_setopt_array($ch,[CURLOPT_CUSTOMREQUEST=>$method,CURLOPT_RETURNTRANSFER=>true,CURLOPT_FOLLOWLOCATION=>false,
        CURLOPT_CONNECTTIMEOUT=>8,CURLOPT_TIMEOUT=>35,CURLOPT_HTTPHEADER=>array_merge($request,$extra),
        CURLOPT_HEADERFUNCTION=>static function($ch,$line) use (&$headers) {
            $pos=strpos($line,':');if ($pos!==false) $headers[strtolower(trim(substr($line,0,$pos)))]=trim(substr($line,$pos+1));
            return strlen($line);
        }]);
    $raw=curl_exec($ch);$code=(int)curl_getinfo($ch,CURLINFO_RESPONSE_CODE);curl_close($ch);
    $json=is_string($raw)?json_decode($raw,true):null;
    if ($raw===false || $code<200 || $code>=300 || (is_array($json)&&($json['success']??true)!==true)) {
        error_log('[MEDIA STREAM] Provider request failed: HTTP '.$code);
        throw new NuFailure(503,'STREAM_PROVIDER','Cloudflare Stream could not complete the request. Check Stream credentials, capacity and connectivity.');
    }
    return ['headers'=>$headers,'result'=>$json['result']??null];
}
function nu_media_upload_url(string $url): string {
    $u=parse_url($url);$host=strtolower((string)($u['host']??''));
    if (($u['scheme']??'')!=='https' || isset($u['user'])||isset($u['pass'])||isset($u['port'])
        || !($host==='upload.videodelivery.net'||str_ends_with($host,'.videodelivery.net')||str_ends_with($host,'.cloudflarestream.com')))
        throw new NuFailure(503,'STREAM_UPLOAD','Cloudflare returned an unrecognised upload endpoint.');
    return $url;
}
function nu_media_cf_details(string $uid): array {
    $v=nu_media_cf('GET','/'.nu_media_uid($uid))['result'];
    if (!is_array($v)) throw new NuFailure(503,'STREAM_PROVIDER','Video details unavailable.');
    return $v;
}
function nu_media_secure_ready(array $v): bool {
    return ($v['requireSignedURLs']??false)===true && ($v['readyToStream']??false)===true && ($v['status']['state']??'')==='ready';
}
function nu_media_signed(string $uid): array {
    $c=nu_media_cf_config();
    // Verify privacy on each playback request; never sign or serve public assets.
    if (!nu_media_secure_ready(nu_media_cf_details($uid))) throw new NuFailure(503,'STREAM_NOT_READY','This video is not ready for protected playback.');
    $exp=time()+7200;
    $t=nu_media_cf('POST','/'.nu_media_uid($uid).'/token',['exp'=>$exp])['result']['token']??null;
    if (!is_string($t)||!preg_match('/^[A-Za-z0-9_.-]+$/D',$t)) throw new NuFailure(503,'STREAM_TOKEN','Protected playback could not start.');
    $base='https://'.$c['cloudflare_customer_host'].'/'.$t;
    return ['hls'=>$base.'/manifest/video.m3u8','iframe'=>$base.'/iframe','expires_at'=>gmdate('c',$exp)];
}
function nu_media_hosted(PDO $db,int $id): ?array {
    try { $v=nu_media_stmt($db,'SELECT * FROM nu_media_stream_videos WHERE video_id=?',[$id])->fetch(PDO::FETCH_ASSOC); }
    catch(PDOException $e) {
        if ((int)($e->errorInfo[1]??0)===1146) return null;
        throw $e;
    }
    return $v?:null;
}
function nu_media_photo_upload(PDO $db,array $file,string $title,string $caption,bool $publish): void {
    if (($file['error']??UPLOAD_ERR_NO_FILE)!==UPLOAD_ERR_OK || !is_uploaded_file((string)($file['tmp_name']??''))
        || ($file['size']??0)<1 || $file['size']>8000000)
        throw new InvalidArgumentException('Choose a valid image up to 8 MB. Check PHP upload_max_filesize and post_max_size.');
    $tmp=$file['tmp_name'];$mime=(new finfo(FILEINFO_MIME_TYPE))->file($tmp);
    $type=['image/jpeg'=>'jpg','image/png'=>'png','image/webp'=>'webp'][$mime]??null;
    $info=@getimagesize($tmp);
    if (!$type || !$info || ($info['mime']??'')!==$mime || $info[0]<1 || $info[1]<1 || $info[0]>6000 || $info[1]>6000 || $info[0]*$info[1]>16000000)
        throw new InvalidArgumentException('Upload a real JPG, PNG or WebP image (max 16 megapixels).');
    $key=bin2hex(random_bytes(32));$path=nu_media_store().'/'.$key.'.'.$type;
    if (!move_uploaded_file($tmp,$path)) throw new NuFailure(503,'IMAGE_STORAGE','The server could not save the image.');
    chmod($path,0600);
    try {nu_media_stmt($db,'INSERT INTO nu_mobile_media_photos(asset_key,title,caption,mime,published) VALUES(?,?,?,?,?)',[$key,$title,$caption,$mime,(int)$publish]);}
    catch(Throwable $e){@unlink($path);throw $e;}
}
function nu_media_photo_send(PDO $db,int $id,bool $admin=false): never {
    $row=nu_media_stmt($db,'SELECT asset_key,mime FROM nu_mobile_media_photos WHERE id=?'.($admin?'':' AND published=1'),[$id])->fetch(PDO::FETCH_ASSOC);
    if (!$row || !preg_match('/^[a-f0-9]{64}$/D',$row['asset_key'])) {http_response_code(404);exit;}
    $ext=['image/jpeg'=>'jpg','image/png'=>'png','image/webp'=>'webp'][$row['mime']]??null;
    if (!$ext) {http_response_code(404);exit;}
    $path=nu_media_store().'/'.$row['asset_key'].'.'.$ext;
    if (!is_file($path)||!is_readable($path)){http_response_code(404);exit;}
    header('Content-Type: '.$row['mime']);header('Content-Length: '.filesize($path));
    header('X-Content-Type-Options: nosniff');header('Cache-Control: '.($admin?'private, no-store':'public, max-age=60'));
    readfile($path);exit;
}
function nu_media_youtube(string $raw): string {
    $url=trim($raw);
    if (preg_match('/<iframe\b[^>]*\bsrc\s*=\s*["\x27]([^"\x27]+)["\x27]/i',$url,$m)) $url=html_entity_decode($m[1],ENT_QUOTES|ENT_HTML5,'UTF-8');
    $u=parse_url($url);
    if (!is_array($u)||!in_array(strtolower($u['scheme']??''),['https','http'],true)||isset($u['user'])||isset($u['pass'])||isset($u['port'])) throw new InvalidArgumentException('Paste a valid YouTube URL or embed.');
    $host=strtolower($u['host']??'');$path=trim($u['path']??'','/');$id='';
    if ($host==='youtu.be') $id=explode('/',$path)[0];
    elseif (in_array($host,['youtube.com','www.youtube.com','m.youtube.com','www.youtube-nocookie.com','youtube-nocookie.com'],true)) {
        if ($path==='watch') {parse_str($u['query']??'',$q);$id=$q['v']??'';}
        elseif(preg_match('#^(?:embed|shorts|live)/([^/]+)$#D',$path,$m))$id=$m[1];
    }
    if (!is_string($id)||!preg_match('/^[A-Za-z0-9_-]{11}$/D',$id)) throw new InvalidArgumentException('Use a valid individual YouTube video URL (watch, share, Shorts or embed).');
    return 'https://www.youtube.com/embed/'.$id;
}
function nu_media_podcast(string $raw): string {
    $v=trim($raw);
    if (preg_match('/<iframe\b[^>]*\bsrc\s*=\s*["\x27]([^"\x27]+)["\x27]/i',$v,$m)) $v=html_entity_decode($m[1],ENT_QUOTES|ENT_HTML5,'UTF-8');
    $u=parse_url($v);
    if (strlen($v)>2000 || !filter_var($v,FILTER_VALIDATE_URL) || ($u['scheme']??'')!=='https'||isset($u['user'])||isset($u['pass']))
        throw new InvalidArgumentException('Paste a valid HTTPS podcast or embed URL.');
    return $v;
}
