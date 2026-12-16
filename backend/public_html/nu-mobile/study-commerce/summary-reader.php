<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/paper-reader.php';

/** Read the same private Level 2 masters used by the website publisher. */
final class NuSummaryReader
{
    private const PREFIX = 'summary-master:';
    private const MAX_PAGES = 1200;
    private const MAX_BYTES = 50 * 1024 * 1024;
    private readonly NuMobilePdfRenderer $renderer;

    public function __construct(private readonly array $config)
    {
        $this->renderer=new NuMobilePdfRenderer($config);
    }

    public static function source(string $key): string
    {
        return self::reference($key) ?? throw new NuFailure(422,'SUMMARY_MASTER_REFERENCE',
            'The catalogue entry is missing its private master PDF reference.');
    }

    public static function reference(string $value): ?string
    {
        return preg_match('~\A(?:summary-master:|masters/)?([a-f0-9]{48})(?:\.pdf)?\z~i',trim($value),$match)
            ? self::PREFIX.strtolower($match[1]) : null;
    }

    public static function protectedRecord(array $row): bool
    {
        return strtolower(trim((string)($row['storage_type']??'')))==='private_local'
            || (int)($row['security_level']??0)>=2 || self::reference((string)($row['file_path']??''))!==null;
    }

    public static function isPrivate(string $source): bool
    {
        return str_starts_with($source,self::PREFIX);
    }

    public function catalogueSource(string $path): string
    {
        $canonical=self::reference($path);
        if ($canonical!==null) return $canonical;
        $path=trim($path);
        if (preg_match('~\A/(?:[^\x00-\x1f\x7f/]+/)+([a-f0-9]{48})\.pdf\z~',$path,$match)
            && realpath(dirname($path))===$this->masterDirectory()) {
            return self::source($match[1]);
        }
        return self::source($path);
    }

    private function masterDirectory(): string
    {
        $public=realpath($this->config['root']);
        $storage=$this->config['root'].'/includes/summary-private-storage.php';
        if (!is_readable($storage)) throw new NuFailure(503,'SUMMARY_READER_SETUP','The private summary library could not be opened.');
        try {
            require_once $storage;
            $directory=function_exists('nu_summary_private_root')?realpath(nu_summary_private_root().'/masters'):false;
        } catch (Throwable $error) {
            error_log('[MOBILE SUMMARY] Private storage setup failed: '.get_class($error));
            throw new NuFailure(503,'SUMMARY_READER_SETUP','The private summary library could not be opened.');
        }
        if (!$public||!$directory||!is_dir($directory)||$directory===$public||str_starts_with($directory,$public.DIRECTORY_SEPARATOR)) {
            throw new NuFailure(503,'SUMMARY_READER_SETUP','The private summary master directory is unavailable.');
        }
        return $directory;
    }

    private function master(string $source): string
    {
        $key=substr($source,strlen(self::PREFIX));
        if (!self::isPrivate($source) || !preg_match('/\A[a-f0-9]{48}\z/',$key)) {
            throw new NuFailure(404,'FILE_UNAVAILABLE','This protected summary is unavailable.');
        }
        $directory=$this->masterDirectory();
        $path=realpath($directory.'/'.$key.'.pdf');
        if (!$path||dirname($path)!==$directory||basename($path)!==$key.'.pdf'||!is_file($path)||!is_readable($path)) {
            throw new NuFailure(422,'SUMMARY_MASTER_MISSING','The private master PDF is missing or unreadable.');
        }
        return $path;
    }

    public function read(string $source, int $account, ?int $page=null, mixed $expected=null): array|string
    {
        $path=$this->master($source);
        $revision=substr(hash('sha256',$source.':'.filemtime($path).':'.filesize($path)),0,16);
        if ($page===null) return $this->renderer->describe($path,self::MAX_PAGES,self::MAX_BYTES)
            +['revision'=>$revision,'downloadable'=>true];
        if ($expected!==$revision) throw new NuFailure(409,'SUMMARY_UPDATED','Reopen the summary to read its current version.');
        $watermark=strtoupper(substr(hash('sha256','noun-summary:'.$account.':'.$source),0,12));
        return ($_GET['format']??null)==='interactive'
            ? $this->renderer->interactive($path,$page,$watermark,self::MAX_PAGES,self::MAX_BYTES)
            : $this->renderer->page($path,$page,$watermark,self::MAX_PAGES,self::MAX_BYTES);
    }

    public function check(string $source): int
    {
        return $this->renderer->checkFirstPage($this->master($source),self::MAX_PAGES,self::MAX_BYTES);
    }

    public function readPurchase(string $saved, array $current, int $account, ?int $page, mixed $expected): array|string
    {
        return $this->withPurchasedMaster($saved,$current,fn(string $source)=>$this->read($source,$account,$page,$expected));
    }

    public function searchPurchase(string $saved,array $current,array $body): array
    {
        return $this->withPurchasedMaster($saved,$current,function(string $source) use($body): array {
            $path=$this->master($source);
            $revision=substr(hash('sha256',$source.':'.filemtime($path).':'.filesize($path)),0,16);
            if (($body['revision']??null)!==$revision) {
                throw new NuFailure(409,'SUMMARY_UPDATED','Reopen the summary to search its current version.');
            }
            return $this->renderer->search($path,self::MAX_PAGES,self::MAX_BYTES,$body);
        });
    }

    public function exportPurchase(string $saved,array $current,int $account,string $password): array
    {
        return $this->withPurchasedMaster($saved,$current,function(string $source)use($account,$password):array {
            $watermark=strtoupper(substr(hash('sha256','noun-summary:'.$account.':'.$source),0,12));
            return $this->renderer->encryptedCopy($this->master($source),$watermark,$password,self::MAX_PAGES,self::MAX_BYTES);
        });
    }

    private function withPurchasedMaster(string $saved,array $current,Closure $use): array|string
    {
        try {
            return $use($saved);
        } catch (NuFailure $error) {
            if (!in_array($error->reason,['SUMMARY_MASTER_MISSING','READER_MASTER_PASSWORD','READER_DOCUMENT'],true)
                || !self::protectedRecord($current)) throw $error;
            $replacement=$this->catalogueSource((string)$current['file_path']);
            if ($replacement===$saved) throw $error;
            return $use($replacement);
        }
    }
}
