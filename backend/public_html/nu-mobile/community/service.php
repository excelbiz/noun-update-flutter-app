<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/core.php';
require_once dirname(__DIR__).'/workspace/service.php';

/** Private delivery spool. Durable chat history belongs to the app's local storage. */
final class NuCommunity
{
    public const TERMS_VERSION = 1;
    public const TTL = 3 * 86400;
    public const MAX_MEDIA = 12 * 1024 * 1024;
    private const MAX_ROOM_MESSAGES = 600;
    private const MAX_MEDIA_BYTES = 512 * 1024 * 1024;
    private const MEDIA = [
        'image'=>['image/jpeg'=>'jpg','image/png'=>'png','image/webp'=>'webp'],
        'video'=>['video/mp4'=>'mp4','video/quicktime'=>'mov','video/webm'=>'webm','video/3gpp'=>'3gp'],
        'audio'=>['audio/mp4'=>'m4a','audio/x-m4a'=>'m4a','video/mp4'=>'m4a','audio/mpeg'=>'mp3',
            'audio/aac'=>'aac','audio/ogg'=>'ogg','application/ogg'=>'ogg','audio/wav'=>'wav','audio/x-wav'=>'wav',
            'audio/amr'=>'amr','audio/webm'=>'webm','video/webm'=>'webm'],
        'voice'=>['audio/mp4'=>'m4a','audio/x-m4a'=>'m4a','video/mp4'=>'m4a'],
    ];

    private readonly string $root;

    public function __construct(array $config)
    {
        $public = realpath((string)($config['root']??''));
        if (!$public || ($config['mobile_community_enabled']??true)!==true) {
            throw new NuFailure(503,'COMMUNITY_UNAVAILABLE','The Student Community is currently closed.');
        }
        $target = rtrim((string)($config['community_relay_dir']??dirname($public).'/nounupdate-private/mobile-community'),'/');
        if (!str_starts_with($target,'/') || preg_match('~(?:^|/)\.{1,2}(?:/|$)|[\x00-\x1f]~',$target)
            || self::within($target,$public)) {
            throw new NuFailure(503,'COMMUNITY_STORAGE','Set a private community relay directory in the website configuration.');
        }
        if (!is_dir($target) && !@mkdir($target,0700,true) && !is_dir($target)) self::storage();
        $resolved=realpath($target);
        $documentRoot=realpath((string)($_SERVER['DOCUMENT_ROOT']??''));
        if (!$resolved || is_link($target) || self::within($resolved,$public)
            || ($documentRoot && isset($_SERVER['DOCUMENT_ROOT']) && $_SERVER['DOCUMENT_ROOT']!=='' && self::within($resolved,$documentRoot))
            || !is_writable($resolved) || (fileperms($resolved)&0077)!==0) self::storage();
        $this->root=$resolved;
        foreach (['rooms','members','reports'] as $dir) self::directory($this->root.'/'.$dir);
    }

    private static function within(string $path,string $parent): bool
    {
        return $path===$parent || str_starts_with($path,$parent.'/');
    }

    private static function storage(): never
    {
        throw new NuFailure(503,'COMMUNITY_STORAGE','Community delivery storage is temporarily unavailable.');
    }

    private static function directory(string $path): void
    {
        if (is_link($path)) self::storage();
        if (!is_dir($path) && !@mkdir($path,0700) && !is_dir($path)) self::storage();
    }

