<?php
declare(strict_types=1);

/** Generates bounded watermarked images from server-approved PDF paths. */
final class NuMobilePdfRenderer
{
    private string|false|null $websitePython=null;

    public function __construct(private readonly array $config) {}

    private static function executable(mixed $path): bool
    {
        return is_string($path) && str_starts_with($path,'/') && is_executable($path);
    }

    private function websitePython(): string|false
    {
        if ($this->websitePython!==null) return $this->websitePython;
        $this->websitePython=false;
        $root=$this->config['root']??null;
        if (!is_string($root) || $root==='') return false;
        $helper=$root.'/includes/summary-private-storage.php';
        if (!is_readable($helper)) return false;
        try {
            require_once $helper;
            if (function_exists('nu_summary_private_config')) {
                $python=nu_summary_private_config()['python']??null;
                if (is_string($python)) $this->websitePython=$python;
            }
        } catch (Throwable $error) {
            error_log('[MOBILE PDF] Website renderer configuration unavailable: '.get_class($error));
        }
        return $this->websitePython;
    }

    private function interpreters(): Generator
    {
        $seen=[];
        foreach (['study_pdf_python','premium_paper_python'] as $setting) {
            $python=$this->config[$setting]??null;
            if (!self::executable($python) || isset($seen[$python])) continue;
            $seen[$python]=true;
            yield $python;
        }
        $python=$this->websitePython();
        if (self::executable($python) && !isset($seen[$python])) yield $python;
    }

    public function available(): bool
    {
        return function_exists('proc_open') && $this->interpreters()->valid();
    }

    public function count(string $file, int $maxPages, int $maxBytes): int
    {
        return $this->pageCount($file,0,'',$maxPages,$maxBytes);
    }

    public function checkFirstPage(string $file, int $maxPages, int $maxBytes): int
    {
        return $this->pageCount($file,-1,'000000000000',$maxPages,$maxBytes);
    }

    private function pageCount(string $file,int $mode,string $reference,int $maxPages,int $maxBytes): int
    {
        return (int)$this->run($file,$mode,$reference,$maxPages,$maxBytes,48,static function (string $output) use($maxPages): bool {
            $count=filter_var(trim($output),FILTER_VALIDATE_INT);
            return $count!==false && $count>=1 && $count<=$maxPages;
        });
    }

    public function page(string $file, int $page, string $watermark, int $maxPages, int $maxBytes): string
    {
        if ($page<1 || $page>$maxPages) throw new NuFailure(404,'READER_PAGE_MISSING','This page is unavailable.');
        return $this->run($file,$page,$watermark,$maxPages,$maxBytes,1600000,
            static fn(string $image):bool=>str_starts_with($image,"\xff\xd8\xff") && str_ends_with($image,"\xff\xd9"));
    }

    private static function unavailable(): NuFailure
    {
        return new NuFailure(503,'READER_SETUP','The in-app reader could not open this document.');
    }

    private function run(string $file, int $page, string $watermark, int $maxPages, int $maxBytes, int $limit, Closure $valid): string
    {
        if (!is_file($file) || !is_readable($file)) throw self::unavailable();
        if (!function_exists('proc_open')) throw new NuFailure(503,'READER_PROCESS_DISABLED','The server cannot start the protected PDF reader. In Power Space, ask the administrator to check PHP process access.');
        $deadline=microtime(true)+14;
        $versions=iterator_to_array($this->interpreters(),false);
        if (!$versions) throw new NuFailure(503,'READER_PYTHON_MISSING','The protected PDF reader needs a working Python executable. Check the reader configuration in Power Space.');
        $reason=null;
        $missingPackage=false;
        foreach ($versions as $index=>$python) {
            $now=microtime(true);
            if ($now>=$deadline) break;
            $command=[$python,__DIR__.'/render-paper.py',$file,(string)$page,$watermark,(string)$maxPages,(string)$maxBytes];
            $output=$this->runInterpreter($command,$limit,$index<count($versions)-1?min($now+5,$deadline):$deadline);
            if ($output!==null && $valid($output)) return $output;
            if (in_array($output,['NU_READER_PASSWORD','NU_READER_LIMIT','NU_READER_DOCUMENT'],true)) $reason=$output;
            if ($output==='NU_READER_DEPENDENCY') $missingPackage=true;
        }
        if ($reason==='NU_READER_PASSWORD') throw new NuFailure(422,'READER_MASTER_PASSWORD','The private master PDF needs to be replaced with the original copy that opens without a password.');
        if ($reason==='NU_READER_LIMIT') throw new NuFailure(422,'READER_FILE_LIMIT','This PDF exceeds the protected reader’s page or file-size limit.');
        if ($reason==='NU_READER_DOCUMENT') throw new NuFailure(422,'READER_DOCUMENT','The private PDF could not be read. Check the original master in Power Space.');
        if ($missingPackage) throw new NuFailure(503,'READER_DEPENDENCY','The server’s protected PDF reader needs PyMuPDF in its configured Python environment.');
        error_log('[MOBILE PDF] No configured website interpreter produced a valid reader page or page count.');
        throw self::unavailable();
    }

    private function runInterpreter(array $command, int $limit, float $deadline): ?string
    {
        $process=proc_open($command,
            [0=>['file','/dev/null','r'],1=>['pipe','w'],2=>['file','/dev/null','a']],$pipes);
        if (!is_resource($process)) return null;
        $output='';
        stream_set_blocking($pipes[1],false);
        try {
            while (!feof($pipes[1]) && strlen($output)<$limit && microtime(true)<$deadline) {
                $read=[$pipes[1]];
                $write=$except=null;
                if (stream_select($read,$write,$except,0,150000)>0) $output.=fread($pipes[1],65536);
            }
        } finally {
            $complete=feof($pipes[1]);
            fclose($pipes[1]);
            if (!$complete) proc_terminate($process,9);
            proc_close($process);
        }
        return $complete && strlen($output)<$limit?$output:null;
    }
}

final class NuMobilePaperReader
{
    private readonly NuMobilePdfRenderer $renderer;

    public function __construct(array $config)
    {
        $this->renderer=new NuMobilePdfRenderer($config);
    }

    public function available(): bool
    {
        return $this->renderer->available() && function_exists('ppq_path');
    }

    public function page(array $paper, int $number, int $walletUser): string
    {
        if (!$this->available()) throw new NuFailure(503,'PAPER_READER_SETUP','The protected reader is temporarily unavailable.');
        if ($number<1 || $number>(int)$paper['page_count'] || $number>40) {
            throw new NuFailure(404,'PAPER_PAGE_MISSING','This paper page is unavailable.');
        }
        $key=(string)($paper['safe_key']??'');
        if (!preg_match('/\A[a-f0-9]{48}\z/',$key)) throw new NuFailure(503,'PAPER_READER_SETUP','The protected paper is unavailable.');
        $file=ppq_path('clean',$key);
        if (!is_string($file)) throw new NuFailure(503,'PAPER_READER_SETUP','The protected paper is unavailable.');
        $watermark=strtoupper(substr(hash('sha256','noun-paper:'.$walletUser.':'.$paper['id']),0,12));
        return $this->renderer->page($file,$number,$watermark,40,10485760);
    }
}

function nu_mobile_reader_image(string $image): never
{
    header('Cache-Control: private, no-store');
    header('Content-Type: image/jpeg');
    header('Content-Length: '.strlen($image));
    echo $image;
    exit;
}
