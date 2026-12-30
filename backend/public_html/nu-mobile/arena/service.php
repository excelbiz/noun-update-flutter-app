<?php
declare(strict_types=1);
require_once dirname(__DIR__).'/core.php';
require_once dirname(__DIR__).'/mock/grade.php';
require_once dirname(__DIR__).'/study-commerce/wallet.php';

/** No entry fees, no wagers, no client-reported score or money. All times are server times. */
final class NuStudyArena {
    const QUESTIONS=10, GAME_SECONDS=600, INVITE_SECONDS=120, PRESENCE_SECONDS=90,
        REWARD_XP=1000, CREDIT_MINOR=5000, CAP_MINOR=50000, DAILY_WINS=3;
    const LEVELS=[
        [0,'Recruit'],[250,'Novice'],[750,'Apprentice'],[1500,'Explorer'],[2500,'Challenger'],
        [4000,'Strategist'],[6000,'Scholar'],[8500,'Veteran'],[12000,'Expert'],[17000,'Master'],
        [24000,'Grandmaster'],[33000,'Champion'],[45000,'Elite'],[60000,'Legend'],[80000,'Hall of Fame'],
    ];
    public function __construct(private PDO $db,private PDO $walletDb,private PDO $bank,
        private int $account,private string $semester,private string $alias='Student',private bool $cashMode=false){}
    private function edition():string{return $this->cashMode?'direct':'play';}
    private function q(string $sql,array $args=[]):PDOStatement{$s=$this->db->prepare($sql);$s->execute($args);return $s;}
    private function row(string $sql,array $args=[]):?array{return $this->q($sql,$args)->fetch(PDO::FETCH_ASSOC)?:null;}
    private function sum(string $sql,array $args=[]):int{return (int)$this->q($sql,$args)->fetchColumn();}
    private static function json(array $v):string{return json_encode($v,JSON_THROW_ON_ERROR|JSON_INVALID_UTF8_SUBSTITUTE);}
    private static function decode(?string $v):array{return $v===null?[]:json_decode($v,true,32,JSON_THROW_ON_ERROR);}
    private function tx(callable $fn):mixed{$this->db->beginTransaction();try{$r=$fn();$this->db->commit();return $r;}catch(Throwable $e){if($this->db->inTransaction())$this->db->rollBack();throw $e;}}
    private function lockAccounts(int ...$ids):void{
        $ids=array_values(array_unique($ids));sort($ids);
        foreach($ids as $id)$this->q('SELECT id FROM nu_accounts WHERE id=? FOR UPDATE',[$id])->fetchColumn();
    }
    private function code(mixed $raw):string{
        if(!is_string($raw)||!preg_match('/^[A-Z]{2,8}[0-9]{3,4}$/D',$raw))throw new NuFailure(422,'ARENA_COURSE','Choose a registered course.');
        return $raw;
    }
    private function eligible(int $who,string $course):bool{
        if(!$this->row("SELECT a.id FROM nu_accounts a JOIN nu_learning_enrolments e ON e.account_id=a.id
            WHERE a.id=? AND a.status='active' AND e.semester_key=? AND e.course_code=?",[$who,$this->semester,$course]))return false;
        $s=$this->walletDb->prepare('SELECT 1 FROM nu_learning_terms WHERE account_id=? AND semester_key=?');
        $s->execute([$who,$this->semester]);return (bool)$s->fetchColumn();
    }
    private function requireCourse(string $course):void{
        if(!$this->eligible($this->account,$course))throw new NuFailure(403,'ARENA_COURSE','Activate Study Hub and select this course for the active semester.');
    }
    private function walletId(int $who):int{
        return $this->sum("SELECT l.wallet_user_id FROM nu_accounts a JOIN nu_account_wallet_links l ON l.account_id=a.id
            WHERE a.id=? AND a.status='active' AND a.email_verified_at IS NOT NULL",[$who]);
    }
    private function safeAlias():string{
        $name=trim(preg_replace('/[^\p{L}\p{N} -]/u','',strip_tags($this->alias))??'');
        $first=preg_split('/\s+/u',$name)[0]??'Student';
        return mb_substr($first?:'Student',0,22).' · '.substr(hash('sha256','arena:'.$this->account),0,5);
    }
    public static function rank(int $xp):array{
        $level=0;
        foreach(self::LEVELS as $i=>$row){if($xp<$row[0])break;$level=$i;}
        return ['stage'=>$level+1,'name'=>self::LEVELS[$level][1],'threshold'=>self::LEVELS[$level][0],
            'next'=>self::LEVELS[$level+1][0]??null];
    }
    public static function xp(int $score,int $other):int{
        if($score<6)return 0;
        if($score>$other)return $score===10?50:($score>=8?40:20);
        if($score===$other)return $score>=8?15:0;
        return 10;
    }
    private function expire():void{
        // Bound to this user's own rows; no periodic full-table sweep.
        $this->q("UPDATE nu_arena_matches SET state='expired' WHERE state IN ('pending','playing') AND deadline<=?
         AND (challenger=? OR opponent=?)",[time(),$this->account,$this->account]);
    }
    private function activeFor(int $who):?array{
        return $this->row("SELECT id,edition FROM nu_arena_matches WHERE semester_key=? AND state IN ('pending','playing')
            AND deadline>? AND (challenger=? OR opponent=?) LIMIT 1",[$this->semester,time(),$who,$who]);
    }
    public function lobby(mixed $raw,bool $online):array{
        $code=$this->code($raw);$this->requireCourse($code);$this->expire();
        // A student who removed an active course must not be trapped by its old challenge.
        $this->q("UPDATE nu_arena_matches m SET state='expired' WHERE m.semester_key=? AND m.state IN ('pending','playing')
            AND (m.challenger=? OR m.opponent=?) AND NOT EXISTS(
                SELECT 1 FROM nu_learning_enrolments e WHERE e.account_id=? AND e.semester_key=m.semester_key AND e.course_code=m.course_code)",
            [$this->semester,$this->account,$this->account,$this->account]);
        if($online)$this->q('INSERT INTO nu_arena_presence(account_id,semester_key,course_code,edition,alias,seen) VALUES(?,?,?,?,?,?)
            ON DUPLICATE KEY UPDATE semester_key=VALUES(semester_key),course_code=VALUES(course_code),edition=VALUES(edition),alias=VALUES(alias),seen=VALUES(seen)',
            [$this->account,$this->semester,$code,$this->edition(),$this->safeAlias(),time()]);
        else $this->q('DELETE FROM nu_arena_presence WHERE account_id=?',[$this->account]);
        $players=$this->q("SELECT p.account_id,p.alias FROM nu_arena_presence p JOIN nu_learning_enrolments e
            ON e.account_id=p.account_id AND e.semester_key=p.semester_key AND e.course_code=p.course_code
            JOIN nu_accounts a ON a.id=p.account_id AND a.status='active'
            WHERE p.semester_key=? AND p.course_code=? AND p.edition=? AND p.account_id<>? AND p.seen>=?
            ORDER BY p.seen DESC LIMIT 25",[$this->semester,$code,$this->edition(),$this->account,time()-self::PRESENCE_SECONDS])->fetchAll(PDO::FETCH_ASSOC);
        $peers=[];
        if($players){
            $ids=array_map('intval',array_column($players,'account_id'));$marks=implode(',',array_fill(0,count($ids),'?'));
            $w=$this->walletDb->prepare("SELECT account_id FROM nu_learning_terms WHERE semester_key=? AND account_id IN ($marks)");
            $w->execute([$this->semester,...$ids]);$paid=array_fill_keys($w->fetchAll(PDO::FETCH_COLUMN),true);
            $busyRows=$this->q("SELECT challenger,opponent FROM nu_arena_matches WHERE semester_key=? AND state IN ('pending','playing')
                AND deadline>? AND (challenger IN ($marks) OR opponent IN ($marks))",[$this->semester,time(),...$ids,...$ids])->fetchAll(PDO::FETCH_ASSOC);
            $busy=[];foreach($busyRows as $b){$busy[$b['challenger']]=true;$busy[$b['opponent']]=true;}
            $points=$this->q("SELECT account_id,SUM(xp) FROM nu_arena_awards WHERE account_id IN ($marks) GROUP BY account_id",$ids)->fetchAll(PDO::FETCH_KEY_PAIR);
            foreach($players as $p){
                $id=(int)$p['account_id'];if(!isset($paid[$id])||isset($busy[$id]))continue;
                $xp=(int)($points[$id]??0);
                $peers[]=['id'=>(string)$id,'alias'=>$p['alias'],'xp'=>$xp,'rank'=>self::rank($xp)['name']];
            }
        }
        $active=$this->activeFor($this->account);
        $last=$this->row("SELECT id FROM nu_arena_matches WHERE semester_key=? AND course_code=? AND edition=? AND (challenger=? OR opponent=?)
            ORDER BY created DESC,id DESC LIMIT 1",[$this->semester,$code,$this->edition(),$this->account,$this->account]);
        $top=$this->q("SELECT account_id,MAX(alias) alias,SUM(xp) xp FROM nu_arena_awards
            WHERE semester_key=? AND course_code=? GROUP BY account_id ORDER BY xp DESC,account_id LIMIT 20",
            [$this->semester,$code])->fetchAll(PDO::FETCH_ASSOC);
        $leader=[];foreach($top as $i=>$p)$leader[]=['position'=>$i+1,'alias'=>$p['alias'],'xp'=>(int)$p['xp'],'me'=>(int)$p['account_id']===$this->account];
        $lifetime=$this->sum('SELECT COALESCE(SUM(xp),0) FROM nu_arena_awards WHERE account_id=?',[$this->account]);
        $reward=$this->sum('SELECT COALESCE(SUM(reward_xp),0) FROM nu_arena_awards WHERE account_id=? AND semester_key=?',[$this->account,$this->semester]);
        $reserved=$this->sum("SELECT COALESCE(SUM(points),0) FROM nu_arena_claims WHERE account_id=? AND semester_key=?",[$this->account,$this->semester]);
        $used=$this->sum("SELECT COALESCE(SUM(amount_minor),0) FROM nu_arena_claims WHERE account_id=? AND semester_key=? AND state<>'declined'",[$this->account,$this->semester]);
        $budget=$this->row('SELECT enabled,budget_minor FROM nu_arena_budgets WHERE semester_key=?',[$this->semester]);
        $claims=$this->q("SELECT id,state,amount_minor,wallet_reference FROM nu_arena_claims WHERE account_id=? AND semester_key=? ORDER BY created_at DESC LIMIT 10",[$this->account,$this->semester])->fetchAll(PDO::FETCH_ASSOC);
        return ['account_id'=>(string)$this->account,'semester'=>$this->semester,'course'=>$code,'players'=>$peers,
            'leaderboard'=>$leader,'lifetime_xp'=>$lifetime,'rank'=>self::rank($lifetime),'levels'=>self::LEVELS,
            'reward_xp'=>$this->cashMode?max(0,$reward-$reserved):0,'reserved_minor'=>$this->cashMode?$used:0,'reward_block'=>$this->cashMode?self::REWARD_XP:0,'credit_minor'=>$this->cashMode?self::CREDIT_MINOR:0,
            'cap_minor'=>$this->cashMode?self::CAP_MINOR:0,'claims_open'=>$this->cashMode&&(int)($budget['enabled']??0)===1,
            'rewards_available'=>$this->cashMode,'claims'=>$this->cashMode?$claims:[],
            'active_id'=>($active['edition']??null)===$this->edition()?$active['id']:null,'last_id'=>$last['id']??null];
    }
    public function invite(mixed $raw,mixed $peer):array{
        $code=$this->code($raw);$this->requireCourse($code);
        if(!is_string($peer)||!ctype_digit($peer)||($id=(int)$peer)<1||$id===$this->account)
            throw new NuFailure(422,'ARENA_OPPONENT','Choose another course mate.');
        // Both students must opt in via an active course lobby heartbeat.
        if(!$this->eligible($id,$code))throw new NuFailure(409,'ARENA_OFFLINE','This student is no longer available.');
        return $this->tx(function()use($id,$code){
            $this->lockAccounts($this->account,$id);
            $existing=$this->activeFor($this->account);
            if($existing){if($existing['edition']!==$this->edition())throw new NuFailure(409,'ARENA_BUSY','You already have an active challenge.');return ['id'=>$existing['id']];}
            if($this->activeFor($id))throw new NuFailure(409,'ARENA_BUSY','This course mate is already in a challenge.');
            $p=$this->row('SELECT alias FROM nu_arena_presence WHERE account_id=? AND semester_key=? AND course_code=? AND edition=? AND seen>=?',
                [$id,$this->semester,$code,$this->edition(),time()-self::PRESENCE_SECONDS]);
            $own=$this->row('SELECT 1 FROM nu_arena_presence WHERE account_id=? AND semester_key=? AND course_code=? AND edition=? AND seen>=?',
                [$this->account,$this->semester,$code,$this->edition(),time()-self::PRESENCE_SECONDS]);
            if(!$own)throw new NuFailure(409,'ARENA_OFFLINE','Go online in the Arena lobby before challenging a student.');
            if(!$p)throw new NuFailure(409,'ARENA_OFFLINE','This student is no longer available.');
            $match=bin2hex(random_bytes(16));$now=time();
            $this->q("INSERT INTO nu_arena_matches(id,semester_key,course_code,challenger,opponent,alias_a,alias_b,edition,state,created,deadline)
                VALUES(?,?,?,?,?,?,?,?,'pending',?,?)",[$match,$this->semester,$code,$this->account,$id,$this->safeAlias(),$p['alias'],$this->edition(),$now,$now+self::INVITE_SECONDS]);
            return ['id'=>$match];
        });
    }
    private function owned(string $id,bool $lock=false):array{
        if(!preg_match('/^[a-f0-9]{32}$/D',$id))throw new NuFailure(404,'ARENA_MATCH','Challenge unavailable.');
        $r=$this->row('SELECT * FROM nu_arena_matches WHERE id=? AND semester_key=? AND edition=? AND (challenger=? OR opponent=?)'.($lock?' FOR UPDATE':''),
            [$id,$this->semester,$this->edition(),$this->account,$this->account]);
        if(!$r)throw new NuFailure(404,'ARENA_MATCH','Challenge unavailable.');
        return $r;
    }
    /** Only use gradeable, distinct, four-option MCQs; never send answer keys to clients. */
    public static function pack(array $rows):array{
        $valid=[];$seen=[];
        foreach($rows as $row){
            if(nuQuizQuestionType($row)!=='mcq')continue;
            $opts=nuQuizOptions($row);$grade=nuQuizGradeQuestion($row,null);
            $prompt=trim(html_entity_decode(strip_tags((string)($row['question_text']??'')),ENT_QUOTES|ENT_HTML5,'UTF-8'));
            $key=nuQuizNormalise($prompt);
            if(!$opts||count($opts)!==4||!$grade['counted']||$key===''||isset($seen[$key])||mb_strlen($prompt)>1500)continue;
            $opts=array_map(static fn($o)=>trim(html_entity_decode(strip_tags($o),ENT_QUOTES|ENT_HTML5,'UTF-8')),$opts);
            if(count(array_unique(array_map('nuQuizNormalise',$opts)))!==4||min(array_map('mb_strlen',$opts))<1||max(array_map('mb_strlen',$opts))>500)continue;
            $seen[$key]=true;$valid[]=['question'=>$prompt,'options'=>$opts,'correct'=>ord($grade['correct_letter'])-65];
        }
        if(count($valid)<self::QUESTIONS)throw new NuFailure(409,'ARENA_BANK','This course needs more verified quiz questions before competitions can begin.');
        shuffle($valid);$selected=array_slice($valid,0,self::QUESTIONS);
        $shuffle=static function(array $q):array{
            $indices=[0,1,2,3];shuffle($indices);return ['question'=>$q['question'],'options'=>array_map(fn($i)=>$q['options'][$i],$indices),
                'correct'=>array_search($q['correct'],$indices,true)];
        };
        return [array_map($shuffle,$selected),array_map($shuffle,$selected),count($valid)>=30];
    }
    private function questionPack(string $code):array{
        $s=$this->bank->prepare("SELECT q.question_text,q.question_type,q.options,q.answer FROM questions q
            JOIN courses c ON c.id=q.course_id WHERE c.name=? AND q.question_type='mcq' ORDER BY RAND() LIMIT 100");
        $s->execute([$code]);return self::pack($s->fetchAll(PDO::FETCH_ASSOC));
    }
    public function decide(string $id,bool $accept):array{
        $r=$this->owned($id);$this->requireCourse($r['course_code']);
        if((int)$r['opponent']!==$this->account)throw new NuFailure(403,'ARENA_INVITE','Only the invited student may respond.');
        if($r['state']!=='pending')return $this->view($id);
        if(!$this->eligible((int)$r['challenger'],$r['course_code']))throw new NuFailure(409,'ARENA_COURSE','The challenger has left this course.');
        $pack=$accept?$this->questionPack($r['course_code']):null;
        $this->tx(function()use($id,$accept,$pack){
            $r=$this->owned($id,true);if($r['state']!=='pending')return;
            if((int)$r['deadline']<=time())throw new NuFailure(409,'ARENA_EXPIRED','The invitation expired.');
            if(!$accept){$this->q("UPDATE nu_arena_matches SET state='declined' WHERE id=?",[$id]);return;}
            $this->q("UPDATE nu_arena_matches SET state='playing',deadline=?,questions_a=?,questions_b=?,rewardable=? WHERE id=?",
                [time()+self::GAME_SECONDS,self::json($pack[0]),self::json($pack[1]),(int)($pack[2]&&$this->cashMode),$id]);
        });
        return $this->view($id);
    }
    public function view(string $id):array{
        $this->expire();$r=$this->owned($id);$this->requireCourse($r['course_code']);
        $a=(int)$r['challenger']===$this->account;$side=$a?'a':'b';$other=$a?'b':'a';
        $sent=$r['score_'.$side]!==null;$done=$r['state']==='done';
        $award=$done?$this->row('SELECT xp,reward_xp FROM nu_arena_awards WHERE match_id=? AND account_id=?',[$id,$this->account]):null;
        $questions=[];
        if($r['state']==='playing'&&!$sent){
            foreach(self::decode($r['questions_'.$side]) as $q)$questions[]=['question'=>$q['question'],'options'=>$q['options']];
        }
        return ['id'=>$id,'account_id'=>(string)$this->account,'course'=>$r['course_code'],'semester'=>$this->semester,
            'state'=>$r['state'],'incoming'=>!$a,'opponent'=>$r['alias_'.$other],'deadline'=>(int)$r['deadline'],'server_now'=>time(),
            'submitted'=>$sent,'questions'=>$questions,'my_score'=>$sent?(int)$r['score_'.$side]:null,
            'other_score'=>$done?(int)$r['score_'.$other]:null,'xp'=>(int)($award['xp']??0),'reward_xp'=>$this->cashMode?(int)($award['reward_xp']??0):0];
    }
    public function submit(string $id,mixed $answers):array{
        $r=$this->owned($id);$this->requireCourse($r['course_code']);
        if(!is_array($answers)||!array_is_list($answers)||count($answers)!==self::QUESTIONS||
            count(array_filter($answers,static fn($v)=>is_int($v)&&$v>=0&&$v<=3))!==self::QUESTIONS)
            throw new NuFailure(422,'ARENA_ANSWERS','Answer all ten questions before submitting.');
        $this->tx(function()use($id,$r,$answers){
            // Lock both players in deterministic order before match; prevents concurrent reward farming.
            $this->lockAccounts((int)$r['challenger'],(int)$r['opponent']);
            $r=$this->owned($id,true);$side=(int)$r['challenger']===$this->account?'a':'b';
            if($r['score_'.$side]!==null)return; // exact-once, frozen first submission
            if($r['state']!=='playing'||(int)$r['deadline']<=time())throw new NuFailure(409,'ARENA_EXPIRED','The challenge has expired. No XP was awarded.');
            $questions=self::decode($r['questions_'.$side]);$score=0;
            foreach($questions as $i=>$q)if($q['correct']===$answers[$i])$score++;
            $this->q("UPDATE nu_arena_matches SET score_$side=?,answers_$side=? WHERE id=?",[$score,self::json($answers),$id]);
            $r['score_'.$side]=$score;
            if($r['score_a']===null||$r['score_b']===null)return;
            $a=(int)$r['challenger'];$b=(int)$r['opponent'];$day=gmdate('Y-m-d',time()+3600);
            $walletA=$this->walletId($a);$walletB=$this->walletId($b);
            $bothEligible=$this->eligible($a,$r['course_code'])&&$this->eligible($b,$r['course_code']);
            foreach([['a','b',$a,$b],['b','a',$b,$a]] as [$p,$o,$who,$rival]){
                $score=(int)$r['score_'.$p];$other=(int)$r['score_'.$o];$xp=$bothEligible?self::xp($score,$other):0;$reward=0;
                $ranked=$this->sum('SELECT COUNT(*) FROM nu_arena_awards WHERE account_id=? AND day_key=? AND xp>0',[$who,$day]);
                $pairRanked=$this->sum('SELECT COUNT(DISTINCT match_id) FROM nu_arena_awards WHERE account_id=? AND rival_id=? AND day_key=? AND xp>0',[$who,$rival,$day]);
                if($ranked>=10||$pairRanked>=2)$xp=0;
                // Strictly rewarded games. No solo XP, ties, weak wins, shared wallets, or repeat opponents.
                if($xp>=40&&$score>$other&&$other>=5&&$walletA>0&&$walletB>0&&$walletA!==$walletB&&(int)$r['rewardable']===1){
                    $wins=$this->sum('SELECT COUNT(*) FROM nu_arena_awards WHERE account_id=? AND day_key=? AND reward_xp>0',[$who,$day]);
                    $pair=$this->sum('SELECT COUNT(*) FROM nu_arena_awards WHERE day_key=? AND reward_xp>0 AND ((account_id=? AND rival_id=?) OR (account_id=? AND rival_id=?))',[$day,$who,$rival,$rival,$who]);
                    $prior=$this->sum('SELECT COALESCE(SUM(reward_xp),0) FROM nu_arena_awards WHERE account_id=? AND semester_key=?',[$who,$this->semester]);
                    if($wins<self::DAILY_WINS&&$pair===0)$reward=min($xp,max(0,intdiv(self::CAP_MINOR,self::CREDIT_MINOR)*self::REWARD_XP-$prior));
                }
                $this->q('INSERT INTO nu_arena_awards(match_id,account_id,rival_id,semester_key,course_code,alias,xp,reward_xp,day_key) VALUES(?,?,?,?,?,?,?,?,?)',
                    [$id,$who,$rival,$this->semester,$r['course_code'],$r['alias_'.$p],$xp,$reward,$day]);
            }
            $this->q("UPDATE nu_arena_matches SET state='done' WHERE id=?",[$id]);
        });
        return $this->view($id);
    }
    public function redeem(string $key):array{
        if(!$this->cashMode)throw new NuFailure(403,'ARENA_RANK_ONLY','Wallet rewards are unavailable in this edition.');
        if(!preg_match('/^[a-f0-9]{32}$/D',$key))throw new NuFailure(422,'ARENA_REQUEST','Refresh and try again.');
        $walletId=$this->walletId($this->account);
        if($walletId<1)throw new NuFailure(403,'ARENA_WALLET','Verify your account email and link your wallet.');
        return $this->tx(function()use($key,$walletId){
            $this->lockAccounts($this->account);
            $existing=$this->row('SELECT id,account_id,semester_key,state FROM nu_arena_claims WHERE id=?',[$key]);
            if($existing){if((int)$existing['account_id']!==$this->account||$existing['semester_key']!==$this->semester)throw new NuFailure(409,'ARENA_REQUEST','Refresh and try again.');
                return ['id'=>$key,'state'=>$existing['state']];}
            $budget=$this->row('SELECT * FROM nu_arena_budgets WHERE semester_key=? FOR UPDATE',[$this->semester]);
            if(!$budget||(int)$budget['enabled']!==1)throw new NuFailure(409,'ARENA_REWARDS_PAUSED','Wallet reward claims are not open for this semester.');
            $earned=$this->sum('SELECT COALESCE(SUM(reward_xp),0) FROM nu_arena_awards WHERE account_id=? AND semester_key=?',[$this->account,$this->semester]);
            $used=$this->row("SELECT COALESCE(SUM(points),0) points,COALESCE(SUM(CASE WHEN state<>'declined' THEN amount_minor ELSE 0 END),0) amount FROM nu_arena_claims WHERE account_id=? AND semester_key=?",[$this->account,$this->semester]);
            $walletUsed=$this->sum("SELECT COALESCE(SUM(amount_minor),0) FROM nu_arena_claims WHERE wallet_user_id=? AND semester_key=? AND state<>'declined'",[$walletId,$this->semester]);
            $total=$this->sum("SELECT COALESCE(SUM(amount_minor),0) FROM nu_arena_claims WHERE semester_key=? AND state<>'declined'",[$this->semester]);
            if($earned-(int)$used['points']<self::REWARD_XP||max((int)$used['amount'],$walletUsed)+self::CREDIT_MINOR>self::CAP_MINOR)
                throw new NuFailure(409,'ARENA_REWARD_XP','You need 1,000 eligible game XP and room within the ₦500 semester cap.');
            if($total+self::CREDIT_MINOR>(int)$budget['budget_minor'])throw new NuFailure(409,'ARENA_BUDGET','The semester reward budget is fully reserved.');
            $this->q('INSERT INTO nu_arena_claims(id,account_id,semester_key,wallet_user_id,points,amount_minor) VALUES(?,?,?,?,?,?)',
                [$key,$this->account,$this->semester,$walletId,self::REWARD_XP,self::CREDIT_MINOR]);
            return ['id'=>$key,'state'=>'pending'];
        });
    }
    public function claims():array{
        $claims=$this->q("SELECT * FROM nu_arena_claims WHERE state IN ('pending','approved') ORDER BY created_at LIMIT 80")->fetchAll(PDO::FETCH_ASSOC);
        foreach($claims as &$r){
            $r['evidence']=$this->q("SELECT a.course_code,a.day_key,a.rival_id,a.reward_xp,m.score_a,m.score_b,m.challenger
                FROM nu_arena_awards a JOIN nu_arena_matches m ON m.id=a.match_id WHERE a.account_id=? AND a.semester_key=? AND a.reward_xp>0
                ORDER BY a.day_key DESC,a.match_id DESC LIMIT 80",[$r['account_id'],$r['semester_key']])->fetchAll(PDO::FETCH_ASSOC);
            $r['earned']=$this->sum('SELECT COALESCE(SUM(reward_xp),0) FROM nu_arena_awards WHERE account_id=? AND semester_key=?',[$r['account_id'],$r['semester_key']]);
        }
        unset($r);return $claims;
    }
    public function budget():array{return $this->row('SELECT * FROM nu_arena_budgets WHERE semester_key=?',[$this->semester])??['enabled'=>0,'budget_minor'=>0];}
    public function setBudget(int $amount,bool $enabled,string $actor):void{
        if($amount<0||$amount>100000000)throw new InvalidArgumentException('Budget must be between ₦0 and ₦1,000,000.');
        $this->tx(function()use($amount,$enabled,$actor){
            $this->q('INSERT IGNORE INTO nu_arena_budgets(semester_key) VALUES(?)',[$this->semester]);
            $this->q('SELECT semester_key FROM nu_arena_budgets WHERE semester_key=? FOR UPDATE',[$this->semester])->fetchColumn();
            $used=$this->sum("SELECT COALESCE(SUM(amount_minor),0) FROM nu_arena_claims WHERE semester_key=? AND state<>'declined'",[$this->semester]);
            if($amount<$used)throw new InvalidArgumentException('Budget cannot be reduced below already reserved rewards.');
            $this->q('UPDATE nu_arena_budgets SET budget_minor=?,enabled=?,updated_by=? WHERE semester_key=?',[$amount,(int)$enabled,$actor,$this->semester]);
        });
    }
    public function review(string $id,bool $approve,string $actor,string $reason):string{
        if(!preg_match('/^[a-f0-9]{32}$/D',$id)||trim($reason)===''||mb_strlen($reason)>240)throw new InvalidArgumentException('Select a claim and enter a review reason.');
        $r=$this->tx(function()use($id,$approve,$actor,$reason){
            $r=$this->row('SELECT * FROM nu_arena_claims WHERE id=? FOR UPDATE',[$id]);
            if(!$r)throw new InvalidArgumentException('Claim not found.');
            if($r['state']==='credited')return $r;
            if($r['state']==='declined')throw new InvalidArgumentException('Claim was declined.');
            if(!$approve){
                if($r['state']!=='pending')throw new InvalidArgumentException('An approved claim must be reconciled, not declined.');
                // A rejected claim cannot be recycled to create unlimited approvals.
                $this->q("UPDATE nu_arena_claims SET state='declined',reviewed_by=?,review_reason=? WHERE id=?",[$actor,$reason,$id]);return ['state'=>'declined'];
            }
            if($this->walletId((int)$r['account_id'])!==(int)$r['wallet_user_id'])throw new InvalidArgumentException('Wallet link or account verification changed. Investigate before crediting.');
            if($r['state']==='pending')$this->q("UPDATE nu_arena_claims SET state='approved',reviewed_by=?,review_reason=? WHERE id=?",[$actor,$reason,$id]);
            return $r;
        });
        if($r['state']==='declined')return 'Declined';
        if($r['state']==='credited')return (string)$r['wallet_reference'];
        $wallet=new NuStudyWallet($this->walletDb,(int)$r['account_id'],(int)$r['wallet_user_id']);
        $reference=$wallet->purchase([],function(array $balance)use($wallet,$r,$id,$actor){
            $key='study-arena:'.$id;
            $prior=$wallet->row('SELECT ledger_reference,wallet_user_id,amount_minor,service_code FROM nu_cwallet_ledger WHERE idempotency_key=?',[$key]);
            if($prior){if((int)$prior['wallet_user_id']!==$wallet->walletUser||(int)$prior['amount_minor']!==self::CREDIT_MINOR||$prior['service_code']!=='study_arena_reward')
                throw new RuntimeException('Reward ledger mismatch.');return $prior['ledger_reference'];}
            if((int)$r['amount_minor']!==self::CREDIT_MINOR||(int)$r['points']!==self::REWARD_XP)throw new RuntimeException('Reward amount mismatch.');
            $before=(int)$balance['balance_minor'];$after=$before+self::CREDIT_MINOR;$ref='NUA-'.strtoupper($id);
            $changed=$wallet->run('UPDATE nu_cwallet_accounts SET balance_minor=?,updated_at=UTC_TIMESTAMP() WHERE id=? AND balance_minor=?',[$after,$balance['id'],$before]);
            if($changed->rowCount()!==1)throw new RuntimeException('Wallet balance changed.');
            $wallet->run("INSERT INTO nu_cwallet_ledger(wallet_account_id,wallet_user_id,ledger_reference,entry_type,amount_minor,currency,
              balance_before_minor,balance_after_minor,service_code,service_reference,idempotency_key,description,metadata_json,created_at)
              VALUES(?,?,?,'credit',?,'NGN',?,?,?,?,?,?,?,UTC_TIMESTAMP())",
              [$balance['id'],$wallet->walletUser,$ref,self::CREDIT_MINOR,$before,$after,'study_arena_reward',$id,$key,'Approved Study Arena game reward',
                self::json(['semester'=>$r['semester_key'],'reviewed_by'=>$actor])]);
            return $ref;
        });
        $this->q("UPDATE nu_arena_claims SET state='credited',wallet_reference=? WHERE id=? AND state='approved'",[$reference,$id]);
        return $reference;
    }
}
