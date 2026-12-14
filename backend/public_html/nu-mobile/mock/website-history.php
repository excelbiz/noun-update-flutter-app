<?php
declare(strict_types=1);

require_once __DIR__.'/grade.php';
require_once __DIR__.'/course-registration.php';

final class NuMockWebsiteHistory
{
    private ?bool $syncReady=null;

    public function __construct(private readonly PDO $bank) {}

    private static function plain(mixed $value): string
    {
        return trim(html_entity_decode(strip_tags((string)$value),ENT_QUOTES|ENT_HTML5,'UTF-8'));
    }

    public function syncReady(): bool
    {
        if ($this->syncReady===null) {
            $probe=$this->bank->query("SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA=DATABASE()
                AND TABLE_NAME IN ('attempts','nu_mobile_mock_site_attempts') AND ENGINE='InnoDB'");
            $this->syncReady=(int)$probe->fetchColumn()===2;
        }
        return $this->syncReady;
    }

    private function publishedRows(int $userId, ?int $attempt=null, int $limit=100): array
    {
        $sync=$this->syncReady();
        $query='SELECT a.id,a.score,a.time_taken,UNIX_TIMESTAMP(a.attempt_date) AS completed,
            c.name AS code,c.title,'.($sync?'COALESCE(m.question_count,c.question_count)':'c.question_count').' AS total'
            .($sync?',m.run_id':',NULL AS run_id')
            .($attempt!==null?',a.attempted_questions':'')
            .' FROM attempts a JOIN courses c ON c.id=a.course_id'
            .($sync?' LEFT JOIN nu_mobile_mock_site_attempts m ON m.website_attempt_id=a.id AND m.mock_user_id=a.user_id':'')
            .' WHERE a.user_id=? AND a.score IS NOT NULL';
        if ($attempt!==null) $query.=' AND a.id=? LIMIT 1';
        else $query.=' ORDER BY a.attempt_date DESC,a.id DESC LIMIT '.max(1,min(100,$limit));
        $statement=$this->bank->prepare($query);
        $statement->execute($attempt!==null?[$userId,$attempt]:[$userId]);
        return $statement->fetchAll(PDO::FETCH_ASSOC);
    }

    public function recent(int $userId,int $limit=100): array
    {
        return array_map(static fn(array $row):array=>[
            'id'=>'site-'.(int)$row['id'],'native_id'=>$row['run_id'],
            'course_code'=>self::plain($row['code']),'course_title'=>self::plain($row['title']),
            'mode'=>'timed','source'=>'website','finished_at'=>gmdate('c',(int)$row['completed']),
            'score'=>(int)$row['score'],'total'=>(int)$row['total'],'time_seconds'=>max(0,(int)$row['time_taken']),
        ],$this->publishedRows($userId,null,$limit));
    }

    public function result(int $userId,int $attempt): array
    {
        $row=$this->publishedRows($userId,$attempt)[0]??null;
        if ($row===null) throw new NuMockFailure(404,'MOCK_ATTEMPT','Attempt not found.');
        $analysis=json_decode((string)$row['attempted_questions'],true);
        $review=[];
        $total=0;
        $skipped=0;
        foreach (is_array($analysis)?array_values($analysis):[] as $index=>$item) {
            if (!is_array($item)) continue;
            $answer=(string)($item['user_text']??$item['user_answer']??'');
            $counted=($item['counted']??true)!==false;
            $status=match($item['status']??null) {
                'correct','incorrect','unanswered','needs_review' => $item['status'],
                default => trim($answer)===''?'unanswered':(!empty($item['is_correct'])?'correct':'incorrect'),
            };
            if ($counted) {
                $total++;
                if ($status==='unanswered') $skipped++;
            }
            $review[]=['number'=>$index+1,'text'=>self::plain($item['question']??$item['question_text']??''),
                'status'=>$status,'answer'=>self::plain($answer),
                'correct_answer'=>self::plain($item['correct_text']??$item['correct_answer']??''),
                'explanation'=>self::plain($item['explanation']??'')];
        }
        return ['id'=>'site-'.$attempt,'mode'=>'timed','status'=>'finished','course_code'=>self::plain($row['code']),
            'course_title'=>self::plain($row['title']),'score'=>(int)$row['score'],'total'=>$total?:((int)$row['total']),
            'skipped'=>$skipped,'review'=>$review,'finished_at'=>gmdate('c',(int)$row['completed'])];
    }

    public function publish(int $userId,array $run): bool
    {
        if ($run['mode']!=='timed' || $run['finished_at']===null || !$this->syncReady()) return false;
        $questions=json_decode((string)$run['questions_json'],true,32,JSON_THROW_ON_ERROR);
        $answers=json_decode((string)$run['answers_json'],true,32,JSON_THROW_ON_ERROR);
        $analysis=[];
        foreach ($questions as $index=>$question) {
            $id=(int)($question['id']??0);
            if ($id<1) return false;
            $answer=$answers[$index]??null;
            $marked=nuQuizGradeQuestion($question,$answer);
            $options=[];
            foreach (nuQuizOptions($question)??[] as $n=>$option) $options[chr(97+$n)]=$option;
            $analysis[]=['id'=>$id,'question_id'=>$id,'question'=>(string)$question['question_text'],
                'question_type'=>nuQuizQuestionType($question),'options'=>$options,'correct_answer'=>(string)$question['answer'],
                'user_answer'=>$answer,'is_correct'=>$marked['is_correct'],'status'=>$marked['status'],'counted'=>$marked['counted'],
                'correct_letter'=>$marked['correct_letter'],'correct_text'=>$marked['correct_text'],
                'user_letter'=>$marked['user_letter'],'user_text'=>$marked['user_text'],'review_issue'=>$marked['issue'],
                'explanation'=>(string)($question['explanation']??'')];
        }
        if (!$analysis) return false;
        $this->bank->beginTransaction();
        try {
            $claim=$this->bank->prepare('INSERT INTO nu_mobile_mock_site_attempts(run_id,mock_user_id,question_count)
                VALUES (?,?,?) ON DUPLICATE KEY UPDATE run_id=run_id');
            $claim->execute([$run['id'],$userId,count($analysis)]);
            $find=$this->bank->prepare('SELECT mock_user_id,website_attempt_id FROM nu_mobile_mock_site_attempts WHERE run_id=? FOR UPDATE');
            $find->execute([$run['id']]);
            $mapping=$find->fetch(PDO::FETCH_ASSOC);
            if (!$mapping || (int)$mapping['mock_user_id']!==$userId) {
                throw new RuntimeException('Mock attempt owner changed.');
            }
            if ($mapping['website_attempt_id']===null) {
                $this->bank->prepare('INSERT INTO attempts(user_id,course_id,attempted_questions,score,time_taken,attempt_date)
                    VALUES (?,?,?,?,?,FROM_UNIXTIME(?))')->execute([$userId,(int)$run['course_id'],
                        json_encode($analysis,JSON_THROW_ON_ERROR|JSON_INVALID_UTF8_SUBSTITUTE),(int)$run['score'],
                        max(0,(int)$run['finished_at']-(int)$run['started_at']),(int)$run['finished_at']]);
                $id=(int)$this->bank->lastInsertId();
                if ($id<1) throw new RuntimeException('Mock website did not return an attempt ID.');
                $this->bank->prepare('UPDATE nu_mobile_mock_site_attempts SET website_attempt_id=? WHERE run_id=?')->execute([$id,$run['id']]);
            }
            $this->bank->commit();
            return true;
        } catch (Throwable $error) {
            if ($this->bank->inTransaction()) $this->bank->rollBack();
            throw $error;
        }
    }

    public function leaderboard(string $root, ?int $courseId): array
    {
        $helper=$root.'/functions.php';
        if (!is_readable($helper)) throw new NuMockFailure(503,'MOCK_LEADERBOARD_SETUP','The website leaderboard is temporarily unavailable.');
        require_once $helper;
        if ($courseId!==null && function_exists('getCourseLeaderboardData')) {
            return array_map(static fn(array $row):array=>['name'=>self::plain($row['user_name']??''),
                'program'=>self::plain($row['user_program']??''),'score'=>(int)($row['best_score']??0),
                'total'=>(int)($row['question_count']??0)],getCourseLeaderboardData($this->bank,$courseId));
        }
        if ($courseId===null && function_exists('getOverallTopStudentsDynamic')) {
            return array_map(static fn(array $row):array=>['name'=>self::plain($row['user_name']??''),
                'program'=>self::plain($row['user_program']??''),'score'=>(int)($row['total_score']??0),'total'=>null],
                getOverallTopStudentsDynamic($this->bank,10));
        }
        throw new NuMockFailure(503,'MOCK_LEADERBOARD_SETUP','The website leaderboard is temporarily unavailable.');
    }
}
