<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/core.php';

/** Fulfilment records and money use the same PDO transaction. */
final class NuStudyWallet
{
    public function __construct(
        private readonly PDO $db,
        public readonly int $account,
        private readonly int $walletUser,
    ) {}

    public function run(string $sql, array $args=[]): PDOStatement
    {
        $s=$this->db->prepare($sql);
        $s->execute($args);
        return $s;
    }

    public function row(string $sql, array $args=[]): ?array
    {
        return $this->run($sql,$args)->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    public function rate(string $scope, int $limit): void
    {
        $window=intdiv(time(),600);
        $this->run('INSERT INTO nu_mobile_study_rate(account_id,scope,window_id,hits)
            VALUES (?,?,?,1) ON DUPLICATE KEY UPDATE hits=IF(window_id=VALUES(window_id),hits+1,1),
            window_id=VALUES(window_id)',[$this->account,$scope,$window]);
        $count=(int)$this->run('SELECT hits FROM nu_mobile_study_rate WHERE account_id=? AND scope=?',
            [$this->account,$scope])->fetchColumn();
        if($count>$limit) throw new NuFailure(429,'STUDY_LIMIT','Too many requests. Please try again in a few minutes.');
    }

    public function wallet(bool $lock=false): array
    {
        if($this->walletUser<1) throw new NuFailure(409,'WALLET_LINK_REQUIRED','Link your central wallet before making a purchase.');
        $row=$this->row("SELECT a.id,a.balance_minor FROM nu_cwallet_accounts a
            JOIN nu_cwallet_users u ON u.id=a.wallet_user_id WHERE a.wallet_user_id=?
            AND a.currency='NGN' AND a.status='active' AND u.status='active' LIMIT 1"
            .($lock?' FOR UPDATE':''),[$this->walletUser]);
        if(!$row) throw new NuFailure(409,'WALLET_UNAVAILABLE','Your wallet is not ready for purchases. No money has been deducted.');
        return $row;
    }

    public function checkoutReady(array $fulfilmentTables): bool
    {
        foreach(array_merge(['nu_cwallet_accounts','nu_cwallet_users','nu_cwallet_orders','nu_cwallet_ledger'],$fulfilmentTables) as $table){
            $row=$this->row('SELECT ENGINE FROM information_schema.TABLES WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME=?',[$table]);
            if(strtoupper((string)($row['ENGINE']??''))!=='INNODB') return false;
        }
        return true;
    }

    public function purchase(array $fulfilmentTables, callable $work): mixed
    {
        if(!$this->checkoutReady($fulfilmentTables)) {
            throw new NuFailure(503,'STUDY_CHECKOUT_SETUP','Study checkout is not ready on this server. No money has been deducted.');
        }
        $this->db->beginTransaction();
        try{
            $result=$work($this->wallet(true));
            $this->db->commit();
            return $result;
        }catch(Throwable $e){
            if($this->db->inTransaction())$this->db->rollBack();
            throw $e;
        }
    }

    public function debit(array $wallet,string $service,string $product,int $amount,string $key,string $label,array $details=[]): int
    {
        if(!$this->db->inTransaction()||$amount<0)throw new LogicException('A study payment must be part of a fulfilment transaction.');
        $before=(int)$wallet['balance_minor'];
        if($before<$amount)throw new NuFailure(402,'INSUFFICIENT_BALANCE','Your central wallet balance is too low for this purchase.');
        $after=$before-$amount;
        $reference='NUS-'.strtoupper(bin2hex(random_bytes(12)));
        $metadata=json_encode(['account_id'=>$this->account]+$details,JSON_THROW_ON_ERROR|JSON_INVALID_UTF8_SUBSTITUTE);
        $this->run("INSERT INTO nu_cwallet_orders
            (order_reference,wallet_user_id,wallet_account_id,service_code,product_code,amount_minor,currency,payment_source,status,idempotency_key,metadata_json,created_at,updated_at,paid_at,fulfilled_at)
            VALUES (?,?,?,?,?,?,'NGN','wallet','fulfilled',?,?,UTC_TIMESTAMP(),UTC_TIMESTAMP(),UTC_TIMESTAMP(),UTC_TIMESTAMP())",
            [$reference,$this->walletUser,$wallet['id'],$service,$product,$amount,$key,$metadata]);
        $order=(int)$this->db->lastInsertId();
        if($amount>0){
            $change=$this->run('UPDATE nu_cwallet_accounts SET balance_minor=?,updated_at=UTC_TIMESTAMP()
                WHERE id=? AND balance_minor=?',[$after,$wallet['id'],$before]);
            if($change->rowCount()!==1)throw new RuntimeException('Study purchase balance update failed.');
            $this->run("INSERT INTO nu_cwallet_ledger (wallet_account_id,wallet_user_id,ledger_reference,entry_type,amount_minor,
                currency,balance_before_minor,balance_after_minor,service_code,service_reference,payment_provider,payment_reference,
                idempotency_key,description,metadata_json,created_at)
                VALUES (?,?,?,'debit',?,'NGN',?,?,?,?,NULL,NULL,?,?,?,UTC_TIMESTAMP())",
                [$wallet['id'],$this->walletUser,'NUL-'.$reference,$amount,$before,$after,$service,$reference,'study:'.$reference,$label,$metadata]);
        }
        return $order;
    }

    public function courseAccess(string $code): bool
    {
        return $this->row('SELECT order_id FROM nu_mobile_course_access WHERE account_id=? AND course_code=?',[$this->account,$code])!==null;
    }

    public function unlockCourse(string $code,int $amount,int $confirmed): bool
    {
        return $this->purchase(['nu_mobile_course_access'],function(array $wallet)use($code,$amount,$confirmed){
            if($this->courseAccess($code))return false;
            if($amount!==$confirmed)throw new NuFailure(409,'PRICE_CHANGED','The Smart Course Summary price changed. Review it before paying.');
            $id=$this->debit($wallet,'mobile_course_summary',$code,$amount,
                'study:course:'.hash('sha256',$this->account.':'.$code),'Course Summary · '.$code);
            $this->run('INSERT INTO nu_mobile_course_access(account_id,course_code,order_id) VALUES (?,?,?)',[$this->account,$code,$id]);
            return true;
        });
    }

    public function progress(string $code,string $hash,string $version): int
    {
        return (int)($this->row('SELECT last_revealed_section FROM nu_mobile_course_progress
            WHERE account_id=? AND course_code=? AND source_hash=? AND prompt_version=?',
            [$this->account,$code,$hash,$version])['last_revealed_section']??-1);
    }

    public function reveal(string $code,string $hash,string $version,int $index): int
    {
        $this->run('INSERT INTO nu_mobile_course_progress(account_id,course_code,source_hash,prompt_version,last_revealed_section)
            VALUES (?,?,?,?,?) ON DUPLICATE KEY UPDATE last_revealed_section=GREATEST(last_revealed_section,VALUES(last_revealed_section))',
            [$this->account,$code,$hash,$version,$index]);
        return $this->progress($code,$hash,$version);
    }
}
