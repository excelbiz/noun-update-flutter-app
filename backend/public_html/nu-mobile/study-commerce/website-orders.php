<?php
declare(strict_types=1);

require_once __DIR__.'/wallet.php';
require_once __DIR__.'/pdfs.php';
require_once __DIR__.'/summary-reader.php';

/** The paid orders displayed by the website's My Account page. */
final class NuWebsiteExamOrders
{
    private readonly NuExamPdfs $pdfs;
    private readonly NuSummaryReader $reader;

    public function __construct(private PDO $db, private string $verifiedEmail, array $config)
    {
        $this->pdfs=new NuExamPdfs($config);
        $this->reader=new NuSummaryReader($config);
    }

    private function rows(?int $orderId=null): array
    {
        $statement=$this->db->prepare('SELECT id,purchased_files FROM orders WHERE LOWER(customer_email)=LOWER(?)
            AND amount_paid>0'.($orderId===null?' ORDER BY id DESC LIMIT 150':' AND id=? LIMIT 1'));
        $statement->execute($orderId===null?[$this->verifiedEmail]:[$this->verifiedEmail,$orderId]);
        return $statement->fetchAll(PDO::FETCH_ASSOC);
    }

    private function files(array $row): array
    {
        $items=json_decode((string)$row['purchased_files'],true);
        if (!is_array($items)) return [];
        $result=[];
        foreach (array_values(array_slice($items,0,100)) as $index=>$item) {
            if (!is_array($item) || !is_string($item['file_path']??null) || trim($item['file_path'])==='') continue;
            $path=$item['file_path'];
            if (($item['storage_type']??null)==='private_local' || (int)($item['security_level']??0)>=2
                || preg_match('/\A[a-f0-9]{48}(?:\.pdf)?\z/',$path)) {
                try { $path=NuSummaryReader::source($path); }
                catch (NuFailure) { continue; }
            }
            $result[$index+1]=['name'=>mb_substr((string)($item['file_name']??'Exam Summary'),0,180),
                'file_id'=>(int)($item['file_id']??0),'file_path'=>$path];
        }
        return $result;
    }

    public function catalogue(): array
    {
        $files=[];
        foreach ($this->rows() as $row) {
            foreach ($this->files($row) as $index=>$file) {
                $base='/exam-summaries/website/'.(int)$row['id'].'/'.$index;
                $access=NuSummaryReader::isPrivate($file['file_path'])?['reader_path'=>$base]:['pdf_path'=>$base.'/pdf'];
                $files[]=['name'=>$file['name'],'order_id'=>(int)$row['id']]+$access;
                if (count($files)>=150) return $files;
            }
        }
        return $files;
    }

    public function ownsAny(array $cart): bool
    {
        $paths=array_column($cart,'file_path');
        $ids=array_column($cart,'file_id');
        try { $orders=$this->rows(); }
        catch (PDOException $error) {
            if ($error->getCode()==='42S02') return false;
            throw $error;
        }
        foreach ($orders as $row) {
            foreach ($this->files($row) as $file) {
                if (($file['file_id']>0 && in_array($file['file_id'],$ids,true))
                    || in_array($file['file_path'],$paths,true)) return true;
            }
        }
        return false;
    }

    private function ownedFile(int $order, int $index): array
    {
        $row=$this->rows($order)[0]??null;
        $file=$row===null?null:($this->files($row)[$index]??null);
        if (!$file) throw new NuFailure(404,'ORDER_FILE_MISSING','This purchase is unavailable for your account.');
        return $file;
    }

    public function read(int $order, int $index, int $account, ?int $page, mixed $revision): array|string
    {
        return $this->reader->read($this->ownedFile($order,$index)['file_path'],$account,$page,$revision);
    }

    public function document(int $order, int $index): array
    {
        $file=$this->ownedFile($order,$index);
        if (NuSummaryReader::isPrivate($file['file_path'])) {
            throw new NuFailure(409,'SUMMARY_READER_ONLY','Open this protected summary in the latest NOUN Update reader.');
        }
        return $this->pdfs->open($file['file_path']);
    }
}
