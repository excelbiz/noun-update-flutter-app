<?php
declare(strict_types=1);

/** Runs the existing website answer controller inside the authenticated mobile request. */
final class NuMobileTmaSolver
{
    private readonly string $controller;
    private readonly string $privateDirectory;

    public function __construct(string $root, private readonly ?int $requiredPrice = null)
    {
        $this->controller = $root.'/api/premium-tma/answer.php';
        $this->privateDirectory = dirname($root).'/nounupdate-private';
    }

    public function configuration(): array
    {
        $core = $this->privateDirectory.'/premium-tma-core.php';
        if (!is_readable($core) || !is_readable($this->controller)) {
            throw new NuFailure(503, 'TMA_SOLVER_SETUP', 'The TMA answer service is temporarily unavailable.');
        }
        require_once $core;
        $price = defined('NUTMA_PRICE_MINOR') ? NUTMA_PRICE_MINOR : null;
        if (!is_int($price) || $price < 1 || $price > 1000000
            || ($this->requiredPrice !== null && $price !== $this->requiredPrice)) {
            throw new NuFailure(503, 'TMA_PRICE_SETUP', 'The current solver price could not be verified.');
        }
        return ['enabled' => true, 'amount_minor' => $price, 'currency' => 'NGN'];
    }

    public static function validateSubmission(array $input, int $price): void
    {
        $code = self::validate($input, 'course_code', 5, 12);
        if (!preg_match('/^[A-Z]{2,8}[0-9]{3,4}$/D', $code)) {
            throw new NuFailure(422, 'TMA_COURSE', 'Enter a course code like GST101.');
        }
        self::validate($input, 'question', 12, 3200);
        if (!in_array($input['tma'] ?? null, ['1','2','3'], true)) {
            throw new NuFailure(422, 'TMA_ASSIGNMENT', 'Select TMA 1, 2 or 3.');
        }
        $type = $input['question_type'] ?? null;
        if (!in_array($type, ['auto','fitg'], true)) {
            throw new NuFailure(422, 'TMA_INPUT', 'Choose a valid question type.');
        }
        if ($type === 'auto') {
            $options = self::validate($input, 'options', 3, 3200);
            $choices = array_filter(preg_split('/\R/u', $options) ?: [], static fn(string $s): bool => trim($s) !== '');
            if (count($choices) < 2 || count($choices) > 8) {
                throw new NuFailure(422, 'TMA_OPTIONS', 'Put two to eight answer options on separate lines.');
            }
        } elseif (($input['options'] ?? '') !== '') {
            throw new NuFailure(422, 'TMA_OPTIONS', 'Clear the options for a fill-in question.');
        }
        if (($input['expected_price_minor'] ?? null) !== $price) {
            throw new NuFailure(409, 'TMA_PRICE_CHANGED', 'Review the current price before checking this answer.');
        }
    }

