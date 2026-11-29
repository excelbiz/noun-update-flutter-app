<?php
declare(strict_types=1);

require_once __DIR__.'/cache.php';

/** Use the existing website grader, with the original cached marking scheme. */
final class NuPopGrading
{
    public function __construct(private readonly NuWebsitePopBank $bank, private readonly ?Closure $send = null) {}

    private function query(string $sql, array $args): mysqli_stmt
    {
        $statement = $this->bank->connection()->prepare($sql);
        if (!$statement || !$statement->execute($args)) throw new RuntimeException('POP submission storage is unavailable.');
        return $statement;
    }

    private function row(string $sql, array $args): ?array
    {
        $statement = $this->query($sql,$args);
        return $statement->get_result()->fetch_assoc();
    }

    public function submit(int $account, ?string $email, string $id, array $body): array
    {
        $key = $body['request_key'] ?? null;
        $revision = $body['revision'] ?? null;
        $answers = $body['answers'] ?? null;
        if (!is_string($key) || !preg_match('/^[a-f0-9]{32}$/D',$key)
            || !is_string($revision) || !preg_match('/^[a-z0-9-]{2,80}$/D',$revision)
            || !is_array($answers) || !array_is_list($answers) || count($answers) !== 6) {
            throw new NuFailure(422,'POP_SUBMISSION','Send the six answer slots for this paper.');
        }
        foreach ($answers as &$answer) {
            if (!is_string($answer) || strlen($answer)>16000 || !mb_check_encoding($answer,'UTF-8')
                || mb_strlen($answer,'UTF-8')>4000) {
                throw new NuFailure(422,'POP_ANSWER_LENGTH','Each answer can contain up to 4,000 characters.');
            }
            $answer = trim($answer);
        }
        unset($answer);
        if (!array_filter($answers,static fn(string $answer):bool=>$answer!=='')) {
            throw new NuFailure(422,'POP_NO_ANSWERS','Enter an answer before submitting your paper.');
        }
        $fingerprint = hash('sha256',json_encode([$id,$revision,$answers],JSON_THROW_ON_ERROR));
        $lock = 'nu_mobile_pop_'.hash('sha1',(string)$account);
        if ((int)($this->row('SELECT GET_LOCK(?,0) AS acquired',[$lock])['acquired'] ?? 0) !== 1) {
            throw new NuFailure(409,'POP_GRADING_PENDING','Your paper is already being graded. Try again in a moment.');
        }
        try {
            $prior = $this->row('SELECT fingerprint,result_json,
                last_attempt_at > UTC_TIMESTAMP()-INTERVAL 45 SECOND AS recent
                FROM nu_mobile_pop_submissions WHERE account_id=? AND request_key=?',[$account,$key]);
            if ($prior) {
                if (!hash_equals($prior['fingerprint'],$fingerprint)) {
                    throw new NuFailure(409,'POP_REQUEST_CHANGED','Submit the edited answers as a new attempt.');
                }
                if ($prior['result_json'] !== null) return json_decode($prior['result_json'],true,32,JSON_THROW_ON_ERROR);
                if ((int)$prior['recent'] === 1) throw new NuFailure(429,'POP_GRADING_PENDING','Wait a moment before retrying this submission.');
            }
            $used = $this->row('SELECT COUNT(*) AS total FROM nu_mobile_pop_submissions
                WHERE account_id=? AND last_attempt_at>=UTC_TIMESTAMP()-INTERVAL 10 MINUTE',[$account]);
            if (!$prior && (int)$used['total']>=4) {
                throw new NuFailure(429,'POP_GRADING_LIMIT','Please wait a few minutes before submitting another paper.');
            }

            $paper = $this->bank->paper($id,true);
            if (!hash_equals($paper['revision'],$revision)) {
                throw new NuFailure(409,'POP_PAPER_UPDATED','The website revised this paper. Open it again to practise with the current questions.');
            }
            $this->query('INSERT INTO nu_mobile_pop_submissions (account_id,request_key,fingerprint,last_attempt_at)
                VALUES (?,?,?,UTC_TIMESTAMP()) ON DUPLICATE KEY UPDATE last_attempt_at=UTC_TIMESTAMP()',[$account,$key,$fingerprint]);
            $questions = [];
            foreach ($paper['questions'] as $i=>$question) {
                $questions[] = ['user_answer'=>$answers[$i], 'ideal_answer'=>$question['model_answer'],
                    'marking_scheme'=>$question['marking_scheme'], 'marks'=>$question['marks']];
            }
            $grade = $this->send ? ($this->send)($questions) : self::website($questions);
            $result = self::result($grade,$questions);
            $history = $email === null ? null : $this->historyPayload($paper,$answers,$result);
            $db = $this->bank->connection();
            $db->begin_transaction();
            try {
                $result['history_saved'] = false;
                if ($history !== null) {
                    try {
                        $this->query('INSERT INTO user_exam_history
                            (user_email,course_code,score,total_marks,difficulty,exam_details) VALUES (?,?,?,?,?,?)',
                            [$email,$paper['course_code'],$result['score'],$result['total_marks'],$paper['difficulty'],$history]);
                        $result['history_saved'] = true;
                    } catch (mysqli_sql_exception $error) {
                        error_log('[POP MOBILE] Website history SQL failure '.(int)$error->getCode());
                    }
                }
                $this->query('UPDATE nu_mobile_pop_submissions SET result_json=? WHERE account_id=? AND request_key=?',
                    [json_encode($result,JSON_THROW_ON_ERROR|JSON_INVALID_UTF8_SUBSTITUTE),$account,$key]);
                $db->commit();
            } catch (Throwable $error) {
                $db->rollback();
                throw $error;
            }
            return $result;
        } finally {
            $this->query('SELECT RELEASE_LOCK(?)',[$lock]);
        }
    }

    private function historyPayload(array $paper, array $answers, array $result): string
    {
        $details = ['questions'=>[],'userAnswers'=>[]];
        foreach ($paper['questions'] as $index=>$question) {
            $details['questions'][] = ['text'=>$question['prompt'],'answer'=>$question['model_answer'],
                'marks'=>$question['marks'],'marking_scheme'=>$question['marking_scheme'],'compulsory'=>$index===0];
            $grade = $result['questions'][$index];
            $details['userAnswers'][] = ['id'=>'q-'.$index,'answer'=>$answers[$index],
                'score'=>$grade['score'],'feedback'=>$grade['feedback'],'counted'=>$grade['counted']];
        }
        return json_encode($details,JSON_THROW_ON_ERROR|JSON_UNESCAPED_UNICODE|JSON_INVALID_UTF8_SUBSTITUTE);
    }

    public static function result(array $grade, array $questions): array
    {
        $rows = $grade['gradedAnswers'] ?? null;
        $out = [];
        $sum = 0;
        $total = 0;
        if (!is_array($rows) || !array_is_list($rows) || count($rows)!==6) self::badResult();
        foreach ($questions as $i=>$question) {
            $row = $rows[$i];
            $score = $row['score'] ?? null;
            $counted = $row['counted'] ?? null;
            $feedback = $row['feedback'] ?? null;
            if (!is_int($score) || $score<0 || $score>$question['marks'] || !is_bool($counted)
                || !is_string($feedback) || (!$counted && $score!==0) || ($i===0 && !$counted)) self::badResult();
            $sum += $score;
            if ($counted) $total += $question['marks'];
            $out[] = ['score'=>$score,'marks'=>$question['marks'],'counted'=>$counted,'feedback'=>mb_substr($feedback,0,1600)];
        }
        if ($total!==70 || $sum!==($grade['totalScore']??null) || $total!==($grade['totalMarksPossible']??null)) self::badResult();
        return ['score'=>$sum,'total_marks'=>$total,'percentage'=>(int)round(100*$sum/$total),'questions'=>$out];
    }

    private static function badResult(): never
    {
        throw new NuFailure(502,'POP_GRADER_RESPONSE','The website grader returned an incomplete result. Your answers are still in the app.');
    }

    private static function website(array $questions): array
    {
        if (!function_exists('curl_init')) self::badResult();
        if (session_status()===PHP_SESSION_ACTIVE) session_write_close();
        $curl = curl_init('https://nounupdate.com/api/generate-exam.php');
        $response = '';
        curl_setopt_array($curl,[
            CURLOPT_POST=>true, CURLOPT_POSTFIELDS=>json_encode(['questions'=>$questions],JSON_THROW_ON_ERROR),
            CURLOPT_HTTPHEADER=>['Accept: application/json','Content-Type: application/json','Origin: https://nounupdate.com'],
            CURLOPT_FOLLOWLOCATION=>false, CURLOPT_PROTOCOLS=>CURLPROTO_HTTPS,
            CURLOPT_CONNECTTIMEOUT=>4, CURLOPT_TIMEOUT=>85,
            CURLOPT_WRITEFUNCTION=>static function ($handle, string $chunk) use (&$response): int {
                if (strlen($response)+strlen($chunk)>64000) return 0;
                $response .= $chunk;
                return strlen($chunk);
            },
        ]);
        $ok = curl_exec($curl);
        $status = (int)curl_getinfo($curl,CURLINFO_RESPONSE_CODE);
        curl_close($curl);
        $data = $ok === true && $status === 200 ? json_decode($response,true,24) : null;
        if (!is_array($data)) {
            error_log('[POP MOBILE] Website grader HTTP '.$status);
            throw new NuFailure(502,'POP_GRADER_UNAVAILABLE','The website grader could not finish. Your answers are still in the app.');
        }
        return $data;
    }
}
