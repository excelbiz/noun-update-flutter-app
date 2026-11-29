<?php
declare(strict_types=1);

/** Resolve a catalogue-owned PDF. Only use canonical HTTPS Drive file downloads. */
final class NuExamPdfs
{
    private const MAX_BYTES = 50000000;
    private const DRIVE_HOSTS = ['drive.google.com','drive.usercontent.google.com'];

    public function __construct(private readonly array $config, private readonly ?Closure $drive = null) {}

    public static function driveUrl(string $source): ?string
    {
        $url = parse_url($source);
        if (!is_array($url) || ($url['scheme'] ?? '') !== 'https'
            || !in_array(strtolower($url['host'] ?? ''), self::DRIVE_HOSTS, true)
            || isset($url['user']) || isset($url['pass']) || isset($url['port'])) return null;
        parse_str($url['query'] ?? '', $query);
        $path = $url['path'] ?? '';
        if (preg_match('#^/file/d/([A-Za-z0-9_-]{10,150})(?:/(?:view|preview))?/?$#D', $path, $match)) {
            $id = $match[1];
        } elseif (in_array($path, ['/open','/uc','/download'], true)) {
            $id = $query['id'] ?? '';
        } else {
            return null;
        }
        if (!is_string($id) || !preg_match('/^[A-Za-z0-9_-]{10,150}$/D', $id)) return null;
        $parameters = ['id'=>$id,'export'=>'download'];
        if (isset($query['resourcekey'])) {
            if (!is_string($query['resourcekey']) || !preg_match('/^[A-Za-z0-9_-]{1,180}$/D', $query['resourcekey'])) return null;
            $parameters['resourcekey'] = $query['resourcekey'];
        }
        return 'https://drive.usercontent.google.com/download?'.http_build_query($parameters);
    }

    /** @return array{stream: resource, size: int} */
    public function open(string $source, bool $probe = false): array
    {
        $url = self::driveUrl($source);
        if ($url !== null) {
            return $this->drive ? ($this->drive)($url,$probe) : self::download($url,$probe);
        }

        $path = nu_local_purchase_file($this->config,$source);
        $stream = @fopen($path,'rb');
        $size = $stream ? (fstat($stream)['size'] ?? 0) : 0;
        if (!$stream || $size < 5 || $size > self::MAX_BYTES || fread($stream,5) !== '%PDF-') {
            if ($stream) fclose($stream);
            throw new NuFailure(422,'FILE_UNAVAILABLE','This Exam Summary PDF is unavailable.');
        }
        rewind($stream);
        return ['stream'=>$stream,'size'=>$size];
    }

    private static function download(string $url, bool $probe): array
    {
        if (!function_exists('curl_init') || !($file = tmpfile())) {
            throw new NuFailure(503,'DRIVE_UNAVAILABLE','The website PDF connection is temporarily unavailable.');
        }
        $max = $probe ? 1024 : self::MAX_BYTES;
        try {
            for ($i = 0; $i < 4; $i++) {
                rewind($file);
                ftruncate($file,0);
                $headers = [];
                $bytes = 0;
                $limited = false;
                $curl = curl_init($url);
                $options = [
                    CURLOPT_FOLLOWLOCATION=>false, CURLOPT_PROTOCOLS=>CURLPROTO_HTTPS,
                    CURLOPT_CONNECTTIMEOUT=>4, CURLOPT_TIMEOUT=>$probe ? 8 : 35,
                    CURLOPT_HTTPHEADER=>['Accept: application/pdf','Accept-Encoding: identity'],
                    CURLOPT_HEADERFUNCTION=>static function ($handle, string $line) use (&$headers): int {
                        if (str_starts_with($line,'HTTP/')) $headers = [];
                        elseif (str_contains($line,':')) {
                            [$name,$value] = explode(':',$line,2);
                            $headers[strtolower(trim($name))] = trim($value);
                        }
                        return strlen($line);
                    },
                    CURLOPT_WRITEFUNCTION=>static function ($handle, string $chunk) use ($file,$max,&$bytes,&$limited): int {
                        $keep = min($max-$bytes,strlen($chunk));
                        if ($keep > 0 && fwrite($file,substr($chunk,0,$keep)) !== $keep) return 0;
                        $bytes += $keep;
                        $limited = $keep !== strlen($chunk);
                        return $limited ? 0 : $keep;
                    },
                ];
                if ($probe) $options[CURLOPT_RANGE] = '0-1023';
                curl_setopt_array($curl,$options);
                $ok = curl_exec($curl);
                $status = (int)curl_getinfo($curl,CURLINFO_RESPONSE_CODE);
                curl_close($curl);
                if (in_array($status,[301,302,303,307,308],true)) {
                    $next = $headers['location'] ?? '';
                    $target = parse_url($next);
                    if (!is_array($target) || ($target['scheme']??'')!=='https'
                        || !in_array(strtolower($target['host']??''),self::DRIVE_HOSTS,true)
                        || isset($target['user']) || isset($target['pass']) || isset($target['port'])) break;
                    $url = $next;
                    continue;
                }
                $size = $bytes;
                if ($probe) {
                    if ($status === 206 && preg_match('#^bytes 0-[0-9]+/([0-9]+)$#D',$headers['content-range']??'',$range)) {
                        $size = (int)$range[1];
                    } elseif ($status === 200 && ctype_digit($headers['content-length']??'')) {
                        $size = (int)$headers['content-length'];
                    } elseif ($limited || $status !== 200) {
                        break;
                    }
                }
                rewind($file);
                if (($ok === true || ($probe && $limited)) && ($status === 200 || ($probe && $status === 206))
                    && $size >= 5 && $size <= self::MAX_BYTES && $bytes >= 5 && fread($file,5)==='%PDF-') {
                    rewind($file);
                    return ['stream'=>$file,'size'=>$size];
                }
                break;
            }
        } catch (Throwable $error) {
            fclose($file);
            throw $error;
        }
        fclose($file);
        throw new NuFailure(422,'DRIVE_PDF_UNAVAILABLE','This Drive file cannot currently be downloaded as a PDF.');
    }
}
