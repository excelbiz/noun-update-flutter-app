<?php
declare(strict_types=1);

require_once __DIR__.'/grade.php';
require_once __DIR__.'/website-account.php';
require_once __DIR__.'/website-history.php';

final class NuMobileMock
{
    private readonly PDO $attempts;
    private readonly NuMockWebsiteHistory $websiteHistory;

    public function __construct(private readonly PDO $mock, private readonly int $account,
        private readonly ?string $verifiedEmail, ?PDO $attempts = null,
        private readonly ?NuMockWebsiteAccount $websiteAccount = null)
    {
        $this->attempts = $attempts ?? $mock;
        $this->websiteHistory = new NuMockWebsiteHistory($mock);
    }

    public static function questionBank(array $config): ?PDO
    {
        return isset($config['mock_db'])?nu_connect($config['mock_db']):NuPremiumAnalytics::mockPdoFromEnvironment();
    }

    public static function attemptDatabase(PDO $bank, PDO $accounts, array $config): PDO
    {
        $override=$config['mock_attempt_db']??null;
        if ($override!==null && $override!=($config['mock_db']??null)) return nu_connect($override);

        // A copy of the question-bank connection still allows the existing
        // Central Account attempt table to be discovered.
        $check="SELECT 1 FROM information_schema.TABLES WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='nu_mobile_mock_runs'";
        if (!$bank->query($check)->fetchColumn() && $accounts->query($check)->fetchColumn()) return $accounts;
        return $bank;
    }

    private static function storageFailure(PDOException $error, string $operation, ?int $course = null): NuMockFailure
    {
        $driver = (int)($error->errorInfo[1] ?? 0);
        error_log('[CENTRAL MOBILE API] Mock attempt SQLSTATE '.$error->getCode().' driver '.$driver
            .' during '.$operation.($course === null ? '' : ' for course ID '.$course));
        $message = match ($driver) {
            1146 => 'Mock attempt storage is missing. An administrator can create it in Power Space → Study setup.',
            1044, 1045, 1142, 1143 => 'Mock attempt storage needs database permissions. An administrator can check Power Space → Study setup.',
            1054, 1048, 1265, 1364, 1366, 1406 => 'Mock attempt storage rejected the exam data. An administrator can check the PHP error log.',
            1205, 1213 => 'Mock attempt storage is busy. Try saving again shortly.',
            default => 'Mock e-Exam could not open or save attempts. Try again shortly.',
        };
        return new NuMockFailure(503,'MOCK_STORAGE_SETUP',$message);
    }

    private function attemptRows(string $sql, array $parameters): array
    {
        try {
            $statement = $this->attempts->prepare($sql);
            $statement->execute($parameters);
            return $statement->fetchAll(PDO::FETCH_ASSOC);
        } catch (PDOException $e) {
            throw self::storageFailure($e, 'read');
        }
    }

    private function rows(string $sql, array $params = []): array
    {
        $stmt = $this->mock->prepare($sql);
        $stmt->execute($params);
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }

    private function websiteUser(): ?int
    {
        if ($this->websiteAccount!==null) return $this->websiteAccount->identity();
        if ($this->verifiedEmail===null) return null;
        $rows=$this->rows('SELECT id FROM mock_users WHERE LOWER(TRIM(email))=LOWER(?) LIMIT 2',[$this->verifiedEmail]);
        return count($rows)===1 ? (int)$rows[0]['id'] : null;
    }

    private function semester(): string
    {
        return trim((string)($this->rows("SELECT setting_value FROM settings WHERE setting_key='current_semester' LIMIT 1")[0]['setting_value']??''));
    }

