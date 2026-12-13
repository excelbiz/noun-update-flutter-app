<?php
declare(strict_types=1);

require_once __DIR__.'/wallet.php';
require_once __DIR__.'/pdfs.php';
require_once __DIR__.'/summary-reader.php';

final class NuCentralExamSummaries
{
    private ?PDO $content=null;
    private ?bool $privateCatalogue=null;
    private readonly NuExamPdfs $pdfs;
    private readonly NuSummaryReader $reader;

    public function __construct(
        private readonly NuStudyWallet $buyer,
        private readonly array $config,
        ?NuExamPdfs $pdfs=null,
        private readonly ?NuWebsiteExamOrders $websiteOrders=null,
    ) {
        $this->pdfs=$pdfs??new NuExamPdfs($config);
        $this->reader=new NuSummaryReader($config);
    }

    private function content(): PDO
    { return $this->content??=nu_connect($this->config['content_db']); }

    private function items(array $ids, bool $verify): array
    {
        $this->privateCatalogue??=(int)$this->content()->query("SELECT COUNT(*) FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='files' AND COLUMN_NAME IN ('storage_type','security_level')")->fetchColumn()===2;
        $columns=$this->privateCatalogue?',storage_type,security_level':'';
        $sql='SELECT id,name,price,file_path'.$columns.' FROM files WHERE id IN ('.implode(',',array_fill(0,count($ids),'?')).') ORDER BY id';
        $s=$this->content()->prepare($sql);
        $s->execute($ids);
        $items=[];
        foreach($s->fetchAll(PDO::FETCH_ASSOC) as $row){
            $private=($row['storage_type']??null)==='private_local' || (int)($row['security_level']??0)>=2;
            $source=$private ? NuSummaryReader::source((string)$row['file_path'])
                : (string)($this->config['exam_summary_local_files'][(int)$row['id']]??$row['file_path']);
            if ($verify) {
                try {
                    if ($private) {
                        $this->reader->read($source,$this->buyer->account);
                    } else {
                        $pdf=$this->pdfs->open($source,true);
                        fclose($pdf['stream']);
                    }
                } catch (NuFailure $e) {
                    if (!in_array($e->reason,['FILE_UNAVAILABLE','DRIVE_PDF_UNAVAILABLE'],true)) throw $e;
                    throw new NuFailure(422,$e->reason,'Exam Summary #'.(int)$row['id'].' has no accessible PDF. Your wallet has not been charged.');
                }
            }
            $items[]=['file_id'=>(int)$row['id'],'name'=>(string)$row['name'],
                'price_kobo'=>nu_money_to_kobo($row['price']),'file_path'=>$source];
        }
        if(count($items)!==count($ids))throw new NuFailure(409,'FILE_UNAVAILABLE','A selected Exam Summary is no longer available.');
        return $items;
    }

    private function totals(array $items): array
    {
        $subtotal=array_sum(array_column($items,'price_kobo'));
        $bps=(int)($this->config['exam_fee_basis_points']??150);
        if($subtotal>200000000||$bps<0||$bps>10000)
            throw new NuFailure(422,'CART_LIMIT','Reduce the size of this order or contact support.');
        $fee=intdiv($subtotal*$bps+5000,10000);
        if($subtotal+$fee>200000000)throw new NuFailure(422,'CART_LIMIT','Reduce the size of this order.');
        return [$subtotal,$fee,$subtotal+$fee];
    }

    private function checkOwned(array $ids): void
    {
        $sql='SELECT id FROM nu_mobile_exam_items WHERE account_id=? AND file_id IN ('
            .implode(',',array_fill(0,count($ids),'?')).') LIMIT 1';
        if($this->buyer->row($sql,[$this->buyer->account,...$ids]))
            throw new NuFailure(409,'ALREADY_OWNED','At least one selected summary is already in My Exam Summaries. Remove it before checking out.');
    }

