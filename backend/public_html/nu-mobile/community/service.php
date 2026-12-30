<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/core.php';
require_once dirname(__DIR__).'/workspace/service.php';
require_once __DIR__.'/sharing.php';

/** Private delivery spool. Durable chat history belongs to the app's local storage. */
final class NuCommunity
{
    public const TERMS_VERSION = 2;
    public const TTL = 3 * 86400;
    public const MAX_MEDIA = 12 * 1024 * 1024;
    private const MAX_ROOM_MESSAGES = 600;
    private const STATUS_TTL = 86400;
    private const POST_TTL = 14 * 86400;
    private const REACTIONS = ['like','love','support','celebrate','laugh','wow'];
    private ?string $quoteKey = null;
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

    public function __construct(array $config, private ?NuStudentWorkspace $workspace=null)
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
        $rooms=[['id'=>'general','kind'=>'general','title'=>'Update Room','subtitle'=>'Campus-wide ranked student chat']];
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
            'Share official NOUN or NOUN Update links. File uploads are for photos, video and audio. Exam summaries and other documents cannot be shared here.',
            'Keep passwords, phone numbers and matric numbers private. Study centre posts are written by students.',
            'Report harmful posts and use Block to hide a member’s messages.',
        ];
    }

    public function profile(int $id,array $rooms): array
    {
        $member=$this->read($this->memberPath($id));
        if (!empty($member['suspended'])) throw new NuFailure(403,'COMMUNITY_SUSPENDED','This account is currently suspended from the Student Community.');
        $inbox=[];
        foreach (($member['inbox']??[]) as $room) {
            $details=$this->directRoom($id,$room);
            if ($details!==null) $inbox[]=$details;
        }
        $rooms=array_map(fn($room)=>$room+$this->activity($room['id']),$rooms);
        return ['rooms'=>$rooms,'inbox'=>$inbox,'blocked'=>(object)($member['blocked']??[]),
            'member_id'=>(string)$id,'rules'=>self::rules(),'terms_version'=>self::TERMS_VERSION,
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
        if (!preg_match('/\A(?:general|course-[a-z0-9_-]{5,32}|(?:centre|programme)-[a-f0-9]{20}|dm-[a-f0-9]{28})\z/',$room)) {
            throw new NuFailure(404,'COMMUNITY_ROOM','This group is unavailable.');
        }
        return $this->root.'/rooms/'.$room;
    }

    /** Direct rooms are keyed by both members and visible only to those participants. */
    public function directRoom(int $account,string $room): ?array
    {
        if (!preg_match('/\Adm-[a-f0-9]{28}\z/D',$room)) return null;
        $meta=$this->read($this->roomPath($room).'/members.json');
        $participants=$meta['participants']??[];
        if (!isset($participants[$account]) || count($participants)!==2) return null;
        $peer=(int)array_key_first(array_diff_key($participants,[$account=>true]));
        $state=$this->blockedBetween($account,$peer)?'blocked':$meta['state'];
        return ['id'=>$room,'kind'=>'direct','title'=>$participants[$peer],
            'subtitle'=>$state==='pending'?'Private chat request':'Private chat',
            'peer_id'=>(string)$peer,'state'=>$state,'incoming'=>(int)$meta['by']!==$account,'intro_sent'=>!empty($meta['intro_sent'])]
            +$this->activity($room);
    }

    private function requireDirect(int $account,string $room): ?array
    {
        if (!str_starts_with($room,'dm-')) return null;
        return $this->directRoom($account,$room)??throw new NuFailure(404,'COMMUNITY_ROOM','This conversation is unavailable.');
    }

    private function blockedBetween(int $account,int $peer): bool
    {
        $mine=$this->read($this->memberPath($account));
        $their=$this->read($this->memberPath($peer));
        return isset($mine['blocked'][$peer]) || isset($their['blocked'][$account]) || !empty($their['suspended']);
    }

    private function activity(string $room): array
    {
        $info=$this->read($this->roomPath($room).'/activity.json');
        return ['last_sequence'=>(int)($info['sequence']??0),'last_time'=>(int)($info['time']??0)];
    }

    public function startDirect(int $account,string $name,string $source,string $message): array
    {
        $this->requireMember($account);
        if (str_starts_with($source,'dm-')) throw new NuFailure(422,'COMMUNITY_DM','Start a private chat from a shared group.');
        return $this->locked(function()use($account,$name,$source,$message):array {
            $row=$this->find($this->roomPath($source),$message);
            $peer=(int)$row['sender_id'];
            if ($peer<1 || $peer===$account || !empty($row['removed']) || ($row['category']??'chat')!=='chat') {
                throw new NuFailure(422,'COMMUNITY_DM','Choose a message from another student.');
            }
            $member=$this->requireMember($account);
            $other=$this->requireMember($peer);
            if ($this->blockedBetween($account,$peer)) throw new NuFailure(403,'COMMUNITY_DM','Private messaging is unavailable for this conversation.');
            $ids=[min($account,$peer),max($account,$peer)];
            $room='dm-'.substr(hash('sha256',implode(':',$ids)),0,28);
            $dir=$this->roomPath($room);
            $path=$dir.'/members.json';
            if (!$this->read($path)) {
                $day=intdiv(time(),86400);
                $count=($member['request_day']??0)===$day?(int)($member['requests']??0):0;
                if ($count>=12) throw new NuFailure(429,'COMMUNITY_DM_LIMIT','Try starting another private chat tomorrow.');
                $member['request_day']=$day;
                $member['requests']=$count+1;
                self::directory($dir);
                $this->write($path,['participants'=>[$account=>mb_substr(trim($name)?:'NOUN student',0,80),$peer=>$row['sender']],
                    'by'=>$account,'state'=>'pending']);
            }
            // Repeated requests are safe and can repair a missing inbox entry.
            $member['inbox']=array_values(array_unique([...($member['inbox']??[]),$room]));
            $other['inbox']=array_values(array_unique([...($other['inbox']??[]),$room]));
            $this->write($this->memberPath($account),$member);
            $this->write($this->memberPath($peer),$other);
            return $this->requireDirect($account,$room);
        });
    }

    public function decideDirect(int $account,string $room,mixed $decision): array
    {
        $this->requireMember($account);
        if (!in_array($decision,['accept','decline'],true)) throw new NuFailure(422,'COMMUNITY_DM','Choose to accept or decline the chat.');
        return $this->locked(function()use($account,$room,$decision):array {
            $direct=$this->requireDirect($account,$room);
            if ($direct===null || !$direct['incoming'] || $direct['state']==='blocked') {
                throw new NuFailure(403,'COMMUNITY_DM','This chat request is unavailable.');
            }
            $path=$this->roomPath($room).'/members.json';
            $meta=$this->read($path);
            if ($meta['state']==='pending') {
                $meta['state']=$decision==='accept'?'accepted':'declined';
                $this->write($path,$meta);
            }
            return $this->requireDirect($account,$room);
        });
    }

    public function setBlock(int $account,mixed $peer,mixed $blocked): void
    {
        if (!is_string($peer) || !preg_match('/\A[1-9][0-9]{0,17}\z/D',$peer) || (int)$peer===$account || !is_bool($blocked)) {
            throw new NuFailure(422,'COMMUNITY_BLOCK','Choose a student to block or unblock.');
        }
        $this->locked(function()use($account,$peer,$blocked):void {
            $member=$this->requireMember($account);
            $values=$member['blocked']??[];
            if ($blocked) $values[$peer]=true; else unset($values[$peer]);
            $member['blocked']=$values;
            $this->write($this->memberPath($account),$member);
        });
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
        return ($message['time']??0)>$now-match($message['category']??'chat') {
            'status'=>self::STATUS_TTL, 'post'=>self::POST_TTL, default=>self::TTL,
        };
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

    private function quoteSecret(): string
    {
        if ($this->quoteKey!==null) return $this->quoteKey;
        $path=$this->root.'/quote-key';
        $file=fopen($path,'c+b');
        if (!is_resource($file)) self::storage();
        try {
            if (!flock($file,LOCK_EX)) self::storage();
            chmod($path,0600);
            $key=stream_get_contents($file);
            if ($key==='') {
                $key=bin2hex(random_bytes(32));
                if (fwrite($file,$key)!==64 || !fflush($file)) self::storage();
            }
        } finally {
            fclose($file);
        }
        if (!is_string($key) || !preg_match('/\A[a-f0-9]{64}\z/D',$key)) self::storage();
        return $this->quoteKey=$key;
    }

    private function quote(array $row): array
    {
        $text=trim((string)($row['text']??''));
        if ($text==='') $text=match($row['kind']??'') {
            'image'=>'Photo','video'=>'Video','audio'=>'Audio','voice'=>'Voice note',default=>'Message',
        };
        return ['id'=>$row['id'],'sender'=>$row['sender'],'excerpt'=>mb_substr($text,0,160)];
    }

    private function signQuote(string $room,int $account,array $quote): string
    {
        $payload=json_encode([$room,$account,$quote['id'],$quote['sender'],$quote['excerpt']],JSON_THROW_ON_ERROR|JSON_INVALID_UTF8_SUBSTITUTE);
        return hash_hmac('sha256',$payload,$this->quoteSecret());
    }

    private function readReply(int $account,string $room,mixed $reply): ?array
    {
        if ($reply===null) return null;
        if (is_string($reply) && strlen($reply)<=1600) {
            try {$reply=json_decode($reply,true,5,JSON_THROW_ON_ERROR);} catch (JsonException $e) {$reply=false;}
        }
        if (!is_array($reply) || !is_string($reply['id']??null) || !preg_match('/\A[a-f0-9]{32}\z/D',$reply['id'])) {
            throw new NuFailure(422,'COMMUNITY_REPLY','Choose the message you want to reply to again.');
        }
        if (is_string($reply['proof']??null) && is_string($reply['sender']??null) && is_string($reply['excerpt']??null) &&
            strlen($reply['sender'])<=320 && strlen($reply['excerpt'])<=640) {
            $quote=array_intersect_key($reply,array_flip(['id','sender','excerpt']));
            if (hash_equals($this->signQuote($room,$account,$quote),$reply['proof'])) return $quote;
            throw new NuFailure(422,'COMMUNITY_REPLY','That message belongs to another chat or its reply details changed.');
        }
        $row=$this->find($this->roomPath($room),$reply['id']);
        if (!empty($row['removed']) || ($row['category']??'chat')!=='chat') {
            throw new NuFailure(422,'COMMUNITY_REPLY','This message is no longer available to reply to.');
        }
        return $this->quote($row);
    }

    private function wire(array $message,int $account,string $room): array
    {
        if (!empty($message['removed'])) {
            return ['id'=>$message['id'],'sequence'=>$message['sequence'],'time'=>$message['time'],'removed'=>true];
        }
        $message['mine']=$message['sender_id']===(string)$account;
        $message['category']=$message['category']??'chat';
        if ($message['category']==='chat') {
            $quote=$this->quote($message);
            $message['quote']=$quote+['proof'=>$this->signQuote($room,$account,$quote)];
        }
        $reactions=$message['reactions']??[];
        $message['my_reaction']=$reactions[$account]??null;
        $message['reaction_counts']=(object)array_count_values($reactions);
        unset($message['reactions']);
        return $message;
    }

    public function messages(int $account,string $room,int $after): array
    {
        $member=$this->requireMember($account);
        $direct=$this->requireDirect($account,$room);
        $dir=$this->roomPath($room);
        $this->clean();
        $messages=array_values(array_filter($this->read($dir.'/messages.json'),
            fn($row)=>($row['category']??'chat')==='chat' && $this->live($row,time())));
        $since=array_values(array_filter($messages,static fn($row)=>$row['sequence']>$after));
        $page=array_slice($since,0,80);
        $cursor=$page ? $page[count($page)-1]['sequence'] : $after;
        $visible=array_values(array_filter($page,static fn($row)=>!isset($member['blocked'][$row['sender_id']])));
        // Refresh reactions on recent messages even when their sequence has not changed.
        $updates=[];
        foreach (array_slice($messages,-80) as $msg) {
            if (!empty($msg['removed']) || isset($member['blocked'][$msg['sender_id']])) continue;
            $wire=$this->wire($msg,$account,$room);
            $updates[]=['id'=>$wire['id'],'my_reaction'=>$wire['my_reaction']??null,
                'reaction_counts'=>$wire['reaction_counts']??(object)[]]+($room==='general'?['sender_id'=>$wire['sender_id']]:[]);
        }
        return ['items'=>array_map(fn($msg)=>$this->wire($msg,$account,$room),$visible),'cursor'=>$cursor,
            'reaction_updates'=>$updates,'direct'=>$direct,'has_more'=>count($since)>count($page),
            'removed'=>array_values(array_column(array_filter($messages,static fn($row)=>!empty($row['removed'])),'id'))];
    }

    public function visibleRoomMembers(int $account,array $candidates):array
    {
        $viewer=$this->requireMember($account);$out=[];
        foreach(array_slice($candidates,0,50) as $person){
            $id=(int)($person['account_id']??0);if($id<1||isset($viewer['blocked'][$id]))continue;
            $member=$this->read($this->memberPath($id));
            if(!empty($member['suspended'])||($member['terms']??0)!==self::TERMS_VERSION||isset($member['blocked'][$account]))continue;
            $out[]=$person;
        }
        return $out;
    }

    public function updates(int $account,array $rooms,bool $includeStatuses=true): array
    {
        $member=$this->requireMember($account);
        $this->clean();
        $posts=[];
        foreach ($rooms as $entry) {
            if (!in_array($entry['kind'],['general','centre'],true)) continue;
            $room=$entry['id'];
            foreach ($this->read($this->roomPath($room).'/messages.json') as $row) {
                if (($row['category']??'chat')!=='post' || !empty($row['removed']) || isset($member['blocked'][$row['sender_id']]) || !$this->live($row,time())) continue;
                $posts[]=$this->wire($row,$account,$room)+['room'=>$room,'audience'=>$entry['title']];
            }
        }
        usort($posts,static fn($a,$b)=>$b['sequence']<=>$a['sequence']);
        return ['posts'=>array_slice($posts,0,60),'statuses'=>$includeStatuses?$this->statuses($account,$rooms)['items']:[]];
    }

    private static function statusRoom(string $room): bool
    {
        return (bool)preg_match('/\A(?:course-[a-z0-9_-]{5,32}|(?:centre|programme)-[a-f0-9]{20})\z/D',$room);
    }

    private function statusVisible(int $viewer,string $room,array $row,array $member,array $scopes): bool
    {
        if (!self::statusRoom($room) || ($row['category']??'')!=='status' || !empty($row['removed']) || !$this->live($row,time())) return false;
        $author=(int)$row['sender_id'];
        if ($author===$viewer) return true;
        if (isset($member['blocked'][$author]) || !isset($scopes[$author])) return false;
        if (!in_array($room,array_column(self::rooms($scopes[$author]),'id'),true)) return false;
        $their=$this->read($this->memberPath($author));
        return ($their['terms']??0)===self::TERMS_VERSION && empty($their['suspended']) && !isset($their['blocked'][$viewer]);
    }

    private function statusWire(array $row,int $viewer,array $room): array
    {
        return $this->wire($row,$viewer,$room['id'])+[
            'room'=>$room['id'],'audience'=>$room['title'],'expires_at'=>(int)$row['time']+self::STATUS_TTL,
        ];
    }

    public function statuses(int $account,array $rooms): array
    {
        $member=$this->requireMember($account);
        $this->clean();
        $audiences=[];
        $candidates=[];
        foreach ($rooms as $room) {
            if (!self::statusRoom($room['id'])) continue;
            $audiences[$room['id']]=$room;
            foreach ($this->read($this->roomPath($room['id']).'/messages.json') as $row) {
                if (($row['category']??'')==='status' && empty($row['removed']) && $this->live($row,time())) {
                    $candidates[]=$row+['room'=>$room['id']];
                }
            }
        }
        usort($candidates,static fn($a,$b)=>$b['sequence']<=>$a['sequence']);
        $candidates=array_slice($candidates,0,250);
        $scopes=$this->workspace?->communityScopes(array_column($candidates,'sender_id'))??[];
        $items=[];
        foreach ($candidates as $row) {
            if ($this->statusVisible($account,$row['room'],$row,$member,$scopes)) $items[]=$this->statusWire($row,$account,$audiences[$row['room']]);
            if (count($items)===50) break;
        }
        return ['items'=>$items,'audiences'=>array_values($audiences)];
    }

    private function requireVisibleStatus(int $account,string $room,array $row,array $member): void
    {
        $scopes=$this->workspace?->communityScopes([(int)$row['sender_id']])??[];
        if (!$this->statusVisible($account,$room,$row,$member,$scopes)) {
            throw new NuFailure(404,'COMMUNITY_STATUS','This status is no longer available to this group.');
        }
    }

    public function status(int $account,array $room,string $id): array
    {
        $member=$this->requireMember($account);
        $row=$this->find($this->roomPath($room['id']),$id);
        $this->requireVisibleStatus($account,$room['id'],$row,$member);
        return $this->statusWire($row,$account,$room);
    }

    public function deleteStatus(int $account,string $room,string $id): void
    {
        $this->requireMember($account);
        $this->locked(function()use($account,$room,$id):void {
            $dir=$this->roomPath($room);
            $index=$dir.'/messages.json';
            $rows=$this->read($index);
            foreach ($rows as &$row) {
                if ($row['id']!==$id || ($row['category']??'')!=='status' || (int)$row['sender_id']!==$account) continue;
                $row['removed']=true;
                $row['text']='';
                $row['attachment']=null;
                unset($row['reactions']);
                unset($row);
                $this->write($index,$rows);
                $asset=$dir.'/'.$id.'.media';
                if (is_file($asset)) unlink($asset);
                return;
            }
            throw new NuFailure(404,'COMMUNITY_STATUS','Your status is no longer available.');
        });
    }

    public function react(int $account,string $room,string $id,mixed $reaction): array
    {
        $member=$this->requireMember($account);
        $this->requireDirect($account,$room);
        if ($reaction!==null && !in_array($reaction,self::REACTIONS,true)) {
            throw new NuFailure(422,'COMMUNITY_REACTION','Choose a reaction shown on this post.');
        }
        return $this->locked(function()use($account,$member,$room,$id,$reaction):array {
            $dir=$this->roomPath($room);
            $target=$this->find($dir,$id);
            if (($target['category']??'')==='status') $this->requireVisibleStatus($account,$room,$target,$member);
            if (!in_array($target['category']??'chat',['chat','post','status'],true) || !empty($target['removed']) || isset($member['blocked'][$target['sender_id']])) {
                throw new NuFailure(404,'COMMUNITY_MESSAGE','This post is unavailable.');
            }
            $rows=$this->read($dir.'/messages.json');
            foreach ($rows as &$row) {
                if ($row['id']!==$id) continue;
                $values=$row['reactions']??[];
                if ($reaction===null) unset($values[$account]); else $values[$account]=$reaction;
                $row['reactions']=$values;
                $result=$row;
                break;
            }
            unset($row);
            $this->write($dir.'/messages.json',$rows);
            return $this->wire($result,$account,$room);
        });
    }

    private function attachmentType(string $kind,?array $upload): ?array
    {
        if ($kind==='text' && $upload===null) return null;
        if (!isset(self::MEDIA[$kind]) || !is_string($upload['tmp_name']??null) || ($upload['error']??null)!==UPLOAD_ERR_OK
            || !is_uploaded_file($upload['tmp_name'])) {
            throw new NuFailure(422,'COMMUNITY_ATTACHMENT','Choose a photo, video or audio file. Exam summaries, PDFs and other documents cannot be attached.');
        }
        $file=$upload['tmp_name'];
        $size=filesize($file);
        if (!$size || $size>self::MAX_MEDIA || ($kind==='voice' && $size>2*1024*1024)) {
            throw new NuFailure(413,'COMMUNITY_SIZE','Choose a file smaller than 12 MB or a shorter voice note.');
        }
        NuCommunitySharing::mediaOnly($file);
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
        $category=$body['category']??'chat';
        $key=$body['request_id']??null;
        $text=$body['text']??'';
        if (!is_string($kind) || !is_string($key) || !preg_match('/\A[a-f0-9]{32}\z/',$key) ||
            !is_string($text) || !mb_check_encoding($text,'UTF-8') || mb_strlen($text)>1500 ||
            (trim($text)==='' && $kind==='text')) {
            throw new NuFailure(422,'COMMUNITY_MESSAGE','Write a message of up to 1,500 characters or attach a file.');
        }
        if (!in_array($category,['chat','post','status'],true)
            || ($category==='status' && (!self::statusRoom($room) || !in_array($kind,['text','image','video'],true)))
            || ($category==='post' && ($room!=='general' && !str_starts_with($room,'centre-')))) {
            throw new NuFailure(422,'COMMUNITY_POST','Share a status with one course, study centre or programme group. Campus posts use Update Room or your study centre.');
        }
        $this->requireMember($account);
        $this->requireDirect($account,$room);
        NuCommunitySharing::check($text);
        $attachment=$this->attachmentType($kind,$upload);
        $dir=$this->roomPath($room);
        return $this->locked(function()use($account,$name,$room,$dir,$kind,$category,$key,$text,$body,$attachment,$upload):array {
            $member=$this->requireMember($account);
            $direct=$this->requireDirect($account,$room);
            $this->maintain();
            self::directory($dir);
            $index=$dir.'/messages.json';
            $stored=$this->read($index);
            foreach ($stored as $row) {
                if ($this->live($row,time()) && $row['sender_id']===(string)$account && $row['client_id']===$key) return $this->wire($row,$account,$room);
            }
            if ($direct!==null && $direct['state']!=='accepted') {
                if ($direct['state']!=='pending' || $direct['incoming'] || $kind!=='text' ||
                    !empty($this->read($dir.'/members.json')['intro_sent']) ||
                    array_filter($stored,static fn($row)=>(int)$row['sender_id']===$account)) {
                    throw new NuFailure(403,'COMMUNITY_DM','Wait for the other student to accept the chat request.');
                }
            }
            $reply=$category==='chat'?$this->readReply($account,$room,$body['reply']??null):null;
            $minute=intdiv(time(),60);
            $sent=($member['minute']??0)===$minute?($member['sent']??0):0;
            if ($sent>=10) throw new NuFailure(429,'COMMUNITY_RATE','Please wait briefly before sending another message.');
            $member['minute']=$minute;
            $member['sent']=$sent+1;
            $this->write($this->memberPath($account),$member);
            $last=$stored ? $stored[count($stored)-1]['sequence'] : 0;
            $retained=array_values(array_filter($stored,fn($row)=>$this->live($row,time())));
            $limit=match($category){'post'=>100,'status'=>100,default=>self::MAX_ROOM_MESSAGES};
            $matching=array_filter($retained,static fn($row)=>($row['category']??'chat')===$category);
            $drop=array_fill_keys(array_column(array_slice($matching,0,max(0,count($matching)-$limit+1)),'id'),true);
            $retained=array_values(array_filter($retained,static fn($row)=>!isset($drop[$row['id']])));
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
                'kind'=>$kind,'text'=>trim($text),'attachment'=>$attachment,'category'=>$category];
            if ($reply!==null) $message['reply']=$reply;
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
            if ($category==='chat') {
                $this->write($dir.'/activity.json',['sequence'=>$message['sequence'],'time'=>$message['time']]);
            }
            if ($direct!==null && $direct['state']==='pending') {
                $meta=$this->read($dir.'/members.json');
                $meta['intro_sent']=true;
                $this->write($dir.'/members.json',$meta);
            }
            return $this->wire($message,$account,$room);
        });
    }

    public function attachment(int $account,string $room,string $id): array
    {
        $member=$this->requireMember($account);
        $this->requireDirect($account,$room);
        $dir=$this->roomPath($room);
        $row=$this->find($dir,$id);
        if (($row['category']??'')==='status') $this->requireVisibleStatus($account,$room,$row,$member);
        if (isset($member['blocked'][$row['sender_id']])) throw new NuFailure(404,'COMMUNITY_ATTACHMENT','This attachment is unavailable.');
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
        $member=$this->requireMember($account);
        $this->requireDirect($account,$room);
        if (!in_array($reason,['Harassment or abuse','Spam or scam','Inappropriate material','Copyright or privacy','Other'],true)) {
            throw new NuFailure(422,'COMMUNITY_REPORT','Choose a reason for reporting this message.');
        }
        $this->locked(function()use($account,$room,$id,$reason,$member):void {
            $row=$this->find($this->roomPath($room),$id);
            if (($row['category']??'')==='status') $this->requireVisibleStatus($account,$room,$row,$member);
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
