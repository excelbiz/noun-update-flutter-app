<?php
declare(strict_types=1);
require_once dirname(__DIR__).'/arena/service.php';

/** Update Room is the original general room; badges derive solely from awarded Arena XP. */
final class NuUpdateRoom {
    private const PRESENCE_SECONDS=90, ROSTER_LIMIT=25;
    public function __construct(private PDO $db){}
    /** Batch lookups, not one database round trip per displayed message. */
    public function ranks(array $ids):array{
        $ids=array_values(array_unique(array_filter(array_map('intval',$ids),static fn($id)=>$id>0)));
        if(!$ids)return [];
        $ids=array_slice($ids,0,210);
        $marks=implode(',',array_fill(0,count($ids),'?'));
        $s=$this->db->prepare("SELECT account_id,COALESCE(SUM(xp),0) FROM nu_arena_awards WHERE account_id IN ($marks) GROUP BY account_id");
        $s->execute($ids);$points=$s->fetchAll(PDO::FETCH_KEY_PAIR);$out=[];
        foreach($ids as $id){$xp=(int)($points[$id]??0);$out[$id]=NuStudyArena::rank($xp)+['xp'=>$xp];}
        return $out;
    }
    /** Only used by an accepted member actively viewing this room. */
    public function presence(int $account,string $name):array{
        $s=$this->db->prepare('INSERT INTO nu_update_room_presence(account_id,display_name,seen) VALUES(?,?,?)
            ON DUPLICATE KEY UPDATE display_name=VALUES(display_name),seen=VALUES(seen)');
        $s->execute([$account,mb_substr(trim($name)?:'NOUN student',0,80),time()]);
        $s=$this->db->prepare("SELECT p.account_id,p.display_name FROM nu_update_room_presence p JOIN nu_accounts a
            ON a.id=p.account_id AND a.status='active' WHERE p.seen>=? ORDER BY p.seen DESC,p.account_id LIMIT 50");
        $s->execute([time()-self::PRESENCE_SECONDS]);
        return $s->fetchAll(PDO::FETCH_ASSOC);
    }
    public function describe(int $account):array{
        return ['my_rank'=>$this->ranks([$account])[$account]??null,'levels'=>NuStudyArena::LEVELS];
    }
    public function decorate(array $data,int $account,array $roster=[]):array{
        $ids=[$account,...array_column($data['items']??[],'sender_id'),
            ...array_column($data['reaction_updates']??[],'sender_id'),...array_column($roster,'account_id')];
        $ranks=$this->ranks($ids);
        foreach($data['items']??[] as $i=>$item){
            if(isset($item['sender_id'],$ranks[(int)$item['sender_id']]))$data['items'][$i]['rank']=$ranks[(int)$item['sender_id']];
        }
        foreach($data['reaction_updates']??[] as $i=>$item){
            if(isset($item['sender_id'],$ranks[(int)$item['sender_id']]))$data['reaction_updates'][$i]['rank']=$ranks[(int)$item['sender_id']];
        }
        $data['room_rank']=$ranks[$account]??null;
        $data['room_levels']=NuStudyArena::LEVELS;
        return $data;
    }
    public function roster(array $visible,int $account):array{
        $visible=array_slice($visible,0,self::ROSTER_LIMIT);
        $ranks=$this->ranks(array_column($visible,'account_id'));
        return array_map(static fn($p)=>['id'=>(string)$p['account_id'],'name'=>$p['display_name'],
            'me'=>(int)$p['account_id']===$account,'rank'=>$ranks[(int)$p['account_id']]??null],$visible);
    }
    public function sent(array $message,int $account):array{
        if(!empty($message['removed']))return $message;
        $message['rank']=$this->ranks([$account])[$account]??null;
        return $message;
    }
}