    public function quote(mixed $raw,int $walletUser): array
    {
        if(!is_array($raw)||!array_is_list($raw)||!$raw||count($raw)>30)
            throw new NuFailure(422,'INVALID_CART','Select between 1 and 30 Exam Summaries.');
        foreach($raw as $id)if(!is_int($id)||$id<1)
            throw new NuFailure(422,'INVALID_CART','Select valid Exam Summaries.');
        $ids=array_values(array_unique($raw));
        $this->buyer->wallet();
        $this->buyer->rate('exam-quote',40);
        $this->checkOwned($ids);
        $this->checkWebsiteOrders($this->items($ids,false));
        $items=$this->items($ids,true);
        [$subtotal,$fee,$total]=$this->totals($items);
        $quote=bin2hex(random_bytes(16));
        $expires=gmdate('Y-m-d H:i:s',time()+600);
        $this->buyer->run('DELETE FROM nu_mobile_exam_quotes WHERE account_id=? AND expires_at<UTC_TIMESTAMP()-INTERVAL 1 DAY',
            [$this->buyer->account]);
        $this->buyer->run('INSERT INTO nu_mobile_exam_quotes(id,account_id,wallet_user_id,items_json,subtotal_minor,fee_minor,total_minor,expires_at)
            VALUES (?,?,?,?,?,?,?,?)',[$quote,$this->buyer->account,$walletUser,json_encode($items,JSON_THROW_ON_ERROR|JSON_INVALID_UTF8_SUBSTITUTE),
                $subtotal,$fee,$total,$expires]);
        return ['quote_id'=>$quote,'items'=>array_map(static function(array $item):array{
            unset($item['file_path']);return $item;
        },$items),'subtotal_kobo'=>$subtotal,'fee_kobo'=>$fee,'total_kobo'=>$total,'expires_at'=>str_replace(' ','T',$expires).'Z'];
    }

    public function purchase(mixed $quote,int $walletUser,string $requestKey): array
    {
        nu_key($requestKey);
        if(!is_string($quote)||!preg_match('/^[a-f0-9]{32}$/D',$quote))
            throw new NuFailure(422,'INVALID_QUOTE','Review your order total before paying.');
        $key='study:exam:'.hash('sha256',$this->buyer->account.':'.$quote);
        $existing=$this->buyer->row("SELECT id FROM nu_cwallet_orders WHERE idempotency_key=? AND service_code='mobile_exam_summary'",[$key]);
        if ($existing) return $this->order((int)$existing['id']);
        $current=$this->buyer->row('SELECT items_json FROM nu_mobile_exam_quotes
            WHERE id=? AND account_id=? AND wallet_user_id=? AND expires_at>UTC_TIMESTAMP()',[$quote,$this->buyer->account,$walletUser]);
        if (!$current) throw new NuFailure(409,'QUOTE_EXPIRED','Review a fresh order total before paying.');
        $ids=array_column(json_decode($current['items_json'],true,32,JSON_THROW_ON_ERROR),'file_id');
        $this->checkWebsiteOrders($this->items($ids,false));
        $validated=$this->items($ids,true);
        $orderId=$this->buyer->purchase(['nu_mobile_exam_quotes','nu_mobile_exam_items'],function(array $wallet)use($quote,$walletUser,$key,$validated){
            $old=$this->buyer->row("SELECT id FROM nu_cwallet_orders WHERE idempotency_key=? AND service_code='mobile_exam_summary'",[$key]);
            if($old)return (int)$old['id'];
            $q=$this->buyer->row('SELECT * FROM nu_mobile_exam_quotes WHERE id=? AND account_id=? AND wallet_user_id=? FOR UPDATE',
                [$quote,$this->buyer->account,$walletUser]);
            if(!$q||$q['expires_at']<=gmdate('Y-m-d H:i:s'))
                throw new NuFailure(409,'QUOTE_EXPIRED','Review a fresh order total before paying.');
            // MySQL's JSON column can serialize object keys in a different
            // order. Compare the actual server-derived fields, in a fixed order.
            $quoted=array_map(static fn(array $row):array=>[
                'file_id'=>(int)$row['file_id'],'name'=>(string)$row['name'],
                'price_kobo'=>(int)$row['price_kobo'],'file_path'=>(string)$row['file_path'],
            ],json_decode($q['items_json'],true,32,JSON_THROW_ON_ERROR));
            $ids=array_column($quoted,'file_id');
            if(!$ids||count($ids)>30)throw new RuntimeException('Exam quote data is invalid.');
            $this->checkOwned($ids);
            $items=$this->items($ids,false);
            [$subtotal,$fee,$total]=$this->totals($items);
            if($items!==$validated||$items!==$quoted||$total!==(int)$q['total_minor']||$fee!==(int)$q['fee_minor'])
                throw new NuFailure(409,'PRICE_CHANGED','This order changed. Review a fresh total before paying.');
            $id=$this->buyer->debit($wallet,'mobile_exam_summary','exam-summaries',$total,$key,'Exam Summaries',
                ['subtotal_kobo'=>$subtotal,'fee_kobo'=>$fee,'quote_id'=>$quote]);
            foreach($items as $item){
                $this->buyer->run('INSERT INTO nu_mobile_exam_items(order_id,account_id,file_id,name,file_path,price_minor)
                    VALUES (?,?,?,?,?,?)',[$id,$this->buyer->account,$item['file_id'],$item['name'],$item['file_path'],$item['price_kobo']]);
            }
            return $id;
        });
        return $this->order($orderId);
    }

    private function checkWebsiteOrders(array $cart): void
    {
        if ($this->websiteOrders?->ownsAny($cart)) {
            throw new NuFailure(409,'ALREADY_OWNED','A selected summary is already in Website Purchases. Remove it before checking out.');
        }
    }

    public function listOrders(): array
    {
        $rows=$this->buyer->run("SELECT o.id,o.order_reference AS reference,o.amount_minor AS total_kobo,o.created_at
            FROM nu_cwallet_orders o WHERE o.service_code='mobile_exam_summary' AND o.status='fulfilled'
            AND EXISTS(SELECT 1 FROM nu_mobile_exam_items i WHERE i.order_id=o.id AND i.account_id=?)
            ORDER BY o.id DESC LIMIT 100",[$this->buyer->account])->fetchAll(PDO::FETCH_ASSOC);
        return ['items'=>array_map(static fn(array $r)=>['id'=>(int)$r['id'],'reference'=>$r['reference'],
            'total_kobo'=>(int)$r['total_kobo'],'created_at'=>$r['created_at']],$rows)];
    }

    public function order(int $id): array
    {
        $order=$this->buyer->row("SELECT o.id,o.order_reference AS reference,o.amount_minor AS total_kobo,o.created_at
            FROM nu_cwallet_orders o WHERE o.id=? AND o.service_code='mobile_exam_summary' AND o.status='fulfilled'
            AND EXISTS(SELECT 1 FROM nu_mobile_exam_items i WHERE i.order_id=o.id AND i.account_id=?)",
            [$id,$this->buyer->account]);
        if(!$order)throw new NuFailure(404,'ORDER_NOT_FOUND','This order is not in your account.');
        $items=$this->buyer->run('SELECT id,file_id,name,file_path,price_minor AS price_kobo FROM nu_mobile_exam_items
            WHERE order_id=? AND account_id=? ORDER BY id',[$id,$this->buyer->account])->fetchAll(PDO::FETCH_ASSOC);
        $order['id']=(int)$order['id'];
        $order['total_kobo']=(int)$order['total_kobo'];
        $order['items']=array_map(static fn(array $r)=>['id'=>(int)$r['id'],'file_id'=>(int)$r['file_id'],
            'name'=>$r['name'],'price_kobo'=>(int)$r['price_kobo'],
            'reader_path'=>NuSummaryReader::isPrivate($r['file_path'])?'/downloads/'.$r['id']:null],$items);
        return $order;
    }

    private function ownedFile(int $id): array
    {
        $row=$this->buyer->row("SELECT i.file_id,i.file_path FROM nu_mobile_exam_items i JOIN nu_cwallet_orders o ON o.id=i.order_id
            WHERE i.id=? AND i.account_id=? AND o.service_code='mobile_exam_summary' AND o.status='fulfilled'",
            [$id,$this->buyer->account]);
        if(!$row)throw new NuFailure(404,'FILE_NOT_OWNED','This summary is not in your account.');
        return $row;
    }

    public function read(int $id, ?int $page=null, mixed $revision=null): array|string
    {
        $row=$this->ownedFile($id);
        return $this->reader->read($row['file_path'],$this->buyer->account,$page,$revision);
    }

    public function document(int $id, bool $probe = false): array
    {
        $row=$this->ownedFile($id);
        if (NuSummaryReader::isPrivate($row['file_path'])) {
            throw new NuFailure(409,'SUMMARY_READER_ONLY','Open this protected summary in the latest NOUN Update reader.');
        }
        try {
            return $this->pdfs->open($row['file_path'],$probe);
        } catch (NuFailure $e) {
            $mapping=$this->config['exam_summary_local_files'][(int)$row['file_id']]??null;
            if (!is_string($mapping)||$mapping===$row['file_path']||!in_array($e->reason,['FILE_UNAVAILABLE','DRIVE_PDF_UNAVAILABLE'],true)) throw $e;
            return $this->pdfs->open($mapping,$probe);
        }
    }
}