    public static function rooms(array $workspace): array
    {
        $rooms=[['id'=>'general','kind'=>'general','title'=>'NOUN General','subtitle'=>'Campus-wide student discussions']];
        $courses=array_map('nu_exact_course_code',(array)($workspace['courses']??[]));
        foreach (array_slice(array_unique(array_filter($courses)),0,60) as $course) {
            $rooms[]=['id'=>'course-'.strtolower($course),'kind'=>'course','title'=>$course,'subtitle'=>'Course study group'];
        }
        $details=(array)($workspace['details']??[]);
        foreach (['centre'=>['Study centre','Study centre group'],'programme'=>['Programme','Programme group']] as $kind=>[$field,$subtitle]) {
            $title=trim((string)($details[$field]??''));
            if ($title==='') continue;
            $normal=mb_strtolower($title,'UTF-8');
            if ($kind==='centre') $normal=preg_replace('/\s+study\s+cent(?:re|er)\.?$/u','',$normal)??$normal;
            $normal=trim((string)preg_replace('/[^\p{L}\p{N}]+/u',' ',$normal));
            if ($normal==='') continue;
            $rooms[]=['id'=>$kind.'-'.substr(hash('sha256',$normal),0,20),'kind'=>$kind,
                'title'=>mb_substr($title,0,100),'subtitle'=>$subtitle];
        }
        return $rooms;
    }

    public static function rules(): array
    {
        return [
            'Use the groups for NOUN courses, study centres and student life.',
            'Treat other students with respect. Harassment, hate, threats, sexual content, illegal material, and scams are prohibited.',
            'Share material you have permission to post. Keep passwords, phone numbers and matric numbers private.',
            'Report harmful posts and use Block to hide a member’s messages.',
        ];
    }

    public function profile(int $id,array $rooms): array
    {
        $member=$this->read($this->memberPath($id));
        if (!empty($member['suspended'])) throw new NuFailure(403,'COMMUNITY_SUSPENDED','This account is currently suspended from the Student Community.');
        return ['rooms'=>$rooms,'member_id'=>(string)$id,'rules'=>self::rules(),'terms_version'=>self::TERMS_VERSION,
            'accepted'=>($member['terms']??0)===self::TERMS_VERSION,'relay_hours'=>self::TTL/3600,
            'attachment_limit'=>self::MAX_MEDIA];
    }

    public function accept(int $id,mixed $version): void
    {
        if ($version!==self::TERMS_VERSION) throw new NuFailure(409,'COMMUNITY_RULES','Read the current community rules before joining.');
        $this->locked(function()use($id):void {
            $path=$this->memberPath($id);
            $member=$this->read($path);
            if (!empty($member['suspended'])) throw new NuFailure(403,'COMMUNITY_SUSPENDED','This account is currently suspended from the Student Community.');
            $member['terms']=self::TERMS_VERSION;
            $member['accepted_at']=time();
            $this->write($path,$member);
        });
    }

    private function memberPath(int $id): string
    {
        return $this->root.'/members/'.$id.'.json';
    }

    private function requireMember(int $id): array
    {
        $member=$this->read($this->memberPath($id));
        if (!empty($member['suspended'])) throw new NuFailure(403,'COMMUNITY_SUSPENDED','This account is currently suspended from the Student Community.');
        if (($member['terms']??0)!==self::TERMS_VERSION) {
            throw new NuFailure(403,'COMMUNITY_RULES','Accept the community rules before opening group chats.');
        }
        return $member;
    }

    private function roomPath(string $room): string
    {
        if (!preg_match('/\A(?:general|course-[a-z]{2,8}[0-9]{3}|(?:centre|programme)-[a-f0-9]{20})\z/',$room)) {
            throw new NuFailure(404,'COMMUNITY_ROOM','This group is unavailable.');
        }
        return $this->root.'/rooms/'.$room;
    }

    private function read(string $file): array
    {
        if (!is_file($file)) return [];
        $data=file_get_contents($file);
        if ($data===false) self::storage();
        return json_decode($data,true,24,JSON_THROW_ON_ERROR);
    }

    private function write(string $file,array $value): void
    {
        $data=json_encode($value,JSON_UNESCAPED_UNICODE|JSON_THROW_ON_ERROR|JSON_INVALID_UTF8_SUBSTITUTE);
        $temp=tempnam(dirname($file),'.pending-');
        if ($temp===false) self::storage();
        try {
            if (file_put_contents($temp,$data)!==strlen($data) || !rename($temp,$file)) self::storage();
        } finally {
            if (is_file($temp)) unlink($temp);
        }
    }

