<?php
declare(strict_types=1);

/**
 * Install this hook in the existing website answer controller, after it has
 * authenticated its normal central account. Pass the same authoritative
 * integer price used for the debit. Ordinary website requests are unchanged.
 */
function nu_tma_mobile_price_guard(int $priceMinor): void {
    $method=$_SERVER['REQUEST_METHOD']??'GET';
    $quote=$method==='GET'&&($_GET['mobile_quote']??null)==='1';
    $expected=$_SERVER['HTTP_X_NOUN_TMA_EXPECTED_PRICE_MINOR']??null;
    if (!$quote && !($method==='POST'&&$expected!==null)) return;

    if ($priceMinor<1||$priceMinor>1000000) {
        nu_tma_mobile_price_response(503,['ok'=>false,'code'=>'price_unavailable']);
    }
    if ($quote) {
        nu_tma_mobile_price_response(200,['ok'=>true,'mobile_price_guard'=>1,'amount_minor'=>$priceMinor,'currency'=>'NGN']);
    }
    if (!is_string($expected)||!preg_match('/^[1-9][0-9]{0,6}$/D',$expected)||(int)$expected!==$priceMinor) {
        nu_tma_mobile_price_response(409,['ok'=>false,'code'=>'price_changed']);
    }
}

function nu_tma_mobile_price_response(int $status, array $body): never {
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    header('X-Content-Type-Options: nosniff');
    echo json_encode($body,JSON_THROW_ON_ERROR);
    exit;
}
