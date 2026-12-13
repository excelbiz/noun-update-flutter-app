<?php
declare(strict_types=1);

require_once __DIR__.'/wallet.php';

final class NuMobileFunding
{
    private const HOSTS = [
        'squad' => ['squadco.com'],
        'monnify' => ['monnify.com'],
        'flutterwave' => ['flutterwave.com'],
        'paystack' => ['paystack.com', 'paystack.co'],
    ];

    public function __construct(private NuStudyWallet $wallet, private WalletFundingService $funding) {}

    public function methods(): array
    {
        $this->wallet->wallet();
        $ready = $this->wallet->checkoutReady(['nu_mobile_funding_requests','wallet_payment_intents']);
        $items = [];
        if ($ready) {
            foreach ($this->funding->liveGateways() as $method) {
                $code = $method['code'] ?? '';
                if (!isset(self::HOSTS[$code])) continue;
                $items[] = ['code'=>$code, 'name'=>(string)$method['name'], 'label'=>(string)$method['label']];
            }
        }
        return ['items'=>$items, 'minimum_kobo'=>WalletFundingService::MIN_AMOUNT_MINOR,
            'maximum_kobo'=>WalletFundingService::MAX_AMOUNT_MINOR];
    }

    private static function checkoutAllowed(string $provider, string $url): bool
    {
        $parts = parse_url($url);
        if (!is_array($parts) || ($parts['scheme']??null)!=='https' || isset($parts['user'])
            || isset($parts['pass']) || ($parts['port']??443)!==443 || strlen($url)>1000) return false;
        $host = strtolower((string)($parts['host']??''));
        foreach (self::HOSTS[$provider]??[] as $domain) {
            if ($host===$domain || str_ends_with($host,'.'.$domain)) return true;
        }
        return false;
    }

    public function initialize(array $account, array $body, string $requestKey): array
    {
        nu_key($requestKey);
        $provider = $body['provider']??null;
        $amount = $body['amount_kobo']??null;
        if (!is_string($provider) || !isset(self::HOSTS[$provider]) || !is_int($amount)
            || $amount<WalletFundingService::MIN_AMOUNT_MINOR || $amount>WalletFundingService::MAX_AMOUNT_MINOR) {
            throw new NuFailure(422,'INVALID_FUNDING','Choose a payment method and enter an amount within the displayed limits.');
        }
        $methods = array_column($this->methods()['items'],'code');
        $uid = $this->wallet->walletUser;
        $previous = $this->wallet->purchase(['nu_mobile_funding_requests','wallet_payment_intents'],
            function () use ($uid,$requestKey,$provider,$amount,$methods): ?array {
                $row=$this->wallet->row('SELECT * FROM nu_mobile_funding_requests WHERE wallet_user_id=? AND request_key=?',[$uid,$requestKey]);
                if ($row) return $row;
                if (!in_array($provider,$methods,true)) throw new NuFailure(409,'GATEWAY_UNAVAILABLE','Choose an available payment method.');
                $pending=$this->wallet->row("SELECT r.request_key FROM nu_mobile_funding_requests r
                    LEFT JOIN wallet_payment_intents i ON CAST(i.intent_reference AS BINARY)=CAST(r.intent_reference AS BINARY)
                        AND i.wallet_user_id=r.wallet_user_id
                    WHERE r.wallet_user_id=? AND r.created_at>NOW()-INTERVAL 40 MINUTE
                    AND (i.status IS NULL OR i.status IN ('created','initialized','pending','paid')) LIMIT 1",[$uid]);
                if ($pending) throw new NuFailure(409,'FUNDING_PENDING','Recheck your existing wallet payment before starting another.');
                $this->wallet->run('INSERT INTO nu_mobile_funding_requests(wallet_user_id,request_key,provider,amount_minor) VALUES(?,?,?,?)',
                    [$uid,$requestKey,$provider,$amount]);
                return null;
            });
        if ($previous) {
            if ($previous['provider']!==$provider || (int)$previous['amount_minor']!==$amount) {
                throw new NuFailure(409,'FUNDING_CHANGED','This payment was started with a different amount or provider.');
            }
            if (!$previous['intent_reference']) return $this->recover($requestKey);
            return $this->status($previous['intent_reference']);
        }
        try {
            $result=$this->funding->initialize($account,$uid,$provider,$amount,null,['mobile_request_key'=>$requestKey]);
            $ref=(string)($result['intent_reference']??'');
            $url=(string)($result['checkout_url']??'');
            if (!preg_match('/\A[A-Za-z0-9_-]{8,100}\z/',$ref) || !self::checkoutAllowed($provider,$url)) {
                throw new RuntimeException('Unexpected provider checkout result.');
            }
            $this->wallet->run('UPDATE nu_mobile_funding_requests SET intent_reference=?,checkout_url=? WHERE wallet_user_id=? AND request_key=?',
                [$ref,$url,$uid,$requestKey]);
            return $this->status($ref);
        } catch (Throwable $error) {
            error_log('[MOBILE FUNDING] Initialization requires recheck: '.get_class($error).' '.$error->getCode());
            return $this->recover($requestKey);
        }
    }

    private function recover(string $requestKey): array
    {
        $uid=$this->wallet->walletUser;
        $row=$this->wallet->row("SELECT intent_reference FROM wallet_payment_intents
            WHERE wallet_user_id=? AND purpose='wallet_funding'
            AND JSON_UNQUOTE(JSON_EXTRACT(metadata_json,'$.mobile_request_key'))=? ORDER BY id DESC LIMIT 1",[$uid,$requestKey]);
        if (!$row) throw new NuFailure(409,'FUNDING_PENDING','The provider response could not be confirmed. Recheck the same payment.');
        $ref=$row['intent_reference'];
        $this->wallet->run('UPDATE nu_mobile_funding_requests SET intent_reference=? WHERE wallet_user_id=? AND request_key=?',[$ref,$uid,$requestKey]);
        return $this->status($ref);
    }

    public function status(string $reference): array
    {
        $row=$this->wallet->row("SELECT i.intent_reference,i.provider,i.status,i.credited_at,
            i.expires_at<=NOW() AS expired,r.checkout_url FROM wallet_payment_intents i
            LEFT JOIN nu_mobile_funding_requests r ON CAST(r.intent_reference AS BINARY)=CAST(i.intent_reference AS BINARY)
                AND r.wallet_user_id=i.wallet_user_id
            WHERE i.intent_reference=? AND i.wallet_user_id=? AND i.purpose='wallet_funding' AND i.currency='NGN'",
            [$reference,$this->wallet->walletUser]);
        if (!$row) throw new NuFailure(404,'FUNDING_NOT_FOUND','This wallet payment is unavailable.');
        // The provider-verified website flow alone sets credited_at and writes the wallet ledger.
        $status=$row['status']==='credited' && !$row['credited_at'] ? 'pending' : $row['status'];
        if ((int)$row['expired']===1 && in_array($status,['created','initialized'],true)) $status='expired';
        $url=(string)($row['checkout_url']??'');
        return ['reference'=>$reference,'status'=>$status,'provider'=>$row['provider'],
            'authorization_url'=>in_array($status,['initialized','pending'],true) && (int)$row['expired']!==1
                && self::checkoutAllowed($row['provider'],$url)?$url:null];
    }
}
