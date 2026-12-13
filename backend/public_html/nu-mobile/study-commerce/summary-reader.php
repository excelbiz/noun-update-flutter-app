<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/paper-reader.php';

/** Read the same private Level 2 masters used by the website publisher. */
final class NuSummaryReader
{
    private const PREFIX = 'summary-master:';
    private const MAX_PAGES = 1200;
    private const MAX_BYTES = 50000000;
    private readonly NuMobilePdfRenderer $renderer;

    public function __construct(private readonly array $config)
    {
        $this->renderer=new NuMobilePdfRenderer($config);
    }

    public static function source(string $key): string
    {
        if (!preg_match('/\A([a-f0-9]{48})(?:\.pdf)?\z/',$key,$match)) {
            throw new NuFailure(422,'FILE_UNAVAILABLE','This protected summary has no available master copy.');
        }
        return self::PREFIX.$match[1];
    }

    public static function isPrivate(string $source): bool
    {
        return str_starts_with($source,self::PREFIX);
    }

    private function master(string $source): string
    {
        $key=substr($source,strlen(self::PREFIX));
        if (!self::isPrivate($source) || !preg_match('/\A[a-f0-9]{48}\z/',$key)) {
            throw new NuFailure(404,'FILE_UNAVAILABLE','This protected summary is unavailable.');
        }
        $public=realpath($this->config['root']);
        $storage=$this->config['root'].'/includes/summary-private-storage.php';
        if (!is_readable($storage)) throw new NuFailure(503,'SUMMARY_READER_SETUP','The private summary library could not be opened.');
        require_once $storage;
        $directory=function_exists('nu_summary_private_root')?realpath(nu_summary_private_root().'/masters'):false;
        $path=$directory?realpath($directory.'/'.$key.'.pdf'):false;
        if (!$public||!$directory||!$path||$directory===$public||str_starts_with($directory,$public.DIRECTORY_SEPARATOR)
            ||dirname($path)!==$directory||basename($path)!==$key.'.pdf'||!is_file($path)||!is_readable($path)) {
            throw new NuFailure(422,'FILE_UNAVAILABLE','This protected summary has no available master copy.');
        }
        return $path;
    }

    public function read(string $source, int $account, ?int $page=null, mixed $expected=null): array|string
    {
        $path=$this->master($source);
        $revision=substr(hash('sha256',$source.':'.filemtime($path).':'.filesize($path)),0,16);
        if ($page===null) return ['revision'=>$revision,'pages'=>$this->renderer->count($path,self::MAX_PAGES,self::MAX_BYTES)];
        if ($expected!==$revision) throw new NuFailure(409,'SUMMARY_UPDATED','Reopen the summary to read its current version.');
        $watermark=strtoupper(substr(hash('sha256','noun-summary:'.$account.':'.$source),0,12));
        return $this->renderer->page($path,$page,$watermark,self::MAX_PAGES,self::MAX_BYTES);
    }
}
