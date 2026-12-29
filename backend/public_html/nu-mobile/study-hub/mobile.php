<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/study-commerce/wallet.php';
require_once __DIR__.'/coach.php';

/** Use the website's own Study Hub connection, profiles, lessons and entitlement functions. */
final class NuStudyHubMobile
{
    public const PRICE = 200000;
    public const DAYS = 30;

    public function __construct(
        private readonly PDO $hub,
        private readonly int $accountId,
        private readonly ?string $email,
        private readonly bool $emailVerified=false,
        private readonly ?array $semesterScope=null,
    ) {}

    private function run(string $sql,array $args=[]): PDOStatement
    {
        $query=$this->hub->prepare($sql);
        $query->execute($args);
        return $query;
    }

    private function accountLink(): ?array
    {
        $row=$this->run('SELECT u.id,u.email,l.linked_email FROM study_hub_mobile_links l
            JOIN study_hub_users u ON u.id=l.study_user_id WHERE l.central_account_id=?',
            [$this->accountId])->fetch(PDO::FETCH_ASSOC);
        if (!$row) return null;
        if ($this->email===null || !hash_equals($this->email,(string)$row['linked_email'])
            || !hash_equals($this->email,strtolower(trim((string)$row['email'])))) {
            throw new NuFailure(409,'HUB_LINK_CHANGED','The linked account email has changed. Contact NOUN Update support to restore your Study Hub link.');
        }
        return $row;
    }

    public function id(): int
    {
        $linked=$this->accountLink();
        if (!$linked) throw new NuFailure(409,'HUB_LINK_REQUIRED','Connect your website Study Hub account first.');
        return (int)$linked['id'];
    }

    public function connect(array $body,string $studentName): void
    {
        if ($this->email===null) throw new NuFailure(409,'HUB_EMAIL_REQUIRED','Add an email address to your NOUN Update account to connect Study Hub.');
        if ($this->accountLink()) return;
        $password=$body['password']??null;
        $create=($body['create']??null)===true;
        $matches=$this->run('SELECT id FROM study_hub_users WHERE LOWER(TRIM(email))=? ORDER BY id LIMIT 2',
            [$this->email])->fetchAll(PDO::FETCH_COLUMN);
        if (count($matches)>1) throw new NuFailure(409,'HUB_LINK_REVIEW','Contact support to match your website Study Hub account.');
        $this->hub->beginTransaction();
        try {
            if ($matches) {
                $id=(int)$matches[0];
                $profile=$this->run('SELECT email,password_hash FROM study_hub_users WHERE id=? FOR UPDATE',[$id])->fetch(PDO::FETCH_ASSOC);
                if (!$profile || !hash_equals($this->email,strtolower(trim((string)$profile['email'])))) {
                    throw new NuFailure(409,'HUB_LINK_REVIEW','Study Hub could not confirm the current profile email. Reopen it before connecting.');
                }
                // A matching address chooses the profile. The existing Study Hub password proves ownership.
                if (!is_string($password)||strlen($password)>4096||!password_verify($password,(string)$profile['password_hash'])) {
                    throw new NuFailure(403,'HUB_PASSWORD','Enter the password for your website Study Hub profile.');
                }
                $this->checkOperational($id);
            } else {
                if (!$create) throw new NuFailure(404,'HUB_ACCOUNT_MISSING','No Study Hub profile uses this account email. Choose Create Study Hub profile if you are new.');
                if (!$this->emailVerified) {
                    throw new NuFailure(409,'HUB_VERIFY_EMAIL','Confirm your NOUN Update email before creating a new Study Hub profile. Existing profiles can be connected with their Study Hub password.');
                }
                $name=mb_substr(trim($studentName)?:'NOUN Student',0,100);
                $this->run("INSERT INTO study_hub_users(full_name,email,password_hash,programme,level) VALUES(?,?,?,'',0)",
                    [$name,$this->email,password_hash(bin2hex(random_bytes(32)),PASSWORD_DEFAULT)]);
                $id=(int)$this->hub->lastInsertId();
                $this->run('INSERT INTO user_streaks(user_id,current_streak,last_login_date) VALUES(?,1,CURDATE())',[$id]);
                $this->run('INSERT INTO leaderboard(user_id,points) VALUES(?,0)',[$id]);
            }
            $this->run('INSERT INTO study_hub_mobile_links(central_account_id,study_user_id,linked_email) VALUES(?,?,?)',
                [$this->accountId,$id,$this->email]);
            $this->hub->commit();
        } catch (Throwable $error) {
            if ($this->hub->inTransaction()) $this->hub->rollBack();
            if ($error instanceof PDOException && (string)$error->getCode()==='23000') {
                if ($this->accountLink()) return;
                throw new NuFailure(409,'HUB_LINK_REVIEW','The Study Hub profile already exists or has been linked. Reopen Study Hub to continue.');
            }
            throw $error;
        }
    }

    public function checkOperational(int $userId,string $action='getCourseData'): void
    {
        if (study_v29_setting($this->hub,'maintenance_mode','0')==='1') {
            throw new NuFailure(503,'HUB_MAINTENANCE','Study Hub is undergoing maintenance. Please try again shortly.');
        }
        if (study_v29_table_exists($this->hub,'study_hub_admin_user_controls')) {
            $status=$this->run('SELECT account_status FROM study_hub_admin_user_controls WHERE user_id=?',[$userId])->fetchColumn();
            if ($status==='suspended') throw new NuFailure(403,'HUB_SUSPENDED','This Study Hub account is suspended. Contact NOUN Update support.');
        }
        $feature=study_v29_action_feature($action);
        if ($feature && !study_v29_feature_enabled($this->hub,$feature,$userId)) {
            throw new NuFailure(503,'HUB_FEATURE','This Study Hub feature is temporarily unavailable.');
        }
    }

