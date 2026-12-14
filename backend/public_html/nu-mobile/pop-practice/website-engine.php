<?php
declare(strict_types=1);

/** Server-side adapter for the site's existing POP generator and grader. */
final class NuWebsitePopEngine
{
    public static function prepare(string $course, string $difficulty): array
    {
        return self::request(['course'=>$course,'difficulty'=>$difficulty], null);
    }

    public static function grade(array $questions): array
    {
        return self::request([], ['questions'=>$questions]);
    }

    private static function request(array $query, ?array $payload): array
    {
        $grading = $payload !== null;
        if (!function_exists('curl_init')) self::unavailable($grading);
        if (session_status() === PHP_SESSION_ACTIVE) session_write_close();
        $url = 'https://nounupdate.com/api/generate-exam.php'.($query?'?'.http_build_query($query):'');
        $client = curl_init($url);
        $response = '';
        $limit = $grading ? 64000 : 500000;
        $options = [
            CURLOPT_HTTPHEADER=>['Accept: application/json','Content-Type: application/json','Origin: https://nounupdate.com'],
            CURLOPT_PROTOCOLS=>CURLPROTO_HTTPS, CURLOPT_FOLLOWLOCATION=>false,
            CURLOPT_CONNECTTIMEOUT=>5, CURLOPT_TIMEOUT=>145,
            CURLOPT_WRITEFUNCTION=>static function ($handle, string $chunk) use (&$response,$limit): int {
                if (strlen($response)+strlen($chunk)>$limit) return 0;
                $response.=$chunk;
                return strlen($chunk);
            },
        ];
        if ($grading) $options += [CURLOPT_POST=>true, CURLOPT_POSTFIELDS=>json_encode($payload,JSON_THROW_ON_ERROR)];
        curl_setopt_array($client,$options);
        $ok = curl_exec($client);
        $status = (int)curl_getinfo($client,CURLINFO_RESPONSE_CODE);
        curl_close($client);
        $data = $ok===true ? json_decode($response,true,24) : null;
        if (!$grading && $status===404 && is_array($data)) {
            throw new NuFailure(404,'POP_COURSE_NOT_FOUND','This course is not in the website POP question bank.');
        }
        if (!$grading && $status===422 && is_array($data)) {
            throw new NuFailure(422,'POP_MATERIAL_MISSING','This course has no extracted course material for generating POP practice yet.');
        }
        if ($status!==200 || !is_array($data) || isset($data['error'])) {
            error_log('[POP MOBILE] '.($grading?'Grader':'Generator').' HTTP '.$status);
            self::unavailable($grading);
        }
        return $data;
    }

    private static function unavailable(bool $grading): never
    {
        throw $grading
            ? new NuFailure(502,'POP_GRADER_UNAVAILABLE','Grading could not finish. Your answers are still in the app.')
            : new NuFailure(502,'POP_GENERATOR_UNAVAILABLE','The practice paper could not be prepared. Try again shortly.');
    }
}