    private function locked(Closure $action): mixed
    {
        $lock=fopen($this->root.'/relay.lock','c+b');
        if (!is_resource($lock)) self::storage();
        try {
            if (!flock($lock,LOCK_EX)) self::storage();
            return $action();
        } finally {
            fclose($lock);
        }
    }

    private function live(array $message,int $now): bool
    {
        return ($message['time']??0)>$now-self::TTL;
    }

    /** Bound use even if a group or a device stops coming online. */
    private function maintain(): void
    {
        $now=time();
        $marker=$this->root.'/maintenance.json';
        if (($this->read($marker)['last']??0)>$now-300) return;
        foreach (glob($this->root.'/rooms/*',GLOB_ONLYDIR)?:[] as $dir) {
            $index=$dir.'/messages.json';
            $old=$this->read($index);
            $keep=array_values(array_filter($old,fn($row)=>$this->live($row,$now)));
            if (count($old)!==count($keep)) $this->write($index,$keep);
            $retained=array_fill_keys(array_column($keep,'id'),true);
            foreach (glob($dir.'/*.media')?:[] as $asset) {
                if (!isset($retained[basename($asset,'.media')])) unlink($asset);
            }
        }
        foreach (glob($this->root.'/reports/*.json')?:[] as $report) {
            if (filemtime($report)<$now-30*86400) unlink($report);
        }
        $this->write($marker,['last'=>$now]);
    }

    public function clean(): void
    {
        $this->locked(fn()=>$this->maintain());
    }

    private function wire(array $message,int $account): array
    {
        $message['mine']=$message['sender_id']===(string)$account;
        if (!empty($message['removed'])) {
            return ['id'=>$message['id'],'sequence'=>$message['sequence'],'time'=>$message['time'],'removed'=>true];
        }
        return $message;
    }

    public function messages(int $account,string $room,int $after): array
    {
        $this->requireMember($account);
        $dir=$this->roomPath($room);
        $this->clean();
        $messages=array_values(array_filter($this->read($dir.'/messages.json'),fn($row)=>$this->live($row,time())));
        $since=array_values(array_filter($messages,static fn($row)=>$row['sequence']>$after));
        $page=$after===0 ? array_slice($since,-80) : array_slice($since,0,80);
        $cursor=$page ? $page[count($page)-1]['sequence'] : $after;
        return ['items'=>array_map(fn($msg)=>$this->wire($msg,$account),$page),'cursor'=>$cursor,
            'has_more'=>$after!==0 && count($since)>count($page),
            'removed'=>array_values(array_column(array_filter($messages,static fn($row)=>!empty($row['removed'])),'id'))];
    }

    private function attachmentType(string $kind,?array $upload): ?array
    {
        if ($kind==='text' && $upload===null) return null;
        if (!isset(self::MEDIA[$kind]) || !is_string($upload['tmp_name']??null) || ($upload['error']??null)!==UPLOAD_ERR_OK
            || !is_uploaded_file($upload['tmp_name'])) {
            throw new NuFailure(422,'COMMUNITY_ATTACHMENT','Choose a supported photo, video or audio file.');
        }
        $file=$upload['tmp_name'];
        $size=filesize($file);
        if (!$size || $size>self::MAX_MEDIA || ($kind==='voice' && $size>2*1024*1024)) {
            throw new NuFailure(413,'COMMUNITY_SIZE','Choose a file smaller than 12 MB or a shorter voice note.');
        }
        $mime=(new finfo(FILEINFO_MIME_TYPE))->file($file);
        $extension=self::MEDIA[$kind][$mime]??null;
        if ($extension===null || ($kind==='image' && !@getimagesize($file))) {
            throw new NuFailure(422,'COMMUNITY_FORMAT','This attachment format is unavailable.');
        }
        return ['mime'=>$mime,'extension'=>$extension,'size'=>$size];
    }

