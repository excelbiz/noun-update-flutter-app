<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/academic/course-code.php';

final class NuStudentWorkspace {
    private const DETAIL_KEYS = ['Name','Programme','Faculty','Level','Study centre','Session','Semester'];

    public function __construct(private PDO $pdo, private ?string $semester=null) {}

    private function normaliseDetails(mixed $value): array {
        if (!is_array($value)) return [];
        $out=[];
        foreach (self::DETAIL_KEYS as $key) {
            if (!array_key_exists($key,$value)) continue;
            $text=trim((string)$value[$key]);
            if (mb_strlen($text)>120) throw new InvalidArgumentException('Student detail values must be 120 characters or fewer.');
            $out[$key]=$text;
        }
        return $out;
    }

    private function normaliseCourses(mixed $value): array {
        if (!is_array($value)) return [];
        $out=[];
        foreach ($value as $raw) {
            $course=nu_exact_course_code($raw);
            if ($course===null) throw new InvalidArgumentException('One of the course codes is invalid.');
            $out[$course]=true;
            if (count($out)>60) throw new InvalidArgumentException('A maximum of 60 courses can be saved.');
        }
        return array_keys($out);
    }

    private function normalisePins(mixed $value): array {
        if (!is_array($value)) return [];
        $out=[];
        foreach ($value as $raw) {
            if (!is_string($raw)) throw new InvalidArgumentException('Send a valid pinned-tool list.');
            $id=trim($raw);
            if (!preg_match('/^[a-z0-9][a-z0-9_-]{0,79}$/D',$id)) throw new InvalidArgumentException('One of the pinned tools is invalid.');
            if (self::isPasPin($id)) continue;
            $out[$id]=true;
            if (count($out)>50) throw new InvalidArgumentException('Too many pinned tools were supplied.');
        }
        return array_keys($out);
    }

    private static function isPasPin(mixed $value): bool {
        return is_string($value) && (bool)preg_match('/^pas(?:$|[-_])/iD',$value);
    }

    private function decoded(?string $json): array {
        if ($json===null || $json==='') return [];
        $value=json_decode($json,true);
        return is_array($value)?$value:[];
    }

    private function raw(int $accountId): array {
        $stmt=$this->pdo->prepare('SELECT details_json,courses_json,pins_json,revision,updated_at FROM nu_mobile_student_workspaces WHERE account_id=? LIMIT 1');
        $stmt->execute([$accountId]);
        $row=$stmt->fetch(PDO::FETCH_ASSOC);
        if (!$row) return ['account_id'=>(string)$accountId,'exists'=>false,'details'=>(object)[],'courses'=>[],'pins'=>[],'revision'=>0,'updated_at'=>null];
        return [
            'account_id'=>(string)$accountId,'exists'=>true,
            'details'=>(object)$this->decoded($row['details_json']??null),
            'courses'=>$this->decoded($row['courses_json']??null),
            'pins'=>array_values(array_filter($this->decoded($row['pins_json']??null),
                static fn($id)=>!self::isPasPin($id))),
            'revision'=>(int)$row['revision'],
            'updated_at'=>isset($row['updated_at'])?str_replace(' ','T',$row['updated_at']).'Z':null,
        ];
    }

