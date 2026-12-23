<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/academic/course-code.php';
require_once __DIR__.'/website-engine.php';

function mobilePopExportPaper(array $course, string $difficulty, array $cached, bool $marking = false): ?array
{
    $roles = ['compulsory'=>[], 'optional'=>[]];
    $seen = [];
    foreach ($cached as $row) {
        $scheme = json_decode((string)$row['marking_scheme'], true);
        $role = $scheme['_question_role'] ?? null;
        if (($scheme['_format_version'] ?? null) !== 'noun_pop_v2' || !in_array($role,['compulsory','optional'],true)) continue;
        $prompt = trim((string)$row['question_text']);
        $answer = trim((string)$row['model_answer']);
        if ($prompt === '' || $answer === '' || strlen($prompt)>5000 || strlen($answer)>10000) continue;
        $fingerprint = hash('sha256', preg_replace('/\s+/u',' ',mb_strtolower($prompt,'UTF-8')) ?: $prompt);
        if (isset($seen[$fingerprint])) continue;
        $seen[$fingerprint] = true;
        $question = ['prompt'=>$prompt,'model_answer'=>$answer,'marks'=>$role==='compulsory'?25:15];
        if ($marking) $question['marking_scheme'] = $scheme;
        $roles[$role][] = $question;
    }
    if (!$roles['compulsory'] || count($roles['optional']) < 5) return null;

    $questions = array_merge(array_slice($roles['compulsory'],0,1), array_slice($roles['optional'],0,5));
    $code = $course['course_code'];
    $public = array_map(static function (array $question): array {
        unset($question['marking_scheme']);
        return $question;
    },$questions);
    $hash = substr(hash('sha256',json_encode($public,JSON_UNESCAPED_UNICODE|JSON_THROW_ON_ERROR)),0,12);
    return ['id'=>strtolower($code).'-'.$difficulty.'-'.$hash,'published'=>false,
        'exam_mode'=>'pop','level'=>$course['level'],'course_code'=>$code,'title'=>'Written practice',
        'difficulty'=>$difficulty,
        'instructions'=>'Answer Question 1 and any other three questions. Question 1 is compulsory and carries 25 marks. Each other question carries 15 marks.',
        'questions'=>$questions];
}

/** Read the already generated papers from the same cache as website POP. */
final class NuWebsitePopBank
{
    private const DIFFICULTIES = ['easy','moderate','hard'];
    private const SCHEME = "(CASE WHEN JSON_VALID(marking_scheme) THEN marking_scheme ELSE '{}' END)";

    public function __construct(private readonly mysqli $database, private readonly ?Closure $classify = null) {}

    public static function connect(string $root, ?Closure $classify = null): self
    {
        $bootstrap = $root.'/api/_bootstrap.php';
        if (!is_readable($bootstrap)) throw new RuntimeException('Website POP bootstrap unavailable.');
        require_once $bootstrap;
        return new self(db_connection(),$classify);
    }

    public function connection(): mysqli
    {
        return $this->database;
    }

    public function status(): array
    {
        $this->rows('SELECT course_code,title,units FROM extracted_texts LIMIT 0');
        $this->rows('SELECT course_code,difficulty,question_text,model_answer,marking_scheme FROM ai_question_cache LIMIT 0');
        try {
            $this->rows('SELECT account_id,window_hour,requests FROM nu_mobile_pop_preparation_limits LIMIT 0');
            $this->rows('SELECT account_id,request_key,fingerprint,result_json,last_attempt_at FROM nu_mobile_pop_submissions LIMIT 0');
            $this->rows('SELECT id,course_code,difficulty,paper_json FROM nu_mobile_pop_papers LIMIT 0');
            $this->rows('SELECT user_email,course_code,score,total_marks,difficulty,exam_details,exam_date FROM user_exam_history LIMIT 0');
        } catch (RuntimeException $error) {
            if (!in_array($error->getCode(),[1054,1146],true)) throw $error;
            throw new NuFailure(503,'POP_PREPARATION_SETUP','POP preparation and grading storage need to be checked in Power Space → Study setup.');
        }
        if ($this->classify!==null) ($this->classify)(['CIT301']);
        return ['question_bank'=>true,'preparation_storage'=>true,'grading_storage'=>true];
    }