    public function send(int $account,string $name,string $room,array $body,?array $upload=null): array
    {
        $kind=$body['kind']??'text';
        $key=$body['request_id']??null;
        $text=$body['text']??'';
        if (!is_string($kind) || !is_string($key) || !preg_match('/\A[a-f0-9]{32}\z/',$key) ||
            !is_string($text) || !mb_check_encoding($text,'UTF-8') || mb_strlen($text)>1500 ||
            (trim($text)==='' && $kind==='text')) {
            throw new NuFailure(422,'COMMUNITY_MESSAGE','Write a message of up to 1,500 characters or attach a file.');
        }
        $this->requireMember($account);
        $attachment=$this->attachmentType($kind,$upload);
        $dir=$this->roomPath($room);
        return $this->locked(function()use($account,$name,$dir,$kind,$key,$text,$attachment,$upload):array {
            $member=$this->requireMember($account);
            $this->maintain();
            self::directory($dir);
            $index=$dir.'/messages.json';
            $stored=$this->read($index);
            foreach ($stored as $row) {
                if ($this->live($row,time()) && $row['sender_id']===(string)$account && $row['client_id']===$key) return $this->wire($row,$account);
            }
            $minute=intdiv(time(),60);
            $sent=($member['minute']??0)===$minute?($member['sent']??0):0;
            if ($sent>=10) throw new NuFailure(429,'COMMUNITY_RATE','Please wait briefly before sending another message.');
            $member['minute']=$minute;
            $member['sent']=$sent+1;
            $this->write($this->memberPath($account),$member);
            $last=$stored ? $stored[count($stored)-1]['sequence'] : 0;
            $retained=array_values(array_filter($stored,fn($row)=>$this->live($row,time())));
            $retained=array_slice($retained,-(self::MAX_ROOM_MESSAGES-1));
            $id=bin2hex(random_bytes(16));
            $asset=$dir.'/'.$id.'.media';
            if ($attachment!==null) {
                $bytes=0;
                foreach (glob($this->root.'/rooms/*/*.media')?:[] as $file) $bytes+=(int)filesize($file);
                if ($bytes+$attachment['size']>self::MAX_MEDIA_BYTES) {
                    throw new NuFailure(503,'COMMUNITY_MEDIA_BUSY','Attachment storage is busy. Send a text message or try again later.');
                }
                if (!move_uploaded_file($upload['tmp_name'],$asset)) self::storage();
                chmod($asset,0600);
            }
            $message=['id'=>$id,'client_id'=>$key,'sequence'=>max($last+1,(int)(microtime(true)*1000000)),
                'time'=>time(),'sender_id'=>(string)$account,'sender'=>mb_substr(trim($name)?:'NOUN student',0,80),
                'kind'=>$kind,'text'=>trim($text),'attachment'=>$attachment];
            $retained[]=$message;
            try {
                $this->write($index,$retained);
            } catch (Throwable $error) {
                if (is_file($asset)) unlink($asset);
                throw $error;
            }
            $keep=array_fill_keys(array_column($retained,'id'),true);
            foreach ($stored as $row) {
                if (!isset($keep[$row['id']]) && is_file($dir.'/'.$row['id'].'.media')) unlink($dir.'/'.$row['id'].'.media');
            }
            return $this->wire($message,$account);
        });
    }

    public function attachment(int $account,string $room,string $id): array
    {
        $this->requireMember($account);
        $dir=$this->roomPath($room);
        $row=$this->find($dir,$id);
        if (!empty($row['removed']) || !$row['attachment']) throw new NuFailure(404,'COMMUNITY_ATTACHMENT','This attachment is no longer available.');
        $stream=@fopen($dir.'/'.$id.'.media','rb');
        if (!is_resource($stream)) throw new NuFailure(404,'COMMUNITY_ATTACHMENT','This attachment expired on the relay.');
        return ['stream'=>$stream]+$row['attachment'];
    }

    private function find(string $dir,string $id): array
    {
        if (preg_match('/\A[a-f0-9]{32}\z/',$id)) {
            foreach ($this->read($dir.'/messages.json') as $row) {
                if ($row['id']===$id && $this->live($row,time())) return $row;
            }
        }
        throw new NuFailure(404,'COMMUNITY_MESSAGE','This message has expired from the delivery relay.');
    }

