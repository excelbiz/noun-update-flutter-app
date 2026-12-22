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

    public function encryptedCopy(string $file, string $watermark, string $password, int $maxPages, int $maxBytes): array
    {
        return $this->run($file,-2,$watermark,$maxPages,$maxBytes,54*1024*1024,
            static fn(string $value):bool=>str_starts_with($value,'%PDF-'),$password);
    }

    public function describe(string $file,int $maxPages,int $maxBytes): array
    {
        return $this->metadata($file,0,'',$maxPages,$maxBytes,['mode'=>'contents']);
    }

    public function interactive(string $file,int $page,string $watermark,int $maxPages,int $maxBytes): array
    {
        return $this->metadata($file,$page,$watermark,$maxPages,$maxBytes,[
            'mode'=>'interactive',
            'lite'=>($_GET['quality']??null)==='lite',
        ]);
    }

    public function search(string $file,int $maxPages,int $maxBytes,array $body): array
    {
        $query=$body['query']??null;
        $first=$body['first_page']??1;
        if (!is_string($query) || strlen($query)>256 || !is_int($first) || $first<1 || $first>$maxPages) {
            throw new NuFailure(422,'READER_SEARCH','Enter a short phrase to find in the document.');
        }
        $query=trim($query);
        if (mb_strlen($query)<2 || mb_strlen($query)>64 || preg_match('/[\x00-\x1f\x7f]/',$query)) {
            throw new NuFailure(422,'READER_SEARCH','Enter between 2 and 64 characters to search.');
        }
        return $this->metadata($file,0,'',$maxPages,$maxBytes,['mode'=>'search','query'=>$query,'first'=>$first]);
    }

    private function metadata(string $file,int $page,string $watermark,int $maxPages,int $maxBytes,array $options): array
    {
        if ($page<0 || $page>$maxPages) throw new NuFailure(404,'READER_PAGE_MISSING','This page is unavailable.');
        $result=$this->run($file,$page,$watermark,$maxPages,$maxBytes,2150000,
            static fn(string $output):bool=>str_starts_with($output,'{'),null,$options);
        $data=json_decode($result,true,16,JSON_THROW_ON_ERROR);
        if (!is_array($data)) throw self::unavailable();
        return $data;
    }

    private static function unavailable(): NuFailure
    {
        return new NuFailure(503,'READER_SETUP','The in-app reader could not open this document.');
    }

    private function run(string $file, int $page, string $watermark, int $maxPages, int $maxBytes, int $limit, Closure $valid, ?string $exportPassword=null, array $options=[]): string|array
    {
        if (!is_file($file) || !is_readable($file)) throw self::unavailable();
        if (!function_exists('proc_open')) throw new NuFailure(503,'READER_PROCESS_DISABLED','The server cannot start the protected PDF reader. In Power Space, ask the administrator to check PHP process access.');
        $deadline=microtime(true)+($exportPassword===null?14:40);
        $versions=iterator_to_array($this->interpreters(),false);
        if (!$versions) throw new NuFailure(503,'READER_PYTHON_MISSING','The protected PDF reader needs a working Python executable. Check the reader configuration in Power Space.');
        $reason=null;
        $missingPackage=false;
        $key=pathinfo($file,PATHINFO_FILENAME);
        $passwords=$this->config['study_pdf_master_passwords']??[];
        $sourcePassword=is_array($passwords)&&preg_match('/\A[a-f0-9]{48}\z/',$key) ? ($passwords[$key]??'') : '';
        $input=json_encode(['master'=>is_string($sourcePassword)&&strlen($sourcePassword)<=127?$sourcePassword:'',
            'export'=>$exportPassword,'reader'=>$options],JSON_THROW_ON_ERROR);
        foreach ($versions as $index=>$python) {
            $now=microtime(true);
            if ($now>=$deadline) break;
            $command=[$python,__DIR__.'/render-paper.py',$file,(string)$page,$watermark,(string)$maxPages,(string)$maxBytes];
            $result=$this->runInterpreter($command,$input,$limit,
                $index<count($versions)-1 && $exportPassword===null?min($now+5,$deadline):$deadline);
            if ($result===null) continue;
            $output=$exportPassword===null?stream_get_contents($result['stream']):fread($result['stream'],48);
            if (is_string($output) && $valid($output)) {
                if ($exportPassword!==null) {
                    rewind($result['stream']);
                    return $result;
                }
                fclose($result['stream']);
                return $output;
            }
            fclose($result['stream']);
            if (in_array($output,['NU_READER_PASSWORD','NU_READER_LIMIT','NU_READER_DOCUMENT'],true)) $reason=$output;
            if ($output==='NU_READER_DEPENDENCY') $missingPackage=true;
        }
        if ($reason==='NU_READER_PASSWORD') throw new NuFailure(422,'READER_MASTER_PASSWORD','The private PDF master is locked. Ask NOUN Update support to check the publisher copy.');
        if ($reason==='NU_READER_LIMIT') throw new NuFailure(422,'READER_FILE_LIMIT','This PDF exceeds the protected reader’s page or file-size limit.');
        if ($reason==='NU_READER_DOCUMENT') throw new NuFailure(422,'READER_DOCUMENT','The private PDF could not be read. Check the original master in Power Space.');
        if ($missingPackage) throw new NuFailure(503,'READER_DEPENDENCY','The server’s protected PDF reader needs PyMuPDF in its configured Python environment.');
        error_log('[MOBILE PDF] No configured website interpreter produced a valid reader page or page count.');
        throw self::unavailable();
    }

    private function runInterpreter(array $command, string $input, int $limit, float $deadline): ?array
    {
        $output=fopen('php://temp/maxmemory:2097152','w+b');
        if (!is_resource($output)) return null;
        $process=proc_open($command,
            [0=>['pipe','r'],1=>['pipe','w'],2=>['file','/dev/null','a']],$pipes);
        if (!is_resource($process)) {
            fclose($output);
            return null;
        }
        fwrite($pipes[0],$input);
        fclose($pipes[0]);
        $size=0;
        stream_set_blocking($pipes[1],false);
        try {
            while (!feof($pipes[1]) && $size<$limit && microtime(true)<$deadline) {
                $read=[$pipes[1]];
                $write=$except=null;
                if (stream_select($read,$write,$except,0,150000)>0) {
                    $chunk=fread($pipes[1],65536);
                    if ($chunk===false || fwrite($output,$chunk)!==strlen($chunk)) break;
                    $size+=strlen($chunk);
                }
            }
        } finally {
            $complete=feof($pipes[1]);
            fclose($pipes[1]);
            if (!$complete) proc_terminate($process,9);
            proc_close($process);
        }
        if (!$complete || $size>=$limit) {
            fclose($output);
            return null;
        }
        rewind($output);
        return ['stream'=>$output,'size'=>$size];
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

    private function source(array $paper): string
    {
        if (!$this->available()) throw new NuFailure(503,'PAPER_READER_SETUP','The protected reader is temporarily unavailable.');
        $key=(string)($paper['safe_key']??'');
        if (!preg_match('/\A[a-f0-9]{48}\z/',$key)) throw new NuFailure(503,'PAPER_READER_SETUP','The protected paper is unavailable.');
        $file=ppq_path('clean',$key);
        if (!is_string($file) || !is_file($file) || !is_readable($file)) {
            throw new NuFailure(503,'PAPER_MASTER_MISSING','The clean practice paper needs to be restored in Premium Papers.');
        }
        return $file;
    }

    public function open(array $paper): array
    {
        $file=$this->source($paper);
        return $this->renderer->describe($file,40,10485760)+['revision'=>$this->revision($file,$paper)];
    }

    private function revision(string $file,array $paper): string
    {
        return substr(hash('sha256',$paper['safe_key'].':'.filemtime($file).':'.filesize($file)),0,16);
    }

    private function checkedSource(array $paper,?string $expected): string
    {
        $file=$this->source($paper);
        if ($expected!==null && !hash_equals($this->revision($file,$paper),$expected)) {
            throw new NuFailure(409,'PAPER_CHANGED','This paper changed. Reopen it to read the current copy.');
        }
        return $file;
    }

    public function page(array $paper, int $number, int $walletUser, ?string $expected=null, bool $interactive=false): string|array
    {
        $file=$this->checkedSource($paper,$expected);
        $watermark=strtoupper(substr(hash('sha256','noun-paper:'.$walletUser.':'.$paper['id']),0,12));
        return $interactive
            ? $this->renderer->interactive($file,$number,$watermark,40,10485760)
            : $this->renderer->page($file,$number,$watermark,40,10485760);
    }

    public function search(array $paper,array $body): array
    {
        $revision=$body['revision']??null;
        if (!is_string($revision)) throw new NuFailure(409,'PAPER_CHANGED','Reopen this paper to use search.');
        return $this->renderer->search($this->checkedSource($paper,$revision),40,10485760,$body);
    }

    public function export(array $paper,int $walletUser,string $password): array
    {
        $watermark=strtoupper(substr(hash('sha256','noun-paper:'.$walletUser.':'.$paper['id']),0,12));
        return $this->renderer->encryptedCopy($this->source($paper),$watermark,$password,40,10485760);
    }
}

