<?php
declare(strict_types=1);

require_once __DIR__.'/coach.php';

/** Authoring, audio storage and the single approved generation queue. */
final class NuStudyCoachEditor
{
    private readonly NuStudyCoach $coach;

    public function __construct(private readonly PDO $db)
    {
        $this->coach = new NuStudyCoach($db);
    }

    private function query(string $sql, array $args = []): PDOStatement
    {
        return $this->coach->query($sql, $args);
    }

    private function atomic(callable $work): mixed
    {
        $this->db->beginTransaction();
        try {
            $settings = $this->query('SELECT * FROM study_hub_coach_settings WHERE id=1 FOR UPDATE')->fetch(PDO::FETCH_ASSOC);
            if (!$settings) throw new RuntimeException('Study Coach settings have not been installed.');
            $result = $work($settings);
            $this->db->commit();
            return $result;
        } catch (Throwable $error) {
            if ($this->db->inTransaction()) $this->db->rollBack();
            throw $error;
        }
    }

    public static function db(string $root): PDO
    {
        require_once $root.'/study-hub-api-helpers.php';
        load_env_file(dirname($root).'/.env');
        $host = trim((string)getenv('DB_HOST'));
        $name = trim((string)getenv('DB_NAME'));
        $user = trim((string)getenv('DB_USER'));
        if ($host === '' || $name === '' || $user === '') throw new RuntimeException('Study Hub database is unavailable.');
        return new PDO("mysql:host={$host};dbname={$name};charset=utf8mb4", $user, (string)getenv('DB_PASS'), [
            PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC,
            PDO::ATTR_EMULATE_PREPARES=>false,
            PDO::ATTR_TIMEOUT=>5,
        ]);
    }

    private static function field(mixed $value, int $max, string $label): string
    {
        $text = is_string($value) ? trim($value) : '';
        if ($text === '' || !mb_check_encoding($text, 'UTF-8') || mb_strlen($text) > $max ||
            preg_match('/[\x00-\x08\x0B\x0C\x0E-\x1F]/', $text)) {
            throw new InvalidArgumentException("Enter {$label} using at most {$max} characters.");
        }
        return $text;
    }

    public static function draftContent(array $input): array
    {
        $data = [];
        foreach (['introduction'=>340,'explanation'=>1800,'script'=>1800,'transcript'=>1950,
            'question'=>460,'recap'=>450,'source'=>300] as $name => $max) {
            $data[$name] = self::field($input[$name] ?? null, $max, str_replace('_', ' ', $name));
        }
        $options = $input['options'] ?? [];
        $feedback = $input['feedback'] ?? [];
        if (!is_array($options) || !is_array($feedback) || !array_is_list($options) || !array_is_list($feedback)) {
            throw new InvalidArgumentException('Provide the answer choices and reviewed feedback in order.');
        }
        $data['options'] = $data['feedback'] = [];
        foreach ($options as $index => $option) {
            if (is_string($option) && trim($option) === '' && trim(is_string($feedback[$index] ?? null) ? $feedback[$index] : '') === '') continue;
            if ($index !== count($data['options']) || $index > 3) {
                throw new InvalidArgumentException('Provide two to four consecutive answer choices.');
            }
            $data['options'][] = self::field($option, 260, 'an answer choice');
            $data['feedback'][] = self::field($feedback[$index] ?? null, 540, 'course-specific feedback for this choice');
        }
        $correct = filter_var($input['correct_index'] ?? null, FILTER_VALIDATE_INT, ['options'=>['min_range'=>0,'max_range'=>3]]);
        if ($correct === false || !isset($data['options'][$correct]) || count($data['options']) < 2 ||
            count(array_unique(array_map('mb_strtolower', $data['options']))) !== count($data['options'])) {
            throw new InvalidArgumentException('Provide at least two distinct choices and mark the correct answer.');
        }
        $data['correct_index'] = $correct;
        return $data;
    }