    public function dispatch(array $input): never
    {
        $price = $this->configuration()['amount_minor'];
        self::validateSubmission($input, $price);

        // The Central API has already authenticated the bearer. Supply a
        // private, request-scoped CSRF pair to the existing controller.
        if (session_status() === PHP_SESSION_ACTIVE) session_write_close();
        session_id('');
        if (!session_start(['use_cookies'=>0, 'use_only_cookies'=>1, 'use_strict_mode'=>1, 'cache_limiter'=>''])) {
            throw new NuFailure(503, 'TMA_SOLVER_SETUP', 'The solver could not start an answer session.');
        }
        $session = session_id();
        register_shutdown_function(static function () use ($session): void {
            if (session_status() === PHP_SESSION_ACTIVE && session_id() === $session) session_destroy();
        });
        $csrf = bin2hex(random_bytes(32));
        $_SESSION['nutma_csrf'] = $csrf;
        $_SERVER['HTTP_X_TMA_CSRF'] = $csrf;
        $_SERVER['HTTP_X_NOUN_TMA_EXPECTED_PRICE_MINOR'] = (string)$price;

        // The website controller owns the wallet debit and exits with JSON.
        // Translate that response without an HTTP round trip or a browser.
        ob_start(static function (string $body) use ($price): string {
            try {
                $payload = ['data'=>self::result((int)http_response_code(), $body, $price)];
            } catch (NuFailure $error) {
                http_response_code($error->status);
                $payload = ['error'=>['code'=>$error->reason,'message'=>$error->getMessage()]];
            }
            return json_encode($payload, JSON_INVALID_UTF8_SUBSTITUTE | JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
        });
        require $this->controller;
        exit;
    }

    public function history(int $walletId, ?int $answerId = null): array
    {
        $price = $this->configuration()['amount_minor'];
        $db = nu_cwallet_pdo();
        if ($answerId !== null) {
            $query = $db->prepare("SELECT id,course_code,tma,encrypted_answer FROM nutma_answer_requests
                WHERE id=? AND wallet_user_id=? AND state='complete' AND encrypted_answer IS NOT NULL");
            $query->execute([$answerId,$walletId]);
            $row = $query->fetch(PDO::FETCH_ASSOC);
            if (!$row || !$row['encrypted_answer']) {
                throw new NuFailure(404, 'TMA_ANSWER_MISSING', 'This saved answer is unavailable.');
            }
            $data = json_encode(['ok'=>true, 'already_paid'=>true, 'charged_minor'=>0,
                'answer'=>nutma_public_answer(nutma_decrypt((string)$row['encrypted_answer']))],
                JSON_THROW_ON_ERROR | JSON_INVALID_UTF8_SUBSTITUTE);
            return self::result(200, $data, $price) + ['course_code'=>$row['course_code'], 'tma'=>(string)$row['tma']];
        }
        $query = $db->prepare("SELECT id,course_code,tma,created_at FROM nutma_answer_requests
            WHERE wallet_user_id=? AND state='complete' AND encrypted_answer IS NOT NULL
            ORDER BY id DESC LIMIT 40");
        $query->execute([$walletId]);
        return ['items' => array_map(static fn(array $row): array => [
            'id'=>(int)$row['id'], 'course_code'=>$row['course_code'], 'tma'=>(string)$row['tma'], 'created_at'=>$row['created_at'],
        ], $query->fetchAll(PDO::FETCH_ASSOC))];
    }

    public static function result(int $status, string $raw, int $price): array
    {
        $data=json_decode($raw,true,24);
        $providerCode=is_array($data)?($data['code']??''):'';
        if ($status===409&&$providerCode==='price_changed') {
            throw new NuFailure(409,'TMA_PRICE_CHANGED','The price changed before checkout. Review the current price first.');
        }
        if ($status===409&&$providerCode==='in_progress') {
            throw new NuFailure(409,'TMA_IN_PROGRESS','This question is still being checked. Wait a moment and retry the same question.');
        }
        if ($status!==200||!is_array($data)||($data['ok']??null)!==true) {
            if ($providerCode==='material_missing') {
                throw new NuFailure(404,'TMA_MATERIAL_MISSING','The solver could not find supporting course material for this code. No charge was made.');
            }
            if ($providerCode==='insufficient_evidence') {
                throw new NuFailure(422,'TMA_WEAK_EVIDENCE','The available material did not give a clear answer. No charge was made.');
            }
            if ($status===402||in_array($providerCode,['insufficient_balance','insufficient_funds'],true)) {
                throw new NuFailure(402,'TMA_WALLET_FUNDS','Your Central Wallet has insufficient funds.');
            }
            if ($status===429)throw new NuFailure(429,'TMA_LIMIT','Please wait a moment before asking another question.');
            if (in_array($status,[400,422],true))throw new NuFailure(422,'TMA_UNANSWERED','The solver could not use this question. Check the course, wording and options.');
            throw new NuFailure(503,'TMA_CHECK_RESULT','The answer could not be confirmed. Check your wallet history before trying the same question again.');
        }
        $answer=$data['answer']??null;
        $already=($data['already_paid']??false)===true;
        $charged=filter_var($data['charged_minor']??null,FILTER_VALIDATE_INT);
        if (!is_array($answer)||!is_string($answer['answer_text']??null)||trim($answer['answer_text'])===''
            ||($already?$charged!==0:$charged!==$price)) {
            throw new NuFailure(503,'TMA_CHECK_RESULT','The answer or charge could not be confirmed. Check your wallet history before trying again.');
        }
        $text=[];
        foreach(['answer_text'=>2400,'answer_label'=>16,'answer_source'=>32,'explanation'=>6500,'evidence_quote'=>2800,'material_reference'=>320,'confidence_label'=>40,'confidence_basis'=>500] as $field=>$max) {
            $text[$field]=is_string($answer[$field]??null)?mb_substr(trim($answer[$field]),0,$max):'';
        }
        $text['confidence_score']=self::number($answer['confidence_score']??null,0,100);
        $text['material_page']=self::number($answer['material_page']??null,1,100000);
        $text['material_line']=self::number($answer['material_line']??null,1,1000000);
        return ['answer'=>$text,'charged_minor'=>$charged,'already_paid'=>$already,'currency'=>'NGN'];
    }

    private static function number(mixed $value, int $min, int $max): ?int {
        return is_int($value)&&$value>=$min&&$value<=$max?$value:null;
    }

    private static function validate(array $input,string $key,int $minimum,int $limit): string {
        $value=$input[$key]??null;
        if(!is_string($value)||!mb_check_encoding($value,'UTF-8')||mb_strlen(trim($value))<$minimum||mb_strlen($value)>$limit) {
            throw new NuFailure(422,'TMA_INPUT','Check the question, course code and answer options.');
        }
        return trim($value);
    }

}