    public static function periodEnabled(PDO $pdo): bool {
        return (int)$pdo->query("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() AND table_name IN ('nu_mobile_workspace_periods','nu_learning_enrolments')")->fetchColumn()===2;
    }
    private function run(string $sql,array $args=[]): PDOStatement {
        $s=$this->pdo->prepare($sql);$s->execute($args);return $s;
    }
    private function snapshot(int $id,string $term,array $codes): void {
        $this->run("INSERT INTO nu_mobile_workspace_periods(account_id,semester_key,courses_json,outcomes_json) VALUES(?,?,?,'{}') ON DUPLICATE KEY UPDATE courses_json=VALUES(courses_json),updated_at=UTC_TIMESTAMP()",[$id,$term,json_encode(array_values($codes),JSON_THROW_ON_ERROR)]);
    }
    private function syncEnrolments(int $id,string $term,array $codes): void {
        $this->run('DELETE FROM nu_learning_enrolments WHERE account_id=? AND semester_key=?',[$id,$term]);
        foreach($codes as $code) if(strlen($code)<=16)
            $this->run('INSERT INTO nu_learning_enrolments(account_id,semester_key,course_code) VALUES(?,?,?)',[$id,$term,$code]);
    }
    private function lock(int $id): void {
        $this->run("INSERT IGNORE INTO nu_mobile_student_workspaces(account_id,details_json,courses_json,pins_json,revision,updated_at) VALUES(?,'{}','[]','[]',0,UTC_TIMESTAMP())",[$id]);
        $this->run('SELECT revision FROM nu_mobile_student_workspaces WHERE account_id=? FOR UPDATE',[$id])->fetchColumn();
    }
    public function get(int $accountId): array {
        if($this->semester===null)return $this->raw($accountId);
        $term=$this->semester;
        $this->pdo->beginTransaction();
        try {
            $this->lock($accountId);
            $row=$this->raw($accountId);
            $details=(array)$row['details'];
            $old=$details['Session']??'';
            $enrolled=$this->run('SELECT semester_key,course_code FROM nu_learning_enrolments WHERE account_id=? ORDER BY course_code',[$accountId])->fetchAll(PDO::FETCH_ASSOC);
            $byTerm=[];foreach($enrolled as $e)$byTerm[$e['semester_key']][]=$e['course_code'];
            $known=$this->run('SELECT semester_key,courses_json,outcomes_json FROM nu_mobile_workspace_periods WHERE account_id=? ORDER BY semester_key DESC',[$accountId])->fetchAll(PDO::FETCH_ASSOC);
            $snapshots=array_column($known,null,'semester_key');
            foreach($byTerm as $key=>$codes)if(!isset($snapshots[$key])&&$key!==$term)$this->snapshot($accountId,$key,$codes);
            $hasOld=is_string($old)&&preg_match('/^20[0-9]{2}_[12]$/D',$old);
            // A committed workspace is authoritative, including an intentionally empty list.
            // Never union legacy enrolments into a saved selection.
            if($hasOld&&$old!==$term)$this->snapshot($accountId,$old,$row['courses']);
            if($old===$term){
                $codes=$row['courses'];
            }elseif(isset($snapshots[$term])){
                $codes=$this->decoded($snapshots[$term]['courses_json']);
            }else{
                // Only explicitly assigned enrolments for the target term may be restored.
                $codes=$byTerm[$term]??[];
            }
            $codes=$this->normaliseCourses($codes);
            if($old!==$term||!isset($snapshots[$term])||$codes!==$row['courses']){
                $details['Session']=$term;$details['Semester']=str_ends_with($term,'_1')?'First Semester':'Second Semester';
                $this->run('UPDATE nu_mobile_student_workspaces SET details_json=?,courses_json=?,revision=revision+1,updated_at=UTC_TIMESTAMP() WHERE account_id=?',[json_encode($details,JSON_THROW_ON_ERROR),json_encode($codes,JSON_THROW_ON_ERROR),$accountId]);
                $this->snapshot($accountId,$term,$codes);
            }elseif($codes!==$this->decoded($snapshots[$term]['courses_json'])){
                $this->snapshot($accountId,$term,$codes);
            }
            $synced=array_values(array_filter($codes,static fn($code)=>strlen($code)<=16));
            $existing=$byTerm[$term]??[];
            sort($synced);sort($existing);
            if($synced!==$existing)$this->syncEnrolments($accountId,$term,$codes);
            $row=$this->raw($accountId);
            $history=$this->run('SELECT semester_key,courses_json,outcomes_json FROM nu_mobile_workspace_periods WHERE account_id=? AND semester_key<>? ORDER BY semester_key DESC',[$accountId,$term])->fetchAll(PDO::FETCH_ASSOC);
            $row['semester']=$term;
            $row['history']=array_map(fn($r)=>['semester'=>$r['semester_key'],'courses'=>$this->decoded($r['courses_json']),'outcomes'=>(object)$this->decoded($r['outcomes_json'])],$history);
            $this->pdo->commit();return $row;
        }catch(Throwable $e){if($this->pdo->inTransaction())$this->pdo->rollBack();throw $e;}
    }
    public function outcome(int $accountId,array $body): array {
        $term=$body['semester']??null;$code=nu_exact_course_code($body['course']??null);$outcome=$body['outcome']??null;
        if($this->semester===null||!is_string($term)||!preg_match('/^20[0-9]{2}_[12]$/D',$term)||$term===$this->semester||$code===null||!in_array($outcome,['pending','passed','failed','withdrawn'],true))
            throw new InvalidArgumentException('Choose an archived course and a valid result.');
        $this->pdo->beginTransaction();
        try{
            $this->lock($accountId);
            $row=$this->run('SELECT courses_json,outcomes_json FROM nu_mobile_workspace_periods WHERE account_id=? AND semester_key=? FOR UPDATE',[$accountId,$term])->fetch(PDO::FETCH_ASSOC);
            if(!$row||!in_array($code,$this->decoded($row['courses_json']),true))throw new InvalidArgumentException('Course is not in your archived semester.');
            $outcomes=$this->decoded($row['outcomes_json']);$outcomes[$code]=$outcome;
            $this->run('UPDATE nu_mobile_workspace_periods SET outcomes_json=? WHERE account_id=? AND semester_key=?',[json_encode($outcomes,JSON_THROW_ON_ERROR),$accountId,$term]);
            $this->pdo->commit();
        }catch(Throwable $e){if($this->pdo->inTransaction())$this->pdo->rollBack();throw $e;}
        return $this->get($accountId);
    }

