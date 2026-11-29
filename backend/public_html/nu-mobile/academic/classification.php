<?php
declare(strict_types=1);

require_once __DIR__.'/course-code.php';

final class NuAssessmentClassifier
{
    public const PRIORITY = ['semester'=>6, 'variant'=>5, 'programme'=>4, 'course'=>3, 'exception'=>2, 'default'=>1];
    public const FORMATS = [
        'e_exam', 'pop', 'laboratory_practical', 'computer_practical', 'field_practical',
        'clinical_practical', 'teaching_practice', 'siwes', 'project', 'presentation',
        'defence', 'coursework', 'combined', 'other', 'pending', 'ordinary_theory',
    ];

    public static function context(mixed $value): string
    {
        if (!is_string($value) || strlen($value)>360 || !mb_check_encoding($value, 'UTF-8')
            || preg_match('/[\x00-\x1f\x7f]/', $value) || preg_match('/^[=+@-]/', ltrim($value))) {
            throw new InvalidArgumentException('Enter a valid faculty or programme name.');
        }
        return mb_strtolower(trim(preg_replace('/\s+/u', ' ', $value) ?? ''), 'UTF-8');
    }

    public static function semester(mixed $value): string
    {
        if (!is_string($value) || ($value!=='' && !preg_match('/^20[0-9]{2}_[12]$/D', $value))) {
            throw new InvalidArgumentException('Enter a semester such as 2026_2.');
        }
        return $value;
    }

    /** @return list<array<string,mixed>> */
    public static function resolve(array $rows, string $semester, string $programme, string $faculty): array
    {
        $groups = [];
        foreach ($rows as $row) {
            foreach (['semester'=>$semester, 'programme'=>$programme, 'faculty'=>$faculty] as $scope=>$value) {
                if ($row[$scope]!=='' && $row[$scope]!==$value) continue 2;
            }
            $groups[$row['component_key']][] = $row;
        }
        $components = [];
        foreach ($groups as $key=>$candidates) {
            // Ties with different answers require review. A more specific scope at
            // the same priority can override a semester-wide or programme-wide rule.
            $rank = static fn(array $r): int => 3*self::PRIORITY[$r['scope']]
                + (int)($r['programme']!=='') + (int)($r['faculty']!=='');
            $highest = max(array_map($rank, $candidates));
            $best = array_values(array_filter($candidates, static fn($r)=>$rank($r)===$highest));
            $answers = array_unique(array_map(static fn($r)=>$r['format']==='ordinary_theory'
                ? (in_array((int)$r['course_level'], [100,200], true) ? 'e_exam' : 'pop')
                : $r['format'], $best));
            $sources = array_values(array_unique(array_filter(array_column($best, 'source_url'))));
            sort($sources, SORT_STRING);
            $conflict = count($answers)!==1;
            $format = $conflict ? 'pending' : reset($answers);
            $scope = $best[0]['scope'];
            $status = $conflict ? 'conflict' : ($format==='pending' ? 'pending' : match ($scope) {
                'exception' => 'configured',
                'default' => 'fallback',
                default => 'verified',
            });
            $components[] = [
                'component_key'=>$key, 'format'=>$format, 'status'=>$status,
                'rule_scope'=>$scope, 'source_urls'=>$sources,
            ];
        }
        usort($components, static fn($a, $b)=>strcmp($a['component_key'], $b['component_key']));
        return $components ?: [[
            'component_key'=>'assessment', 'format'=>'pending', 'status'=>'pending',
            'rule_scope'=>null, 'source_urls'=>[],
        ]];
    }
}

/** The published revision and its rows are immutable after publication. */
final class NuAcademicRulebook
{
    public const COLUMNS = ['course_code', 'component_key', 'format', 'scope', 'semester',
        'programme', 'faculty', 'course_level', 'source_url'];

    public function __construct(private readonly PDO $pdo) {}