    public function membership(array $legacy): array {
        if ($this->semesterScope===null) return $legacy;
        // Offline copies may live at most 72 hours after the latest online verification.
        if(($this->semesterScope['active']??true)!==true)return array_replace($legacy,['semester'=>$this->semesterScope['semester']]);
        return ['is_premium'=>true,'expires_at'=>gmdate('Y-m-d H:i:s',time()+72*3600),
            'semester'=>$this->semesterScope['semester']];
    }
    private function requireCourse(string $code): void {
        if ($this->semesterScope!==null && !in_array($code,$this->semesterScope['courses'],true))
            throw new NuFailure(403,'HUB_COURSE_REQUIRED','Select this course in Semester Study Hub first.');
    }

    public function status(?NuStudyWallet $wallet): array
    {
        $link=$this->accountLink();
        $data=['linked'=>$link!==null,'can_connect'=>$this->email!==null,'central_email_verified'=>$this->emailVerified,
            'amount_kobo'=>self::PRICE,'days'=>self::DAYS];
        // The 0.10.27 screen treats false as a block. Let signed-in accounts with a usable
        // address reach the password-based link flow without calling the address verified.
        if ($this->emailVerified || $link!==null) $data['email_verified']=true;
        elseif ($this->email===null) $data['email_verified']=false;
        $sample=(new NuStudyCoach($this->hub))->sample();
        if ($sample) $data['coach_sample']=$sample;
        if (!$link) return $data;
        $id=(int)$link['id'];
        $this->checkOperational($id,'getPremiumStatus');
        if ($wallet!==null) {
            try { $this->recoverWalletOrder($wallet,$id); }
            catch (Throwable $error) { error_log('[MOBILE STUDY HUB] Access recovery pending: '.get_class($error)); }
        }
        study_hub_repair_known_success_entitlement($this->hub,$id);
        $access=$this->membership(get_premium_status($this->hub,$id));
        return $data+['active'=>!empty($access['is_premium']),'semester'=>$access['semester']??null,'expires_at'=>$access['expires_at']??null,
            'coach_offline_seconds'=>$sample ? NuStudyCoach::offlineSeconds($access, false) : 0,
            'study_offline_seconds'=>NuStudyCoach::offlineSeconds($access,false),
            'wallet_ready'=>$wallet!==null && $this->priceReady()];
    }

    private static function course(mixed $raw): string
    {
        $code=is_string($raw)?strtoupper(trim($raw)):'';
        if (!preg_match('/\A[A-Z]{2,8}[0-9]{3,4}\z/D',$code)) {
            throw new NuFailure(422,'HUB_COURSE','Select a valid NOUN course code.');
        }
        return $code;
    }

