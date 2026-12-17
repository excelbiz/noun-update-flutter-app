<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/core.php';

/** Read and grade published coaching alongside the original Study Hub learning modules. */
final class NuStudyCoach
{
    public const AUDIO_LIMIT = 1048576;
    public const OFFLINE_MAX = 86400;
    private ?array $settings = null;

    public function __construct(private readonly PDO $db) {}

    public function query(string $sql, array $arguments = []): PDOStatement
    {
        $statement = $this->db->prepare($sql);
        $statement->execute($arguments);
        return $statement;
    }

    public function settings(): array
    {
        if ($this->settings === null) {
            try {
                $this->settings = $this->query('SELECT * FROM study_hub_coach_settings WHERE id=1')->fetch(PDO::FETCH_ASSOC) ?: [];
            } catch (PDOException $error) {
                if ((string)$error->getCode() !== '42S02') throw $error;
                $this->settings = [];
            }
        }
        return $this->settings;
    }

    public function sample(): ?array
    {
        $settings = $this->settings();
        if (empty($settings['enabled']) || empty($settings['sample_module_id'])) return null;
        $row = $this->published((int)$settings['sample_module_id']);
        return $row ? $this->label($row) : null;
    }

    public function path(string $course): array
    {
        $settings = $this->settings();
        if (empty($settings['enabled']) || $settings['course_code'] !== $course) return [];
        return $this->query("SELECT p.module_id,p.revision_id FROM study_hub_coach_publication p
            JOIN learning_modules m ON m.id=p.module_id WHERE m.course_code=? AND m.module_type='lesson'", [$course])
            ->fetchAll(PDO::FETCH_KEY_PAIR);
    }

    public function published(int $module): ?array
    {
        $settings = $this->settings();
        if (empty($settings['enabled'])) return null;
        return $this->query("SELECT m.id AS module_id,m.course_code,m.module_title,r.id AS revision,r.content_json,
                r.clip_key,c.state AS clip_state,c.file_sha256,c.file_bytes
            FROM study_hub_coach_publication p
            JOIN study_hub_coach_revisions r ON r.id=p.revision_id AND r.module_id=p.module_id AND r.approved_at IS NOT NULL
            JOIN learning_modules m ON m.id=p.module_id AND m.module_type='lesson'
            LEFT JOIN study_hub_coach_clips c ON c.clip_key=r.clip_key
            WHERE m.id=? AND m.course_code=?", [$module, $settings['course_code']])->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    private function label(array $row): array
    {
        return ['module'=>(int)$row['module_id'], 'revision'=>(int)$row['revision'],
            'course'=>$row['course_code'], 'title'=>$row['module_title']];
    }

    public function access(NuStudyHubMobile $hub, ?int $id, array $membership, int $module, bool $sample): array
    {
        $row = $this->published($module);
        if (!$row || ($sample && $module !== (int)$this->settings()['sample_module_id'])) {
            throw new NuFailure(404, 'COACH_UNAVAILABLE', 'This coached lesson is no longer available. Refresh the learning path.');
        }
        if (!$sample) {
            if (!$id || empty($membership['is_premium'])) {
                throw new NuFailure(403, 'HUB_MEMBERSHIP', 'An active Study Hub membership opens this coached lesson.');
            }
            $hub->accessibleModule($id, $module);
        }
        return $row;
    }

    public static function offlineSeconds(array $membership, bool $sample, ?int $now = null): int
    {
        if ($sample) return self::OFFLINE_MAX;
        if (empty($membership['is_premium']) || !is_string($membership['expires_at'] ?? null)) return 0;
        $expiry = strtotime($membership['expires_at']);
        return $expiry === false ? 0 : max(0, min(self::OFFLINE_MAX, $expiry - ($now ?? time())));
    }

    public function lesson(array $row, array $membership, bool $sample, ?int $id): array
    {
        $content = $this->content($row);
        $clip = $row['clip_state'] === 'ready' && self::audioFile((string)$row['clip_key']) !== null;
        return $this->label($row) + [
            'introduction'=>$content['introduction'], 'explanation'=>$content['explanation'],
            'transcript'=>$content['transcript'], 'question'=>$content['question'], 'options'=>$content['options'],
            'recap'=>$content['recap'], 'source'=>$content['source'],
            'completed'=>!$sample && $id !== null && (bool)$this->query(
                "SELECT 1 FROM user_progress WHERE user_id=? AND module_id=? LIMIT 1", [$id, $row['module_id']])->fetchColumn(),
            'audio'=>$clip ? ['sha256'=>$row['file_sha256'], 'bytes'=>(int)$row['file_bytes']] : null,
            'offline_seconds'=>self::offlineSeconds($membership, $sample),
        ];
    }

    public function content(array $row): array
    {
        return json_decode($row['content_json'], true, 20, JSON_THROW_ON_ERROR);
    }

    public function grade(array $row, int $revision, mixed $answer): array
    {
        if ($revision !== (int)$row['revision']) {
            throw new NuFailure(409, 'COACH_REVISED', 'This lesson was updated. Reopen it to answer the current question.');
        }
        $content = $this->content($row);
        if (!is_int($answer) || !isset($content['options'][$answer])) {
            throw new NuFailure(422, 'HUB_ANSWER', 'Choose an available answer.');
        }
        return ['revision'=>$revision, 'answer_index'=>$answer, 'correct'=>$answer === $content['correct_index'],
            'question'=>$content['question'], 'options'=>$content['options'],
            'answer'=>$content['options'][$content['correct_index']], 'response'=>$content['options'][$answer],
            'explanation'=>$content['feedback'][$answer]];
    }

    public function event(string $course, string $event): void
    {
        if (!in_array($event, ['sample_starts','completions','audio_downloads','app_plays','return_visits'], true)) return;
        try {
            // Aggregate only. No account IDs, answer text, network addresses or audio recordings.
            $this->query("INSERT INTO study_hub_coach_events(event_date,course_code,{$event}) VALUES(UTC_DATE(),?,1)
                ON DUPLICATE KEY UPDATE {$event}={$event}+1", [$course]);
        } catch (PDOException $error) {
            error_log('[STUDY COACH] Usage counter unavailable: '.$error->getCode());
        }
    }

    public static function storage(): ?string
    {
        $configured = getenv('NU_STUDY_COACH_AUDIO_DIR');
        $dir = is_string($configured) && str_starts_with($configured, '/') ? realpath($configured) : false;
        $root = realpath(dirname(__DIR__, 2));
        return $dir && $root && is_dir($dir) && $dir !== $root && !str_starts_with($dir, $root.'/') ? $dir : null;
    }

    public static function audioFile(string $key): ?string
    {
        if (!preg_match('/\A[a-f0-9]{64}\z/D', $key) || !($dir = self::storage())) return null;
        $file = $dir.'/'.$key.'.mp3';
        return !is_link($file) && is_file($file) && is_readable($file) ? $file : null;
    }

    public static function stream(string $file, bool $range = true): never
    {
        if (session_status() === PHP_SESSION_ACTIVE) session_write_close();
        $input = fopen($file, 'rb');
        $size = $input ? (int)fstat($input)['size'] : 0;
        if ($size < 128 || $size > self::AUDIO_LIMIT) {
            if ($input) fclose($input);
            throw new NuFailure(404, 'COACH_AUDIO', 'The recording is unavailable. You can read the transcript.');
        }
        $first = 0;
        $last = $size - 1;
        $header = $range ? ($_SERVER['HTTP_RANGE'] ?? '') : '';
        if ($header !== '') {
            if (!preg_match('/\Abytes=(\d{1,9})-(\d{0,9})\z/D', $header, $match) ||
                ($first = (int)$match[1]) >= $size || ($match[2] !== '' && (int)$match[2] < $first)) {
                fclose($input);
                header('Content-Range: bytes */'.$size);
                http_response_code(416);
                exit;
            }
            $last = $match[2] === '' ? $last : min($last, (int)$match[2]);
            http_response_code(206);
            header('Content-Range: bytes '.$first.'-'.$last.'/'.$size);
        }
        if ($range) header('Accept-Ranges: bytes');
        header('Cache-Control: private, no-store');
        header('Content-Type: audio/mpeg');
        header('Content-Length: '.($last - $first + 1));
        header('X-Content-Type-Options: nosniff');
        $output = fopen('php://output', 'wb');
        stream_copy_to_stream($input, $output, $last - $first + 1, $first);
        fclose($input);
        exit;
    }
}