    public function active(): array
    {
        $row = $this->pdo->query('SELECT r.id, r.published_at FROM nu_mobile_academic_head h
            JOIN nu_mobile_academic_revisions r ON r.id=h.revision_id WHERE h.id=1')
            ->fetch(PDO::FETCH_ASSOC);
        if (!$row) throw new RuntimeException('No assessment rules have been published.');
        return ['revision'=>(int)$row['id'], 'published_at'=>str_replace(' ', 'T', $row['published_at']).'Z'];
    }

    public function revisions(): array
    {
        return $this->pdo->query('SELECT id, admin_id, reason, restored_from, published_at
            FROM nu_mobile_academic_revisions ORDER BY id DESC LIMIT 20')->fetchAll(PDO::FETCH_ASSOC);
    }

    public function lookup(array $codes, string $semester, string $programme, string $faculty): array
    {
        $active = $this->active();
        $groups = [];
        if ($codes) {
            $parameters = implode(',', array_fill(0, count($codes), '?'));
            $stmt = $this->pdo->prepare('SELECT '.implode(',', self::COLUMNS)."
                FROM nu_mobile_academic_rules WHERE revision_id=? AND course_code IN ($parameters)");
            $stmt->execute([$active['revision'], ...$codes]);
            foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $row) $groups[$row['course_code']][] = $row;
        }
        return $active + ['semester'=>$semester!=='' ? $semester : null, 'items'=>array_map(
            static fn($code)=>['course_code'=>$code,
                'components'=>NuAssessmentClassifier::resolve($groups[$code]??[], $semester, $programme, $faculty)],
            $codes)];
    }

    public static function readCsv(string $path): array
    {
        if (!is_file($path) || filesize($path)>2_000_000 || !($file=fopen($path, 'rb'))) {
            throw new InvalidArgumentException('Upload a CSV file of up to 2 MB.');
        }
        try {
            $header = fgetcsv($file, 0, ',', '"', '');
            if (is_array($header)) $header[0] = preg_replace('/^\xEF\xBB\xBF/', '', (string)$header[0]);
            if ($header!==self::COLUMNS) throw new InvalidArgumentException('The CSV columns do not match the download template.');
            $rows = [];
            $keys = [];
            for ($line=2; ($values=fgetcsv($file, 0, ',', '"', ''))!==false; $line++) {
                if ($values===[null]) continue;
                if (count($values)!==count(self::COLUMNS)) throw new InvalidArgumentException("Check the columns in CSV row $line.");
                try {
                    $row = self::validate(array_combine(self::COLUMNS, array_map('trim', $values)));
                    // SHA-256 of the field array avoids lossy index collation or delimiter ambiguity.
                    $key = hash('sha256', json_encode($row, JSON_THROW_ON_ERROR));
                    if (isset($keys[$key])) throw new InvalidArgumentException("Duplicates row {$keys[$key]}.");
                    $keys[$key] = $line;
                    $rows[] = $row + ['rule_key'=>$key];
                } catch (InvalidArgumentException $e) {
                    throw new InvalidArgumentException("CSV row $line. ".$e->getMessage(), 0, $e);
                }
                if (count($rows)>10000) throw new InvalidArgumentException('The limit is 10,000 rules per publication.');
            }
            if (!$rows) throw new InvalidArgumentException('Include at least one rule.');
            return $rows;
        } finally {
            fclose($file);
        }
    }

    public static function validate(array $row): array
    {
        $code = nu_exact_course_code($row['course_code']);
        $component = $row['component_key'];
        $format = $row['format'];
        $scope = $row['scope'];
        if ($code===null || !preg_match('/^[a-z][a-z0-9_]{0,39}$/D', $component)
            || !in_array($format, NuAssessmentClassifier::FORMATS, true)
            || !isset(NuAssessmentClassifier::PRIORITY[$scope])) {
            throw new InvalidArgumentException('Choose a valid course code, component, format and rule scope.');
        }
        $semester = NuAssessmentClassifier::semester($row['semester']);
        $programme = NuAssessmentClassifier::context($row['programme']);
        $faculty = NuAssessmentClassifier::context($row['faculty']);
        $specific = $programme!=='' || $faculty!=='';
        if (($scope==='semester')!==($semester!=='')
            || ($scope==='programme' && !$specific)
            || ($specific && !in_array($scope, ['semester','variant','programme'], true))) {
            throw new InvalidArgumentException('Check the semester, programme and faculty fields for this rule scope.');
        }
        $level = $row['course_level'];
        if (($format==='ordinary_theory')!==($scope==='default')
            || ($format==='ordinary_theory' && !preg_match('/^[1-9]00$/D', $level))
            || ($level!=='' && !preg_match('/^[1-9]00$/D', $level))
            || (in_array($format, ['e_exam','pop','ordinary_theory'], true) && $component!=='theory')
            || ($component==='theory' && !in_array($format, ['e_exam','pop','ordinary_theory','pending'], true))
            || ($scope==='exception' && !in_array($format, ['e_exam','pop'], true))) {
            throw new InvalidArgumentException('Check the theory component, format and course level.');
        }
        $source = $row['source_url'];
        $url = parse_url($source);
        if (($source!=='' || $scope!=='exception') && (strlen($source)>1000
            || filter_var($source, FILTER_VALIDATE_URL)===false
            || ($url['scheme']??'')!=='https' || isset($url['user']) || isset($url['pass']))) {
            throw new InvalidArgumentException('Provide the HTTPS source for this rule.');
        }
        return ['course_code'=>$code, 'component_key'=>$component, 'format'=>$format, 'scope'=>$scope,
            'semester'=>$semester, 'programme'=>$programme, 'faculty'=>$faculty,
            'course_level'=>$level==='' ? null : (int)$level, 'source_url'=>$source==='' ? null : $source];
    }

    public function publish(int $base, int $admin, string $reason, ?array $rows, ?int $restore = null): int
    {
        // A dedicated singleton serialises publications and validates the same
        // base revision the administrator reviewed, including rollback.
        $this->pdo->beginTransaction();
        try {
            $active = (int)$this->pdo->query('SELECT revision_id FROM nu_mobile_academic_head WHERE id=1 FOR UPDATE')->fetchColumn();
            if ($active!==$base || $active<1) throw new InvalidArgumentException('The published rules changed. Preview your changes again.');
            if ($restore!==null) {
                $exists = $this->pdo->prepare('SELECT id FROM nu_mobile_academic_revisions WHERE id=?');
                $exists->execute([$restore]);
                if (!$exists->fetchColumn() || $restore===$base) throw new InvalidArgumentException('Choose an earlier publication to restore.');
            }
            $create = $this->pdo->prepare('INSERT INTO nu_mobile_academic_revisions (admin_id, reason, restored_from, published_at)
                VALUES (?,?,?,UTC_TIMESTAMP())');
            $create->execute([$admin,$reason,$restore]);
            $revision = (int)$this->pdo->lastInsertId();
            $columns = implode(',', self::COLUMNS);
            if ($restore!==null) {
                $this->pdo->prepare("INSERT INTO nu_mobile_academic_rules (revision_id,rule_key,$columns)
                    SELECT ?,rule_key,$columns FROM nu_mobile_academic_rules WHERE revision_id=?")->execute([$revision,$restore]);
            } else {
                if (!$rows) throw new InvalidArgumentException('Preview a rules file before publishing.');
                $insert = $this->pdo->prepare("INSERT INTO nu_mobile_academic_rules (revision_id,rule_key,$columns)
                    VALUES (?,?,?,?,?,?,?,?,?,?,?)");
                foreach ($rows as $row) $insert->execute([
                    $revision,$row['rule_key'],...array_map(static fn($column)=>$row[$column],self::COLUMNS),
                ]);
            }
            $this->pdo->prepare('UPDATE nu_mobile_academic_head SET revision_id=? WHERE id=1')->execute([$revision]);
            $this->pdo->commit();
            return $revision;
        } catch (Throwable $e) {
            $this->pdo->rollBack();
            throw $e;
        }
    }

    public function export(): array
    {
        $stmt = $this->pdo->prepare('SELECT '.implode(',', self::COLUMNS).'
            FROM nu_mobile_academic_rules WHERE revision_id=? ORDER BY course_code,component_key,scope,semester,programme,faculty');
        $stmt->execute([$this->active()['revision']]);
        return $stmt->fetchAll(PDO::FETCH_NUM);
    }
}
