<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');

$root=dirname(__DIR__,2);
require_once $root.'/secure_session.php';
require_once $root.'/includes/mock-wallet-adapter.php';
require_once $root.'/nu-mobile/mock/website-account.php';

try {
    if (($_SERVER['REQUEST_METHOD']??'GET')!=='POST') throw new NuMockFailure(405,'MOCK_METHOD','Send a wallet payment request.');
    $userId=requireSecureMockUser('/mock_login.php');
    $central=nu_auth_pdo();
    nu_cwallet_pdo();
    require $root.'/config.php';
    nu_wallet_verify_csrf((string)($_POST['csrf']??''),'mock-service-payment');
    if (!is_string($_POST['request_key']??null) || trim($_POST['request_key'])==='') {
        throw new NuMockFailure(422,'MOCK_PAYMENT_REQUEST','Reload Mock e-Exam before paying.');
    }
    $courses=is_string($_POST['intended_courses']??null) ? mb_substr($_POST['intended_courses'],0,1500) : '';
    echo json_encode(nu_mobile_mock_wallet_activate($central,$pdo,(int)$userId,null,null,$courses),JSON_INVALID_UTF8_SUBSTITUTE);
} catch (NuMockFailure $error) {
    http_response_code($error->reason==='INSUFFICIENT_BALANCE'?409:$error->status);
    echo json_encode(['success'=>false,'error'=>$error->getMessage()],JSON_INVALID_UTF8_SUBSTITUTE);
} catch (Throwable $error) {
    error_log('[MOCK] Website wallet confirmation failed: '.get_class($error).' '.$error->getCode());
    http_response_code(422);
    echo json_encode(['success'=>false,'error'=>'The wallet confirmation could not be completed. Refresh Mock and check your wallet.']);
}
