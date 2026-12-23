<?php
declare(strict_types=1);

/** Server-side adapter for the site's existing POP generator and grader. */
final class NuWebsitePopEngine
{
    public static function prepare(mysqli $database, string $course, string $difficulty, bool $fresh=false, array $earlierPrompts=[]): array
    {
        $generator = dirname(__DIR__, 2).'/api/generate-exam.php';
        if (!is_readable($generator)) {
            throw new NuFailure(503,'POP_GENERATOR_SETUP','The POP question generator needs to be set up on the website.');
        }
        if (session_status() === PHP_SESSION_ACTIVE) session_write_close();
        if (!defined('NU_POP_GENERATOR_LIBRARY')) define('NU_POP_GENERATOR_LIBRARY', true);
        require_once $generator;
        if ($fresh) return nu_generate_pop_paper($database,$course,$difficulty,true,fresh:true,earlierPrompts:$earlierPrompts);
        return nu_generate_pop_paper($database,$course,$difficulty,true);
    }

    public static function grade(array $questions): array
    {
        if (!function_exists('curl_init')) self::gradingUnavailable();
        if (session_status() === PHP_SESSION_ACTIVE) session_write_close();
        $client = curl_init('https://nounupdate.com/api/generate-exam.php');
        $response = '';
        $options = [
            CURLOPT_HTTPHEADER=>['Accept: application/json','Content-Type: application/json','Origin: https://nounupdate.com'],
            CURLOPT_PROTOCOLS=>CURLPROTO_HTTPS, CURLOPT_FOLLOWLOCATION=>false,
            CURLOPT_CONNECTTIMEOUT=>5, CURLOPT_TIMEOUT=>145,
            CURLOPT_POST=>true, CURLOPT_POSTFIELDS=>json_encode(['questions'=>$questions],JSON_THROW_ON_ERROR),
            CURLOPT_WRITEFUNCTION=>static function ($handle, string $chunk) use (&$response): int {
                if (strlen($response)+strlen($chunk)>64000) return 0;
                $response.=$chunk;
                return strlen($chunk);
            },
        ];
        curl_setopt_array($client,$options);
        $ok = curl_exec($client);
        $status = (int)curl_getinfo($client,CURLINFO_RESPONSE_CODE);
        curl_close($client);
        $data = $ok===true ? json_decode($response,true,24) : null;
        if ($status!==200 || !is_array($data) || isset($data['error'])) {
            error_log('[POP MOBILE] Grader HTTP '.$status);
            self::gradingUnavailable();
        }
        return $data;
    }

    private static function gradingUnavailable(): never
    {
        throw new NuFailure(502,'POP_GRADER_UNAVAILABLE','Grading could not finish. Your answers are still in the app.');
    }
}
