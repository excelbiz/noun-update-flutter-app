<?php
declare(strict_types=1);
require_once dirname(__DIR__).'/core.php';
require_once dirname(__DIR__).'/workspace/service.php';
require_once dirname(__DIR__).'/study-commerce/wallet.php';

/** The Mock admin's existing setting is the source of truth. Never infer it from a date. */
final class NuSemesterLearning {
    public const PRICE = 200000; // kobo
    public function __construct(private PDO $db, private PDO $mock, private int $account) {}
    public static function semester(mixed $value): string {
        if (!is_string($value) || !preg_match('/^20[0-9]{2}_[12]$/D', $value))
            throw new NuFailure(503,'SEMESTER_UNAVAILABLE','The active semester is not configured.');
        return $value;
    }
    public static function code(mixed $value): string {
        $code=is_string($value)?strtoupper(trim($value)):'';
        if (!preg_match('/^[A-Z]{2,8}[0-9]{3,4}$/D',$code))
            throw new NuFailure(422,'COURSE_CODE','Enter a valid course code.');
        return $code;
    }
    private function run(PDO $db,string $sql,array $args=[]): PDOStatement {
        $s=$db->prepare($sql); $s->execute($args); return $s;
    }
    public function current(): string {
        return self::semester(trim((string)$this->mock->query(
            "SELECT setting_value FROM settings WHERE setting_key='current_semester' LIMIT 1")->fetchColumn()));
    }
    private function expect(mixed $expected): string {
        $current=$this->current();
        if ($expected!==$current) throw new NuFailure(409,'SEMESTER_CHANGED','The active semester changed. Refresh and try again.');
        return $current;
    }
    private function term(PDO $walletDb,string $semester): bool {
        return (bool)$this->run($walletDb,'SELECT 1 FROM nu_learning_terms WHERE account_id=? AND semester_key=?',
            [$this->account,$semester])->fetchColumn();
    }
    public function status(PDO $walletDb): array {
        $semester=$this->current();
        if(NuStudentWorkspace::periodEnabled($this->db))(new NuStudentWorkspace($this->db,$semester))->get($this->account);
        $codes=$this->run($this->db,'SELECT course_code FROM nu_learning_enrolments WHERE account_id=? AND semester_key=? ORDER BY course_code',
            [$this->account,$semester])->fetchAll(PDO::FETCH_COLUMN);
        return ['account_id'=>(string)$this->account,'semester'=>$semester,'price_kobo'=>self::PRICE,'active'=>$this->term($walletDb,$semester),
            'courses'=>$codes,'offline_until'=>gmdate('Y-m-d\TH:i:s\Z',time()+72*3600)];
    }
    public function catalogue(string $query): array {
        $query=substr(trim($query),0,80);
        $q=str_replace(['!','%','_'],['!!','!%','!_'],$query);
        return $this->run($this->db,"SELECT course_code,title FROM nu_learning_courses
            WHERE course_code LIKE ? ESCAPE '!' OR title LIKE ? ESCAPE '!' ORDER BY course_code LIMIT 100",
            ['%'.$q.'%','%'.$q.'%'])->fetchAll(PDO::FETCH_ASSOC);
    }
    public function enrol(mixed $expected,mixed $raw): array {
        $semester=$this->expect($expected);
        if (!is_array($raw) || count($raw)>60) throw new NuFailure(422,'COURSE_LIST','Choose up to 60 courses.');
        $codes=array_values(array_unique(array_map([self::class,'code'],$raw)));
        if(NuStudentWorkspace::periodEnabled($this->db)){
            $workspace=new NuStudentWorkspace($this->db,$semester);
            $state=$workspace->get($this->account);
            $this->expect($semester);
            try{$workspace->save($this->account,['semester'=>$semester,'details'=>(array)$state['details'],'courses'=>$codes,'pins'=>$state['pins'],'base_revision'=>$state['revision']]);}
            catch(RuntimeException $e){if($e->getMessage()==='WORKSPACE_CONFLICT')throw new NuFailure(409,'WORKSPACE_CONFLICT','Your courses changed. Refresh and try again.');throw $e;}
            return ['semester'=>$semester,'courses'=>$codes];
        }
        // Only codes in the administrator-maintained catalogue can be selected.
        foreach ($codes as $code) {
            if (!$this->run($this->db,'SELECT 1 FROM nu_learning_courses WHERE course_code=?',[$code])->fetchColumn())
                throw new NuFailure(422,'COURSE_UNKNOWN','A selected course is not in the catalogue. Request it from support.');
        }
        $this->db->beginTransaction();
        try {
            // Serialize concurrent edits for this account with a connection-scoped lock.
            $lock='nu_learning_enrol_'.$this->account;
            if ((int)$this->run($this->db,'SELECT GET_LOCK(?,4)',[$lock])->fetchColumn()!==1)
                throw new NuFailure(429,'BUSY','Please try again shortly.');
            try {
                $this->expect($semester);
                $this->run($this->db,'DELETE FROM nu_learning_enrolments WHERE account_id=? AND semester_key=?',[$this->account,$semester]);
                foreach ($codes as $code) $this->run($this->db,'INSERT INTO nu_learning_enrolments(account_id,semester_key,course_code) VALUES(?,?,?)',
                    [$this->account,$semester,$code]);
                $this->db->commit();
            } finally { $this->run($this->db,'SELECT RELEASE_LOCK(?)',[$lock])->closeCursor(); }
        } catch (Throwable $e) { if ($this->db->inTransaction()) $this->db->rollBack(); throw $e; }
        return ['semester'=>$semester,'courses'=>$codes];
    }
    public function purchase(NuStudyWallet $wallet,mixed $expected,mixed $price,string $key): array {
        $semester=$this->expect($expected);
        if ($price!==self::PRICE) throw new NuFailure(409,'PRICE_CHANGED','Review the Study Hub price.');
        $key='learning:'.$this->account.':'.nu_key($key);
        $wallet->purchase(['nu_learning_terms'],function(array $balance) use($wallet,$semester,$key): void {
            $this->expect($semester);
            // The wallet row is locked by purchase(), serializing charges for this wallet.
            if ($this->termForWallet($wallet,$semester)) return;
            $existing=$wallet->row('SELECT id,metadata_json FROM nu_cwallet_orders WHERE wallet_user_id=? AND idempotency_key=?',
                [$wallet->walletUser,$key]);
            if ($existing) throw new NuFailure(409,'REQUEST_REUSED','Refresh your membership before trying again.');
            $order=$wallet->debit($balance,'mobile_study_hub','study_hub_semester',self::PRICE,$key,
                'Study Hub · '.$semester,['semester'=>$semester]);
            $wallet->run('INSERT INTO nu_learning_terms(account_id,semester_key,order_id,source,activated_at) VALUES(?,?,?,?,UTC_TIMESTAMP())',
                [$this->account,$semester,$order,'wallet']);
        });
        return ['semester'=>$semester,'active'=>true];
    }
    private function termForWallet(NuStudyWallet $wallet,string $semester): bool {
        return (bool)$wallet->row('SELECT 1 FROM nu_learning_terms WHERE account_id=? AND semester_key=?',
            [$this->account,$semester]);
    }
    public function lessons(PDO $walletDb,bool $hosted=false): array {
        $semester=$this->current();
        $active=$this->term($walletDb,$semester);
        if(!$active)return ['semester'=>$semester,'active'=>false,'items'=>[]];
        if(NuStudentWorkspace::periodEnabled($this->db))(new NuStudentWorkspace($this->db,$semester))->get($this->account);
        // Existing private MP4 library remains usable without optional hosted-media storage.
        $hasHosted=(bool)$this->run($this->db,"SELECT 1 FROM information_schema.tables WHERE table_schema=DATABASE() AND table_name='nu_media_stream_videos'")->fetchColumn();
        $filter=$hasHosted?($hosted?" AND (s.video_id IS NULL OR s.state='ready')":" AND s.video_id IS NULL"):'';
        $provider=$hasHosted?"CASE WHEN s.video_id IS NULL THEN 'local' ELSE 'cloudflare' END":"'local'";
        $join=$hasHosted?' LEFT JOIN nu_media_stream_videos s ON s.video_id=v.id ':' ';
        $items=$this->run($this->db,'SELECT v.id,v.course_code,v.module_number,v.unit_number,v.title,v.offline_allowed,'
            .$provider.' AS provider, r.best_correct FROM nu_learning_videos v JOIN nu_learning_enrolments e ON e.course_code=v.course_code'
            .$join.'LEFT JOIN nu_learning_check_results r ON r.video_id=v.id AND r.account_id=? AND r.semester_key=?
            WHERE e.account_id=? AND e.semester_key=? AND v.published=1'.$filter.' ORDER BY v.course_code,v.module_number,v.unit_number',
            [$this->account,$semester,$this->account,$semester])->fetchAll(PDO::FETCH_ASSOC);
        return ['semester'=>$semester,'active'=>$active,'items'=>$items];
    }
    /** Both streaming and downloads recheck membership and enrolment. */
    public function video(PDO $walletDb,int $id,bool $download,string $expected): array {
        $semester=$this->expect($expected);
        if (!$this->term($walletDb,$semester)) throw new NuFailure(403,'HUB_REQUIRED','Activate Study Hub for this semester.');
        if(NuStudentWorkspace::periodEnabled($this->db))(new NuStudentWorkspace($this->db,$semester))->get($this->account);
        $row=$this->run($this->db,'SELECT v.* FROM nu_learning_videos v JOIN nu_learning_enrolments e ON e.course_code=v.course_code
            WHERE v.id=? AND v.published=1 AND e.account_id=? AND e.semester_key=?',
            [$id,$this->account,$semester])->fetch(PDO::FETCH_ASSOC);
        if (!$row || ($download && !(int)$row['offline_allowed'])) throw new NuFailure(403,'VIDEO_ACCESS','This lesson is unavailable for your courses.');
        return $row;
    }
    public function check(int $video,mixed $answer,mixed $expected): array {
        $semester=$this->expect($expected);
        $row=$this->run($this->db,'SELECT question,options_json,correct_index,explanation FROM nu_learning_checks WHERE video_id=?',
            [$video])->fetch(PDO::FETCH_ASSOC);
        if (!$row) return ['available'=>false];
        $options=json_decode($row['options_json'],true,8,JSON_THROW_ON_ERROR);
        if ($answer===null) return ['available'=>true,'question'=>$row['question'],'options'=>$options];
        if (!is_int($answer) || !array_key_exists($answer,$options))
            throw new NuFailure(422,'CHECK_ANSWER','Choose a valid answer.');
        $correct=$answer===(int)$row['correct_index'];
        $this->run($this->db,'INSERT INTO nu_learning_check_results(account_id,semester_key,video_id,best_correct,updated_at)
            VALUES(?,?,?,?,UTC_TIMESTAMP()) ON DUPLICATE KEY UPDATE best_correct=GREATEST(best_correct,VALUES(best_correct)),
            updated_at=UTC_TIMESTAMP()',[$this->account,$semester,$video,(int)$correct]);
        return ['available'=>true,'correct'=>$correct,'explanation'=>$row['explanation']];
    }
    public function request(mixed $expected,mixed $course): array {
        $semester=$this->expect($expected); $code=self::code($course);
        $this->run($this->db,"INSERT IGNORE INTO nu_learning_requests(account_id,semester_key,course_code,resource_type)
            VALUES(?,?,?,'lecture_video')",[$this->account,$semester,$code]);
        return ['recorded'=>true,'course_code'=>$code];
    }
    public static function mediaRoot(): string {
        $path=getenv('NU_LEARNING_VIDEO_DIR') ?: '';
        $root=$path!==''?realpath($path):false;
        $web=realpath(dirname(__DIR__,2));
        if (!$root || !$web || $root===$web || str_starts_with($root,$web.DIRECTORY_SEPARATOR) || !is_dir($root))
            throw new NuFailure(503,'VIDEO_STORAGE','Private video storage is not configured.');
        return $root;
    }
    public static function stream(array $video): never {
        $key=(string)$video['asset_key'];
        if (!preg_match('/^[a-f0-9]{64}$/D',$key)) throw new NuFailure(404,'VIDEO_FILE','Video unavailable.');
        $path=self::mediaRoot().'/'.$key.'.mp4';
        if (!is_file($path) || !is_readable($path)) throw new NuFailure(404,'VIDEO_FILE','Video unavailable.');
        $size=filesize($path); $start=0; $end=$size-1;
        $range=$_SERVER['HTTP_RANGE']??null;
        if ($range!==null) {
            if (!preg_match('/^bytes=(\d+)-(\d*)$/D',$range,$m)) {
                http_response_code(416); header("Content-Range: bytes */$size"); exit;
            }
            $start=(int)$m[1]; if ($m[2]!=='') $end=min($end,(int)$m[2]);
            if ($start>$end || $start>=$size) { http_response_code(416); header("Content-Range: bytes */$size"); exit; }
            http_response_code(206); header("Content-Range: bytes $start-$end/$size");
        }
        $f=fopen($path,'rb'); if (!$f) throw new NuFailure(404,'VIDEO_FILE','Video unavailable.');
        header('Content-Type: video/mp4'); header('Accept-Ranges: bytes');
        header('Cache-Control: private, no-store'); header('Content-Length: '.($end-$start+1));
        header('X-Content-Type-Options: nosniff'); fseek($f,$start);
        $left=$end-$start+1;
        while ($left>0 && !feof($f) && !connection_aborted()) {
            $chunk=fread($f,min(65536,$left)); if ($chunk===false || $chunk==='') break;
            echo $chunk; $left-=strlen($chunk); flush();
        }
        fclose($f); exit;
    }
}

/** Resolve the same Mock admin setting for timetable and assessment services. */
function nu_learning_current_semester(array $config): string {
    require_once dirname(__DIR__).'/companion/analytics.php';
    try {
        $bank=isset($config['mock_db']) ? nu_connect($config['mock_db']) : NuPremiumAnalytics::mockPdoFromEnvironment();
        if (!$bank) throw new RuntimeException('Mock database unavailable.');
        return NuSemesterLearning::semester(trim((string)$bank->query(
            "SELECT setting_value FROM settings WHERE setting_key='current_semester' LIMIT 1")->fetchColumn()));
    } catch (Throwable $e) {
        error_log('[SEMESTER CONTROLLER] '.get_class($e));
        throw new NuFailure(503,'SEMESTER_UNAVAILABLE','The active semester is temporarily unavailable.');
    }
}
