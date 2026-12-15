<?php
declare(strict_types=1);

final class NuMobileSupport
{
    private const DEFAULT_NUMBER = '2349166272869';
    private const TOPICS = ['general','technical','wallet','materials','summaries','papers','mock','tma','account','suggestions'];

    public function __construct(private readonly PDO $pdo) {}

    public static function settings(array $input): array
    {
        $number = $input['whatsapp_number'] ?? self::DEFAULT_NUMBER;
        if (!is_string($number) || !preg_match('/\A[1-9][0-9]{7,14}\z/', $number)) {
            throw new InvalidArgumentException('Enter the WhatsApp number in international digits only.');
        }
        $data = ['whatsapp_number'=>$number];
        foreach (['support_hours','response_time'] as $key) {
            $value = $input[$key] ?? '';
            if (!is_string($value) || mb_strlen($value) > 120 || preg_match('/[\x00-\x1F\x7F<>]/', $value)) {
                throw new InvalidArgumentException('Enter a short, plain-text support availability description.');
            }
            $data[$key] = trim($value) !== '' ? trim($value) : null;
        }
        return $data;
    }

    public function config(): array
    {
        try {
            $json = $this->pdo->query('SELECT features_json FROM nu_mobile_configuration WHERE id=1')->fetchColumn();
            $values = json_decode((string)$json, true);
            if (is_array($values['app_support'] ?? null)) return self::settings($values['app_support']);
        } catch (PDOException $error) {
            if ($error->getCode() !== '42S02') throw $error;
        } catch (InvalidArgumentException) {
            // Older or manually edited configuration can fall back to the official contact.
        }
        return self::settings([]);
    }

    public function initiate(int $account, array $input): array
    {
        $reference = $input['reference'] ?? null;
        $category = $input['category'] ?? null;
        $screen = $input['screen'] ?? null;
        $version = $input['version'] ?? null;
        if ($account < 1 || !is_string($reference) || !preg_match('/\ANU-APP-[A-F0-9]{16}\z/', $reference)
            || !in_array($category,self::TOPICS,true)
            || !is_string($screen) || !preg_match('/\A[A-Za-z][a-zA-Z0-9_]{1,46}\z/', $screen)
            || !is_string($version) || !preg_match('/\A[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\z/', $version)) {
            throw new InvalidArgumentException('Choose a valid mobile support reference.');
        }
        $this->pdo->beginTransaction();
        try {
            $lock = $this->pdo->prepare('SELECT id FROM nu_accounts WHERE id=? FOR UPDATE');
            $lock->execute([$account]);
            if (!$lock->fetchColumn()) throw new InvalidArgumentException('Sign in to record this request.');
            $prior = $this->pdo->prepare('SELECT account_id FROM nu_mobile_support_events WHERE reference=?');
            $prior->execute([$reference]);
            $owner = $prior->fetchColumn();
            if ($owner !== false && (int)$owner !== $account) {
                throw new InvalidArgumentException('Open a fresh support request.');
            }
            if ($owner === false) {
                $limit = $this->pdo->prepare('SELECT COUNT(*) FROM nu_mobile_support_events
                    WHERE account_id=? AND initiated_at > UTC_TIMESTAMP() - INTERVAL 1 HOUR');
                $limit->execute([$account]);
                if ((int)$limit->fetchColumn() >= 12) {
                    $this->pdo->rollBack();
                    return ['recorded'=>false, 'status'=>'rate_limited'];
                }
                $this->pdo->prepare('INSERT INTO nu_mobile_support_events
                    (reference,account_id,category,screen,app_version,initiated_at) VALUES (?,?,?,?,?,UTC_TIMESTAMP())')
                    ->execute([$reference,$account,$category,$screen,$version]);
            }
            $this->pdo->commit();
            return ['reference'=>$reference,'source'=>'mobile_app','status'=>'initiated'];
        } catch (Throwable $error) {
            if ($this->pdo->inTransaction()) $this->pdo->rollBack();
            if ($error instanceof PDOException && $error->getCode() === '42S02') {
                return ['recorded'=>false,'status'=>'storage_pending'];
            }
            throw $error;
        }
    }

    public function latest(): ?array
    {
        try {
            return $this->pdo->query('SELECT reference,account_id,category,screen,app_version,initiated_at
                FROM nu_mobile_support_events ORDER BY initiated_at DESC,reference DESC LIMIT 40')->fetchAll(PDO::FETCH_ASSOC);
        } catch (PDOException $error) {
            if ($error->getCode() !== '42S02') throw $error;
            return null;
        }
    }
}