    private function registration(): array
    {
        $result=['state'=>'activation_unavailable','id'=>null,'semester'=>'','active'=>false,'courses'=>[]];
        try {
            $id=$this->websiteUser();
            if ($id===null) {
                $result['state']=$this->websiteAccount!==null ? 'connect_mock_account'
                    : ($this->verifiedEmail===null ? 'verify_email' : 'match_mock_account');
                $result['semester']=$this->semester();
                return $result;
            }
            $semester=$this->semester();
            if ($semester==='') return $result;
            $user=$this->rows('SELECT is_premium,activated_semester FROM mock_users WHERE id=?',[$id])[0]??[];
            $active=(int)($user['is_premium']??0)===1 && trim((string)($user['activated_semester']??''))===$semester;
            $courses=$this->rows('SELECT DISTINCT c.id,c.name,c.title,c.units FROM user_semester_courses usc
                JOIN courses c ON c.id=usc.course_id WHERE usc.user_id=? AND usc.semester_id=? ORDER BY c.name',[$id,$semester]);
            return ['state'=>$active ? (count($courses)<NU_MOCK_SEMESTER_COURSE_LIMIT ? 'register_course' : 'course_limit') : 'activation_required',
                'id'=>$id,'semester'=>$semester,'active'=>$active,'courses'=>$courses];
        } catch (PDOException $error) {
            error_log('[CENTRAL MOBILE API] Mock activation SQLSTATE '.$error->getCode().' driver '.(int)($error->errorInfo[1]??0));
            return $result;
        }
    }

    private function access(): array
    {
        $action=$this->registration();
        return [$action['state'],$action['active'] ? array_fill_keys(array_map('intval',array_column($action['courses'],'id')),true) : []];
    }

    private static function activationFailure(string $reason): NuMockFailure
    {
        return match ($reason) {
            'verify_email' => new NuMockFailure(403, 'MOCK_ACCESS', 'Verify your NOUN Update account email to use your Mock e-Exam activation.'),
            'match_mock_account' => new NuMockFailure(403, 'MOCK_ACCESS', 'Use the same verified email on NOUN Update and your Mock e-Exam account.'),
            'connect_mock_account' => new NuMockFailure(403,'MOCK_LINK_REQUIRED','Connect your existing website Mock account.'),
            'register_course' => new NuMockFailure(409,'MOCK_REGISTER_COURSE','Register this course using one of your semester slots.'),
            'course_limit' => new NuMockFailure(409,'MOCK_COURSE_LIMIT','You have already registered 13 courses for this semester.'),
            'activation_unavailable' => new NuMockFailure(503, 'MOCK_ACTIVATION_SETUP', 'Mock e-Exam activation is temporarily unavailable. Try again shortly.'),
            default => new NuMockFailure(403, 'MOCK_ACCESS', 'This course needs an active Mock e-Exam course activation for the current semester.'),
        };
    }

    private static function free(array $course): bool
    { return nu_mobile_mock_free_course((string)$course['name']); }

    private static function course(array $course,string $access): array
    {
        return ['id'=>(int)$course['id'],'code'=>trim((string)$course['name']),'title'=>self::plain($course['title']),
            'units'=>(int)$course['units'],'available'=>in_array($access,['free','activated'],true),'access'=>$access];
    }

    public function dashboard(): array
    {
        $registration=$this->registration();
        $cards=array_map(static fn(array $course):array=>self::course($course,
            $registration['active'] ? 'activated' : $registration['state']),$registration['courses']);
        $payment=['price_kobo'=>150000,'wallet_enabled'=>false,'balance_kobo'=>null];
        if (!$registration['active'] && $this->websiteAccount!==null) $payment=$this->websiteAccount->paymentOptions();
        return ['linked'=>$registration['id']!==null,'active'=>$registration['active'],'state'=>$registration['state'],
            'semester'=>$registration['semester'],'courses'=>$cards,'slots_used'=>count($cards),'slot_limit'=>NU_MOCK_SEMESTER_COURSE_LIMIT,
            'website_results'=>$this->websiteHistory->syncReady(),'payment'=>$payment];
    }

    public function register(mixed $courseId,mixed $semester): array
    {
        if (!is_int($courseId) || $courseId<1 || !is_string($semester) || $semester==='') {
            throw new NuMockFailure(422,'MOCK_REGISTER_COURSE','Choose a course from the current semester catalogue.');
        }
        $id=$this->websiteUser();
        if ($id===null) throw self::activationFailure('connect_mock_account');
        return nu_mobile_mock_register_course($this->mock,$id,$courseId,$semester);
    }

    /** Public DTO has only course metadata and access belonging to this account. */
    public function courses(string $query): array
    {
        $query = trim(substr($query, 0, 80));
        [$locked, $access] = $this->access();
        $term = '%'.strtr(strtolower($query), ['!'=>'!!','%'=>'!%','_'=>'!_']).'%';
        $source = $this->rows("SELECT id,name,title,units FROM courses
            WHERE (LOWER(name) LIKE ? ESCAPE '!' OR LOWER(title) LIKE ? ESCAPE '!')
            ORDER BY CASE WHEN UPPER(name) LIKE 'GST%' OR UPPER(name) LIKE 'NOUN-GST%' THEN 0 ELSE 1 END,name LIMIT 60", [$term,$term]);
        return array_map(static function(array $course) use ($locked, $access) {
            $id = (int)$course['id'];
            $grant = self::free($course) ? 'free' : (isset($access[$id]) ? 'activated' : $locked);
            return self::course($course,$grant);
        }, $source);
    }

    /** Check INSERT and UPDATE grants without creating or modifying attempts. */
    public static function checkAttemptWrites(PDO $attempts): void
    {
        $columns = 'id,account_id,active_account_id,course_id,course_code,course_title,mode,questions_json,answers_json,visited_json,started_at,deadline,question_count';
        $attempts->exec("INSERT INTO nu_mobile_mock_runs ($columns) SELECT $columns FROM nu_mobile_mock_runs WHERE 1=0");
        $attempts->exec('UPDATE nu_mobile_mock_runs SET answers_json=answers_json, visited_json=visited_json,
            current_index=current_index, active_account_id=active_account_id, finished_at=finished_at, score=score WHERE 1=0');
    }

    public function status(): array
    {
        $this->rows('SELECT id,course_id,question_type,options,answer FROM questions LIMIT 0');
        $this->attemptRows('SELECT id,account_id,active_account_id,questions_json,answers_json,visited_json,deadline,
            score,question_count,finished_at FROM nu_mobile_mock_runs LIMIT 0',[]);
        try {
            self::checkAttemptWrites($this->attempts);
        } catch (PDOException $error) {
            throw self::storageFailure($error, 'write check');
        }
        return ['question_bank'=>true,'attempt_storage'=>true];
    }

    public function active(): ?array
    {
        $row = $this->attemptRows('SELECT * FROM nu_mobile_mock_runs WHERE active_account_id=? AND account_id=?', [$this->account,$this->account])[0] ?? null;
        if (!$row) return null;
        if ($this->expired($row)) return $this->change($row['id'], 'finish', []);
        return $this->view($row);
    }

    public function start(int $courseId, string $mode): array
    {
        if ($courseId < 1 || !in_array($mode, ['timed','practice'], true)) {
            throw new NuMockFailure(422,'MOCK_START','Choose a course and practice mode.');
        }
        $existing = $this->active();
        if ($existing && $existing['status'] === 'active') return $existing;
        $course = $this->rows('SELECT id,name,title,units FROM courses WHERE id=?', [$courseId])[0] ?? null;
        if (!$course) throw new NuMockFailure(404,'MOCK_COURSE','This course is not available.');
        if (!self::free($course)) {
            [$locked, $access] = $this->access();
            if (!isset($access[$courseId])) throw self::activationFailure($locked);
        }
        $units = filter_var($course['units'], FILTER_VALIDATE_INT, ['options'=>['min_range'=>1]]);
        if (!$units) throw new NuMockFailure(503,'MOCK_COURSE_SETUP','This course is missing its exam settings.');
        $limit = $units <= 2 ? 70 : 100;
        $time = $units <= 2 ? 3600 : 5400;
        // Same selection and grading checks as the existing website exam.
        $source = $this->mock->prepare('SELECT id,question_type,question_text,options,answer,explanation FROM questions WHERE course_id=? ORDER BY RAND() LIMIT ?');
        $source->bindValue(1,$courseId,PDO::PARAM_INT);
        $source->bindValue(2,$limit*3,PDO::PARAM_INT);
        $source->execute();
        $questions = [];
        while ($row = $source->fetch(PDO::FETCH_ASSOC)) {
            $row['question_type'] = nuQuizQuestionType($row);
            $row['options'] = $row['question_type'] === 'mcq' ? nuQuizOptions($row) : null;
            if (!nuQuizGradeQuestion($row,null)['counted'] || trim((string)$row['question_text']) === '') continue;
            $questions[] = $row;
            if (count($questions) === $limit) break;
        }
        $source->closeCursor();
        if (!$questions || ($mode==='timed' && count($questions) !== $limit)) {
            throw new NuMockFailure(409,'MOCK_BANK',$questions
                ? 'This course has '.count($questions).' usable questions. Choose Practice Mode or select a course with a complete timed paper.'
                : 'There are no usable questions for this course yet.');
        }
        $now = time();
        $deadline = $mode==='timed' ? $now+$time : null;
        $id = bin2hex(random_bytes(16));
        $code = trim((string)$course['name']);
        $title = self::plain($course['title']);
        // Course titles can be NULL in the bank. Attempts require a display title.
        if ($title === '') $title = $code;
        try {
            $stmt = $this->attempts->prepare('INSERT INTO nu_mobile_mock_runs
            (id,account_id,active_account_id,course_id,course_code,course_title,mode,questions_json,answers_json,visited_json,started_at,deadline,question_count)
            VALUES (?,?,?,?,?,LEFT(?,255),?,?,?,?,?,?,?)');
            $stmt->execute([$id,$this->account,$this->account,$courseId,$code,$title,$mode,self::json($questions),'{}','[0]',$now,$deadline,count($questions)]);
        } catch (PDOException $e) {
            if ((int)($e->errorInfo[1] ?? 0) === 1062 && ($other = $this->active())) return $other;
            throw self::storageFailure($e, 'start', $courseId);
        }
        return $this->view($this->find($id));
    }

    public function history(int $limit=50): array
    {
        $limit=max(1,min($limit,100));
        $rows = $this->attemptRows('SELECT id,course_code,course_title,mode,started_at,finished_at,score,question_count FROM nu_mobile_mock_runs
            WHERE account_id=? AND finished_at IS NOT NULL ORDER BY finished_at DESC LIMIT '.$limit, [$this->account]);
        $history=array_map(static fn($row)=>[
            'id'=>$row['id'],'course_code'=>$row['course_code'],'course_title'=>$row['course_title'],'mode'=>$row['mode'],
            'finished_at'=>gmdate('c',(int)$row['finished_at']),'score'=>(int)$row['score'],'total'=>(int)$row['question_count'],
            'time_seconds'=>max(0,(int)$row['finished_at']-(int)$row['started_at']),'source'=>'app',
        ],$rows);
        try {
            if (($id=$this->websiteUser())===null) return $history;
            $native=array_fill_keys(array_column($history,'id'),true);
            foreach ($this->websiteHistory->recent($id,$limit) as $row) {
                if ($row['native_id']!==null && isset($native[$row['native_id']])) continue;
                unset($row['native_id']);
                $history[]=$row;
            }
        } catch (PDOException $error) {
            error_log('[MOBILE MOCK] Website history unavailable: '.$error->getCode());
        }
        usort($history,static fn(array $a,array $b):int=>strcmp($b['finished_at'],$a['finished_at']));
        return array_slice($history,0,$limit);
    }

    public function websiteResult(int $attemptId): array
    {
        $id=$this->websiteUser();
        if ($id===null) throw new NuMockFailure(404,'MOCK_ATTEMPT','Attempt not found.');
        return $this->websiteHistory->result($id,$attemptId);
    }

    public function leaderboard(string $root,?int $courseId): array
    {
        if ($this->websiteUser()===null) throw self::activationFailure('connect_mock_account');
        return $this->websiteHistory->leaderboard($root,$courseId);
    }

    public function analytics(): array
    {
        $history=$this->history(100);
        $courses=[];
        $trend=[];
        $recent=[];
        $sum=0.0;
        $best=null;
        $seconds=0;
        $questions=0;
        foreach ($history as $i=>$attempt) {
            $total=(int)$attempt['total'];
            if ($total<1) continue;
            $percentage=round(max(0,min(100,$attempt['score']*100/$total)),1);
            $code=(string)$attempt['course_code'];
            $sum+=$percentage;
            $best=max($best??0,$percentage);
            $seconds+=$attempt['time_seconds'];
            $questions+=$total;
            $course=$courses[$code]??['course_code'=>$code,'course_title'=>$attempt['course_title'],'attempts'=>0,'sum'=>0.0,
                'best_percentage'=>0,'total_time_seconds'=>0,'question_count'=>0,'last_attempt_at'=>$attempt['finished_at']];
            $course['attempts']++;
            $course['sum']+=$percentage;
            $course['best_percentage']=max($course['best_percentage'],$percentage);
            $course['total_time_seconds']+=$attempt['time_seconds'];
            $course['question_count']+=$total;
            $courses[$code]=$course;
            $point=$attempt+['percentage'=>$percentage,'question_count'=>$total,'attempted_at'=>$attempt['finished_at']];
            if ($i<12) $recent[]=$point;
            if ($i<20) $trend[]=['course_code'=>$code,'percentage'=>$percentage,'attempted_at'=>$attempt['finished_at']];
        }
        $count=array_sum(array_column($courses,'attempts'));
        $courses=array_values(array_map(static function(array $course):array {
            $course['average_percentage']=round($course['sum']/$course['attempts'],1);
            $course['average_time_seconds']=(int)round($course['total_time_seconds']/$course['attempts']);
            $course['seconds_per_question']=round($course['total_time_seconds']/$course['question_count'],1);
            unset($course['sum'],$course['question_count']);
            return $course;
        },$courses));
        usort($courses,static fn(array $a,array $b):int=>$a['average_percentage']<=>$b['average_percentage']);
        return ['source'=>'mock','source_available'=>true,'account_linked'=>$this->registration()['id']!==null,'has_data'=>$count>0,
            'summary'=>['attempts'=>$count,'courses'=>count($courses),'average_percentage'=>$count?round($sum/$count,1):null,
                'best_percentage'=>$best,'total_time_seconds'=>$seconds,'average_time_seconds'=>$count?(int)round($seconds/$count):0,
                'seconds_per_question'=>$questions?round($seconds/$questions,1):null],
            'courses'=>$courses,'trend'=>array_reverse($trend),'recent'=>$recent,'generated_at'=>gmdate('c')];
    }

    private function find(string $id, bool $lock = false): array
    {
        if (!preg_match('/^[a-f0-9]{32}$/D',$id)) throw new NuMockFailure(404,'MOCK_ATTEMPT','Attempt not found.');
        $row = $this->attemptRows('SELECT * FROM nu_mobile_mock_runs WHERE id=? AND account_id=? LIMIT 1'.($lock?' FOR UPDATE':''),[$id,$this->account])[0] ?? null;
        if (!$row) throw new NuMockFailure(404,'MOCK_ATTEMPT','Attempt not found.');
        return $row;
    }

    public function get(string $id): array
    {
        $row = $this->find($id);
        return $this->expired($row) ? $this->change($id,'finish',[]) : $this->view($row);
    }

    private function expired(array $row): bool
    { return $row['finished_at']===null && $row['deadline']!==null && time()>=(int)$row['deadline']; }

    private static function json(array $value): string
    { return json_encode($value, JSON_HEX_TAG|JSON_INVALID_UTF8_SUBSTITUTE|JSON_THROW_ON_ERROR); }

    private static function parsed(string $value): array
    { return json_decode($value,true,64,JSON_THROW_ON_ERROR); }

    public function change(string $id, string $action, array $body): array
    {
        try {
            $this->attempts->beginTransaction();
            $row = $this->find($id,true);
            if ($row['finished_at'] === null) {
                $questions = self::parsed($row['questions_json']);
                $answers = self::parsed($row['answers_json']);
                $visited = self::parsed($row['visited_json']);
                $current = (int)$row['current_index'];
                $expired = $this->expired($row);
                $changed = false;
                if (!$expired && array_key_exists('answer',$body)) {
                    $from = $body['index'] ?? null;
                    $value = $body['answer'];
                    if (!is_int($from)||!isset($questions[$from])||!is_string($value)||strlen($value)>2000
                        || ($answer=nuQuizValidateResponse($questions[$from],trim($value)))===null) {
                        throw new NuMockFailure(422,'MOCK_ANSWER','This answer could not be saved. Check the selected question.');
                    }
                    if (($answers[$from] ?? '') !== $answer) {
                        $changed = true;
                        if ($answer === '') unset($answers[$from]); else $answers[$from] = $answer;
                    }
                }
                if (!$expired && isset($body['next'])) {
                    $next = $body['next'];
                    if (!is_int($next)||!isset($questions[$next])) throw new NuMockFailure(422,'MOCK_QUESTION','Choose an existing question.');
                    $seen = in_array($next,$visited,true);
                    $changed = $changed || $next !== $current || !$seen;
                    $current = $next;
                    if (!$seen) $visited[] = $next;
                }
                $finished = $expired || $action==='finish';
                $score = null;
                if ($finished) {
                    $score = 0;
                    foreach ($questions as $n=>$q) if (nuQuizGradeQuestion($q,$answers[$n]??null)['is_correct']) $score++;
                }
                if ($finished || $changed) {
                    $at = $finished ? ($expired ? (int)$row['deadline'] : time()) : null;
                    $answerJson = self::json($answers);
                    $this->attempts->prepare('UPDATE nu_mobile_mock_runs SET answers_json=?,visited_json=?,current_index=?,active_account_id=?,finished_at=?,score=?
                        WHERE id=? AND account_id=?')->execute([$answerJson,self::json($visited),$current,$finished?null:$this->account,$at,$score,$id,$this->account]);
                    $row['answers_json'] = $answerJson;
                    $row['finished_at'] = $at;
                    $row['score'] = $score;
                }
            }
            $this->attempts->commit();
        } catch (Throwable $e) {
            if ($this->attempts->inTransaction()) $this->attempts->rollBack();
            if ($e instanceof PDOException) throw self::storageFailure($e, $action, isset($row) ? (int)$row['course_id'] : null);
            throw $e;
        }
        if ($action==='save'&&$row['finished_at']===null) return ['status'=>'active','id'=>$row['id'],'server_now'=>time()];
        $result=$this->view($row);
        if ($row['finished_at']!==null && $row['mode']==='timed') {
            try {
                $id=$this->websiteUser();
                if ($id!==null) $result['website_saved']=$this->websiteHistory->publish($id,$row);
            } catch (Throwable $error) {
                error_log('[MOBILE MOCK] Website result sync failed: '.get_class($error).' '.$error->getCode());
                $result['website_saved']=false;
            }
        }
        return $result;
    }

    private static function plain(mixed $value): string
    {
        $raw = preg_replace('~<br\s*/?>|</p>~i', "\n",(string)$value) ?? '';
        return trim(html_entity_decode(strip_tags($raw),ENT_QUOTES|ENT_HTML5,'UTF-8'));
    }

    private function view(array $row): array
    {
        $finished = $row['finished_at'] !== null;
        $questions = self::parsed($row['questions_json']);
        $answers = self::parsed($row['answers_json']);
        $base = ['id'=>$row['id'],'course_code'=>$row['course_code'],'course_title'=>$row['course_title'],'mode'=>$row['mode'],
            'server_now'=>time(),'deadline'=>$row['deadline']===null?null:(int)$row['deadline'],'total'=>count($questions)];
        if (!$finished) {
            return $base+['status'=>'active','current'=>(int)$row['current_index'],'visited'=>self::parsed($row['visited_json']),
                'answers'=>(object)$answers,
                'questions'=>array_map(static fn($q)=>[
                    'type'=>nuQuizQuestionType($q),
                    'text'=>self::plain($q['question_text']),
                    'options'=>array_map([self::class,'plain'],nuQuizOptions($q)??[]),
                ],$questions)];
        }
        return $base+['status'=>'finished','score'=>(int)$row['score'],'skipped'=>count($questions)-count($answers),
            'finished_at'=>gmdate('c',(int)$row['finished_at']),
            'review'=>array_map(static function($i,$q)use($answers){
                $marked=nuQuizGradeQuestion($q,$answers[$i]??null);
                return ['number'=>$i+1,'text'=>self::plain($q['question_text']),'status'=>$marked['status'],
                    'answer'=>self::plain($marked['user_text']??$answers[$i]??''),
                    'correct_answer'=>self::plain($marked['correct_text']??$q['answer']),
                    'explanation'=>self::plain($q['explanation'])];
            },array_keys($questions),$questions)];
    }
}