    private function format(string $code, array $components = []): string
    {
        $formats = array_column($components,'format','component_key');
        if (isset($formats['theory'])) return $formats['theory'];
        if ($components && !isset($formats['assessment'])) return 'other';
        // Use the website's POP eligibility rule when no published theory rule applies.
        if (in_array($code,['JIL100','JIL111','JIL112','JIL211','CLL203','CLL231','CLL232','CLL233','CLL234'],true)) return 'pop';
        if (in_array($code,['GST302','NOU707','NOU807'],true) || preg_match('/^[A-Z]{3}[1-2][0-9]{2}$/D',$code)) return 'e_exam';
        return preg_match('/^[A-Z]{2,5}[0-9]{3}$/D',$code) ? 'pop' : 'other';
    }

    private function rows(string $sql, string ...$params): array
    {
        $statement = $this->database->prepare($sql);
        if (!$statement || !$statement->execute($params)) {
            throw new RuntimeException('Website POP query failed.',(int)($statement?$statement->errno:$this->database->errno));
        }
        return $statement->get_result()->fetch_all(MYSQLI_ASSOC);
    }

    public function history(string $email): array
    {
        return $this->rows('SELECT id,course_code,score,total_marks,difficulty,exam_details,exam_date
            FROM user_exam_history WHERE LOWER(user_email)=LOWER(?) ORDER BY exam_date DESC,id DESC LIMIT 500',$email);
    }

    private static function selection(mixed $course, mixed $level): array
    {
        $code = nu_exact_course_code($course);
        if ($code === null || !in_array($level,self::DIFFICULTIES,true)) {
            throw new NuFailure(422,'INVALID_POP_REQUEST','Select a POP course and a difficulty.');
        }
        return [$code,$level];
    }

    private static function freshPaperId(int $accountId, string $code, string $level, mixed $requestKey): string
    {
        if (!is_string($requestKey) || !preg_match('/\A[a-f0-9]{32}\z/',$requestKey)) {
            throw new NuFailure(422,'INVALID_POP_REQUEST','Start a new paper from POP Exam Practice.');
        }
        $digest=substr(hash('sha256',"$accountId:$code:$level:$requestKey"),0,20);
        return 'fresh-'.strtolower($code).'-'.$level.'-'.$digest;
    }

    public function recoverFresh(int $accountId, mixed $course, mixed $level, mixed $requestKey): array
    {
        [$code,$level]=self::selection($course,$level);
        return $this->paper(self::freshPaperId($accountId,$code,$level,$requestKey));
    }

    private function paperToReuse(string $cacheId, ?string $freshId): ?array
    {
        if ($freshId!==null) {
            $paper=$this->recentGenerated('id=?',[$freshId],1)[0]??null;
            return $paper===null ? null : self::forStudent($paper,false);
        }
        try { return $this->paper($cacheId); }
        catch (NuFailure $error) {
            if ($error->reason!=='POP_CACHE_INCOMPLETE') throw $error;
            return null;
        }
    }

    public function prepare(int $accountId, mixed $course, mixed $level, ?Closure $generate = null, ?string $requestKey = null): array
    {
        [$code,$level]=self::selection($course,$level);
        $id = 'cache-'.strtolower($code).'-'.$level;
        $freshId=$requestKey===null ? null : self::freshPaperId($accountId,$code,$level,$requestKey);
        if ($freshId!==null) {
            $classifications=$this->classify ? ($this->classify)([$code]) : [];
            $this->requireWrittenCourse($code,$classifications[$code]??[]);
        }
        $saved=$this->paperToReuse($id,$freshId);
        if ($saved!==null) return $saved;
        $lock = 'nu-mobile-pop-'.sha1($id);
        if ((int)($this->rows('SELECT GET_LOCK(?,0) AS acquired',$lock)[0]['acquired']??0)!==1) {
            throw new NuFailure(409,'POP_PREPARING','This paper is already being prepared. Try opening it again shortly.');
        }
        try {
            $saved=$this->paperToReuse($id,$freshId);
            if ($saved!==null) return $saved;
            if ($freshId===null) {
                $saved=$this->recentGenerated('course_code=? AND difficulty=? AND created_at>=UTC_TIMESTAMP()-INTERVAL 14 DAY',
                    [$code,$level],1)[0]??null;
                if ($saved!==null) return self::forStudent($saved,false);
            }
            $hour = (string)intdiv(time(),3600);
            try {
                // A paid generation request is useful only if the site can store the exact paper.
                $this->rows('SELECT id,course_code,difficulty,paper_json,created_at FROM nu_mobile_pop_papers LIMIT 0');
                $limit = $this->database->prepare('INSERT INTO nu_mobile_pop_preparation_limits(account_id,window_hour,requests)
                    VALUES(?,?,1) ON DUPLICATE KEY UPDATE requests=IF(window_hour=VALUES(window_hour),requests+1,1),window_hour=VALUES(window_hour)');
                if (!$limit || !$limit->execute([(string)$accountId,$hour])) {
                    throw new RuntimeException('POP preparation storage unavailable.', (int)($limit?$limit->errno:$this->database->errno));
                }
                $limit->close();
            } catch (RuntimeException $error) {
                if (!in_array((int)$error->getCode(),[1054,1146],true)) throw $error;
                throw new NuFailure(503,'POP_PREPARATION_SETUP','New POP papers need the website’s exam tables. Check POP Exam Practice in Power Space → Study Setup.');
            }
            $requests = (int)($this->rows('SELECT requests FROM nu_mobile_pop_preparation_limits WHERE account_id=?',(string)$accountId)[0]['requests']??0);
            if ($requests>4) throw new NuFailure(429,'POP_PREPARATION_LIMIT','You can still open saved papers. Try preparing a new one later.');
            $earlierPrompts=[];
            if ($freshId!==null) {
                foreach ($this->recentGenerated('course_code=? AND difficulty=?',[$code,$level],10) as $paper) {
                    array_push($earlierPrompts,...array_column((array)($paper['questions']??[]),'prompt'));
                }
            }
            $generated=$generate ? $generate($code,$level) : NuWebsitePopEngine::prepare($this->database,$code,$level,$freshId!==null,$earlierPrompts);
            if ($freshId!==null && (!is_array($generated) || ($generated['source']??null)!=='openai')) {
                throw new NuFailure(502,'POP_GENERATOR_PAPER','The website did not generate a new paper. Please try again.');
            }
            if (is_array($generated)) return $this->rememberGenerated($code,$level,$generated,$freshId);
            return $this->paper($id);
        } finally {
            $this->rows('SELECT RELEASE_LOCK(?)',$lock);
        }
    }

    private function rememberGenerated(string $code,string $difficulty,array $generated,?string $freshId=null): array
    {
        if (nu_exact_course_code($generated['courseCode']??null)!==$code || ($generated['difficulty']??null)!==$difficulty
            || !is_array($generated['questions']??null) || count($generated['questions'])!==6) {
            throw new NuFailure(502,'POP_GENERATOR_PAPER','The website did not return a complete paper for this course and difficulty.');
        }
        $questions=[];
        foreach (array_values($generated['questions']) as $index=>$question) {
            if (!is_array($question)) throw new NuFailure(502,'POP_GENERATOR_PAPER','The website paper is incomplete.');
            $prompt=is_string($question['text']??null)?trim($question['text']):'';
            $answer=is_string($question['answer']??null)?trim($question['answer']):'';
            $scheme=$question['marking_scheme']??null;
            $marks=$index===0?25:15;
            if ($prompt==='' || strlen($prompt)>5000 || $answer==='' || strlen($answer)>10000
                || !is_array($scheme) || ($question['marks']??null)!==$marks
                || ($question['compulsory']??null)!==($index===0)) {
                throw new NuFailure(502,'POP_GENERATOR_PAPER','The website paper has an unsupported marking layout.');
            }
            $questions[]=['prompt'=>$prompt,'model_answer'=>$answer,'marking_scheme'=>$scheme,'marks'=>$marks];
        }
        $digest=substr(hash('sha256',json_encode($questions,JSON_THROW_ON_ERROR)),0,20);
        $id=$freshId??'site-'.strtolower($code).'-'.$difficulty.'-'.$digest;
        $duration=filter_var($generated['durationMinutes']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>30,'max_range'=>240]]);
        if (!$duration) throw new NuFailure(502,'POP_GENERATOR_PAPER','The website paper does not have a valid time limit.');
        $paper=array_replace($this->metadata($code,$difficulty,(string)($generated['courseTitle']??'')),[
            'id'=>$id,'revision'=>$digest,'duration_minutes'=>$duration,'questions'=>$questions,
            'instructions'=>'Answer Question 1 and any other three questions. Question 1 is worth 25 marks and each optional question is worth 15 marks.',
        ]);
        try {
            $statement=$this->database->prepare('INSERT INTO nu_mobile_pop_papers(id,course_code,difficulty,paper_json,created_at)
                VALUES(?,?,?,?,UTC_TIMESTAMP()) ON DUPLICATE KEY UPDATE id=id');
            $statement->execute([$id,$code,$difficulty,json_encode($paper,JSON_THROW_ON_ERROR|JSON_INVALID_UTF8_SUBSTITUTE)]);
        } catch (mysqli_sql_exception $error) {
            if ((int)$error->getCode()!==1146) throw $error;
            throw new NuFailure(503,'POP_PREPARATION_SETUP','Install the updated POP tables in Power Space → Study Setup to store generated papers.');
        }
        return self::forStudent($paper,false);
    }

    private static function forStudent(array $paper,bool $marking): array
    {
        if (!$marking) {
            foreach ($paper['questions'] as &$question) unset($question['marking_scheme']);
            unset($question);
        }
        return $paper;
    }

    private function recentGenerated(string $where,array $parameters,int $limit): array
    {
        try {
            $rows=$this->rows("SELECT paper_json FROM nu_mobile_pop_papers WHERE $where ORDER BY created_at DESC,id DESC LIMIT $limit",...$parameters);
        } catch (mysqli_sql_exception $error) {
            if ((int)$error->getCode()!==1146) throw $error;
            return [];
        }
        return array_values(array_filter(array_map(static fn(array $row)=>json_decode($row['paper_json'],true,24),$rows),'is_array'));
    }

    private function metadata(string $code, string $difficulty, string $title): array
    {
        return ['id'=>'cache-'.strtolower($code).'-'.$difficulty,'course_code'=>$code,
            'title'=>mb_substr(trim($title),0,180) ?: 'Written practice','difficulty'=>$difficulty,
            'level'=>preg_match('/^[A-Z]{2,8}([1-9])[0-9]{2}$/D',$code,$level)?100*(int)$level[1]:null,'question_count'=>6];
    }

    public function catalogue(string $code, string $difficulty): array
    {
        $code = trim($code)==='' ? '' : nu_exact_course_code($code);
        if ($code === null) {
            throw new NuFailure(422,'INVALID_COURSE','Enter a course code such as MTH301.');
        }
        if ($difficulty !== '' && !in_array($difficulty,self::DIFFICULTIES,true)) {
            throw new NuFailure(422,'INVALID_DIFFICULTY','Choose a valid difficulty.');
        }
        if ($code!=='') {
            $classified = $this->classify ? ($this->classify)([$code]) : [];
            if ($this->format($code,$classified[$code]??[])==='e_exam') {
                return ['items'=>[], 'exam_mode'=>'e_exam'];
            }
        }

        $scheme = self::SCHEME;
        $courseKey="CONVERT(UPPER(REPLACE(course_code,' ','')) USING utf8mb4) COLLATE utf8mb4_general_ci";
        $courseFilter=$code===''?'':"$courseKey=CONVERT(? USING utf8mb4)";
        $bankFilters=$courseFilter===''?'':' AND '.$courseFilter;
        $titleFilter=$courseFilter===''?'':'WHERE '.$courseFilter;
        $parameters=$code===''?[]:[$code];
        if ($difficulty!=='') {
            $bankFilters.=' AND CONVERT(difficulty USING utf8mb4) COLLATE utf8mb4_general_ci=CONVERT(? USING utf8mb4)';
            $parameters[]=$difficulty;
        }
        if ($code!=='') $parameters[]=$code;

        // Group the course text catalogue once, rather than querying it again
        // for each cache group. Both source tables may use legacy collations.
        $rows=$this->rows("SELECT saved.course_code,saved.difficulty,courses.title
            FROM (
                SELECT $courseKey AS course_code,difficulty
                FROM ai_question_cache
                WHERE difficulty IN ('easy','moderate','hard') $bankFilters
                    AND OCTET_LENGTH(TRIM(question_text)) BETWEEN 1 AND 5000
                    AND OCTET_LENGTH(TRIM(model_answer)) BETWEEN 1 AND 10000
                    AND JSON_UNQUOTE(JSON_EXTRACT($scheme, '$._format_version'))='noun_pop_v2'
                GROUP BY $courseKey,difficulty
                HAVING COUNT(DISTINCT CASE WHEN JSON_UNQUOTE(JSON_EXTRACT($scheme, '$._question_role'))='compulsory' THEN LOWER(TRIM(question_text)) END)>=1
                    AND COUNT(DISTINCT CASE WHEN JSON_UNQUOTE(JSON_EXTRACT($scheme, '$._question_role'))='optional' THEN LOWER(TRIM(question_text)) END)>=5
            ) saved
            JOIN (
                SELECT $courseKey AS course_code,MIN(title) AS title
                FROM extracted_texts $titleFilter
                GROUP BY $courseKey
            ) courses ON courses.course_code=saved.course_code
            WHERE courses.title IS NOT NULL
            ORDER BY saved.course_code,saved.difficulty LIMIT 180", ...$parameters);
        $filters=['1=1'];
        $snapshotArgs=[];
        if ($code!=='') {$filters[]='course_code=?';$snapshotArgs[]=$code;}
        if ($difficulty!=='') {$filters[]='difficulty=?';$snapshotArgs[]=$difficulty;}
        $snapshots=$this->recentGenerated(implode(' AND ',$filters),$snapshotArgs,120);
        $courses = array_values(array_unique(array_filter(array_map('nu_exact_course_code',
            array_column(array_merge($rows,$snapshots),'course_code')))));
        $classifications = $this->classify && $courses ? ($this->classify)($courses) : [];
        $items = [];
        foreach ($snapshots as $paper) {
            $key=nu_exact_course_code($paper['course_code']??null);
            if ($key===null || $this->format($key,$classifications[$key]??[])!=='pop') continue;
            $index=$key.'-'.$paper['difficulty'];
            $items[$index]??=array_intersect_key($paper,array_flip(['id','course_code','title','difficulty','level','question_count']));
        }
        foreach ($rows as $row) {
            $key = nu_exact_course_code($row['course_code']);
            if ($key!==null && $this->format($key,$classifications[$key]??[])==='pop') {
                $items[$key.'-'.$row['difficulty']] ??= $this->metadata($key,$row['difficulty'],$row['title']);
            }
        }
        return ['items'=>array_values($items)];
    }

    public function paper(string $id, bool $marking = false): array
    {
        if (preg_match('/\A(?:site|fresh)-[a-z0-9_-]{5,32}-(?:easy|moderate|hard)-[a-f0-9]{20}\z/',$id)) {
            $paper=$this->recentGenerated('id=?',[$id],1)[0]??null;
            if ($paper===null) throw new NuFailure(404,'POP_PAPER_NOT_FOUND','This POP paper is unavailable.');
            $code=$paper['course_code'];
            $classifications=!$marking && $this->classify ? ($this->classify)([$code]) : [];
            if (!$marking) $this->requireWrittenCourse($code,$classifications[$code]??[]);
            return self::forStudent($paper,$marking);
        }
        if (!preg_match('/^cache-([a-z0-9_-]{5,32})-(easy|moderate|hard)$/D',$id,$match)
            || ($code = nu_exact_course_code($match[1]))===null) {
            throw new NuFailure(404,'POP_PAPER_NOT_FOUND','This POP paper is unavailable.');
        }
        if (!$marking) {
            $classifications = $this->classify ? ($this->classify)([$code]) : [];
            $this->requireWrittenCourse($code,$classifications[$code]??[]);
        }
        $difficulty = $match[2];
        $course = $this->rows("SELECT title,units FROM extracted_texts
            WHERE CONVERT(UPPER(REPLACE(course_code,' ','')) USING utf8mb4) COLLATE utf8mb4_general_ci=CONVERT(? USING utf8mb4)
            ORDER BY title LIMIT 1", $code)[0] ?? null;
        if (!$course) throw new NuFailure(404,'POP_COURSE_NOT_FOUND','This course is not in the POP course material library.');
        $paper = $this->metadata($code,$difficulty,(string)$course['title']);
        $cached = $this->rows("SELECT question_text,model_answer,marking_scheme FROM ai_question_cache
            WHERE CONVERT(UPPER(REPLACE(course_code,' ','')) USING utf8mb4) COLLATE utf8mb4_general_ci=CONVERT(? USING utf8mb4)
                AND CONVERT(difficulty USING utf8mb4) COLLATE utf8mb4_general_ci=CONVERT(? USING utf8mb4)
            ORDER BY SHA2(question_text,256), SHA2(model_answer,256), SHA2(marking_scheme,256) LIMIT 300",$code,$difficulty);
        $draft = mobilePopExportPaper($paper,$difficulty,$cached,$marking);
        if ($draft === null) throw new NuFailure(404,'POP_CACHE_INCOMPLETE','This course and difficulty do not have a complete saved practice paper yet.');
        return $paper + ['questions'=>$draft['questions'],'instructions'=>$draft['instructions'],'revision'=>$draft['id'],
            'duration_minutes'=>max(30,min(240,(int)$course['units']*30))];
    }

    private function requireWrittenCourse(string $code, array $components): void
    {
        $format=$this->format($code,$components);
        if ($format==='e_exam') {
            throw new NuFailure(422,'POP_E_EXAM',"$code is an e-exam course. Open Mock E-Exam to practise.");
        }
        if ($format!=='pop') throw new NuFailure(404,'POP_PAPER_NOT_FOUND','Written POP practice is unavailable for this course.');
    }
}
