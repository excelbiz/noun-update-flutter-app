<?php
declare(strict_types=1);

final class NuMobilePaperReader
{
    public function __construct(private string $python) {}

    public function available(): bool
    {
        return str_starts_with($this->python,'/') && is_executable($this->python)
            && function_exists('proc_open') && function_exists('ppq_path');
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
        if (!is_string($file) || !is_file($file) || !is_readable($file)) {
            throw new NuFailure(503,'PAPER_READER_SETUP','The protected paper is unavailable.');
        }
        $watermark=strtoupper(substr(hash('sha256','noun-paper:'.$walletUser.':'.$paper['id']),0,12));
        $process=proc_open([$this->python,__DIR__.'/render-paper.py',$file,(string)$number,$watermark],
            [0=>['file','/dev/null','r'],1=>['pipe','w'],2=>['file','/dev/null','a']],$pipes);
        if (!is_resource($process)) throw new NuFailure(503,'PAPER_READER_SETUP','The protected reader could not open this page.');
        $image='';
        $deadline=microtime(true)+9;
        stream_set_blocking($pipes[1],false);
        try {
            while (!feof($pipes[1]) && strlen($image)<1600000) {
                $read=[$pipes[1]];
                $write=$except=null;
                if (microtime(true)>=$deadline) break;
                if (stream_select($read,$write,$except,0,150000)>0) $image.=fread($pipes[1],65536);
            }
        } finally {
            $complete=feof($pipes[1]);
            fclose($pipes[1]);
            if (!$complete) proc_terminate($process,9);
            proc_close($process);
        }
        if (!$complete || strlen($image)>=1600000 || !str_starts_with($image,"\xff\xd8\xff") || !str_ends_with($image,"\xff\xd9")) {
            throw new NuFailure(503,'PAPER_READER_SETUP','The protected reader could not open this page.');
        }
        return $image;
    }
}
