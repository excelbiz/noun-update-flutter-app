<?php
declare(strict_types=1);

ini_set('display_errors','0');
$root=dirname(__DIR__,2);
require_once $root.'/nu-mobile/tma/portal-price.php';
$method=$_SERVER['REQUEST_METHOD']??'GET';
if (!($method==='GET'&&($_GET['mobile_quote']??null)==='1')&&$method!=='POST') {
    nu_tma_mobile_price_response(405,['ok'=>false,'code'=>'method_not_allowed']);
}

$controller=__DIR__.'/answer.php';
try {
    require_once $root.'/includes/central-auth.php';
    if (!nu_current_account()) nu_tma_mobile_price_response(401,['ok'=>false,'code'=>'login_required']);

    // This fallback is for the reviewed v16 controller, whose wallet engine
    // uses NUTMA_PRICE_MINOR. Other releases need the hook in their own controller.
    $known='17b49b0a1ca60613fc4e018148f3f5075e8aaddbcf6f32ee4d5492f43f286fea';
    if (!is_readable($controller)||hash_file('sha256',$controller)!==$known) {
        nu_tma_mobile_price_response(503,['ok'=>false,'code'=>'controller_needs_price_hook']);
    }
    require_once dirname($root).'/nounupdate-private/premium-tma-core.php';
    if (!defined('NUTMA_PRICE_MINOR')||!is_int(NUTMA_PRICE_MINOR)) {
        nu_tma_mobile_price_response(503,['ok'=>false,'code'=>'price_unavailable']);
    }
    if ($method==='POST'&&!isset($_SERVER['HTTP_X_NOUN_TMA_EXPECTED_PRICE_MINOR'])) {
        nu_tma_mobile_price_response(409,['ok'=>false,'code'=>'price_changed']);
    }
    nu_tma_mobile_price_guard(NUTMA_PRICE_MINOR);
} catch (Throwable $e) {
    error_log('[TMA MOBILE] startup failed: '.get_class($e).' '.$e->getCode());
    nu_tma_mobile_price_response(503,['ok'=>false,'code'=>'solver_unavailable']);
}

// The existing controller owns input validation, CSRF, wallet and the response.
require $controller;
