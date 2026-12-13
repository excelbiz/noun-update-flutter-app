<?php
declare(strict_types=1);

require_once __DIR__.'/grade.php';

final class NuMockFailure extends RuntimeException
{
    public function __construct(public readonly int $status, public readonly string $reason, string $message)
    { parent::__construct($message); }
}

final class NuMobileMock
{
    private readonly PDO $attempts;

    public function __construct(private readonly PDO $mock, private readonly int $account,
        private readonly ?string $verifiedEmail, ?PDO $attempts = null)
    {
        $this->attempts = $attempts ?? $mock;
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

    private static function storageFailure(PDOException $error): NuMockFailure
    {
        error_log('[CENTRAL MOBILE API] Mock attempt SQLSTATE '.$error->getCode().' driver '.(int)($error->errorInfo[1]??0));
        $message=(int)($error->errorInfo[1]??0)===1146
            ? 'Mock attempt storage is missing. An administrator can create it in Power Space → Study setup.'
            : 'Mock e-Exam could not open or save attempts. Try again shortly.';
        return new NuMockFailure(503,'MOCK_STORAGE_SETUP',$message);
    }

    private function attemptRows(string $sql, array $parameters): array
    {
        try {
            $statement = $this->attempts->prepare($sql);
            $statement->execute($parameters);
            return $statement->fetchAll(PDO::FETCH_ASSOC);
        } catch (PDOException $e) {
            throw self::storageFailure($e);
        }
    }

    private function rows(string $sql, array $params = []): array
    {
        $stmt = $this->mock->prepare($sql);
        $stmt->execute($params);
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }

    private function access(): array
    {
        if ($this->verifiedEmail === null) return [];
        $semester = (string)($this->rows("SELECT setting_value FROM settings WHERE setting_key='current_semester' LIMIT 1")[0]['setting_value'] ?? '');
        if ($semester === '') return [];
        // Never guess between two legacy accounts or use an unverified email.
        $rows = $this->rows('SELECT id FROM mock_users WHERE LOWER(email)=LOWER(?) LIMIT 2', [$this->verifiedEmail]);
        if (count($rows) !== 1) return [];
        $active = $this->rows('SELECT usc.course_id FROM user_semester_courses usc JOIN mock_users u ON u.id=usc.user_id
            WHERE u.id=? AND usc.semester_id=? AND u.is_premium=1 AND u.activated_semester=?',
            [(int)$rows[0]['id'], $semester, $semester]);
        return array_fill_keys(array_map(static fn($v)=>(int)$v['course_id'],$active),true);
    }

    private static function free(array $course): bool
    { return (bool)preg_match('/^(?:NOUN-)?GST[0-9]/i', trim((string)$course['name'])); }

    /** Public DTO has only course metadata and access belonging to this account. */
    public function courses(string $query): array
    {
        $query = trim(substr($query, 0, 80));
        $access = $this->access();
        $term = '%'.strtr(strtolower($query), ['!'=>'!!','%'=>'!%','_'=>'!_']).'%';
        $source = $this->rows("SELECT id,name,title,units FROM courses
            WHERE (LOWER(name) LIKE ? ESCAPE '!' OR LOWER(title) LIKE ? ESCAPE '!')
            ORDER BY CASE WHEN UPPER(name) LIKE 'GST%' OR UPPER(name) LIKE 'NOUN-GST%' THEN 0 ELSE 1 END,name LIMIT 60", [$term,$term]);
        return array_map(static fn($c)=>[
            'id'=>(int)$c['id'],'code'=>(string)$c['name'],'title'=>(string)$c['title'],'units'=>(int)$c['units'],
            'available'=>self::free($c)||isset($access[(int)$c['id']]),
        ], $source);
    }

    public function status(): array
    {
        $this->rows('SELECT id,course_id,question_type,options,answer FROM questions LIMIT 0');
        $this->attemptRows('SELECT id,account_id,active_account_id,questions_json,answers_json,visited_json,deadline,
            score,question_count,finished_at FROM nu_mobile_mock_runs LIMIT 0',[]);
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
        if (!self::free($course) && !isset($this->access()[$courseId])) {
            throw new NuMockFailure(403,'MOCK_ACCESS','This course needs an active Mock e-Exam course activation for the current semester.');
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
        try {
            $stmt = $this->attempts->prepare('INSERT INTO nu_mobile_mock_runs
            (id,account_id,active_account_id,course_id,course_code,course_title,mode,questions_json,answers_json,visited_json,started_at,deadline,question_count)
            VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)');
            $stmt->execute([$id,$this->account,$this->account,$courseId,$course['name'],$course['title'],$mode,self::json($questions),'{}','[0]',$now,$deadline,count($questions)]);
        } catch (PDOException $e) {
            if (($e->errorInfo[1] ?? null) === 1062 && ($other = $this->active())) return $other;
            throw self::storageFailure($e);
        }
        return $this->view($this->find($id));
    }

    public function history(): array
    {
        $rows = $this->attemptRows('SELECT id,course_code,course_title,mode,started_at,finished_at,score,question_count FROM nu_mobile_mock_runs
            WHERE account_id=? AND finished_at IS NOT NULL ORDER BY finished_at DESC LIMIT 50', [$this->account]);
        return array_map(static fn($row)=>[
            'id'=>$row['id'],'course_code'=>$row['course_code'],'course_title'=>$row['course_title'],'mode'=>$row['mode'],
            'finished_at'=>gmdate('c',(int)$row['finished_at']),'score'=>(int)$row['score'],'total'=>(int)$row['question_count'],
        ],$rows);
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
                if (!$expired && array_key_exists('answer',$body)) {
                    $from = $body['index'] ?? null;
                    $value = $body['answer'];
                    if (!is_int($from)||!isset($questions[$from])||!is_string($value)||strlen($value)>2000
                        || ($answer=nuQuizValidateResponse($questions[$from],trim($value)))===null) {
                        throw new NuMockFailure(422,'MOCK_ANSWER','This answer could not be saved. Check the selected question.');
                    }
                    if ($answer === '') unset($answers[$from]); else $answers[$from] = $answer;
                }
                if (!$expired && isset($body['next'])) {
                    $next = $body['next'];
                    if (!is_int($next)||!isset($questions[$next])) throw new NuMockFailure(422,'MOCK_QUESTION','Choose an existing question.');
                    $current = $next;
                    if (!in_array($next,$visited,true)) $visited[] = $next;
                }
                $finished = $expired || $action==='finish';
                $score = null;
                if ($finished) {
                    $score = 0;
                    foreach ($questions as $n=>$q) if (nuQuizGradeQuestion($q,$answers[$n]??null)['is_correct']) $score++;
                }
                $at = $finished ? ($expired ? (int)$row['deadline'] : time()) : null;
                $this->attempts->prepare('UPDATE nu_mobile_mock_runs SET answers_json=?,visited_json=?,current_index=?,active_account_id=?,finished_at=?,score=?
                    WHERE id=? AND account_id=?')->execute([self::json($answers),self::json($visited),$current,$finished?null:$this->account,$at,$score,$id,$this->account]);
                $row = $this->find($id);
            }
            $this->attempts->commit();
        } catch (Throwable $e) {
            if ($this->attempts->inTransaction()) $this->attempts->rollBack();
            if ($e instanceof PDOException) throw self::storageFailure($e);
            throw $e;
        }
        return $action==='save'&&$row['finished_at']===null
            ? ['status'=>'active','id'=>$row['id'],'server_now'=>time()]
            : $this->view($row);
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
