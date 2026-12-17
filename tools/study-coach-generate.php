<?php
declare(strict_types=1);

// Keep the cPanel copy outside public_html. The argument is the existing site root.
if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}
$root = isset($argv[1]) ? realpath($argv[1]) : false;
if (!$root || !is_file($root.'/nu-mobile/study-hub/coach-editor.php')) {
    fwrite(STDERR, "Usage: php study-coach-generate.php /absolute/path/public_html\n");
    exit(2);
}
require_once $root.'/nu-mobile/study-hub/coach-editor.php';

try {
    $editor = new NuStudyCoachEditor(NuStudyCoachEditor::db($root));
    $azure = NuStudyCoachEditor::azure();
    if (!$azure || !NuStudyCoach::storage()) {
        fwrite(STDERR, "Generation is disabled until the reviewed voice, rate and private directory are configured.\n");
        exit(0);
    }
    $result = $editor->runOne($azure, static function (array $config, string $script): string {
        $escaped = htmlspecialchars($script, ENT_XML1 | ENT_QUOTES, 'UTF-8');
        $voice = $config['voice'];
        $xml = '<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="en-NG">'
            .'<voice name="'.$voice.'">'.$escaped.'</voice></speak>';
        $curl = curl_init('https://'.$config['region'].'.tts.speech.microsoft.com/cognitiveservices/v1');
        $audio = '';
        curl_setopt_array($curl, [
            CURLOPT_POST=>true, CURLOPT_POSTFIELDS=>$xml, CURLOPT_CONNECTTIMEOUT=>8, CURLOPT_TIMEOUT=>40,
            CURLOPT_FOLLOWLOCATION=>false, CURLOPT_PROTOCOLS=>CURLPROTO_HTTPS,
            CURLOPT_HTTPHEADER=>[
                'Ocp-Apim-Subscription-Key: '.$config['key'],
                'Content-Type: application/ssml+xml',
                'X-Microsoft-OutputFormat: audio-24khz-48kbitrate-mono-mp3',
                'User-Agent: NOUN-Update-Study-Coach',
            ],
            CURLOPT_WRITEFUNCTION=>static function ($handle, string $chunk) use (&$audio): int {
                if (strlen($audio) + strlen($chunk) > NuStudyCoach::AUDIO_LIMIT) return 0;
                $audio .= $chunk;
                return strlen($chunk);
            },
        ]);
        try {
            if (!curl_exec($curl) || (int)curl_getinfo($curl, CURLINFO_RESPONSE_CODE) !== 200) {
                throw new RuntimeException('The voice request needs administrator review.');
            }
        } finally {
            curl_close($curl);
        }
        return $audio;
    });
    echo "Study Coach generation: {$result}\n";
} catch (InvalidArgumentException $error) {
    fwrite(STDERR, $error->getMessage()."\n");
    exit(0);
} catch (Throwable $error) {
    error_log('[STUDY COACH CRON] '.get_class($error).' '.$error->getCode());
    exit(1);
}
