<?php
// Public read-only feed; deliberately independent of the authenticated Central API router.
declare(strict_types=1);
ini_set('display_errors','0');
header('Content-Type: application/json; charset=utf-8');
header('X-Content-Type-Options: nosniff');
header('Cache-Control: no-store');
function nu_yt_json(mixed $data,int $status=200): never {
    http_response_code($status);
    echo json_encode($data,JSON_UNESCAPED_SLASHES|JSON_UNESCAPED_UNICODE|JSON_INVALID_UTF8_SUBSTITUTE);
    exit;
}
if (($_SERVER['REQUEST_METHOD']??'GET')!=='GET') {
    header('Allow: GET');nu_yt_json(['error'=>['code'=>'METHOD','message'=>'GET required.']],405);
}
try {
    require_once dirname(__DIR__).'/includes/central-auth.php';
    require_once dirname(__DIR__).'/nu-mobile/youtube/catalog.php';
    $db=nu_auth_pdo();
    if (isset($_GET['id'])) {
        $r=nu_yt_public_item($db,nu_yt_int($_GET['id'],1,PHP_INT_MAX),'mobile');
        if (!$r) nu_yt_json(['error'=>['code'=>'VIDEO_NOT_FOUND','message'=>'Video unavailable.']],404);
        nu_yt_json(['data'=>['item'=>$r]]);
    }
    // The client never chooses the surface. This endpoint only exposes mobile publications.
    nu_yt_json(['data'=>nu_yt_list($db,'mobile',$_GET,24)]);
} catch(InvalidArgumentException $e) {
    nu_yt_json(['error'=>['code'=>'INVALID_FILTER','message'=>$e->getMessage()]],422);
} catch(Throwable $e) {
    error_log('[YOUTUBE LECTURE CENTRE] '.get_class($e).' '.$e->getCode());
    nu_yt_json(['error'=>['code'=>'CATALOG_UNAVAILABLE','message'=>'Lecture library is temporarily unavailable.']],503);
}