    public function report(int $account,string $room,string $id,mixed $reason): void
    {
        $this->requireMember($account);
        if (!in_array($reason,['Harassment or abuse','Spam or scam','Inappropriate material','Copyright or privacy','Other'],true)) {
            throw new NuFailure(422,'COMMUNITY_REPORT','Choose a reason for reporting this message.');
        }
        $this->locked(function()use($account,$room,$id,$reason):void {
            $row=$this->find($this->roomPath($room),$id);
            $path=$this->root.'/reports/'.hash('sha256',$room.':'.$id.':'.$account).'.json';
            if (is_file($path)) return;
            $memberPath=$this->memberPath($account);
            $member=$this->read($memberPath);
            $day=intdiv(time(),86400);
            $reports=($member['report_day']??0)===$day?($member['report_count']??0):0;
            if ($reports>=20) throw new NuFailure(429,'COMMUNITY_REPORT_RATE','You have reached today’s report limit.');
            $member['report_day']=$day;
            $member['report_count']=$reports+1;
            $this->write($memberPath,$member);
            $this->write($path,['room'=>$room,'message_id'=>$id,'reported_by'=>$account,'sender_id'=>$row['sender_id'],
                'sender'=>$row['sender'],'text'=>$row['text'],'kind'=>$row['kind'],'reason'=>$reason,'created_at'=>time(),'resolved'=>false]);
        });
    }

    public function reports(): array
    {
        $this->clean();
        $open=[];
        foreach (glob($this->root.'/reports/*.json')?:[] as $file) {
            $record=$this->read($file);
            if ($record && empty($record['resolved'])) $open[]= $record+['id'=>basename($file,'.json')];
        }
        usort($open,static fn($a,$b)=>$b['created_at']<=>$a['created_at']);
        return array_slice($open,0,100);
    }

    public function reportedAttachment(string $id): array
    {
        if (!preg_match('/\A[a-f0-9]{64}\z/',$id)) throw new NuFailure(404,'COMMUNITY_REPORT','This report is unavailable.');
        $report=$this->read($this->root.'/reports/'.$id.'.json');
        if (!$report || $report['resolved']) throw new NuFailure(404,'COMMUNITY_REPORT','This report is unavailable.');
        $dir=$this->roomPath($report['room']);
        $row=$this->find($dir,$report['message_id']);
        $stream=!empty($row['attachment']) && empty($row['removed'])?@fopen($dir.'/'.$row['id'].'.media','rb'):false;
        if (!is_resource($stream)) throw new NuFailure(404,'COMMUNITY_ATTACHMENT','The reported media expired.');
        return ['stream'=>$stream]+$row['attachment'];
    }

    public function resolve(string $id,string $action): void
    {
        if (!preg_match('/\A[a-f0-9]{64}\z/',$id) || !in_array($action,['hide','dismiss','suspend'],true)) {
            throw new NuFailure(422,'COMMUNITY_REPORT','Choose a reporting action.');
        }
        $this->locked(function()use($id,$action):void {
            $path=$this->root.'/reports/'.$id.'.json';
            $report=$this->read($path);
            if (!$report || $report['resolved']) return;
            if ($action!=='dismiss') {
                $dir=$this->roomPath($report['room']);
                $index=$dir.'/messages.json';
                $messages=$this->read($index);
                foreach ($messages as &$row) {
                    if ($row['id']!==$report['message_id']) continue;
                    $row['removed']=true;
                    $row['text']='';
                    $row['attachment']=null;
                }
                unset($row);
                if ($messages) $this->write($index,$messages);
                $asset=$dir.'/'.$report['message_id'].'.media';
                if (is_file($asset)) unlink($asset);
            }
            if ($action==='suspend') {
                $memberPath=$this->memberPath((int)$report['sender_id']);
                $member=$this->read($memberPath);
                $member['suspended']=true;
                $this->write($memberPath,$member);
            }
            $report['resolved']=true;
            $this->write($path,$report);
        });
    }
}
