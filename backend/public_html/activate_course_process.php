<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');

require_once __DIR__.'/secure_session.php';
require_once __DIR__.'/nu-mobile/mock/course-registration.php';

try {
    if (($_SERVER['REQUEST_METHOD']??'GET')!=='POST') throw new NuMockFailure(405,'MOCK_METHOD','Send a course registration request.');
    $source=parse_url((string)($_SERVER['HTTP_ORIGIN']??$_SERVER['HTTP_REFERER']??''));
    if (($source['scheme']??null)!=='https' || !in_array(strtolower((string)($source['host']??'')),['nounupdate.com','www.nounupdate.com'],true)) {
        throw new NuMockFailure(403,'MOCK_ORIGIN','Open the Mock dashboard and try again.');
    }
    $userId=requireSecureMockUser('/mock_login.php');
    require __DIR__.'/config.php';
    $id=filter_var($_POST['course_id']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
    echo json_encode(nu_mobile_mock_register_course($pdo,(int)$userId,(int)$id),JSON_INVALID_UTF8_SUBSTITUTE);
} catch (NuMockFailure $error) {
    http_response_code($error->status);
    echo json_encode(['success'=>false,'message'=>$error->getMessage()],JSON_INVALID_UTF8_SUBSTITUTE);
} catch (Throwable $error) {
    error_log('[MOCK] Course registration failed: '.get_class($error).' '.$error->getCode());
    http_response_code(503);
    echo json_encode(['success'=>false,'message'=>'Could not register the course. Try again shortly.']);
}
