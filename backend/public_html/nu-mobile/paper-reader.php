<?php
declare(strict_types=1);

/** Generates bounded watermarked images from server-approved PDF paths. */
final class NuMobilePdfRenderer
{
    private readonly string $python;

    public function __construct(array $config)
    {
        $this->python=(string)($config['study_pdf_python']??$config['premium_paper_python']??'');
    }

    public function available(): bool
    {
        return str_starts_with($this->python,'/') && is_executable($this->python) && function_exists('proc_open');
    }

    public function count(string $file, int $maxPages, int $maxBytes): int
    {
        $count=filter_var(trim($this->run($file,0,'',$maxPages,$maxBytes,40)),FILTER_VALIDATE_INT);
        if ($count===false || $count<1 || $count>$maxPages) throw self::unavailable();
        return $count;
    }

    public function page(string $file, int $page, string $watermark, int $maxPages, int $maxBytes): string
    {
        if ($page<1 || $page>$maxPages) throw new NuFailure(404,'READER_PAGE_MISSING','This page is unavailable.');
        $image=$this->run($file,$page,$watermark,$maxPages,$maxBytes,1600000);
        if (!str_starts_with($image,"\xff\xd8\xff") || !str_ends_with($image,"\xff\xd9")) throw self::unavailable();
        return $image;
    }

    private static function unavailable(): NuFailure
    {
        return new NuFailure(503,'READER_SETUP','The in-app reader could not open this document.');
    }

    private function run(string $file, int $page, string $watermark, int $maxPages, int $maxBytes, int $limit): string
    {
        if (!$this->available() || !is_file($file) || !is_readable($file)) throw self::unavailable();
        $process=proc_open([$this->python,__DIR__.'/render-paper.py',$file,(string)$page,$watermark,(string)$maxPages,(string)$maxBytes],
            [0=>['file','/dev/null','r'],1=>['pipe','w'],2=>['file','/dev/null','a']],$pipes);
        if (!is_resource($process)) throw self::unavailable();
        $output='';
        $deadline=microtime(true)+12;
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
        if (!$complete || strlen($output)>=$limit) throw self::unavailable();
        return $output;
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
