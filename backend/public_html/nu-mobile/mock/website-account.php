<?php
declare(strict_types=1);

require_once __DIR__.'/course-registration.php';

/** The website's existing account, wallet, and semester activation. */
final class NuMockWebsiteAccount
{
    private bool $resolved=false;
    private ?int $mockUserId=null;

    public function __construct(
        private readonly PDO $central,
        private readonly PDO $bank,
        private readonly array $account,
        private readonly int $walletUser,
        private readonly ?string $verifiedEmail,
        private readonly string $root,
    ) {}

    private function email(): string
    {
        $email=strtolower(trim((string)($this->account['email'] ?? $this->verifiedEmail ?? '')));
        return filter_var($email,FILTER_VALIDATE_EMAIL) ? $email : '';
    }

    public function identity(): ?int
    {
        if ($this->resolved) return $this->mockUserId;
        try {
            $statement=$this->central->prepare('SELECT account_id,wallet_user_id,mock_user_id,linked_email
                FROM nu_mock_wallet_links WHERE account_id=? LIMIT 2');
            $statement->execute([(int)$this->account['id']]);
            $links=$statement->fetchAll(PDO::FETCH_ASSOC);
        } catch (PDOException $error) {
            if ($error->getCode()!=='42S02') throw $error;
            $links=[];
        }
        $this->resolved=true;
        $email=$this->email();
        if ($links) {
            if (count($links)!==1 || $email==='' || !hash_equals($email,strtolower(trim((string)$links[0]['linked_email'])))
                || ($this->walletUser>0 && (int)$links[0]['wallet_user_id']!==$this->walletUser)) return null;
            $user=$this->bank->prepare('SELECT id FROM mock_users WHERE id=? AND LOWER(TRIM(email))=? LIMIT 1');
            $user->execute([(int)$links[0]['mock_user_id'],$email]);
            return $this->mockUserId=(int)$user->fetchColumn() ?: null;
        }
        if ($this->verifiedEmail===null) return null;
        $user=$this->bank->prepare('SELECT id FROM mock_users WHERE LOWER(TRIM(email))=LOWER(?) LIMIT 2');
        $user->execute([$this->verifiedEmail]);
        $ids=$user->fetchAll(PDO::FETCH_COLUMN);
        if (count($ids)!==1) return null;
        try {
            $owner=$this->central->prepare('SELECT account_id FROM nu_mock_wallet_links WHERE mock_user_id=? LIMIT 1');
            $owner->execute([(int)$ids[0]]);
            if ($owner->fetchColumn()!==false) return null;
        } catch (PDOException $error) {
            if ($error->getCode()!=='42S02') throw $error;
        }
        return $this->mockUserId=(int)$ids[0];
    }

    public function requireIdentity(): int
    {
        return $this->identity() ?? throw new NuMockFailure(403,'MOCK_LINK_REQUIRED','Connect your existing website Mock account to continue.');
    }

    private function adapter(): void
    {
        $path=$this->root.'/includes/mock-wallet-adapter.php';
        if (!is_readable($path)) throw new NuMockFailure(503,'MOCK_ADAPTER_SETUP','The website Mock wallet service is temporarily unavailable.');
        require_once $path;
        if (!function_exists('nu_mock_payment_context') || !function_exists('nu_mock_purchase_wallet') || !function_exists('nu_mock_link_accounts')) {
            throw new NuMockFailure(503,'MOCK_ADAPTER_SETUP','The website Mock wallet service is temporarily unavailable.');
        }
    }

    public function connect(mixed $password): void
    {
        if ($this->identity()!==null) return;
        $email=$this->email();
        if (!is_string($password) || $password==='' || strlen($password)>4096 || $email==='') {
            throw new NuMockFailure(422,'MOCK_LINK_INPUT','Enter the password for your website Mock account.');
        }
        $this->adapter();
        $statement=$this->bank->prepare('SELECT id,password FROM mock_users WHERE LOWER(TRIM(email))=? LIMIT 2');
        $statement->execute([$email]);
        $matches=$statement->fetchAll(PDO::FETCH_ASSOC);
        $hash=count($matches)===1 ? (string)$matches[0]['password'] : '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2uheWG/igi.';
        if (!password_verify($password,$hash) || count($matches)!==1) {
            throw new NuMockFailure(403,'MOCK_LINK_FAILED','Check the website Mock password and the email on your NOUN Update account.');
        }
        $id=(int)$matches[0]['id'];
        try {
            $walletUser=$this->walletUser>0 ? $this->walletUser : nu_auth_wallet_user_id($this->account);
            nu_mock_link_accounts($this->bank,$this->account,$walletUser,$id);
        } catch (Throwable $error) {
            error_log('[MOBILE MOCK] Website account link failed: '.get_class($error));
            throw new NuMockFailure(409,'MOCK_LINK_CONFLICT','This Mock account could not be linked. Contact NOUN Update support.');
        }
        $this->mockUserId=$id;
    }

    public function paymentOptions(): array
    {
        $default=['price_kobo'=>150000,'wallet_enabled'=>false,'balance_kobo'=>null];
        if (($id=$this->identity())===null) return $default;
        try {
            $this->adapter();
            return nu_mobile_mock_payment_options($this->bank,$id);
        } catch (Throwable $error) {
            error_log('[MOBILE MOCK] Website activation settings unavailable: '.get_class($error));
            return $default;
        }
    }

    public function activate(mixed $semester,mixed $price): array
    {
        if (!is_string($semester) || $semester==='' || !is_int($price) || $price<1) {
            throw new NuMockFailure(422,'MOCK_ACTIVATION_QUOTE','Review the current semester and activation price.');
        }
        $id=$this->requireIdentity();
        $this->adapter();
        return nu_mobile_mock_wallet_activate($this->central,$this->bank,$id,$semester,$price);
    }
}

function nu_mobile_mock_payment_options(PDO $bank,int $userId): array
{
    $context=nu_mock_payment_context($bank,$userId);
    return ['price_kobo'=>(int)($context['price_minor'] ?? 150000),
        'wallet_enabled'=>!empty($context['linked']) && !empty($context['wallet_enabled']),
        'balance_kobo'=>isset($context['balance_minor']) ? (int)$context['balance_minor'] : null];
}

/** Serialise web and app confirmations and reuse the website's debit and fulfilment. */
function nu_mobile_mock_wallet_activate(PDO $central, PDO $bank, int $userId,
    ?string $expectedSemester, ?int $expectedPrice, string $intendedCourses=''): array
{
    $lock='nu_mock_activate_'.$userId;
    $statement=$bank->prepare('SELECT GET_LOCK(?,5)');
    $statement->execute([$lock]);
    if ((int)$statement->fetchColumn()!==1) {
        throw new NuMockFailure(409,'MOCK_PAYMENT_BUSY','An activation is in progress. Refresh your Mock dashboard shortly.');
    }
    $statement->closeCursor();
    try {
        $semester=nu_mock_current_semester($bank);
        if ($expectedSemester!==null && $expectedSemester!==$semester) {
            throw new NuMockFailure(409,'MOCK_SEMESTER_CHANGED','The Mock semester changed. Refresh your dashboard.');
        }
        if (nu_mock_is_premium(nu_mock_user($bank,$userId),$semester)) {
            return ['success'=>true,'already_active'=>true,'semester'=>$semester,'message'=>'Mock e-Exam is active for '.$semester.'.'];
        }
        $context=nu_mock_payment_context($bank,$userId);
        $price=(int)($context['price_minor'] ?? 0);
        $walletUser=(int)($context['wallet_user_id'] ?? 0);
        if (empty($context['linked']) || empty($context['wallet_enabled']) || $price<1 || $walletUser<1) {
            throw new NuMockFailure(503,'MOCK_PAYMENT_UNAVAILABLE','Mock wallet activation is temporarily unavailable.');
        }
        if ($expectedPrice!==null && $expectedPrice!==$price) {
            throw new NuMockFailure(409,'PRICE_CHANGED','The Mock activation price changed. Review the new price.');
        }
        // Reuse a debit after a timeout. Start another payment only after a confirmed refund.
        $refunds=$central->prepare("SELECT COUNT(*) FROM nu_mock_wallet_deliveries
            WHERE wallet_user_id=? AND mock_user_id=? AND semester_id=? AND status='refunded'");
        $refunds->execute([$walletUser,$userId,$semester]);
        $requestKey=substr(hash('sha256','mock-semester:'.$walletUser.':'.$userId.':'.$semester.':'.(int)$refunds->fetchColumn()),0,32);
        $result=nu_mock_purchase_wallet($bank,$userId,$requestKey,$intendedCourses);
        if (empty($result['success'])) throw new NuMockFailure(409,'MOCK_PAYMENT_PENDING','Refresh your Mock dashboard to check the activation.');
        return $result+['success'=>true,'semester'=>$semester,'already_active'=>!empty($result['already_active']),
            'balance_kobo'=>isset($result['balance_minor']) ? (int)$result['balance_minor'] : null,
            'order_reference'=>$result['order_reference'] ?? null,'message'=>'Mock e-Exam is active for '.$semester.'.'];
    } catch (NuMockFailure $error) {
        throw $error;
    } catch (Throwable $error) {
        error_log('[MOBILE MOCK] Website wallet activation failed: '.get_class($error).' '.$error->getCode());
        if (stripos($error->getMessage(),'insufficient wallet balance')!==false) {
            throw new NuMockFailure(402,'INSUFFICIENT_BALANCE','Add funds to your Central Wallet to activate Mock e-Exam.');
        }
        throw new NuMockFailure(409,'MOCK_PAYMENT_PENDING','Activation could not be confirmed. Refresh Mock and check your wallet before trying again.');
    } finally {
        try {
            $release=$bank->prepare('SELECT RELEASE_LOCK(?)');
            $release->execute([$lock]);
            $release->closeCursor();
        } catch (PDOException $error) {
            error_log('[MOBILE MOCK] Activation lock release failed: '.$error->getCode());
        }
    }
}
