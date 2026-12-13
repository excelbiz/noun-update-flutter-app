<?php
declare(strict_types=1);

require_once __DIR__.'/companion/analytics.php';
require_once __DIR__.'/mock/service.php';
require_once __DIR__.'/pop-practice/cache.php';

/** Inspects and installs only the mobile exam tables on the API's existing connections. */
final class NuMobileStudySetup
{
    private const SCHEMAS = [
        'mock' => [
            'file' => 'mock-native.sql',
            'tables' => [
                'nu_mobile_mock_runs' => 'id,account_id,active_account_id,course_id,course_code,course_title,mode,questions_json,answers_json,visited_json,current_index,started_at,deadline,finished_at,score,question_count',
            ],
        ],
        'pop' => [
            'file' => 'pop-mobile-grading.sql',
            'tables' => [
                'nu_mobile_pop_submissions' => 'account_id,request_key,fingerprint,result_json,last_attempt_at',
                'nu_mobile_pop_preparation_limits' => 'account_id,window_hour,requests',
            ],
        ],
    ];

    public function __construct(private readonly string $root, private readonly PDO $accounts, private readonly array $config) {}

    private function connection(string $feature): PDO|mysqli
    {
        if ($feature==='mock') {
            $bank=NuMobileMock::questionBank($this->config);
            if (!$bank) throw new NuFailure(503,'MOCK_BANK_SETUP','Check the mobile Mock question-bank connection.');
            self::query($bank,'SELECT id,name,title,units FROM courses LIMIT 0');
            self::query($bank,'SELECT id,course_id,question_type,options,answer FROM questions LIMIT 0');
            return NuMobileMock::attemptDatabase($bank,$this->accounts,$this->config);
        }
        if ($feature==='pop') {
            $db=NuWebsitePopBank::connect($this->root)->connection();
            self::query($db,'SELECT course_code,title,units FROM extracted_texts LIMIT 0');
            self::query($db,'SELECT course_code,difficulty,question_text,model_answer,marking_scheme FROM ai_question_cache LIMIT 0');
            self::query($db,'SELECT user_email,course_code,score,total_marks,difficulty,exam_details,exam_date FROM user_exam_history LIMIT 0');
            return $db;
        }
        throw new NuFailure(422,'STUDY_SETUP_ACTION','Choose Mock e-Exam or POP Exam Practice.');
    }

    private static function query(PDO|mysqli $db, string $sql): PDOStatement|mysqli_result|bool
    {
        $result=$db->query($sql);
        if ($result===false) {
            $driverCode=$db instanceof PDO?(int)($db->errorInfo()[1]??0):$db->errno;
            throw new RuntimeException('Study database check failed.', $driverCode);
        }
        return $result;
    }

    private static function driverCode(Throwable $error): int
    {
        return (int)($error instanceof PDOException?($error->errorInfo[1]??$error->getCode()):$error->getCode());
    }

    public static function message(Throwable $error): string
    {
        if ($error instanceof NuFailure) return $error->getMessage();
        return match(self::driverCode($error)) {
            1044, 1045, 1142 => 'The configured database user needs access to the selected database. If CREATE is restricted, import the SQL in cPanel phpMyAdmin.',
            1146 => 'An existing website question or history table is missing from the configured database.',
            1054 => 'An existing database table has a different structure. Check the cPanel PHP error log before changing it.',
            default => 'The database check could not finish. Check the cPanel PHP error log for the failed step.',
        };
    }

    private function inspect(PDO|mysqli $db, string $feature): array
    {
        $current=self::query($db,'SELECT DATABASE()');
        $database=$current instanceof PDOStatement?$current->fetchColumn():$current->fetch_row()[0];
        if (!is_string($database)||$database==='') {
            throw new NuFailure(503,'STUDY_DB_REQUIRED','Set the existing website database before installing tables.');
        }
        $missing=[];
        foreach (self::SCHEMAS[$feature]['tables'] as $table=>$columns) {
            try {
                self::query($db,"SELECT $columns FROM $table LIMIT 0");
            } catch (RuntimeException $error) {
                if (self::driverCode($error)!==1146) throw $error;
                $missing[]=$table;
            }
        }
        return ['database'=>$database,'missing'=>$missing];
    }

    public function check(string $feature): array
    {
        return $this->inspect($this->connection($feature),$feature);
    }

    private function migration(string $feature): array
    {
        $expected=self::SCHEMAS[$feature];
        $path=__DIR__.'/migrations/'.$expected['file'];
        $sql=is_readable($path)?file_get_contents($path):false;
        if (!is_string($sql)) {
            throw new NuFailure(503,'STUDY_MIGRATION_FILE','Upload the complete Study setup package or import '.$expected['file'].' in phpMyAdmin.');
        }
        $statements=[];
        foreach (explode(';',preg_replace('/^\s*--[^\r\n]*/m','',$sql)??'') as $part) {
            $statement=trim($part);
            if ($statement==='') continue;
            if (!preg_match('/\ACREATE TABLE IF NOT EXISTS ([a-z0-9_]+)\s*\(/D',$statement,$match)
                || !isset($expected['tables'][$match[1]]) || isset($statements[$match[1]])) {
                throw new RuntimeException('Unexpected Study setup migration statement.');
            }
            $statements[$match[1]]=$statement;
        }
        if (array_diff_key($expected['tables'],$statements)) throw new RuntimeException('Study setup migration is incomplete.');
        return $statements;
    }

    public function install(string $feature): array
    {
        $db=$this->connection($feature);
        $state=$this->inspect($db,$feature);
        if (!$state['missing']) return $state;
        $statements=$this->migration($feature);
        foreach ($state['missing'] as $table) self::query($db,$statements[$table]);
        return $this->inspect($db,$feature);
    }
}