function nu_mobile_pdf_password(array $body): string
{
    $input=$body['matric_number']??null;
    if (!is_string($input) || strlen($input)>40) {
        throw new NuFailure(422,'INVALID_PDF_PASSWORD','Enter your NOUN matric number for the downloaded PDF.');
    }
    $matric=strtoupper((string)preg_replace('/[\s\/-]+/','',trim($input)));
    if (!preg_match('/\ANOUN?[0-9]{8,14}\z/D',$matric)) {
        throw new NuFailure(422,'INVALID_PDF_PASSWORD','Enter a valid NOUN matric number for the downloaded PDF.');
    }
    return $matric;
}

function nu_mobile_send_encrypted_pdf(array $file): never
{
    $stream=$file['stream'];
    $size=$file['size'];
    $invalid=new NuFailure(502,'PDF_EXPORT_INVALID','The server could not prepare a complete protected PDF. Please try again.');
    try {
        if ($size<11 || !rewind($stream) || fread($stream,5)!=='%PDF-') throw $invalid;
        if (fseek($stream,-min($size,1024),SEEK_END)!==0) throw $invalid;
        $tail=stream_get_contents($stream);
        if (!is_string($tail) || !preg_match('/%%EOF[\x00\x09\x0a\x0c\x0d\x20]*\z/',$tail)) throw $invalid;
        rewind($stream);
        $hash=hash_init('sha256');
        if (hash_update_stream($hash,$stream)!==$size || !rewind($stream)) throw $invalid;

        // Website includes or PHP's output handlers can emit bytes before the PDF body.
        @ini_set('zlib.output_compression','0');
        while (ob_get_level()>0 && (ob_get_status()['flags']&PHP_OUTPUT_HANDLER_REMOVABLE)) {
            if (!ob_end_clean()) break;
        }
        if (headers_sent() || (ob_get_length()>0 && !@ob_clean())) throw $invalid;
        header('Cache-Control: private, no-store, no-transform');
        header('Content-Type: application/pdf');
        header('Content-Disposition: attachment; filename="NOUN-Update-protected.pdf"');
        header('Content-Length: '.$size);
        header('X-Noun-Pdf-Sha256: '.hash_final($hash));
        if (fpassthru($stream)!==$size) error_log('[MOBILE PDF] Protected export interrupted.');
    } finally {
        fclose($stream);
    }
    exit;
}

function nu_mobile_reader_image(string $image): never
{
    header('Cache-Control: private, no-store, no-transform');
    if (($_GET['format']??null)==='json') {
        header('Content-Type: application/json; charset=utf-8');
        echo json_encode(['data'=>['jpeg'=>base64_encode($image)]],JSON_THROW_ON_ERROR);
        exit;
    }
    header('Content-Type: image/jpeg');
    header('Content-Length: '.strlen($image));
    echo $image;
    exit;
}
