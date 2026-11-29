<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/academic/course-code.php';

/**
 * Read-only published POP papers. Configure the private export made from
 * approved website content. This endpoint does not write to the website's
 * POP accounts, question generator, attempt history or central wallet.
 */
final class NuPublishedPopPapers
{
    private ?array $papers = null;

    public function __construct(private string $documentRoot, private ?string $configuredFile) {}

    private function load(): array
    {
        if ($this->papers !== null) return $this->papers;
        $root = realpath($this->documentRoot);
        $file = $this->configuredFile ? realpath($this->configuredFile) : false;
        if (!$file || !$root || $file === $root || str_starts_with($file, $root.DIRECTORY_SEPARATOR)
            || !is_file($file) || !is_readable($file) || filesize($file) > 4_000_000) {
            throw new NuFailure(503, 'POP_NOT_PUBLISHED', 'POP papers have not been published to the app yet.');
        }
        $raw = file_get_contents($file, false, null, 0, 4_000_001);
        if ($raw === false || strlen($raw) > 4_000_000) throw new RuntimeException('Invalid POP export size.');
        $data = json_decode($raw, true, 16, JSON_THROW_ON_ERROR);
        if (($data['schema_version'] ?? null) !== 1 || !is_array($data['papers'] ?? null)
            || !array_is_list($data['papers']) || count($data['papers']) > 500) {
            throw new RuntimeException('Invalid POP export structure.');
        }

        $papers = [];
        foreach ($data['papers'] as $row) {
            if (!is_array($row) || ($row['published'] ?? null) !== true || ($row['exam_mode'] ?? null) !== 'pop') continue;
            $level = $row['level'] ?? null;
            if (!is_int($level) || $level < 100 || $level > 900 || $level % 100 !== 0) continue;
            $id = $this->field($row, 'id', 80);
            $code = $this->field($row, 'course_code', 32);
            $difficulty = $this->field($row, 'difficulty', 8);
            if (!preg_match('/^[a-z0-9][a-z0-9-]{1,79}$/D', $id) || isset($papers[$id])
                || nu_exact_course_code($code)!==$code
                || !in_array($difficulty, ['easy','moderate','hard'], true)) {
                throw new RuntimeException('Invalid POP paper metadata.');
            }
            $items = $row['questions'] ?? null;
            if (!is_array($items) || !array_is_list($items) || !$items || count($items) > 30) {
                throw new RuntimeException('Invalid POP question list.');
            }
            $questions = [];
            foreach ($items as $q) {
                if (!is_array($q)) throw new RuntimeException('Invalid POP question.');
                $marks = $q['marks'] ?? null;
                if ($marks !== null && (!is_int($marks) || $marks < 1 || $marks > 100)) {
                    throw new RuntimeException('Invalid POP question marks.');
                }
                $questions[] = ['prompt'=>$this->field($q,'prompt',5000),
                    'marks'=>$marks, 'model_answer'=>$this->field($q,'model_answer',10000,true)];
            }
            $papers[$id] = ['id'=>$id,'course_code'=>$code,'title'=>$this->field($row,'title',180),
                'instructions'=>$this->field($row,'instructions',1800,true),
                'difficulty'=>$difficulty,'level'=>$level,'question_count'=>count($questions),
                'questions'=>$questions];
        }
        return $this->papers = $papers;
    }

    private function field(array $row, string $key, int $max, bool $optional = false): string
    {
        $value = $row[$key] ?? ($optional ? '' : null);
        if (!is_string($value) || strlen($value) > $max || (!$optional && trim($value) === '')) {
            throw new RuntimeException('Invalid POP text field: '.$key);
        }
        return trim($value);
    }

    public function catalogue(string $code, string $difficulty): array
    {
        $code = trim($code)==='' ? '' : nu_exact_course_code($code);
        if ($code === null) {
            throw new NuFailure(422,'INVALID_COURSE','Enter a course code such as MTH301.');
        }
        if ($difficulty !== '' && !in_array($difficulty,['easy','moderate','hard'],true)) {
            throw new NuFailure(422,'INVALID_DIFFICULTY','Choose a valid difficulty.');
        }
        $items = [];
        foreach ($this->load() as $paper) {
            if (($code !== '' && $paper['course_code'] !== $code)
                || ($difficulty !== '' && $paper['difficulty'] !== $difficulty)) continue;
            unset($paper['questions'], $paper['instructions']);
            $items[] = $paper;
        }
        usort($items, static fn($a,$b) => [$a['course_code'],$a['title'],$a['id']] <=> [$b['course_code'],$b['title'],$b['id']]);
        return ['items'=>$items];
    }

    public function paper(string $id): array
    {
        $paper = $this->load()[$id] ?? null;
        if ($paper === null) throw new NuFailure(404,'POP_PAPER_NOT_FOUND','This POP paper is no longer published.');
        return $paper;
    }
}