    public function saveDraft(int $module, array $data, int $admin): int
    {
        if (!$this->query("SELECT 1 FROM learning_modules WHERE id=? AND module_type='lesson'", [$module])->fetchColumn()) {
            throw new InvalidArgumentException('Select an existing lesson from the Study Hub learning path.');
        }
        $this->query('INSERT INTO study_hub_coach_revisions(module_id,content_json,created_by) VALUES(?,?,?)',
            [$module,json_encode(self::draftContent($data),JSON_THROW_ON_ERROR|JSON_UNESCAPED_UNICODE),$admin]);
        return (int)$this->db->lastInsertId();
    }

    public static function voiceProfile(): ?string
    {
        $profile = (string)getenv('NU_STUDY_COACH_VOICE_PROFILE');
        return preg_match('/\A[a-z0-9][a-z0-9_-]{0,39}\z/D', $profile) ? 'en-NG:'.$profile : null;
    }

    public static function clipKey(string $script, string $profile): string
    {
        return hash('sha256', "study-coach:mono-mp3:v1\n{$profile}\n{$script}");
    }

    public static function azure(): ?array
    {
        $profile = self::voiceProfile();
        $voice = (string)getenv('NU_STUDY_COACH_AZURE_VOICE');
        $region = (string)getenv('NU_STUDY_COACH_AZURE_REGION');
        $price = filter_var(getenv('NU_STUDY_COACH_AZURE_MICROUSD_PER_MILLION'), FILTER_VALIDATE_INT,
            ['options'=>['min_range'=>1,'max_range'=>1000000000]]);
        $key = (string)getenv('NU_STUDY_COACH_AZURE_KEY');
        if (!$profile || !$price || $key === '' || !in_array($voice, ['en-NG-EzinneNeural','en-NG-AbeoNeural'], true) ||
            !preg_match('/\A[a-z0-9]{3,24}\z/D', $region) ||
            getenv('NU_STUDY_COACH_AZURE_APPROVED_PROFILE') !== "{$profile}:{$voice}:{$region}:S0") return null;
        return ['profile'=>$profile,'voice'=>$voice,'region'=>$region,'price'=>$price,'key'=>$key];
    }