    public function courses(int $id): array
    {
        // Count modules only for the student's courses instead of joining the whole text catalogue.
        $learned=$this->run("SELECT m.course_code,COUNT(DISTINCT p.module_id) completed,MAX(p.completed_at) last_completed
            FROM user_progress p JOIN learning_modules m ON m.id=p.module_id
            WHERE p.user_id=? AND m.module_type IN ('lesson','quiz') GROUP BY m.course_code ORDER BY m.course_code LIMIT 80",
            [$id])->fetchAll(PDO::FETCH_ASSOC);
        $courses=[];
        if (study_v29_table_exists($this->hub,'study_hub_semester_courses')) {
            $registered=$this->run('SELECT DISTINCT course_code FROM study_hub_semester_courses
                WHERE user_id=? AND semester_key=? AND active=1 ORDER BY course_code LIMIT 80',
                [$id,study_current_semester_key()])->fetchAll(PDO::FETCH_COLUMN);
            foreach ($registered as $code) $courses[$code]=['course_code'=>$code,'completed'=>0,'last_completed'=>null];
        }
        foreach ($learned as $row) $courses[$row['course_code']]=$row;
        if ($this->semesterScope!==null) {
            $allowed=$this->semesterScope['courses'];
            $courses=array_intersect_key($courses,array_flip($allowed));
            foreach ($allowed as $code) $courses[$code]??=['course_code'=>$code,'completed'=>0,'last_completed'=>null];
        }
        if (!$courses) return [];
        $codes=array_keys($courses);
        $marks=implode(',',array_fill(0,count($codes),'?'));
        $totals=$this->run("SELECT course_code,COUNT(*) FROM learning_modules
            WHERE course_code IN ({$marks}) AND module_type IN ('lesson','quiz') GROUP BY course_code",$codes)->fetchAll(PDO::FETCH_KEY_PAIR);
        $titles=study_v29_table_exists($this->hub,'extracted_texts')
            ? $this->run("SELECT course_code,MAX(title) FROM extracted_texts WHERE course_code IN ({$marks}) GROUP BY course_code",
                $codes)->fetchAll(PDO::FETCH_KEY_PAIR) : [];
        foreach ($courses as $code=>&$row) {
            $row['title']=$titles[$code]??null;
            $row['total']=(int)($totals[$code]??0);
            $row['completed']=(int)$row['completed'];
        }
        unset($row);
        return array_values($courses);
    }

    public function nextActivity(int $id, array $courses): ?array
    {
        if (!$courses) return null;
        usort($courses, static fn(array $a, array $b): int => strcmp((string)$b['last_completed'], (string)$a['last_completed']));
        $codes=array_column($courses, 'course_code');
        $placeholders=implode(',', array_fill(0, count($codes), '?'));
        $candidates=$this->run("SELECT m.id AS module,m.course_code AS course,m.module_title AS title,m.module_type AS type,
            CASE WHEN m.module_type='quiz' THEN m.content END AS quiz_content
            FROM learning_modules m LEFT JOIN user_progress p ON p.user_id=? AND p.module_id=m.id
            WHERE m.course_code IN ({$placeholders}) AND m.module_type IN ('lesson','quiz') AND p.module_id IS NULL
            ORDER BY FIELD(m.course_code,{$placeholders}),m.id LIMIT 400", [$id,...$codes,...$codes]);
        while ($row=$candidates->fetch(PDO::FETCH_ASSOC)) {
            if ($row['type']==='quiz' && self::question($row['quiz_content'])===null) continue;
            unset($row['quiz_content']);
            $row['module']=(int)$row['module'];
            $revision=(new NuStudyCoach($this->hub))->path($row['course'])[$row['module']]??null;
            if ($revision) $row['coach_revision']=(int)$revision;
            return $row;
        }
        return null;
    }

    public function progress(int $id): array
    {
        $courses=$this->courses($id);
        $quizzes=$this->run("SELECT m.course_code,COUNT(DISTINCT p.module_id) AS quizzes_completed
            FROM user_progress p JOIN learning_modules m ON m.id=p.module_id
            WHERE p.user_id=? AND m.module_type='quiz' GROUP BY m.course_code",[$id])->fetchAll(PDO::FETCH_KEY_PAIR);
        $attempts=[];
        if (study_v29_table_exists($this->hub,'study_hub_page_quiz_attempts')) {
            foreach ($this->run('SELECT course_code,COUNT(*) AS answered,SUM(is_correct=1) AS correct
                FROM study_hub_page_quiz_attempts WHERE user_id=? GROUP BY course_code',[$id])->fetchAll(PDO::FETCH_ASSOC) as $row) {
                $attempts[$row['course_code']]=['answered'=>(int)$row['answered'],'correct'=>(int)$row['correct']];
            }
        }
        foreach ($courses as &$course) {
            $code=$course['course_code'];
            $course['quizzes_completed']=(int)($quizzes[$code]??0);
            $course+=($attempts[$code]??['answered'=>0,'correct'=>0]);
        }
        unset($course);
        $week=$this->run('SELECT DATE(completed_at) AS day,COUNT(DISTINCT module_id) AS activities
            FROM user_progress WHERE user_id=? AND completed_at>=CURDATE()-INTERVAL 6 DAY
            GROUP BY DATE(completed_at) ORDER BY day',[$id])->fetchAll(PDO::FETCH_KEY_PAIR);
        $recent=$this->run("SELECT m.id AS module,m.course_code AS course,m.module_title AS title,m.module_type AS type,
            MAX(p.completed_at) AS completed_at FROM user_progress p JOIN learning_modules m ON m.id=p.module_id
            WHERE p.user_id=? AND m.module_type IN ('lesson','quiz') GROUP BY m.id,m.course_code,m.module_title,m.module_type
            ORDER BY completed_at DESC,m.id DESC LIMIT 5",[$id])->fetchAll(PDO::FETCH_ASSOC);
        if ($this->semesterScope!==null) {
            $recent=array_values(array_filter($recent,fn($r)=>in_array($r['course'],$this->semesterScope['courses'],true)));
        }
        $game=study_game_state($this->hub,$id);
        return ['courses'=>$courses,'weekly_activity'=>(object)array_map('intval',$week),'recent'=>$recent,
            'today'=>$this->run('SELECT CURDATE()')->fetchColumn(),
            'streak'=>(int)$this->run('SELECT current_streak FROM user_streaks WHERE user_id=?',[$id])->fetchColumn(),
            'total_xp'=>(int)($game['total_xp']??0)];
    }

    public function path(int $id,mixed $course): array
    {
        $code=self::course($course);
        $this->requireCourse($code);
        $items=$this->run("SELECT m.id,m.module_title title,m.module_type type,
            CASE WHEN m.module_type='quiz' THEN m.content END AS quiz_content,
            EXISTS(SELECT 1 FROM user_progress p WHERE p.user_id=? AND p.module_id=m.id) AS complete
            FROM learning_modules m WHERE m.course_code=? AND m.module_type IN ('lesson','quiz')
            ORDER BY m.id LIMIT 400",[$id,$code])->fetchAll(PDO::FETCH_ASSOC);
        $coached=(new NuStudyCoach($this->hub))->path($code);
        foreach ($items as &$item) {
            if (isset($coached[$item['id']])) $item['coach_revision']=(int)$coached[$item['id']];
            if ($item['type']==='quiz' && self::question($item['quiz_content'])===null) $item['needs_review']=true;
            unset($item['quiz_content']);
        }
        unset($item);
        $streak=(int)$this->run('SELECT current_streak FROM user_streaks WHERE user_id=?',[$id])->fetchColumn();
        return ['course'=>$code,'modules'=>$items,'streak'=>$streak,'game'=>study_game_state($this->hub,$id)];
    }

    public function revisionPlan(int $id): array
    {
        $flashcards=study_v29_table_exists($this->hub,'study_hub_flashcards');
        $mistakes=study_v29_table_exists($this->hub,'study_hub_mistakes');
        $cards=$flashcards?$this->run("SELECT course_code, COUNT(*) FROM study_hub_flashcards
            WHERE user_id=? AND state NOT IN ('new','suspended') AND due_at<=NOW() GROUP BY course_code",[$id])->fetchAll(PDO::FETCH_KEY_PAIR):[];
        $retries=$mistakes?$this->run("SELECT course_code, COUNT(*) FROM study_hub_mistakes
            WHERE user_id=? AND status<>'mastered' AND next_review_at<=NOW() GROUP BY course_code",[$id])->fetchAll(PDO::FETCH_KEY_PAIR):[];
        $codes=array_unique([...array_keys($cards),...array_keys($retries)]);
        $tasks=[];
        foreach ($codes as $code) {
            if ($this->semesterScope!==null && !in_array($code,$this->semesterScope['courses'],true)) continue;
            $tasks[]=['course'=>$code,'cards'=>(int)($cards[$code]??0),'mistakes'=>(int)($retries[$code]??0)];
        }
        usort($tasks,static fn($a,$b)=>($b['mistakes']+$b['cards'])<=>($a['mistakes']+$a['cards']) ?: strcmp($a['course'],$b['course']));
        return ['items'=>array_slice($tasks,0,20),'counts_ready'=>$flashcards&&$mistakes];
    }

    public function accessibleModule(int $user,int $module): array
    {
        $row=$this->run('SELECT id,course_code,module_title,module_type,content FROM learning_modules WHERE id=?',
            [$module])->fetch(PDO::FETCH_ASSOC);
        if (!$row || !in_array($row['module_type'],['lesson','quiz'],true)) {
            throw new NuFailure(404,'HUB_MODULE','This learning activity is unavailable.');
        }
        $this->requireCourse((string)$row['course_code']);
        if (!$this->completed($user,$module)) {
            $earlier=$this->run("SELECT id,module_type,CASE WHEN module_type='quiz' THEN content END AS quiz_content
                FROM learning_modules WHERE course_code=? AND id<? AND module_type IN ('lesson','quiz')
                ORDER BY id DESC",[$row['course_code'],$module]);
            while ($previous=$earlier->fetch(PDO::FETCH_ASSOC)) {
                if ($previous['module_type']==='quiz' && self::question($previous['quiz_content'])===null) continue;
                if (!$this->completed($user,(int)$previous['id'])) {
                    throw new NuFailure(403,'HUB_PATH_LOCKED','Complete the previous activity first.');
                }
                break;
            }
        }
        return $row;
    }

    private static function quizText(string $text): string
    {
        return mb_strtolower(trim((string)preg_replace('/\s+/u',' ',html_entity_decode($text,ENT_QUOTES|ENT_HTML5,'UTF-8'))),'UTF-8');
    }

    private static function question(?string $source): ?array
    {
        $data=json_decode($source??'',true);
        if (!is_array($data)) return null;
        $question=is_array($data['questions']??null)?(array_values($data['questions'])[0]??null):$data;
        if (!is_array($question) || !is_array($question['options']??null)) return null;
        $prompt=$question['question']??$question['question_text']??null;
        if (!is_string($prompt)||trim($prompt)==='') return null;
        $normalized=[];
        $options=[];
        $labels=[];
        $positions=[];
        $index=0;
        foreach (array_slice($question['options'],0,8,true) as $label=>$option) {
            $position=$index++;
            if (is_array($option)) $option=$option['text']??$option['label']??null;
            if (!is_string($option)||($key=self::quizText($option))===''||isset($normalized[$key])) continue;
            $option=trim($option);
            $normalized[$key]=$option;
            if (is_string($label)&&preg_match('/\A[A-H]\z/iD',$label)) $labels[strtoupper($label)]=$option;
            $positions[$position]=$option;
            $options[]=$option;
        }
        if (count($options)<2) return null;
        $indexed=$question['correct_index']??$question['answer_index']??null;
        $value=$question['answer']??$question['correct_answer']??null;
        $answer=null;
        if (is_int($indexed)||(is_string($indexed)&&ctype_digit($indexed))) {
            $answer=$positions[(int)$indexed]??null;
        } elseif (is_string($value)) {
            $answer=$normalized[self::quizText($value)]??null;
            if ($answer===null && ctype_digit(trim($value))) $answer=$positions[(int)trim($value)]??null;
            if ($answer===null && preg_match('/\A(?:option\s+)?([A-H])\s*(?:[.):\-]\s*(.*))?\z/isuD',trim($value),$match)) {
                $label=strtoupper($match[1]);
                $labelled=$labels[$label]??$positions[ord($label)-65]??null;
                $suffix=self::quizText($match[2]??'');
                if ($labelled!==null && ($suffix===''||$suffix===self::quizText($labelled))) $answer=$labelled;
            }
        } elseif (is_int($value)) {
            $answer=$normalized[self::quizText((string)$value)]??$positions[$value]??null;
        }
        if ($answer===null) return null;
        return ['question'=>trim($prompt),'options'=>$options,'answer'=>$answer,
            'explanation'=>is_string($question['explanation']??null)?trim($question['explanation']):''];
    }

    private function completed(int $user,int $module): bool
    {
        return (bool)$this->run('SELECT 1 FROM user_progress WHERE user_id=? AND module_id=? LIMIT 1',[$user,$module])->fetchColumn();
    }

    public function module(int $id,int $module): array
    {
        $row=$this->accessibleModule($id,$module);
        $data=json_decode((string)$row['content'],true);
        $common=['id'=>$module,'course'=>$row['course_code'],'title'=>$row['module_title'],'type'=>$row['module_type'],'completed'=>$this->completed($id,$module)];
        if ($row['module_type']==='quiz') {
            $question=self::question($row['content']);
            return $common+['question'=>$question['question']??'','options'=>$question['options']??[],'needs_review'=>$question===null];
        }
        $keys=array_flip(['explanation','summary','text','why_it_matters','key_points','example','exam_tip','takeaway','quick_recall']);
        return $common+['lesson'=>is_array($data)?array_intersect_key($data,$keys):['explanation'=>$row['content']]];
    }

    public function complete(int $id,int $module,array $body,?array $coached=null): array
    {
        $key=$body['request_id']??null;
        if (!is_string($key)||!preg_match('/\A[a-f0-9]{32}\z/D',$key)) {
            throw new NuFailure(422,'HUB_REQUEST','Reopen the activity and try again.');
        }
        $this->hub->beginTransaction();
        try {
            $this->run('SELECT id FROM study_hub_users WHERE id=? FOR UPDATE',[$id])->fetchColumn();
            $previous=$this->run('SELECT module_id,response_json FROM study_hub_mobile_actions WHERE user_id=? AND request_id=?',
                [$id,$key])->fetch(PDO::FETCH_ASSOC);
            if ($previous) {
                if ((int)$previous['module_id']!==$module) throw new NuFailure(409,'HUB_REQUEST','Reopen this activity to continue.');
                $receipt=json_decode($previous['response_json'],true,20,JSON_THROW_ON_ERROR);
                if (($receipt['coach_revision']??null)!==($coached['revision']??null) ||
                    ($receipt['coach_answer_index']??null)!==($coached['answer_index']??null)) {
                    throw new NuFailure(409,'HUB_REQUEST','Reopen this activity to continue.');
                }
                $this->hub->commit();
                return $receipt;
            }
            $row=$this->accessibleModule($id,$module);
            $saved=$this->completed($id,$module);
            $quiz=$row['module_type']==='quiz';
            $result=['completed'=>$saved,'points_awarded'=>0];
            $correct=true;
            study_game_state($this->hub,$id,true);
            if ($coached!==null) {
                $coach=new NuStudyCoach($this->hub);
                $published=$coach->published($module);
                if (!$published || (int)$published['revision']!==$coached['revision']) {
                    throw new NuFailure(409,'COACH_REVISED','This lesson was updated. Reopen it to answer the current question.');
                }
                $correct=$coached['correct'];
                // Retries after completion can show feedback without changing a newer revision schedule.
                if (!$saved) {
                    $column=$correct?'correct_answers':'wrong_answers';
                    $this->run("UPDATE study_hub_game_state SET {$column}={$column}+1 WHERE user_id=?",[$id]);
                    $this->saveQuizEvidence($id,$row,$coached,$coached['options'],$coached['response'],$correct);
                }
                $result+=['correct'=>$correct,'explanation'=>$coached['explanation'],
                    'coach_revision'=>$coached['revision'],'coach_answer_index'=>$coached['answer_index']];
            } elseif ($quiz) {
                $question=self::question($row['content']);
                if ($question===null) throw new NuFailure(409,'HUB_QUIZ_REVIEW','This question needs review. Continue with the next available activity.');
                $response=$body['answer']??null;
                $answer=$question['answer'];
                $options=$question['options'];
                if (!is_string($response)||strlen($response)>6500||!in_array($response,$options,true)) {
                    throw new NuFailure(422,'HUB_ANSWER','Choose an available answer.');
                }
                $correct=$response===$answer;
                if (!$saved) {
                    $column=$correct?'correct_answers':'wrong_answers';
                    $this->run("UPDATE study_hub_game_state SET {$column}={$column}+1 WHERE user_id=?",[$id]);
                    $this->saveQuizEvidence($id,$row,$question,$options,$response,$correct);
                }
                $result+=['correct'=>$correct,'explanation'=>$question['explanation'],'correct_answer'=>$answer];
            }
            if ($correct && !$saved) {
                $this->run("INSERT INTO user_progress(user_id,module_id,status,completed_at) VALUES(?,?,'completed',NOW())",[$id,$module]);
                $this->run('INSERT INTO leaderboard(user_id,points) VALUES(?,15) ON DUPLICATE KEY UPDATE points=points+15',[$id]);
                $this->run('INSERT INTO user_streaks(user_id,current_streak,last_login_date) VALUES(?,1,CURDATE())
                    ON DUPLICATE KEY UPDATE current_streak=CASE
                      WHEN last_login_date=CURDATE() THEN current_streak
                      WHEN last_login_date=CURDATE()-INTERVAL 1 DAY THEN current_streak+1 ELSE 1 END,
                      last_login_date=CURDATE()',[$id]);
                study_game_add_xp($this->hub,$id,15);
                $count=$quiz?'quizzes_completed':'lessons_completed';
                if ($coached!==null) {
                    $this->run('UPDATE study_hub_game_state SET lessons_completed=lessons_completed+1,
                        hearts=LEAST(5,hearts+1),heart_date=CURDATE() WHERE user_id=?',[$id]);
                    $coach->event($row['course_code'],'completions');
                } else {
                    $this->run("UPDATE study_hub_game_state SET {$count}={$count}+1 WHERE user_id=?",[$id]);
                }
                log_user_activity($this->hub,$id,$quiz?'COMPLETED_QUIZ':'COMPLETED_LESSON',$row['course_code']);
                $result['points_awarded']=15;
                $result['completed']=true;
            }
            $result['game']=study_game_state($this->hub,$id);
            $this->run('INSERT INTO study_hub_mobile_actions(user_id,request_id,module_id,response_json) VALUES(?,?,?,?)',
                [$id,$key,$module,json_encode($result,JSON_THROW_ON_ERROR|JSON_INVALID_UTF8_SUBSTITUTE)]);
            $this->hub->commit();
            return $result;
        } catch (Throwable $error) {
            if ($this->hub->inTransaction()) $this->hub->rollBack();
            throw $error;
        }
    }

    private function saveQuizEvidence(int $id,array $module,array $question,array $options,string $response,bool $correct): void
    {
        $text=mb_substr(trim((string)($question['question']??'')),0,1500);
        if ($text==='') return;
        $this->run('INSERT INTO study_hub_page_quiz_attempts(user_id,course_code,page_number,topic,question_text,is_correct,answered_at)
            VALUES(?,?,1,?,?,?,NOW())',[$id,$module['course_code'],mb_substr((string)$module['module_title'],0,180),$text,(int)$correct]);
        $attempt=(int)$this->hub->lastInsertId();
        // Keep the website Mistake Notebook synchronized when its tables are installed.
        if (!study_v29_table_exists($this->hub,'study_hub_mistakes')) return;
        if ($correct) {
            study_v15_register_correct($this->hub,$id,$module['course_code'],$text);
        } else {
            $answer=$question['answer'];
            $index=array_search($answer,$options,true);
            study_v15_capture_wrong($this->hub,$id,$module['course_code'],1,mb_substr((string)$module['module_title'],0,180),
                $text,$options,array_search($response,$options,true),$index===false?null:$index,
                mb_substr((string)($question['explanation']??''),0,5000),$attempt);
        }
    }

    private function priceReady(): bool
    {
        return study_hub_premium_amount_kobo()===self::PRICE && study_hub_premium_days()===self::DAYS;
    }

    private function recoverWalletOrder(NuStudyWallet $wallet,int $id): void
    {
        $order=$wallet->row("SELECT order_reference,metadata_json FROM nu_cwallet_orders
            WHERE wallet_user_id=? AND service_code='mobile_study_hub' AND product_code='study_hub_monthly'
            AND status='fulfilled' AND amount_minor=? ORDER BY id DESC LIMIT 1",[$wallet->walletUser,self::PRICE]);
        if (!$order) return;
        $meta=json_decode((string)$order['metadata_json'],true);
        if ((int)($meta['study_user_id']??0)!==$id || (int)($meta['account_id']??0)!==$this->accountId) return;
        $reference=(string)$order['order_reference'];
        if ($this->run('SELECT 1 FROM study_hub_subscriptions WHERE paystack_reference=?',[$reference])->fetchColumn()) return;
        $this->hub->beginTransaction();
        try {
            study_hub_ensure_premium_delivery($this->hub,$id,$reference,self::DAYS,self::PRICE);
            $this->hub->commit();
        } catch (Throwable $error) {
            if ($this->hub->inTransaction()) $this->hub->rollBack();
            throw $error;
        }
    }

    public function subscribe(NuStudyWallet $wallet,int $id,mixed $expected,string $key): array
    {
        if ($expected!==self::PRICE || !$this->priceReady()) {
            throw new NuFailure(409,'HUB_PRICE','Study Hub pricing needs to be confirmed before continuing.');
        }
        $key='sh-month:'.$this->accountId.':'.nu_key($key);
        $lease='nu_study_hub_wallet_'.$id;
        if ((int)$this->run('SELECT GET_LOCK(?,4)',[$lease])->fetchColumn()!==1) {
            throw new NuFailure(429,'HUB_CHECKOUT_BUSY','Study Hub is checking another request. Try again shortly.');
        }
        try {
            $this->recoverWalletOrder($wallet,$id);
            study_hub_repair_known_success_entitlement($this->hub,$id);
            if (!empty(get_premium_status($this->hub,$id)['is_premium'])) return $this->status($wallet);
            if (!study_v29_table_exists($this->hub,'study_hub_subscriptions')) {
                throw new NuFailure(503,'HUB_BILLING_SETUP','Study Hub checkout is temporarily unavailable.');
            }
            $wallet->purchase([],function(array $balance) use($wallet,$id,$key): void {
                if ($wallet->row('SELECT id FROM nu_cwallet_orders WHERE wallet_user_id=? AND idempotency_key=?',[$wallet->walletUser,$key])) return;
                $wallet->debit($balance,'mobile_study_hub','study_hub_monthly',self::PRICE,$key,'Study Hub · 30 days',['study_user_id'=>$id]);
            });
            $this->recoverWalletOrder($wallet,$id);
            return $this->status($wallet);
        } finally {
            $this->run('SELECT RELEASE_LOCK(?)',[$lease])->closeCursor();
        }
    }

    public static function courseCode(mixed $raw): string { return self::course($raw); }
}

function nu_mobile_study_hub(PDO $studyDb,mixed $geminiKeys): never
{
    $root=dirname(__DIR__,2);
    $authorization=(string)($_SERVER['HTTP_AUTHORIZATION']??$_SERVER['REDIRECT_HTTP_AUTHORIZATION']??'');
    if (!preg_match('/\ABearer ([a-f0-9]{64})\z/D',$authorization,$match)) {
        json_response(['error'=>['code'=>'LOGIN_REQUIRED','message'=>'Sign in to Study Hub first.']],401);
    }
    require_once $root.'/includes/central-auth.php';
    $_COOKIE[NU_AUTH_COOKIE]=$match[1];
    $account=nu_current_account(true);
    header_remove('Set-Cookie');
    if (!$account || (int)($account['id']??0)<1) {
        json_response(['error'=>['code'=>'LOGIN_REQUIRED','message'=>'Sign in to Study Hub first.']],401);
    }
    $accountId=(int)$account['id'];
    $authDb=nu_auth_pdo();
    $emailQuery=$authDb->prepare('SELECT LOWER(TRIM(email)) AS email,email_verified_at IS NOT NULL AS verified FROM nu_accounts WHERE id=?');
    $emailQuery->execute([$accountId]);
    $identity=$emailQuery->fetch(PDO::FETCH_ASSOC)?:[];
    $email=$identity['email']??null;
    $scope=null;
    // Once the semester workspace migration is installed, fail closed for unverified
    // course membership even if the wallet or calendar is temporarily unavailable.
    require_once $root.'/nu-mobile/workspace/service.php';
    $strict=NuStudentWorkspace::periodEnabled($authDb);
    if($strict)$scope=['semester'=>null,'courses'=>[],'active'=>false];
    try {
        require_once $root.'/nu-mobile/bootstrap.php';
        require_once $root.'/nu-mobile/semester-learning/service.php';
        $semester=nu_learning_current_semester($nuConfig??($GLOBALS['nuConfig']??[]));
        $courses=$strict?(new NuStudentWorkspace($authDb,$semester))->get($accountId)['courses']:[];
        if(!$strict){
            $enrol=$authDb->prepare('SELECT course_code FROM nu_learning_enrolments WHERE account_id=? AND semester_key=?');
            $enrol->execute([$accountId,$semester]);$courses=$enrol->fetchAll(PDO::FETCH_COLUMN);
        }
        if($strict)$scope=['semester'=>$semester,'courses'=>$courses,'active'=>false];
        require_once $root.'/includes/central-wallet-bootstrap.php';
        $walletDb=nu_cwallet_pdo();
        $term=$walletDb->prepare('SELECT 1 FROM nu_learning_terms WHERE account_id=? AND semester_key=?');
        $term->execute([$accountId,$semester]);
        if($term->fetchColumn())$scope=['semester'=>$semester,'courses'=>$courses,'active'=>true];
    } catch (Throwable $error) {
        error_log('[STUDY HUB SEMESTER BRIDGE] '.get_class($error));
    }
    $hub=new NuStudyHubMobile($studyDb,$accountId,is_string($email)&&filter_var($email,FILTER_VALIDATE_EMAIL)?$email:null,
        !empty($identity['verified']),$scope);
    try {
        $operation=$_GET['mobile_action']??'';
        $method=$_SERVER['REQUEST_METHOD']??'GET';
        $websiteActions=[
            'generate'=>['POST','generateNextModules','handle_generate_next_modules'],
            'analytics'=>['GET','getAnalyticsData','handle_get_analytics_data'],
            'flashcard-start'=>['POST','startFlashcardSession','handle_start_flashcard_session'],
            'flashcard-rate'=>['POST','rateFlashcard','handle_rate_flashcard'],
            'flashcard-save'=>['POST','saveFlashcard','handle_save_flashcard'],
            'flashcard-library'=>['GET','getFlashcardLibrary','handle_get_flashcard_library'],
            'mistakes'=>['GET','getMistakeNotebook','handle_get_mistake_notebook'],
            'mistake-retry'=>['POST','retryMistake','handle_retry_mistake'],
            'mistake-rate'=>['POST','rateLegacyMistake','handle_rate_legacy_mistake'],
        ];
        $directActions=['status'=>'GET','connect'=>'POST','courses'=>'GET','path'=>'GET','module'=>'GET','complete'=>'POST','subscribe'=>'POST',
            'coach-lesson'=>'GET','coach-audio'=>'GET','coach-answer'=>'POST','coach-event'=>'POST','progress-report'=>'GET','revision-plan'=>'GET'];
        if (!is_string($operation) || $method!==($directActions[$operation]??$websiteActions[$operation][0]??null)) {
            throw new NuFailure(405,'HUB_ACTION','This action is unavailable in Study Hub.');
        }
        $isPlay=($_SERVER['HTTP_X_NOUN_DISTRIBUTION']??'')==='play';
        if ($isPlay && $operation==='subscribe') {
            throw new NuFailure(403,'PLAY_EXISTING_ACCESS','Sign in to use Study Hub access already on your account.');
        }
        $body=[];
        if ($method==='POST') {
            $raw=file_get_contents('php://input',false,null,0,8193);
            if (!is_string($raw)||strlen($raw)>8192) throw new NuFailure(413,'HUB_INPUT','This Study Hub request is too long.');
            $body=json_decode($raw,true);
            if (!is_array($body)) throw new NuFailure(422,'HUB_INPUT','This Study Hub request is invalid.');
        }
        if ($operation==='connect') {
            nu_mobile_limit_identity_action($authDb,'study-hub-link',$accountId,8);
            $hub->connect($body,(string)($account['display_name']??''));
            $operation='status';
        }
        $wallet=null;
        if (in_array($operation,['status','subscribe'],true)) {
            $link=$authDb->prepare('SELECT wallet_user_id FROM nu_account_wallet_links WHERE account_id=?');
            $link->execute([$accountId]);
            if ($walletId=(int)$link->fetchColumn()) {
                try {
                    require_once $root.'/includes/central-wallet-bootstrap.php';
                    $wallet=new NuStudyWallet(nu_cwallet_pdo(),$accountId,$walletId);
                } catch (Throwable $error) { error_log('[MOBILE STUDY HUB] Central Wallet is unavailable.'); }
            }
        }
        if ($operation==='status') json_response(['data'=>$hub->status($wallet)]);
        if (str_starts_with($operation,'coach-')) {
            $sample=($_GET['sample']??null)==='1';
            try { $id=$hub->id(); }
            catch (NuFailure $error) {
                if (!$sample || $error->reason!=='HUB_LINK_REQUIRED') throw $error;
                $id=null;
            }
            $hub->checkOperational($id??0,$operation==='coach-answer'?'recordQuizAttempt':'getCourseData');
            if ($operation==='coach-answer' || $operation==='coach-event') {
                nu_mobile_limit_identity_action($authDb,'study-coach',$accountId,90);
            }
            $module=filter_var($_GET['module']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
            if (!$module) throw new NuFailure(422,'HUB_MODULE','Select a coached lesson.');
            $membership=$id && !$sample ? $hub->membership(get_premium_status($studyDb,$id)) : [];
            $coach=new NuStudyCoach($studyDb);
            $row=$coach->access($hub,$id,$membership,$module,$sample);
            if ($operation==='coach-lesson') {
                if ($sample) $coach->event($row['course_code'],'sample_starts');
                json_response(['data'=>$coach->lesson($row,$membership,$sample,$id)]);
            }
            $revision=(int)filter_var($_GET['revision']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
            if ($revision!==(int)$row['revision']) {
                throw new NuFailure(409,'COACH_REVISED','This lesson was updated. Reopen it to continue.');
            }
            if ($operation==='coach-audio') {
                $file=$row['clip_state']==='ready' ? NuStudyCoach::audioFile((string)$row['clip_key']) : null;
                if (!$file) throw new NuFailure(404,'COACH_AUDIO','The recording is unavailable. You can read the transcript.');
                $coach->event($row['course_code'],'audio_downloads');
                NuStudyCoach::stream($file,false);
            }
            if ($operation==='coach-event') {
                $event=match($body['event']??null) {'play'=>'app_plays','return'=>'return_visits',default=>null};
                if ($event) $coach->event($row['course_code'],$event);
                json_response(['data'=>['recorded'=>$event!==null]]);
            }
            $graded=$coach->grade($row,$revision,$body['answer_index']??null);
            $result=$sample ? ['correct'=>$graded['correct'],'explanation'=>$graded['explanation'],'points_awarded'=>0]
                : $hub->complete($id,$module,$body,$graded);
            json_response(['data'=>$result]);
        }
        $id=$hub->id();
        $hub->checkOperational($id,$websiteActions[$operation][1]??match($operation) {
            'complete'=>'recordQuizAttempt','subscribe'=>'initializePremiumPayment',default=>'getCourseData',
        });
        if ($operation==='subscribe') {
            throw new NuFailure(409,'HUB_SEMESTER_REQUIRED','New Study Hub activations use the semester plan. Open Semester Study Hub.');

        }
        $membership=$hub->membership(get_premium_status($studyDb,$id));
        if (empty($membership['is_premium'])) {
            throw new NuFailure(403,'HUB_MEMBERSHIP','An active Study Hub membership is required for this learning path.');
        }
        if (isset($websiteActions[$operation])) {
            if ($scope!==null && empty(get_premium_status($studyDb,$id)['is_premium'])) {
                throw new NuFailure(503,'HUB_LEGACY_FEATURE','This older Study Hub tool is being connected to semester access. Your lecture access remains available.');
            }
            $handler=$websiteActions[$operation][2];
            if (!function_exists($handler)) throw new NuFailure(503,'HUB_FEATURE','This Study Hub feature is temporarily unavailable.');
            if (session_status()===PHP_SESSION_ACTIVE) session_write_close();
            $_SESSION=['user_id'=>$id];
            if ($operation==='generate') {
                nu_mobile_limit_identity_action($authDb,'study-hub-generate',$accountId,4);
                $_GET['code']=NuStudyHubMobile::courseCode($_GET['code']??null);
                $handler($studyDb,$geminiKeys);
            } else {
                if ($method==='POST') nu_mobile_limit_identity_action($authDb,'study-hub-revision',$accountId,90);
                $handler($studyDb);
            }
            exit;
        }
        if ($operation==='courses') {
            $courses=$hub->courses($id);
            json_response(['data'=>['items'=>$courses,'next'=>$hub->nextActivity($id,$courses)]]);
        }
        if ($operation==='progress-report') json_response(['data'=>$hub->progress($id)]);
        if ($operation==='revision-plan') json_response(['data'=>$hub->revisionPlan($id)]);
        $module=filter_var($_GET['module']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
        if (in_array($operation,['module','complete'],true) && !$module) {
            throw new NuFailure(422,'HUB_MODULE','Select a learning activity.');
        }
        $result=match($operation) {
            'path'=>$hub->path($id,$_GET['code']??null),
            'module'=>$hub->module($id,$module)+['offline_seconds'=>NuStudyCoach::offlineSeconds($membership,false)],
            'complete'=>$hub->complete($id,$module,$body),
            default=>throw new NuFailure(405,'HUB_ACTION','This action is unavailable.'),
        };
        json_response(['data'=>$result]);
    } catch (NuFailure $error) {
        json_response(['error'=>['code'=>$error->reason,'message'=>$error->getMessage()]],$error->status);
    } catch (Throwable $error) {
        error_log('[MOBILE STUDY HUB] '.get_class($error).' '.$error->getCode());
        json_response(['error'=>['code'=>'HUB_UNAVAILABLE','message'=>'Study Hub could not finish this request. Refresh before retrying.']],503);
    }
    exit;
}
