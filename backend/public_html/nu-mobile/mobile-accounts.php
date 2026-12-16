<?php
declare(strict_types=1);

require_once __DIR__.'/study-commerce/wallet.php';

final class NuMobileAccounts
{
    public function __construct(private readonly PDO $db) {}

    private function run(string $sql,array $params=[]): PDOStatement
    {
        $statement=$this->db->prepare($sql);
        $statement->execute($params);
        return $statement;
    }

    public function referralStatus(int $account): array
    {
        $code=$this->run('SELECT code FROM nu_mobile_referral_codes WHERE account_id=?',[$account])->fetchColumn();
        if (!$code) {
            for ($attempt=0;$attempt<3&&!$code;$attempt++) {
                $this->run('INSERT IGNORE INTO nu_mobile_referral_codes(account_id,code) VALUES(?,?)',
                    [$account,strtoupper(bin2hex(random_bytes(6)))]);
                $code=$this->run('SELECT code FROM nu_mobile_referral_codes WHERE account_id=?',[$account])->fetchColumn();
            }
            if (!$code) throw new RuntimeException('Referral identifier could not be allocated.');
        }
        $submitted=$this->run('SELECT status FROM nu_mobile_referrals WHERE invited_id=?',[$account])->fetchColumn();
        $history=$this->run('SELECT status,reward_minor,wallet_reference,created_at FROM nu_mobile_referrals
            WHERE inviter_id=? ORDER BY created_at DESC LIMIT 30',[$account])->fetchAll(PDO::FETCH_ASSOC);
        $counts=$this->run("SELECT COUNT(*) invites, COALESCE(SUM(IF(status='credited',reward_minor,0)),0) earned_minor
            FROM nu_mobile_referrals WHERE inviter_id=?",[$account])->fetch(PDO::FETCH_ASSOC);
        return ['code'=>$code,'claimed'=>$submitted?:null,'invite_count'=>(int)$counts['invites'],
            'earned_kobo'=>(int)$counts['earned_minor'],'history'=>$history];
    }

    public function claim(int $account,mixed $input): array
    {
        $code=is_string($input)?strtoupper(trim($input)):'';
        if (!preg_match('/\A[A-F0-9]{12}\z/D',$code)) {
            throw new NuFailure(422,'REFERRAL_CODE','Enter the 12-character invite code.');
        }
        $inviter=(int)$this->run('SELECT account_id FROM nu_mobile_referral_codes WHERE code=?',[$code])->fetchColumn();
        if (!$inviter || $inviter===$account) throw new NuFailure(422,'REFERRAL_CODE','Use a valid code from another student.');
        $created=$this->run('SELECT 1 FROM nu_accounts WHERE id=? AND created_at>=NOW()-INTERVAL 7 DAY',[$account])->fetchColumn();
        if (!$created) throw new NuFailure(422,'REFERRAL_WINDOW','Enter an invite code within seven days of creating your account.');
        $this->run('INSERT INTO nu_mobile_referrals(invited_id,inviter_id) VALUES(?,?)
            ON DUPLICATE KEY UPDATE invited_id=invited_id',[$account,$inviter]);
        $owner=(int)$this->run('SELECT inviter_id FROM nu_mobile_referrals WHERE invited_id=?',[$account])->fetchColumn();
        if ($owner!==$inviter) throw new NuFailure(409,'REFERRAL_CLAIMED','An invitation is already attached to your account.');
        return $this->referralStatus($account);
    }

    public function deletionStatus(int $account): ?array
    {
        return $this->run('SELECT status,created_at FROM nu_mobile_deletion_requests WHERE account_id=?',[$account])->fetch(PDO::FETCH_ASSOC)?:null;
    }

    public function requestDeletion(int $account): array
    {
        $this->run('INSERT INTO nu_mobile_deletion_requests(account_id) VALUES(?)
            ON DUPLICATE KEY UPDATE account_id=account_id',[$account]);
        return $this->deletionStatus($account)??throw new RuntimeException('Deletion request was not saved.');
    }

    public function reviewDeletion(int $account,int $admin,string $action): void
    {
        $status=match($action) {
            'processing'=>'processing',
            'completed'=>'completed',
            default=>throw new InvalidArgumentException('Invalid deletion status.'),
        };
        $required=$status==='completed'?'processing':'requested';
        $result=$this->run('UPDATE nu_mobile_deletion_requests SET status=?,reviewed_by=? WHERE account_id=? AND status=?',
            [$status,$admin,$account,$required]);
        if (!$result->rowCount()) throw new NuFailure(409,'DELETION_STATE','This request has already changed. Refresh the list.');
    }

    public function declineReferral(int $invited,int $admin): void
    {
        $result=$this->run("UPDATE nu_mobile_referrals SET status='declined',reviewed_by=? WHERE invited_id=? AND status='pending'",[$admin,$invited]);
        if (!$result->rowCount()) throw new NuFailure(409,'REFERRAL_STATE','This referral has already been reviewed.');
    }

    public function approveReferral(PDO $walletDb,int $invited,int $admin,mixed $input): string
    {
        // Save the reviewed amount before calling a wallet that may use a separate database.
        $this->db->beginTransaction();
        try {
            $row=$this->run('SELECT * FROM nu_mobile_referrals WHERE invited_id=? FOR UPDATE',[$invited])->fetch(PDO::FETCH_ASSOC);
            if (!$row || $row['status']==='declined') throw new NuFailure(409,'REFERRAL_STATE','This referral is unavailable.');
            if ($row['status']==='credited') {
                $this->db->commit();
                return (string)$row['wallet_reference'];
            }
            $inviter=(int)$row['inviter_id'];
            $identities=$this->run("SELECT a.id,l.wallet_user_id FROM nu_accounts a
                JOIN nu_account_wallet_links l ON l.account_id=a.id
                WHERE a.id IN (?,?) AND a.email_verified_at IS NOT NULL AND a.status='active'",
                [$inviter,$invited])->fetchAll(PDO::FETCH_KEY_PAIR);
            $walletId=(int)($identities[$inviter]??0);
            $invitedWallet=(int)($identities[$invited]??0);
            if ($walletId<1 || $invitedWallet<1 || $walletId===$invitedWallet) {
                throw new NuFailure(409,'REFERRAL_VERIFICATION','Both students need verified, active accounts and separate linked wallets.');
            }
            if ($row['status']==='pending') {
                $amount=nu_money_to_kobo($input);
                if ($amount<1 || $amount>1000000) throw new NuFailure(422,'REFERRAL_AMOUNT','Enter the approved reward amount in naira, up to ₦10,000.');
                $this->run("UPDATE nu_mobile_referrals SET status='approved',reward_minor=?,reviewed_by=? WHERE invited_id=?",
                    [$amount,$admin,$invited]);
            } else {
                $amount=(int)$row['reward_minor'];
            }
            $this->db->commit();
        } catch (Throwable $error) {
            if ($this->db->inTransaction()) $this->db->rollBack();
            throw $error;
        }

        $wallet=new NuStudyWallet($walletDb,$inviter,$walletId);
        $reference=$wallet->purchase([],fn(array $balance): string =>
            $this->creditReferral($wallet,$balance,$invited,$amount,$admin));
        $this->run("UPDATE nu_mobile_referrals SET status='credited',wallet_reference=? WHERE invited_id=? AND status='approved'",
            [$reference,$invited]);
        return $reference;
    }

    private function creditReferral(NuStudyWallet $wallet,array $balance,int $invited,int $amount,int $admin): string
    {
        $key='mobile-referral:'.$invited;
        $prior=$wallet->row('SELECT ledger_reference,wallet_user_id,amount_minor,service_code FROM nu_cwallet_ledger WHERE idempotency_key=?',[$key]);
        if ($prior) {
            if ((int)$prior['wallet_user_id']!==$wallet->walletUser || (int)$prior['amount_minor']!==$amount
                || $prior['service_code']!=='mobile_referral') throw new RuntimeException('Referral wallet credit does not match its approval.');
            return (string)$prior['ledger_reference'];
        }
        $before=(int)$balance['balance_minor'];
        $after=$before+$amount;
        $reference='NUR-'.strtoupper(bin2hex(random_bytes(12)));
        $update=$wallet->run('UPDATE nu_cwallet_accounts SET balance_minor=?,updated_at=UTC_TIMESTAMP() WHERE id=? AND balance_minor=?',
            [$after,$balance['id'],$before]);
        if ($update->rowCount()!==1) throw new RuntimeException('Referral wallet balance update failed.');
        $wallet->run("INSERT INTO nu_cwallet_ledger(wallet_account_id,wallet_user_id,ledger_reference,entry_type,amount_minor,
            currency,balance_before_minor,balance_after_minor,service_code,service_reference,idempotency_key,description,metadata_json,created_at)
            VALUES (?,?,?,'credit',?,'NGN',?,?,?,?,?,?,?,UTC_TIMESTAMP())",
            [$balance['id'],$wallet->walletUser,$reference,$amount,$before,$after,'mobile_referral',(string)$invited,
                $key,'Approved NOUN Update referral reward',json_encode(['reviewed_by'=>$admin],JSON_THROW_ON_ERROR)]);
        return $reference;
    }

    public function pendingReferrals(): array
    {
        return $this->run("SELECT r.*,a.email_verified_at inviter_verified,b.email_verified_at invited_verified
            FROM nu_mobile_referrals r JOIN nu_accounts a ON a.id=r.inviter_id JOIN nu_accounts b ON b.id=r.invited_id
            WHERE r.status IN ('pending','approved') ORDER BY r.created_at LIMIT 80")->fetchAll(PDO::FETCH_ASSOC);
    }

    public function pendingDeletions(): array
    {
        return $this->run("SELECT d.*,a.email FROM nu_mobile_deletion_requests d
            LEFT JOIN nu_accounts a ON a.id=d.account_id WHERE d.status IN ('requested','processing')
            ORDER BY d.created_at LIMIT 80")->fetchAll(PDO::FETCH_ASSOC);
    }
}