    public function approve(int $revision, int $admin, string $mode, ?string $recording = null): int
    {
        if (!in_array($mode, ['transcript','recording','generate'], true)) throw new InvalidArgumentException('Select a publication option.');
        if ($mode === 'recording') self::validateMp3($recording ?? '');
        return $this->atomic(function (array $settings) use ($revision,$admin,$mode,$recording): int {
            $row = $this->query("SELECT r.*,m.course_code FROM study_hub_coach_revisions r
                JOIN learning_modules m ON m.id=r.module_id AND m.module_type='lesson' WHERE r.id=? FOR UPDATE", [$revision])->fetch();
            if (!$row) throw new InvalidArgumentException('Choose a draft revision for an existing lesson.');
            if ($row['approved_at'] !== null) return (int)$row['module_id'];
            $profile = self::voiceProfile();
            $script = $this->coach->content($row)['script'];
            $key = $profile ? self::clipKey($script, $profile) : null;
            $clip = $key ? $this->query('SELECT * FROM study_hub_coach_clips WHERE clip_key=?', [$key])->fetch() : null;
            if (!$clip && $mode !== 'transcript') {
                if (!$key || !NuStudyCoach::storage()) throw new InvalidArgumentException('Configure the reviewed voice and private audio directory first.');
                if ($mode === 'recording') {
                    $this->writeClip($key, $recording);
                    $this->query("INSERT INTO study_hub_coach_clips(clip_key,profile,source,state,file_sha256,file_bytes)
                        VALUES(?,?,'recording','ready',?,?)", [$key,$profile,hash('sha256',$recording),strlen($recording)]);
                } else {
                    $azure = self::azure();
                    if (!$azure) throw new InvalidArgumentException('Activate generation after confirming the voice, rights and region price.');
                    $chars = mb_strlen($script);
                    $estimate = self::cost($chars, $azure['price']);
                    $month = gmdate('Y-m');
                    $this->withinBudget($settings, $month, $estimate);
                    $this->query("INSERT INTO study_hub_coach_clips(clip_key,profile,source,state,script_text,billable_chars,cost_microusd,budget_month)
                        VALUES(?,?,'azure','queued',?,?,?,?)", [$key,$profile,$script,$chars,$estimate,$month]);
                }
            }
            if ($mode === 'transcript' && !$clip) $key = null;
            if ($mode !== 'transcript' && ($clip['state'] ?? null) === 'uncertain') {
                throw new InvalidArgumentException('This recording job needs review. Check the usage record before enabling another voice version.');
            }
            $this->query('UPDATE study_hub_coach_revisions SET clip_key=?,approved_by=?,approved_at=UTC_TIMESTAMP() WHERE id=?',
                [$key,$admin,$revision]);
            if ($mode !== 'generate' || ($clip['state'] ?? null) === 'ready') {
                $this->publish($row, $revision, $admin, $settings);
            }
            return (int)$row['module_id'];
        });
    }

    private function publish(array $row, int $revision, int $admin, array $settings): void
    {
        $module = (int)$row['module_id'];
        if (!empty($settings['enabled']) && $settings['course_code'] === $row['course_code'] &&
            !$this->query('SELECT 1 FROM study_hub_coach_publication WHERE module_id=?', [$module])->fetchColumn() &&
            $this->publishedCount($row['course_code']) >= 15) {
            throw new InvalidArgumentException('The pilot already has 15 published lessons.');
        }
        if (!empty($settings['enabled']) && $module === (int)$settings['sample_module_id'] &&
            !$this->query("SELECT 1 FROM study_hub_coach_revisions r JOIN study_hub_coach_clips c ON c.clip_key=r.clip_key
                WHERE r.id=? AND c.state='ready' AND c.profile=?", [$revision,self::voiceProfile()])->fetchColumn()) {
            throw new InvalidArgumentException('The live free sample needs a ready recording. Preview and approve its audio before replacing it.');
        }
        if (!empty($settings['enabled']) && $settings['course_code'] === $row['course_code'] &&
            $this->query("SELECT 1 FROM study_hub_coach_revisions r JOIN study_hub_coach_clips c ON c.clip_key=r.clip_key
                WHERE r.id=? AND c.profile<>?", [$revision,self::voiceProfile() ?? ''])->fetchColumn()) {
            throw new InvalidArgumentException('Keep the live pilot on its approved voice profile.');
        }
        $this->query('INSERT INTO study_hub_coach_publication(module_id,revision_id,published_by,published_at)
            VALUES(?,?,?,UTC_TIMESTAMP()) ON DUPLICATE KEY UPDATE revision_id=VALUES(revision_id),
            published_by=VALUES(published_by),published_at=VALUES(published_at)', [$module,$revision,$admin]);
    }

    public function rollback(int $revision, int $admin): int
    {
        return $this->atomic(function (array $settings) use ($revision,$admin): int {
            $row = $this->query("SELECT r.*,m.course_code FROM study_hub_coach_revisions r JOIN learning_modules m
                ON m.id=r.module_id AND m.module_type='lesson' WHERE r.id=? AND r.approved_at IS NOT NULL", [$revision])->fetch();
            if (!$row) throw new InvalidArgumentException('Choose a previously approved revision.');
            if ($row['clip_key'] !== null && (!$this->query("SELECT 1 FROM study_hub_coach_clips WHERE clip_key=? AND state='ready'",
                [$row['clip_key']])->fetchColumn() || !NuStudyCoach::audioFile($row['clip_key']))) {
                throw new InvalidArgumentException('Preview the ready recording before activating this revision.');
            }
            $this->publish($row, $revision, $admin, $settings);
            return (int)$row['module_id'];
        });
    }

    private function publishedCount(string $course): int
    {
        return (int)$this->query("SELECT COUNT(*) FROM study_hub_coach_publication p JOIN learning_modules m ON m.id=p.module_id
            WHERE m.course_code=? AND m.module_type='lesson'", [$course])->fetchColumn();
    }

    public function configure(string $course, int $sample, bool $enabled, int $cap): void
    {
        if (($course !== '' && !preg_match('/\A[A-Z]{2,8}[0-9]{3,4}\z/D', $course)) || $cap < 0 || $cap > 1000000000) {
            throw new InvalidArgumentException('Check the course code and monthly generation cap.');
        }
        $this->atomic(function () use ($course,$sample,$enabled,$cap): void {
            if ($enabled) {
                $count = $this->publishedCount($course);
                $voice = self::voiceProfile();
                $sampleClip = $this->query("SELECT c.clip_key FROM study_hub_coach_publication p
                    JOIN learning_modules m ON m.id=p.module_id
                    JOIN study_hub_coach_revisions r ON r.id=p.revision_id AND r.approved_at IS NOT NULL
                    JOIN study_hub_coach_clips c ON c.clip_key=r.clip_key
                    WHERE m.id=? AND m.course_code=? AND m.module_type='lesson' AND c.state='ready' AND c.profile=?",
                    [$sample,$course,$voice])->fetchColumn();
                if ($count < 10 || $count > 15 || !$sampleClip || !NuStudyCoach::audioFile($sampleClip)) {
                    throw new InvalidArgumentException('Publish 10–15 reviewed lessons and select one free sample with approved audio.');
                }
                $mixed = $this->query("SELECT 1 FROM study_hub_coach_publication p JOIN learning_modules m ON m.id=p.module_id
                    JOIN study_hub_coach_revisions r ON r.id=p.revision_id JOIN study_hub_coach_clips c ON c.clip_key=r.clip_key
                    WHERE m.course_code=? AND c.profile<>? LIMIT 1", [$course,$voice])->fetchColumn();
                if ($mixed) throw new InvalidArgumentException('All available recordings in the pilot must use the same approved voice profile.');
            }
            $this->query('UPDATE study_hub_coach_settings SET course_code=?,sample_module_id=?,enabled=?,monthly_cap_microusd=? WHERE id=1',
                [$course,$sample ?: null,(int)$enabled,$cap]);
        });
    }

    public static function cost(int $characters, int $pricePerMillion): int
    {
        return intdiv($characters * $pricePerMillion + 999999, 1000000);
    }

    private function withinBudget(array $settings, string $month, int $cost, ?string $excluding = null): void
    {
        $amount = $this->query("SELECT COALESCE(SUM(cost_microusd),0) FROM study_hub_coach_clips
            WHERE source='azure' AND budget_month=? AND (? IS NULL OR clip_key<>?)", [$month,$excluding,$excluding])->fetchColumn();
        if ($cost < 1 || (int)$amount + $cost > (int)$settings['monthly_cap_microusd']) {
            throw new InvalidArgumentException('The monthly generation cap has been reached. Published recordings remain available.');
        }
    }

    public function runOne(array $azure, callable $synthesize): string
    {
        $job = $this->atomic(function (array $settings) use ($azure): ?array {
            $job = $this->query("SELECT * FROM study_hub_coach_clips WHERE source='azure' AND state='queued' AND profile=?
                ORDER BY created_at,clip_key LIMIT 1 FOR UPDATE", [$azure['profile']])->fetch();
            if (!$job) return null;
            $month = gmdate('Y-m');
            $cost = self::cost((int)$job['billable_chars'], $azure['price']);
            $this->withinBudget($settings, $month, $cost, $job['clip_key']);
            $this->query("UPDATE study_hub_coach_clips SET state='running',attempted_at=UTC_TIMESTAMP(),
                budget_month=?,cost_microusd=? WHERE clip_key=?", [$month,$cost,$job['clip_key']]);
            return $job;
        });
        if (!$job) return 'empty';
        $key = $job['clip_key'];
        try {
            $bytes = $synthesize($azure, $job['script_text']);
            self::validateMp3($bytes);
            $this->writeClip($key, $bytes);
            $this->query("UPDATE study_hub_coach_clips SET state='ready',file_sha256=?,file_bytes=?,script_text=NULL
                WHERE clip_key=? AND state='running'", [hash('sha256',$bytes),strlen($bytes),$key]);
            return 'ready';
        } catch (Throwable $error) {
            // A request can have been billable even when its response was interrupted.
            $this->query("UPDATE study_hub_coach_clips SET state='uncertain' WHERE clip_key=? AND state='running'", [$key]);
            error_log('[STUDY COACH] Recording needs review: '.get_class($error).' '.$error->getCode());
            return 'uncertain';
        }
    }

    private function writeClip(string $key, string $bytes): void
    {
        $dir = NuStudyCoach::storage();
        if (!$dir || !is_writable($dir)) throw new InvalidArgumentException('The private coach audio directory is unavailable.');
        $dest = $dir.'/'.$key.'.mp3';
        if (file_exists($dest) || is_link($dest)) {
            if (!is_link($dest) && hash_file('sha256',$dest) === hash('sha256',$bytes)) return;
            throw new RuntimeException('An audio file already exists for this recording.');
        }
        $temp = tempnam($dir, '.coach-');
        if (!$temp) throw new RuntimeException('Could not save audio.');
        try {
            if (!chmod($temp, 0600) || file_put_contents($temp, $bytes, LOCK_EX) !== strlen($bytes) || !rename($temp, $dest)) {
                throw new RuntimeException('Could not save audio.');
            }
        } finally {
            if (is_file($temp)) unlink($temp);
        }
    }

    /** Validate every MP3 frame, including channel mode and permitted bitrates. */
    public static function validateMp3(string $audio): void
    {
        $invalid = static function (): never {
            throw new InvalidArgumentException('Use a complete mono MP3 encoded at 32, 40 or 48 kbps.');
        };
        $length = strlen($audio);
        if ($length < 128 || $length > NuStudyCoach::AUDIO_LIMIT) $invalid();
        $offset = 0;
        if (substr($audio, 0, 3) === 'ID3') {
            foreach (unpack('C*', substr($audio, 6, 4)) as $byte) {
                if ($byte >= 128) $invalid();
                $offset = ($offset << 7) + $byte;
            }
            $offset += 10 + ((ord($audio[5]) & 16) ? 10 : 0);
            if ($offset > 65536) $invalid();
        }
        if (substr($audio, -128, 3) === 'TAG') $length -= 128;
        $frames = 0;
        while ($offset + 4 <= $length) {
            $header = array_values(unpack('C*', substr($audio, $offset, 4)));
            [, $second, $third, $fourth] = $header;
            $version = ($second >> 3) & 3;
            $frequency = ($third >> 2) & 3;
            $rateIndex = $third >> 4;
            if ($header[0] !== 255 || ($second & 224) !== 224 || $version === 1 ||
                (($second >> 1) & 3) !== 1 || $frequency === 3 || ($fourth & 192) !== 192) $invalid();
            $rate = ($version === 3 ? [1=>32,2=>40,3=>48] : [4=>32,5=>40,6=>48])[$rateIndex] ?? 0;
            if (!$rate) $invalid();
            $hz = intdiv([44100,48000,32000][$frequency], $version === 3 ? 1 : ($version === 2 ? 2 : 4));
            $offset += intdiv($rate * ($version === 3 ? 144000 : 72000), $hz) + (($third >> 1) & 1);
            $frames++;
        }
        if ($frames < 8 || $offset !== $length) $invalid();
    }
}