    /** Read only the fields that determine group eligibility for status authors. */
    public function communityScopes(array $accountIds): array {
        $ids=array_values(array_unique(array_filter(array_map('intval',$accountIds))));
        if (!$ids) return [];
        $marks=implode(',',array_fill(0,count($ids),'?'));
        $stmt=$this->pdo->prepare("SELECT account_id,details_json,courses_json FROM nu_mobile_student_workspaces WHERE account_id IN ($marks)");
        $stmt->execute($ids);
        $scopes=[];
        $snapshots=[];
        if($this->semester!==null){
            $q=$this->run("SELECT account_id,courses_json FROM nu_mobile_workspace_periods WHERE semester_key=? AND account_id IN ($marks)",[$this->semester,...$ids]);
            $snapshots=$q->fetchAll(PDO::FETCH_KEY_PAIR);
        }
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $row) {
            $details=$this->decoded($row['details_json']);
            $courses=$this->decoded($row['courses_json']);
            if($this->semester!==null&&($details['Session']??null)!==$this->semester)
                $courses=$this->decoded($snapshots[$row['account_id']]??null);
            $scopes[(int)$row['account_id']]=['details'=>$details,'courses'=>$courses];
        }
        return $scopes;
    }

    public function save(int $accountId,array $body): array {
        if(isset($body['account_id']) && $body['account_id']!==(string)$accountId)throw new InvalidArgumentException('The signed-in account changed. Reopen your workspace.');
        $details=$this->normaliseDetails($body['details']??[]);
        $courses=$this->normaliseCourses($body['courses']??[]);
        $pins=$this->normalisePins($body['pins']??[]);
        $base=$body['base_revision']??null;
        if (!is_int($base) || $base<0) throw new InvalidArgumentException('Send a valid workspace revision.');
        if($this->semester!==null){
            $current=$this->get($accountId);
            if(($body['semester']??$details['Session']??null)!==$this->semester||$base!==$current['revision'])throw new RuntimeException('WORKSPACE_CONFLICT');
            $details['Session']=$this->semester;
            $details['Semester']=str_ends_with($this->semester,'_1')?'First Semester':'Second Semester';
        }
        $detailsJson=json_encode($details,JSON_UNESCAPED_SLASHES|JSON_UNESCAPED_UNICODE|JSON_THROW_ON_ERROR);
        $coursesJson=json_encode($courses,JSON_UNESCAPED_SLASHES|JSON_UNESCAPED_UNICODE|JSON_THROW_ON_ERROR);
        $pinsJson=json_encode($pins,JSON_UNESCAPED_SLASHES|JSON_UNESCAPED_UNICODE|JSON_THROW_ON_ERROR);
        try {
            $this->pdo->beginTransaction();
            $stmt=$this->pdo->prepare('SELECT revision FROM nu_mobile_student_workspaces WHERE account_id=? LIMIT 1 FOR UPDATE');
            $stmt->execute([$accountId]);
            $current=$stmt->fetchColumn();
            if ($current===false) {
                if ($base!==0) throw new RuntimeException('WORKSPACE_CONFLICT');
                $insert=$this->pdo->prepare('INSERT INTO nu_mobile_student_workspaces(account_id,details_json,courses_json,pins_json,revision,updated_at) VALUES(?,?,?,?,1,UTC_TIMESTAMP())');
                $insert->execute([$accountId,$detailsJson,$coursesJson,$pinsJson]);
            } else {
                if ((int)$current!==$base) throw new RuntimeException('WORKSPACE_CONFLICT');
                $update=$this->pdo->prepare('UPDATE nu_mobile_student_workspaces SET details_json=?,courses_json=?,pins_json=?,revision=revision+1,updated_at=UTC_TIMESTAMP() WHERE account_id=? AND revision=?');
                $update->execute([$detailsJson,$coursesJson,$pinsJson,$accountId,$base]);
                if ($update->rowCount()!==1) throw new RuntimeException('WORKSPACE_CONFLICT');
            }
            if($this->semester!==null){$this->snapshot($accountId,$this->semester,$courses);$this->syncEnrolments($accountId,$this->semester,$courses);}
            $this->pdo->commit();
            return $this->get($accountId);
        } catch (Throwable $e) {
            if ($this->pdo->inTransaction()) $this->pdo->rollBack();
            throw $e;
        }
    }
}
