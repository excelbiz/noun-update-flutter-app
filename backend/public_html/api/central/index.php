<?php
declare(strict_types=1);
ini_set('display_errors', '0');
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');
function response(array $data, int $status = 200): never {
    http_response_code($status);
    echo json_encode($data, JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE);
    exit;
}
function failure(int $status, string $code, string $message): never {
    response(['error'=>['code'=>$code,'message'=>$message]], $status);
}
function optionalWalletSnapshot(PDO $pdo,int $accountId): array {
    $link=$pdo->prepare('SELECT wallet_user_id FROM nu_account_wallet_links WHERE account_id=?');
    $link->execute([$accountId]);
    $walletId=(int)$link->fetchColumn();
    if($walletId<1)return ['wallet_id'=>0,'wallet'=>null];
    require_once dirname(__DIR__,2).'/includes/central-wallet-bootstrap.php';
    $pdo=nu_cwallet_pdo();
    $stmt=$pdo->prepare("SELECT a.balance_minor,a.currency,a.status FROM nu_cwallet_accounts a JOIN nu_cwallet_users u ON u.id=a.wallet_user_id WHERE a.wallet_user_id=? AND a.currency='NGN' AND u.status='active'");
    $stmt->execute([$walletId]);
    $wallet=$stmt->fetch(PDO::FETCH_ASSOC);
    if(!$wallet)return ['wallet_id'=>$walletId,'wallet'=>null];
    $wallet=['balance_kobo'=>(int)$wallet['balance_minor'],'currency'=>$wallet['currency'],'status'=>$wallet['status']];
    try {
        $history=walletLedgerPage($pdo,$walletId,50,null);
        $wallet['transactions']=$history['items'];
        $wallet['history_next']=$history['next_cursor'];
    } catch (Throwable $error) {
        // Do not hide a valid balance when the ledger service is temporarily unavailable.
        error_log('[CENTRAL MOBILE WALLET HISTORY] '.get_class($error).' '.$error->getCode());
        $wallet['history_warning']='Transaction history is temporarily unavailable. Refresh or contact support.';
    }
    return ['wallet_id'=>$walletId,'wallet'=>$wallet];
}
function walletLedgerPage(PDO $db,int $walletId,int $limit,?string $before): array {
    $limit=max(1,min(50,$limit));
    $sql="SELECT id,ledger_reference,entry_type,amount_minor,currency,description,service_code,created_at
          FROM nu_cwallet_ledger WHERE wallet_user_id=? AND currency='NGN'";
    $args=[$walletId];
    if($before!==null){$sql.=' AND id<?';$args[]=$before;}
    $stmt=$db->prepare($sql.' ORDER BY id DESC LIMIT '.($limit+1));$stmt->execute($args);
    $rows=$stmt->fetchAll(PDO::FETCH_ASSOC);$more=count($rows)>$limit;
    if($more)array_pop($rows);
    $items=[];
    foreach($rows as $row)$items[]=['id'=>(string)$row['id'],'reference'=>$row['ledger_reference'],'type'=>$row['entry_type'],
        'amount_kobo'=>(int)$row['amount_minor'],'currency'=>$row['currency'],'title'=>$row['description']?:$row['entry_type'],
        'service'=>$row['service_code'],'created_at'=>$row['created_at'],'status'=>'posted'];
    return ['items'=>$items,'next_cursor'=>$more?(string)$rows[count($rows)-1]['id']:null];

}
function verifiedAccountEmail(PDO $pdo,int $accountId): ?string {
    $stmt=$pdo->prepare('SELECT email FROM nu_accounts WHERE id=? AND email_verified_at IS NOT NULL');
    $stmt->execute([$accountId]);
    $found=$stmt->fetchColumn();
    if(!is_string($found))return null;
    $email=strtolower(trim($found));
    return filter_var($email,FILTER_VALIDATE_EMAIL)?$email:null;
}
function centralLinkedWalletUser(PDO $pdo, int $accountId): int {
    $statement=$pdo->prepare('SELECT wallet_user_id FROM nu_account_wallet_links WHERE account_id=? LIMIT 1');
    $statement->execute([$accountId]);
    return (int)$statement->fetchColumn();
}
function keepMobileSession(PDO $pdo, string $token): void {
    // Extend this already authenticated mobile session at most once a day.
    // Revocation and the website's account-status and user-agent checks still apply.
    try {
        $stmt = $pdo->prepare('UPDATE nu_auth_sessions SET expires_at=NOW()+INTERVAL 180 DAY
            WHERE token_hash=? AND revoked_at IS NULL AND expires_at>NOW()
            AND expires_at<NOW()+INTERVAL 179 DAY');
        $stmt->execute([hash('sha256', $token)]);
    } catch (PDOException $error) {
        // A valid session can continue to use its original expiry.
        error_log('[MOBILE AUTH] Session extension unavailable: '.$error->getCode());
    }
}
try {
    $root = dirname(__DIR__, 2);
    require_once $root.'/includes/central-auth.php';
    $pdo = nu_auth_pdo();
    $method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
    $route = '/'.trim((string)($_GET['route'] ?? ''), '/');
    // Mobile endpoint accepts bearer tokens only, never ambient browser cookies.
    unset($_COOKIE[NU_AUTH_COOKIE]);
    $body = [];
    $communityUpload=$method==='POST' && preg_match('#^/community/rooms/[a-z0-9_-]{3,39}/attachment$#D',$route);
    if ($method === 'POST' && $route !== '/profile/photo' && !$communityUpload) {
        $limit = str_starts_with($route,'/pop-bank/') ? 160000 : 65536;
        $raw = file_get_contents('php://input', false, null, 0, $limit+1);
        if (strlen($raw ?: '') > $limit) failure(413, 'TOO_LARGE', 'Request is too large.');
        try { $body = json_decode($raw ?: '{}', true, 32, JSON_THROW_ON_ERROR); }
        catch (Throwable $e) { failure(400, 'INVALID_JSON', 'Send a valid request.'); }
        if (!is_array($body)) failure(400, 'INVALID_JSON', 'Send a valid request.');
    }
    // Official public dashboard pictures only. Unpublished images are not exposed.
    if ($method==='GET' && ($route==='/app/media/photos' || preg_match('#^/app/media/photo/([1-9][0-9]{0,17})$#D',$route,$officialPhoto))) {
        require_once $root.'/nu-mobile/media/service.php';
        if ($route==='/app/media/photos') {
            $rows=$pdo->query('SELECT id,title,caption FROM nu_mobile_media_photos WHERE published=1 ORDER BY id DESC LIMIT 20')->fetchAll(PDO::FETCH_ASSOC);
            response(['data'=>['items'=>$rows]]);
        }
        nu_media_photo_send($pdo,(int)$officialPhoto[1]);
    }
    if ($method==='GET' && $route==='/app/support/config') {
        require_once $root.'/nu-mobile/support/service.php';
        header('Cache-Control: public, max-age=300');
        response(['data'=>(new NuMobileSupport($pdo))->config()]);
    }
    if ($method==='GET' && $route==='/app/notifications/config') {
        require_once $root.'/nu-mobile/core.php';
        $features=json_decode((string)$pdo->query('SELECT features_json FROM nu_mobile_configuration WHERE id=1')->fetchColumn(),true);
        $edition=($_GET['distribution']??null)==='play'?'play':'direct';
        header('Cache-Control: public, max-age=300');
        response(['data'=>['app_id'=>nu_mobile_push_id($features['push_android'][$edition]??null)]]);
    }
    if ($method === 'POST' && $route === '/auth/login') {
        $identifier = $body['email'] ?? '';
        $password = $body['password'] ?? '';
        if (!is_string($identifier) || !is_string($password) || strlen($identifier)>191 || strlen($password)>4096) {
            failure(422, 'INVALID_LOGIN', 'Enter your email or matric number and password.');
        }
        try { nu_auth_login($identifier, $password, true); }
        catch (RuntimeException $e) { failure(401, 'LOGIN_FAILED', 'Unable to sign in. Check your details, or wait a few minutes before trying again.'); }
        $token = '';
        foreach (headers_list() as $header) {
            if (preg_match('/^Set-Cookie:\s*'.preg_quote(NU_AUTH_COOKIE, '/').'=([a-f0-9]{64})(?:;|$)/i', $header, $m)) $token = $m[1];
        }
        header_remove('Set-Cookie');
        if ($token === '') throw new RuntimeException('Central session was not issued.');
        keepMobileSession($pdo, $token);
        response(['data'=>['access_token'=>$token,'refresh_token'=>'','identity'=>'central']]);
    }
    if ($method==='POST' && in_array($route,['/auth/register','/auth/reset-request','/auth/reset-finish'],true)) {
        require_once $root.'/nu-mobile/account-auth.php';
        header_remove('Set-Cookie');
        $result=nu_mobile_account_form($pdo,$route,$body);
        header_remove('Set-Cookie');
        response(['data'=>$result],$route==='/auth/register'?201:200);
    }
    if ($method==='GET' && preg_match('#^/posts/(announcements|exams)(?:/([1-9][0-9]{0,9}))?$#D', $route, $post)) {
        require_once $root.'/nu-mobile/editorial.php';
        $site = rtrim(getenv('NU_SITE_URL') ?: 'https://nounupdate.com', '/');
        $page = is_string($_GET['page'] ?? null) ? (int)$_GET['page'] : 1;
        try {
            $content = (new NuMobileEditorial($pdo, $site))->read($post[1], $page, isset($post[2]) ? (int)$post[2] : null);
        } catch (PDOException $e) {
            error_log('[MOBILE EDITORIAL] Published posts unavailable: '.$e->getCode());
            failure(503, 'POSTS_UNAVAILABLE', 'These published posts are temporarily unavailable.');
        }
        if ($content === null) failure(404, 'POST_NOT_FOUND', 'This post is unavailable.');
        response(['data' => $content]);
    }
    if (str_starts_with($route,'/premium/') || str_starts_with($route,'/motivation') || $route==='/profile/preferences') {
        require_once $root.'/nu-mobile/companion/service.php';
        $companion=new NuCompanion($pdo,null,static function() use($root): PDO {
            require_once $root.'/includes/central-wallet-bootstrap.php';
            return nu_cwallet_pdo();
        });
        if($method==='GET' && $route==='/premium/config') {
            $plans=$companion->configuration();
            $plans['wallet_checkout_ready']=($plans['new_subscriptions_enabled']||$plans['renewals_enabled'])
                && $companion->walletCheckoutReady();
            response(['data'=>$plans]);
        }
        if($method==='GET' && $route==='/motivation/today') response(['data'=>['quote'=>$companion->dailyQuote()]]);
    }
    $header = (string)($_SERVER['HTTP_AUTHORIZATION'] ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ?? '');
    if (!preg_match('/^Bearer ([a-f0-9]{64})$/D', $header, $match)) failure(401,'LOGIN_REQUIRED','Sign in to your NOUN Update account.');
    $_COOKIE[NU_AUTH_COOKIE] = $match[1];
    $account = nu_current_account(true);
    header_remove('Set-Cookie');
    if (!$account) failure(401,'LOGIN_REQUIRED','Your session has expired. Please sign in again.');
    $accountId=(int)$account['id'];
    if ($route !== '/auth/logout') keepMobileSession($pdo, $match[1]);
    if ($method==='POST' && ($_SERVER['HTTP_X_NOUN_DISTRIBUTION']??'')==='play') {
        if (in_array($route,['/wallet/fund','/exam-summaries/quote','/exam-summaries/purchase',
            '/premium/purchase','/mock/activate','/tma-solver/answer'],true)
            || preg_match('#^/premium-papers/[1-9][0-9]*/buy$#D',$route)) {
            failure(403,'PLAY_EXISTING_ACCESS','This edition opens resources already available on your account.');
        }
        if ($route==='/course-summary') unset($body['expected_price']);
    }

    if (in_array($route,['/referrals','/referrals/claim','/profile/deletion-request'],true)) {
        require_once $root.'/nu-mobile/mobile-accounts.php';
        $mobileAccounts=new NuMobileAccounts($pdo);
        try {
            if ($method==='GET' && $route==='/referrals') response(['data'=>$mobileAccounts->referralStatus($accountId)]);
            if ($method==='POST' && $route==='/referrals/claim') {
                nu_mobile_limit_identity_action($pdo,'referral-claim',$accountId,8);
                response(['data'=>$mobileAccounts->claim($accountId,$body['code']??null)]);
            }
            if ($route==='/profile/deletion-request') {
                if ($method==='GET') response(['data'=>['request'=>$mobileAccounts->deletionStatus($accountId)]]);
                if ($method==='POST' && ($body['confirm']??null)===true) {
                    response(['data'=>['request'=>$mobileAccounts->requestDeletion($accountId)]]);
                }
            }
        } catch (PDOException $error) {
            error_log('[MOBILE ACCOUNTS] SQLSTATE '.$error->getCode());
            failure(503,'MOBILE_ACCOUNTS_SETUP','This account service is temporarily unavailable. Please try again shortly.');
        }
        failure(405,'METHOD_NOT_ALLOWED','This account action is unavailable.');
    }

    $release=[];
    if (str_starts_with($route,'/community/') || in_array($route,['/mock/start','/pop-bank/generate','/tma-solver/answer'],true)) {
        try {
            $json=$pdo->query('SELECT features_json FROM nu_mobile_configuration WHERE id=1')->fetchColumn();
            $release=json_decode((string)$json,true)['mobile_release']??[];
        } catch (PDOException $error) {error_log('[mobile] release configuration unavailable');}
        $switch=['/mock/start'=>'pause_mock','/pop-bank/generate'=>'pause_pop','/tma-solver/answer'=>'pause_solver'][$route]??null;
        if ($switch && ($release[$switch]??false)===true) {
            failure(503,'SERVICE_PAUSED','This service is paused for maintenance. Try again later.');
        }
    }
    if (str_starts_with($route,'/community/')) {
        $posting=($release['moderated_posts']??false)===true;
        // Chat is a separate moderated conversation, not a public post or status.
        $generalChat=($release['pause_general_chat']??false)!==true;
        require_once $root.'/nu-mobile/bootstrap.php';
        require_once $root.'/nu-mobile/community/service.php';
        $semester=null;$periodUnavailable=false;
        if(NuStudentWorkspace::periodEnabled($pdo)){
            require_once $root.'/nu-mobile/semester-learning/service.php';
            try{$semester=nu_learning_current_semester($nuConfig);}catch(NuFailure $e){$periodUnavailable=true;}
        }
        $studentWorkspace=new NuStudentWorkspace($pdo,$semester);
        $community=new NuCommunity($nuConfig,$studentWorkspace);
        // Update Room ranks are optional until its additive database migrations are deployed.
        require_once $root.'/nu-mobile/community/update-room.php';
        $updateRoom=new NuUpdateRoom($pdo);
        $workspace=$studentWorkspace->get($accountId);
        if($periodUnavailable)$workspace['courses']=[];
        $rooms=NuCommunity::rooms($workspace);
        if ($method==='GET' && $route==='/community/rooms') {
            $profile=$community->profile($accountId,$rooms);
            if($profile['accepted'])try{$profile['update_room']=$updateRoom->describe($accountId);}catch(PDOException){}
            response(['data'=>['semester'=>$semester,'general_chat_enabled'=>$generalChat]+$profile]);
        }
        if ($method==='POST' && $route==='/community/terms') {
            $community->accept($accountId,$body['version']??null);
            response(['data'=>['semester'=>$semester,'general_chat_enabled'=>$generalChat]+$community->profile($accountId,$rooms)]);
        }
        if ($method==='GET' && $route==='/community/updates') {
            response(['data'=>['posting_enabled'=>$posting]+$community->updates($accountId,$rooms,($_GET['posts_only']??null)!=='1')]);
        }
        if ($method==='GET' && $route==='/community/statuses') {
            response(['data'=>['posting_enabled'=>$posting]+$community->statuses($accountId,$rooms)]);
        }
        if ($method==='POST' && $route==='/community/blocks') {
            $community->setBlock($accountId,$body['student_id']??null,$body['blocked']??null);
            response(['data'=>['saved'=>true]]);
        }
        if ($method==='POST' && $route==='/community/inbox') {
            $source=$body['room']??null;
            $message=$body['message_id']??null;
            if (!in_array($source,array_column($rooms,'id'),true) || !is_string($message)) {
                failure(404,'COMMUNITY_ROOM','Find the student’s message in a group you share.');
            }
            $name=(string)($account['display_name']??'NOUN student');
            response(['data'=>$community->startDirect($accountId,$name,$source,$message)]);
        }
        if (preg_match('#^/community/rooms/([a-z0-9_-]{3,39})/(messages|attachment|decision|(?:media|report|react|status|status-delete)/([a-f0-9]{32}))$#D',$route,$matchRoom)) {
            $room=$matchRoom[1];
            $group=array_column($rooms,null,'id')[$room]??null;
            if ($group===null && $community->directRoom($accountId,$room)===null) {
                failure(404,'COMMUNITY_ROOM','This conversation is unavailable for your account.');
            }
            $action=$matchRoom[2];
            if ($method==='GET' && $group!==null && str_starts_with($action,'status/')) {
                response(['data'=>$community->status($accountId,$group,$matchRoom[3])]);
            }
            if ($method==='POST' && $group!==null && str_starts_with($action,'status-delete/')) {
                $community->deleteStatus($accountId,$room,$matchRoom[3]);
                response(['data'=>['deleted'=>true]]);
            }
            if ($method==='GET' && $action==='messages') {
                $after=filter_var($_GET['after']??0,FILTER_VALIDATE_INT,['options'=>['min_range'=>0]]);
                if ($after===false) failure(422,'COMMUNITY_CURSOR','Refresh the conversation to continue.');
                $messages=$community->messages($accountId,$room,$after);
                if($room==='general'){
                    // A cursor read by background chat syncing does not publish presence.
                    try{
                        $messages=$updateRoom->decorate($messages,$accountId);
                        if(($_GET['room_presence']??null)==='1'){
                            $presence=$updateRoom->presence($accountId,(string)($account['display_name']??'NOUN student'));
                            $messages['room_members']=$updateRoom->roster($community->visibleRoomMembers($accountId,$presence),$accountId);
                        }
                    }catch(PDOException){/* Existing chat stays usable while the migrations are deployed. */}
                }
                response(['data'=>['posting_enabled'=>$room!=='general'||$generalChat]+$messages]);
            }
            if ($method==='POST' && ($action==='messages' || $action==='attachment')) {
                $category=($communityUpload?$_POST:$body)['category']??'chat';
                if ((!$posting&&in_array($category,['post','status'],true)) || (!$generalChat&&$room==='general'&&$category==='chat')) {
                    failure(403,'POSTING_PAUSED','Posting is paused while moderation is unavailable.');
                }
                if ($communityUpload && ((int)($_SERVER['CONTENT_LENGTH']??0)>NuCommunity::MAX_MEDIA+65536 || !$_FILES)) {
                    failure(413,'COMMUNITY_UPLOAD_SIZE','This file exceeded the website upload limit. Try a smaller attachment.');
                }
                $name=(string)($account['display_name']??'NOUN student');
                $data=$community->send($accountId,$name,$room,$communityUpload?$_POST:$body,$communityUpload?($_FILES['media']??[]):null);
                if($room==='general'&&$category==='chat')try{$data=$updateRoom->sent($data,$accountId);}catch(PDOException){}
                response(['data'=>$data]);
            }
            if ($method==='POST' && $action==='decision') {
                response(['data'=>$community->decideDirect($accountId,$room,$body['decision']??null)]);
            }
            if ($method==='POST' && str_starts_with($action,'report/')) {
                $community->report($accountId,$room,$matchRoom[3],$body['reason']??null);
                response(['data'=>['reported'=>true]]);
            }
            if ($method==='POST' && str_starts_with($action,'react/')) {
                response(['data'=>$community->react($accountId,$room,$matchRoom[3],$body['reaction']??null)]);
            }
            if ($method==='GET' && str_starts_with($action,'media/')) {
                $file=$community->attachment($accountId,$room,$matchRoom[3]);
                header('Cache-Control: private, no-store');
                header('Content-Type: '.$file['mime']);
                header('Content-Length: '.$file['size']);
                fpassthru($file['stream']);
                fclose($file['stream']);
                exit;
            }
        }
        failure(404,'COMMUNITY_ROUTE','This Community action is unavailable.');
    }
    if (preg_match('#^/premium-papers/(?:catalog|purchases|[1-9][0-9]{0,9}/(?:pdf|read|buy|export|search|page/[1-9][0-9]?))$#D', $route)) {
        if (str_ends_with($route,'/pdf')) failure(410,'PAPER_READER_ONLY','Read this paper in the protected app reader.');
        if ($method !== (preg_match('#/(buy|export|search)$#D',$route)?'POST':'GET')) failure(405,'METHOD_NOT_ALLOWED','This Premium Papers request is not supported.');
        require_once $root.'/nu-mobile/bootstrap.php';
        require_once $root.'/nu-mobile/premium-papers.php';
        nu_mobile_premium_papers($pdo,$accountId,$route,$root,$nuConfig,$body);
    }
    $preparePop = $method==='POST' && $route==='/pop-bank/prepare';
    $generatePop = $route==='/pop-bank/generate' && in_array($method,['GET','POST'],true);
    $popStatus = $method==='GET' && $route==='/pop-bank/status';
    if ($preparePop || $generatePop || $popStatus || ($method==='GET' && preg_match('#^/pop-bank(?:/([a-z0-9_-]{2,80}))?$#D',$route,$paper))) {
        require_once $root.'/nu-mobile/bootstrap.php';
        require_once $root.'/nu-mobile/workspace/service.php';
        require_once $root.'/nu-mobile/pop-practice/cache.php';
        try {
            $classify=null;
            if(($nuConfig['academic_classification_enabled']??false)===true){
                $classify=static function(array $codes)use($nuConfig,$pdo,$accountId,$root):array{
                    $details=(array)(new NuStudentWorkspace($pdo))->get($accountId)['details'];
                    try {
                        $rules=new NuAcademicRulebook(nu_connect($nuConfig['content_db']));
                        require_once $root.'/nu-mobile/semester-learning/service.php';
                        $result=$rules->lookup($codes,NuAssessmentClassifier::semester(nu_learning_current_semester($nuConfig)),
                            NuAssessmentClassifier::context($details['Programme']??''),
                            NuAssessmentClassifier::context($details['Faculty']??''));
                    } catch (RuntimeException $error) {
                        error_log('[MOBILE POP] Assessment rules unavailable: '.get_class($error).' '.$error->getCode());
                        return [];
                    }
                    return array_column($result['items'],'components','course_code');
                };
            }
            $bank=NuWebsitePopBank::connect($root,$classify);
            if ($popStatus) {
                $status=$bank->status();
                if (!is_readable($root.'/api/generate-exam.php')) {
                    failure(503,'POP_GENERATOR_SETUP','The website POP generator and grader are unavailable.');
                }
                response(['data'=>$status]);
            }
            if ($generatePop) {
                if ($method==='GET') {
                    response(['data'=>$bank->recoverFresh($accountId,$_GET['course']??null,$_GET['difficulty']??null,$_GET['request_key']??null)]);
                }
                $requestKey=$body['request_key']??null;
                if (!is_string($requestKey)) failure(422,'INVALID_POP_REQUEST','Start a new paper from POP Exam Practice.');
                response(['data'=>$bank->prepare($accountId,$body['course_code']??null,$body['difficulty']??null,requestKey:$requestKey)]);
            }
            if ($preparePop) response(['data'=>$bank->prepare($accountId,$body['course_code']??null,$body['difficulty']??null)]);
            response(['data'=>isset($paper[1])?$bank->paper($paper[1]):$bank->catalogue(
                is_string($_GET['course']??null)?$_GET['course']:'',
                is_string($_GET['difficulty']??null)?$_GET['difficulty']:'')]);
        } catch (NuFailure $e) {
            throw $e;
        } catch (Throwable $e) {
            error_log('[CENTRAL MOBILE API] POP bank unavailable: '.get_class($e).' '.$e->getCode());
            failure(503,'POP_BANK_SETUP','The website POP question bank is temporarily unavailable.');
        }
    }
    if ($method==='POST' && preg_match('#^/pop-bank/([a-z0-9_-]{2,80})/grade$#D',$route,$paper)) {
        require_once $root.'/nu-mobile/core.php';
        require_once $root.'/nu-mobile/pop-practice/grading.php';
        try {
            $verified=verifiedAccountEmail($pdo,$accountId);
            $grader=new NuPopGrading(NuWebsitePopBank::connect($root));
            response(['data'=>$grader->submit($accountId,$verified,$paper[1],$body)]);
        } catch (NuFailure $e) {
            throw $e;
        } catch (Throwable $e) {
            error_log('[CENTRAL MOBILE API] POP grading setup: '.get_class($e).' '.$e->getCode());
            failure(503,'POP_GRADING_SETUP','POP grading could not connect to the website question or result storage.');
        }
    }
    if ($method === 'POST' && $route === '/auth/logout') {
        $stmt=$pdo->prepare('UPDATE nu_auth_sessions SET revoked_at=NOW() WHERE token_hash=? AND account_id=?');
        $stmt->execute([hash('sha256',$match[1]),$accountId]);
        response(['data'=>['signed_out'=>true]]);
    }
    if ($method==='GET'&&$route==='/ads/config') {
        require_once $root.'/nu-mobile/bootstrap.php';
        if (($nuConfig['mobile_news_ads_enabled']??false)!==true) response(['data'=>['news_banner'=>false]]);
        require_once $root.'/nu-mobile/companion/service.php';
        $status=(new NuCompanion($pdo))->entitlement($accountId);
        response(['data'=>['news_banner'=>($status['status']??null)==='inactive']]);
    }
    if (str_starts_with($route,'/tma-solver/')) {
        require_once $root.'/nu-mobile/bootstrap.php';
        if (($nuConfig['tma_solver_enabled']??true)!==true) {
            failure(503,'TMA_SOLVER_SETUP','The TMA answer service is disabled on the server.');
        }
        require_once $root.'/nu-mobile/tma/solver.php';
        $solver=new NuMobileTmaSolver($root,isset($nuConfig['tma_expected_price_minor'])?(int)$nuConfig['tma_expected_price_minor']:null);
        if ($method==='GET'&&$route==='/tma-solver/config') response(['data'=>$solver->configuration()]);
        if ($method==='POST'&&$route==='/tma-solver/answer') $solver->dispatch($body);
        if ($method==='GET'&&preg_match('#^/tma-solver/history(?:/([1-9][0-9]{0,17}))?$#D',$route,$saved)) {
            require_once $root.'/includes/central-wallet-bootstrap.php';
            $walletUser=(int)nu_auth_wallet_user_id($account);
            if ($walletUser<1) failure(409,'WALLET_LINK_REQUIRED','Link your Central Wallet to open saved answers.');
            response(['data'=>$solver->history($walletUser,isset($saved[1])?(int)$saved[1]:null)]);
        }
        failure(405,'METHOD_NOT_ALLOWED','This TMA Solver request is not supported.');
    }
    if ($route==='/wallet/methods'||$route==='/wallet/fund'||preg_match('#^/wallet/fund/([A-Za-z0-9_-]{8,100})/verify$#D',$route,$fundingReference)) {
        if ($method!==($route==='/wallet/methods'?'GET':'POST')) failure(405,'METHOD_NOT_ALLOWED','This wallet request is not supported.');
        $serviceFile=$root.'/includes/wallet-funding-service.php';
        if (!is_readable($serviceFile)) {
            if ($route==='/wallet/methods') response(['data'=>['items'=>[]]]);
            failure(503,'FUNDING_SETUP','Wallet funding is temporarily unavailable.');
        }
        require_once $root.'/includes/central-wallet-bootstrap.php';
        require_once $serviceFile;
        require_once $root.'/nu-mobile/study-commerce/funding.php';
        $link=$pdo->prepare('SELECT wallet_user_id FROM nu_account_wallet_links WHERE account_id=?');
        $link->execute([$accountId]);
        $walletUser=(int)$link->fetchColumn();
        if ($walletUser<1) failure(409,'WALLET_LINK_REQUIRED','Link your Central Wallet before adding funds.');
        $walletDb=nu_cwallet_pdo();
        $funding=new NuMobileFunding(new NuStudyWallet($walletDb,$accountId,$walletUser),new WalletFundingService($walletDb));
        if ($route==='/wallet/methods') response(['data'=>$funding->methods()]);
        if ($route==='/wallet/fund') response(['data'=>$funding->initialize($account,$body,(string)($_SERVER['HTTP_IDEMPOTENCY_KEY']??''))]);
        response(['data'=>$funding->status($fundingReference[1])]);
    }
    $premiumMockAnalytics=$method==='GET'&&$route==='/premium/analytics/mock';
    if (str_starts_with($route, '/mock/') || $premiumMockAnalytics) {
        if ($premiumMockAnalytics) {
            $entitlement=$companion->entitlement($accountId);
            if (empty($entitlement['active']) || empty($entitlement['features']['mock_analytics'])) {
                failure(403,'PREMIUM_FEATURE_REQUIRED','Active NOUN Update Premium is required for this analytics view. Your exam practice remains available without this analytics layer.');
            }
        }
        require_once $root.'/nu-mobile/bootstrap.php';
        require_once $root.'/nu-mobile/companion/analytics.php';
        require_once $root.'/nu-mobile/mock/service.php';
        try {
            $mockDb = NuMobileMock::questionBank($nuConfig);
        } catch (Throwable $e) {
            error_log('[CENTRAL MOBILE API] Mock connection unavailable: '.get_class($e));
            $mockDb=null;
        }
        if (!$mockDb) failure(503, 'MOCK_UNAVAILABLE', 'The Mock e-Exam question bank is not connected on this server.');
        $verified=verifiedAccountEmail($pdo,$accountId);
        try {
            $attempts=NuMobileMock::attemptDatabase($mockDb,$pdo,$nuConfig);
        } catch (Throwable $e) {
            error_log('[CENTRAL MOBILE API] Mock attempt connection failed: '.get_class($e).' '.$e->getCode());
            failure(503,'MOCK_STORAGE_SETUP','Mock e-Exam could not open saved attempts. Try again shortly.');
        }
        $walletUser=centralLinkedWalletUser($pdo,$accountId);
        $website=new NuMockWebsiteAccount($pdo,$mockDb,$account,$walletUser,$verified,$root);
        $mock = new NuMobileMock($mockDb,$accountId,$verified,$attempts,$website);
        try {
            if ($method==='GET' && $route==='/mock/status') response(['data'=>$mock->status()]);
            if ($method==='GET' && $route==='/mock/courses') response(['data'=>['items'=>$mock->courses((string)($_GET['q']??''))]]);
            if ($method==='GET' && $route==='/mock/active') response(['data'=>['attempt'=>$mock->active()]]);
            if ($method==='GET' && $route==='/mock/history') response(['data'=>['items'=>$mock->history()]]);
            if ($method==='GET' && $route==='/mock/dashboard') response(['data'=>$mock->dashboard()]);
            if ($method==='GET' && ($route==='/mock/analytics'||$premiumMockAnalytics)) response(['data'=>$mock->analytics()]);
            if ($method==='GET' && $route==='/mock/leaderboard') {
                $course=isset($_GET['course_id'])?filter_var($_GET['course_id'],FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]):null;
                if ($course===false) failure(422,'MOCK_COURSE','Choose an existing Mock course.');
                response(['data'=>['items'=>$mock->leaderboard($root,$course)]]);
            }
            if ($method==='GET' && preg_match('#^/mock/website-attempt/([1-9][0-9]{0,17})$#D',$route,$matchAttempt)) {
                response(['data'=>$mock->websiteResult((int)$matchAttempt[1])]);
            }
            if ($method==='POST' && $route==='/mock/connect') {
                require_once $root.'/includes/central-wallet-bootstrap.php';
                require_once $root.'/nu-mobile/study-commerce/wallet.php';
                (new NuStudyWallet(nu_cwallet_pdo(),$accountId,$walletUser))->rate('mock-account-link',6);
                $website->connect($body['password']??null);
                response(['data'=>$mock->dashboard()]);
            }
            if ($method==='POST' && $route==='/mock/activate') response(['data'=>$website->activate($body['semester']??null,$body['price_kobo']??null)]);
            if ($method==='POST' && $route==='/mock/register-course') response(['data'=>$mock->register($body['course_id']??null,$body['semester']??null)]);
            if ($method==='POST' && $route==='/mock/start') {
                if (!is_int($body['course_id']??null)||!is_string($body['mode']??null)) {
                    failure(422,'MOCK_START','Choose a course and practice mode.');
                }
                response(['data'=>$mock->start($body['course_id'],$body['mode'])]);
            }
            if (preg_match('#^/mock/attempt/([a-f0-9]{32})(?:/(save|finish))?$#D',$route,$m)) {
                if ($method==='GET' && !isset($m[2])) response(['data'=>$mock->get($m[1])]);
                if ($method==='POST' && isset($m[2])) response(['data'=>$mock->change($m[1],$m[2],$body)]);
            }
        } catch (NuMockFailure $e) { failure($e->status,$e->reason,$e->getMessage()); }
        catch (PDOException $e) {
            error_log('[CENTRAL MOBILE API] Mock bank SQLSTATE '.$e->getCode().' driver '.(int)($e->errorInfo[1]??0));
            failure(503,'MOCK_BANK_SETUP','The Mock question bank is unavailable. Try again shortly.');
        }
        failure(404,'MOCK_ROUTE','Mock e-Exam action not found.');
    }
    if ($route==='/exam-summaries/website'||preg_match('#^/exam-summaries/website/([1-9][0-9]{0,17})/([1-9][0-9]{0,2})/(export|search|pdf|read|page/([1-9][0-9]{0,3}))$#D',$route,$websiteFile)) {
        if ($method!==(in_array($websiteFile[3]??null,['export','search'],true)?'POST':'GET')) failure(405,'METHOD_NOT_ALLOWED','This website purchase request is not supported.');
        $email=verifiedAccountEmail($pdo,$accountId);
        require_once $root.'/nu-mobile/bootstrap.php';
        require_once $root.'/nu-mobile/study-commerce/website-orders.php';
        $walletUser=centralLinkedWalletUser($pdo,$accountId);
        $walletDb=null;
        if ($walletUser>0) {
            try {
                require_once $root.'/includes/central-wallet-bootstrap.php';
                $walletDb=nu_cwallet_pdo();
            } catch (Throwable $error) {
                error_log('[MOBILE SUMMARY] Website wallet purchases unavailable: '.get_class($error));
            }
        }
        if ($email===null && $walletDb===null) failure(409,'ACCOUNT_EMAIL_REQUIRED','Verify the email address used for your website purchases.');
        $websiteOrders=new NuWebsiteExamOrders($pdo,$email,$nuConfig,$accountId,$walletDb,$walletUser);
        if ($route==='/exam-summaries/website') response(['data'=>['items'=>$websiteOrders->catalogue()]]);
        if ($websiteFile[3]==='search') {
            nu_mobile_limit_identity_action($pdo,'protected-search',$accountId,40);
            response(['data'=>$websiteOrders->search((int)$websiteFile[1],(int)$websiteFile[2],$body)]);
        }
        if ($websiteFile[3]==='export') {
            if ($walletDb!==null) (new NuStudyWallet($walletDb,$accountId,$walletUser))->rate('summary-protected-export',10);
            nu_mobile_send_encrypted_pdf($websiteOrders->export((int)$websiteFile[1],(int)$websiteFile[2],nu_mobile_pdf_password($body)));
        }
        if ($websiteFile[3]!=='pdf') {
            $page=isset($websiteFile[4])?(int)$websiteFile[4]:null;
            $result=$websiteOrders->read((int)$websiteFile[1],(int)$websiteFile[2],$accountId,$page,$_GET['revision']??null);
            if (is_string($result)) nu_mobile_reader_image($result);
            response(['data'=>$result]);
        }
        $pdf=$websiteOrders->document((int)$websiteFile[1],(int)$websiteFile[2]);
        header('Cache-Control: private, no-store');
        header('Content-Type: application/pdf');
        header('Content-Disposition: inline; filename="exam-summary.pdf"');
        header('Content-Length: '.$pdf['size']);
        fpassthru($pdf['stream']);
        fclose($pdf['stream']);
        exit;
    }
    if ($route==='/study-status/checkout'||$route==='/course-summary'||$route==='/orders'||str_starts_with($route,'/orders/')
        ||str_starts_with($route,'/exam-summaries/')||str_starts_with($route,'/downloads/')) {
        require_once $root.'/nu-mobile/bootstrap.php';
        require_once $root.'/nu-mobile/study-commerce/wallet.php';
        require_once $root.'/includes/central-wallet-bootstrap.php';
        // Account-to-wallet links belong to the authenticated identity database.
        $walletUser=centralLinkedWalletUser($pdo,$accountId);
        $walletDb=nu_cwallet_pdo();
        $buyer=new NuStudyWallet($walletDb,$accountId,$walletUser);
        if($method==='GET'&&$route==='/study-status/checkout'){
            $buyer->wallet();
            response(['data'=>[
                'exam_summaries'=>$buyer->checkoutReady(['nu_mobile_exam_quotes','nu_mobile_exam_items','nu_mobile_study_rate']),
                'smart_course_summary'=>$buyer->checkoutReady(['nu_mobile_course_access','nu_mobile_course_progress','nu_mobile_study_rate']),
            ]]);
        }
        if ($route==='/course-summary') {
            require_once $root.'/nu-mobile/study-commerce/courses.php';
            $course=new NuCentralCourseSummaries($buyer,$nuConfig);
            $action=$_GET['action']??'';
            if($method==='GET'&&$action==='check_access')response(['data'=>$course->access($_GET['course']??null)]);
            if($method==='POST'&&$action==='summarize_init')response(['data'=>$course->open($body)]);
            if($method==='POST'&&$action==='summarize_section')response(['data'=>$course->section($body)]);
        } else {
            require_once $root.'/nu-mobile/study-commerce/exams.php';
            $email=verifiedAccountEmail($pdo,$accountId);
            $websiteOrders=null;
            if ($email!==null || $walletUser>0) {
                require_once $root.'/nu-mobile/study-commerce/website-orders.php';
                $websiteOrders=new NuWebsiteExamOrders($pdo,$email,$nuConfig,$accountId,$walletDb,$walletUser);
            }
            $exams=new NuCentralExamSummaries($buyer,$nuConfig,websiteOrders:$websiteOrders);
            if($method==='GET'&&$route==='/exam-summaries/ownership')response(['data'=>$exams->ownership($_GET['ids']??null)]);
            if($method==='POST'&&$route==='/exam-summaries/quote')response(['data'=>$exams->quote($body['file_ids']??null,$walletUser)]);
            if($method==='POST'&&$route==='/exam-summaries/purchase')response(['data'=>$exams->purchase(
                $body['quote_id']??null,$walletUser,(string)($_SERVER['HTTP_IDEMPOTENCY_KEY']??''))]);
            if($method==='GET'&&$route==='/orders')response(['data'=>$exams->listOrders()]);
            if($method==='GET'&&preg_match('#^/orders/([1-9][0-9]{0,17})$#D',$route,$m))response(['data'=>$exams->order((int)$m[1])]);
            if ($method==='POST' && preg_match('#^/downloads/([1-9][0-9]{0,17})/search$#D',$route,$m)) {
                $buyer->rate('protected-search',40);
                response(['data'=>$exams->search((int)$m[1],$body)]);
            }
            if ($method==='POST' && preg_match('#^/downloads/([1-9][0-9]{0,17})/export$#D',$route,$m)) {
                nu_mobile_send_encrypted_pdf($exams->export((int)$m[1],nu_mobile_pdf_password($body)));
            }
            if ($method==='GET' && preg_match('#^/downloads/([1-9][0-9]{0,17})/(?:read|page/([1-9][0-9]{0,3}))$#D',$route,$m)) {
                $page=isset($m[2])?(int)$m[2]:null;
                $result=$exams->read((int)$m[1],$page,$_GET['revision']??null);
                if (is_string($result)) nu_mobile_reader_image($result);
                response(['data'=>$result]);
            }
            if(preg_match('#^/downloads/([1-9][0-9]{0,17})(/pdf)?$#D',$route,$m)){
                if($method==='POST'&&!isset($m[2])){
                    $pdf=$exams->document((int)$m[1],true);
                    fclose($pdf['stream']);
                    response(['data'=>['url'=>'/downloads/'.$m[1].'/pdf']]);
                }
                if($method==='GET'&&isset($m[2])){
                    $pdf=$exams->document((int)$m[1]);
                    header('Content-Type: application/pdf');
                    header('Content-Disposition: inline; filename="exam-summary.pdf"');
                    header('Content-Length: '.$pdf['size']);
                    fpassthru($pdf['stream']);
                    fclose($pdf['stream']);
                    exit;
                }
            }
        }
        failure(404,'STUDY_ROUTE','This study resource action is not available.');
    }
    if ($route === '/profile/photo') {
        require_once $root.'/nu-mobile/profile-photo/service.php';
        $photos = new NuProfilePhoto($pdo);
        try {
            if ($method === 'GET') {
                $photo = $photos->get($accountId);
                if (!$photo) failure(404, 'PHOTO_NOT_SET', 'You have not added a profile photo.');
                $etag = '"'.$photo['revision'].'"';
                header('Cache-Control: private, no-cache');
                header('Vary: Authorization');
                header('ETag: '.$etag);
                if (($_SERVER['HTTP_IF_NONE_MATCH'] ?? '') === $etag) { http_response_code(304); exit; }
                header('Content-Type: image/jpeg');
                header('Content-Length: '.strlen($photo['photo_jpeg']));
                header('Content-Disposition: inline; filename="profile-'.$photo['revision'].'.jpg"');
                echo $photo['photo_jpeg'];
                exit;
            }
            if ($method === 'POST') {
                $declared = (int)($_SERVER['CONTENT_LENGTH'] ?? 0);
                if ($declared >= NuProfilePhoto::MAX_BYTES) {
                    failure(413, 'PHOTO_TOO_LARGE', 'Your photo must be smaller than 150 KB.');
                }
                $bytes = file_get_contents('php://input', false, null, 0, NuProfilePhoto::MAX_BYTES);
                if (!is_string($bytes) || $bytes === '') failure(422, 'PHOTO_INVALID', 'Select a photo.');
                $mime = strtolower(trim(explode(';', (string)($_SERVER['CONTENT_TYPE'] ?? ''), 2)[0]));
                response(['data'=>['revision'=>$photos->replace($accountId, $bytes, $mime)]]);
            }
            if ($method === 'DELETE') {
                $photos->remove($accountId);
                response(['data'=>['revision'=>null]]);
            }
        } catch (NuProfilePhotoError $e) {
            failure($e->status, $e->reason, $e->getMessage());
        }
        failure(405, 'METHOD_NOT_ALLOWED', 'This profile photo action is not supported.');
    }
    if (str_starts_with($route,'/arena/')) {
        require_once $root.'/nu-mobile/bootstrap.php';
        require_once $root.'/nu-mobile/semester-learning/service.php';
        require_once $root.'/nu-mobile/mock/service.php';
        require_once $root.'/nu-mobile/companion/analytics.php';
        require_once $root.'/nu-mobile/arena/service.php';
        if(!NuStudentWorkspace::periodEnabled($pdo))failure(503,'ARENA_SETUP','Semester course registration must be configured first.');
        $bank=NuMobileMock::questionBank($nuConfig);
        if(!$bank)failure(503,'ARENA_SETUP','The course question bank is temporarily unavailable.');
        $term=(new NuSemesterLearning($pdo,$bank,$accountId))->current();
        $expected=$method==='POST'?($body['semester']??null):($_GET['semester']??null);
        if($expected!==$term)failure(409,'SEMESTER_CHANGED','The active semester changed. Reopen Study Hub.');
        (new NuStudentWorkspace($pdo,$term))->get($accountId);
        require_once $root.'/includes/central-wallet-bootstrap.php';
        $cashMode=($_SERVER['HTTP_X_NOUN_DISTRIBUTION']??'')==='direct';
        $arena=new NuStudyArena($pdo,nu_cwallet_pdo(),$bank,$accountId,$term,(string)($account['display_name']??'Student'),$cashMode);
        if($method==='POST'&&$route==='/arena/lobby')response(['data'=>$arena->lobby($body['course']??null,($body['online']??false)===true)]);
        if($method==='POST'&&$route==='/arena/invite'){
            nu_mobile_limit_identity_action($pdo,'arena-invite',$accountId,18);
            response(['data'=>$arena->invite($body['course']??null,$body['opponent']??null)]);
        }
        if($method==='POST'&&$route==='/arena/redeem'){
            nu_mobile_limit_identity_action($pdo,'arena-redeem',$accountId,8);
            response(['data'=>$arena->redeem(is_string($body['request_id']??null)?$body['request_id']:'')]);
        }
        if(preg_match('#^/arena/match/([a-f0-9]{32})(?:/(accept|decline|submit))?$#D',$route,$m)){
            $action=$m[2]??'';
            if($method==='GET'&&$action==='')response(['data'=>$arena->view($m[1])]);
            if($method==='POST'&&in_array($action,['accept','decline'],true)){
                nu_mobile_limit_identity_action($pdo,'arena-decide',$accountId,18);
                response(['data'=>$arena->decide($m[1],$action==='accept')]);
            }
            if($method==='POST'&&$action==='submit')response(['data'=>$arena->submit($m[1],$body['answers']??null)]);
        }
        failure(404,'ARENA_ROUTE','This competition action is unavailable.');
    }
    if (str_starts_with($route,'/semester-learning/')) {
        require_once $root.'/nu-mobile/bootstrap.php';
        require_once $root.'/nu-mobile/semester-learning/service.php';
        require_once $root.'/nu-mobile/mock/service.php';
        require_once $root.'/nu-mobile/companion/analytics.php';
        $bank=NuMobileMock::questionBank($nuConfig);
        if (!$bank) failure(503,'SEMESTER_UNAVAILABLE','The semester controller is not connected.');
        $learning=new NuSemesterLearning($pdo,$bank,$accountId);
        if ($method==='GET' && $route==='/semester-learning/current')
            response(['data'=>['semester'=>$learning->current()]]);
        if ($method==='GET' && $route==='/semester-learning/catalogue')
            response(['data'=>['items'=>$learning->catalogue((string)($_GET['q']??''))]]);
        if ($method==='POST' && $route==='/semester-learning/enrol')
            response(['data'=>$learning->enrol($body['semester']??null,$body['courses']??null)]);
        if ($method==='POST' && $route==='/semester-learning/request') {
            require_once $root.'/includes/central-wallet-bootstrap.php';
            $rate=new NuStudyWallet(nu_cwallet_pdo(),$accountId,centralLinkedWalletUser($pdo,$accountId));
            $rate->rate('learning-request',30);
            response(['data'=>$learning->request($body['semester']??null,$body['course']??null)]);
        }
        require_once $root.'/includes/central-wallet-bootstrap.php';
        $walletDb=nu_cwallet_pdo();
        $wallet=new NuStudyWallet($walletDb,$accountId,centralLinkedWalletUser($pdo,$accountId));
        if ($method==='GET' && $route==='/semester-learning/status')
            response(['data'=>$learning->status($walletDb)]);
        if ($method==='GET' && $route==='/semester-learning/lessons')
            response(['data'=>$learning->lessons($walletDb,($_GET['hosted']??'')==='1')]);
        if ($method==='POST' && $route==='/semester-learning/activate') {
            if (($_SERVER['HTTP_X_NOUN_DISTRIBUTION']??'')==='play')
                failure(403,'PLAY_EXISTING_ACCESS','This edition opens access already available on your account.');
            // Older APKs display a hard-coded price. Require the new confirmation UI
            // for a new purchase; existing paid access is untouched.
            $appVersion=(string)($_SERVER['HTTP_X_APP_VERSION']??'');
            if ($appVersion!==''&&preg_match('/^[0-9]+[.][0-9]+[.][0-9]+$/D',$appVersion)&&version_compare($appVersion,'0.10.43','<'))
                failure(409,'APP_UPDATE_REQUIRED','Update NOUN Update to review the new Study Hub semester price. No money has been deducted.');
            response(['data'=>$learning->purchase($wallet,$body['semester']??null,$body['price_kobo']??null,
                (string)($_SERVER['HTTP_IDEMPOTENCY_KEY']??''))]);
        }
        if (preg_match('#^/semester-learning/check/([1-9][0-9]{0,17})$#D',$route,$m)) {
            $semester=$method==='POST'?($body['semester']??null):($_GET['semester']??null);
            $learning->video($walletDb,(int)$m[1],false,(string)$semester);
            if ($method==='GET') response(['data'=>$learning->check((int)$m[1],null,$semester)]);
            if ($method==='POST') response(['data'=>$learning->check((int)$m[1],$body['answer']??null,$semester)]);
        }
        if ($method==='GET' && preg_match('#^/semester-learning/playback/([1-9][0-9]{0,17})$#D',$route,$m)) {
            // The existing current-semester, enrolled-course and paid Study Hub checks run first.
            $lesson=$learning->video($walletDb,(int)$m[1],false,(string)($_GET['semester']??''));
            require_once $root.'/nu-mobile/media/service.php';
            $hosted=nu_media_hosted($pdo,(int)$lesson['id']);
            if (!$hosted || $hosted['state']!=='ready') failure(404,'STREAM_UNAVAILABLE','This hosted lecture is unavailable.');
            $signed=nu_media_signed($hosted['stream_uid']);
            response(['data'=>['hls'=>$signed['hls'],'expires_at'=>$signed['expires_at']]]);
        }
        if ($method==='GET' && preg_match('#^/semester-learning/video/([1-9][0-9]{0,17})$#D',$route,$m)) {
            $video=$learning->video($walletDb,(int)$m[1],($_GET['download']??'')==='1',(string)($_GET['semester']??''));
            require_once $root.'/nu-mobile/media/service.php';
            if (nu_media_hosted($pdo,(int)$video['id'])) failure(422,'APP_UPDATE_REQUIRED','Update the NOUN Update app to watch this hosted lecture.');
            NuSemesterLearning::stream($video);
        }
        failure(404,'LEARNING_ROUTE','This learning action is unavailable.');
    }
    if ($route==='/workspace'||$route==='/workspace/outcome') {
        require_once $root.'/nu-mobile/workspace/service.php';
        $semester=null;
        if(NuStudentWorkspace::periodEnabled($pdo)){
            // Central authentication does not load the mobile database configuration.
            require_once $root.'/nu-mobile/bootstrap.php';
            require_once $root.'/nu-mobile/semester-learning/service.php';
            $semester=nu_learning_current_semester($nuConfig);
        }
        $workspace=new NuStudentWorkspace($pdo,$semester);
        if($route==='/workspace/outcome'&&$method==='POST'){
            try{response(['data'=>$workspace->outcome($accountId,$body)]);}
            catch(InvalidArgumentException $e){failure(422,'INVALID_OUTCOME',$e->getMessage());}
        }
        if ($method==='GET') response(['data'=>$workspace->get($accountId)]);
        if ($method==='POST') {
            try { response(['data'=>$workspace->save($accountId,$body)]); }
            catch (RuntimeException $e) {
                if ($e->getMessage()==='WORKSPACE_CONFLICT') failure(409,'WORKSPACE_CONFLICT','Your student workspace changed on another device. Refresh and save again.');
                throw $e;
            }
        }
        failure(405,'METHOD_NOT_ALLOWED','This workspace request is not supported.');
    }
    if ($route==='/saved-resources') {
        require_once $root.'/nu-mobile/saved-resources/service.php';
        $savedResources=new NuSavedResources($pdo);
        try {
            if($method==='GET')response(['data'=>$savedResources->all($accountId)]);
            if($method==='POST')response(['data'=>$savedResources->save($accountId,$body)]);
        } catch(InvalidArgumentException $e) {
            failure(422,'INVALID_SAVED_RESOURCE',$e->getMessage());
        }
        failure(405,'METHOD_NOT_ALLOWED','This saved-resource request is not supported.');
    }
    if ($route==='/app/support/initiate') {
        if ($method!=='POST') failure(405,'METHOD_NOT_ALLOWED','Open a mobile support request.');
        require_once $root.'/nu-mobile/support/service.php';
        try {
            $result=(new NuMobileSupport($pdo))->initiate($accountId,$body);
            if (($result['status']??null)==='rate_limited') failure(429,'SUPPORT_RATE_LIMIT','Try again later.');
            response(['data'=>$result]);
        } catch (InvalidArgumentException $error) {
            failure(422,'INVALID_SUPPORT',$error->getMessage());
        }
    }
    if ($route==='/profile/settings') {
        require_once $root.'/nu-mobile/account-settings/service.php';
        $settings=new NuAccountSettings($pdo);
        try {
            if($method==='GET')response(['data'=>$settings->get($accountId)]);
            if($method==='POST')response(['data'=>$settings->save($accountId,$body)]);
        } catch(InvalidArgumentException $e) {
            failure(422,'INVALID_ACCOUNT_SETTINGS',$e->getMessage());
        }
        failure(405,'METHOD_NOT_ALLOWED','This settings request is not supported.');
    }
    if (preg_match('#^/study/([A-Z]{2,5}[0-9]{3})/state$#D',$route,$studyMatch)) {
        require_once $root.'/nu-mobile/study-state/service.php';
        $studyState=new NuStudyState($pdo);
        try {
            if($method==='GET')response(['data'=>$studyState->get($accountId,$studyMatch[1])]);
            if($method==='POST')response(['data'=>$studyState->save($accountId,$studyMatch[1],$body)]);
        } catch(InvalidArgumentException $e) {
            failure(422,'INVALID_STUDY_STATE',$e->getMessage());
        } catch(RuntimeException $e) {
            if($e->getMessage()==='STUDY_STATE_CONFLICT')failure(409,'STUDY_STATE_CONFLICT','Your study progress changed on another device. Review the latest notes before saving again.');
            throw $e;
        }
        failure(405,'METHOD_NOT_ALLOWED','This study progress request is not supported.');
    }
    if(isset($companion)) {
        if($method==='GET' && $route==='/premium/status') response(['data'=>$companion->entitlement($accountId)]);
        if($method==='GET' && $route==='/profile/preferences') response(['data'=>$companion->preferences($accountId)]);
        if($method==='POST' && $route==='/profile/preferences') response(['data'=>$companion->savePreferences($accountId,$body)]);
        if($method==='GET' && $route==='/motivation/saved') response(['data'=>['items'=>$companion->savedQuotes($accountId)]]);
        if($method==='POST' && $route==='/motivation/saved') {
            if(!is_int($body['quote_id']??null)||!is_bool($body['saved']??null))throw new InvalidArgumentException('Send a valid quote selection.');
            $companion->saveQuote($accountId,$body['quote_id'],$body['saved']);
            response(['data'=>['saved'=>$body['saved']]]);
        }
        if($method==='GET' && $route==='/premium/analytics/pop') {
            $entitlement=$companion->entitlement($accountId);
            if(empty($entitlement['active']) || empty($entitlement['features']['pop_analytics'])) {
                failure(403,'PREMIUM_FEATURE_REQUIRED','Active NOUN Update Premium is required for this analytics view. Your exam practice remains available without this analytics layer.');
            }
            $email=verifiedAccountEmail($pdo,$accountId);
            if($email===null)failure(409,'ACCOUNT_EMAIL_REQUIRED','Verify your account email before loading analytics.');
            require_once $root.'/nu-mobile/companion/analytics.php';
            require_once $root.'/nu-mobile/pop-practice/cache.php';
            $analytics=new NuPremiumAnalytics($pdo,null,
                static fn(string $email):array=>NuWebsitePopBank::connect($root)->history($email));
            response(['data'=>$analytics->pop($email)]);
        }
    }
    if ($method==='GET' && $route==='/app/bootstrap') {
        // A failed optional service must not invalidate an authenticated account.
        // Do not fall back to unscoped courses when the semester controller fails.
        $bootstrapWorkspace=null;
        $workspaceWarning=null;
        try {
            require_once $root.'/nu-mobile/workspace/service.php';
            $semester=null;
            if(NuStudentWorkspace::periodEnabled($pdo)){
                require_once $root.'/nu-mobile/bootstrap.php';
                require_once $root.'/nu-mobile/semester-learning/service.php';
                $semester=nu_learning_current_semester($nuConfig);
            }
            $bootstrapWorkspace=(new NuStudentWorkspace($pdo,$semester))->get($accountId);
        } catch (Throwable $e) {
            error_log('[CENTRAL MOBILE WORKSPACE] '.get_class($e).' '.$e->getCode());
            $workspaceWarning='Your course workspace is temporarily unavailable. Your student account remains signed in.';
        }
        $bootstrapSettings=null;
        $settingsWarning=null;
        try {
            require_once $root.'/nu-mobile/account-settings/service.php';
            $bootstrapSettings=(new NuAccountSettings($pdo))->get($accountId);
        } catch (Throwable $e) {
            error_log('[CENTRAL MOBILE SETTINGS] '.get_class($e).' '.$e->getCode());
            $settingsWarning='Your account preferences are temporarily unavailable. Your student account remains signed in.';
        }
        $walletWarning=null;
        try{$walletSnapshot=optionalWalletSnapshot($pdo,$accountId);}
        catch(Throwable $e){
            error_log('[CENTRAL MOBILE WALLET] '.$e->getMessage());
            $walletSnapshot=['wallet_id'=>0,'wallet'=>null];
            $walletWarning='Your wallet is temporarily unavailable. Your student account remains available.';
        }
        $photoAvailable = false;
        $photoRevision = null;
        try {
            $photoService = $root.'/nu-mobile/profile-photo/service.php';
            if (is_file($photoService)) {
                require_once $photoService;
                $photoRevision = (new NuProfilePhoto($pdo))->revision($accountId);
                $photoAvailable = function_exists('imagecreatefromstring') && function_exists('imagejpeg');
            }
        } catch (Throwable $e) {
            // Keep authentication, workspace and wallet working before the optional migration.
            error_log('[CENTRAL MOBILE PHOTO] Profile photo storage unavailable.');
        }
        response(['data'=>[
            'profile'=>['id'=>$accountId,'name'=>$account['display_name'] ?: 'Student','email'=>$account['email'],
                'matric_number'=>$account['matric_no'] ?? null,'photo_revision'=>$photoRevision,
                'created_at'=>$account['created_at'] ?? null],
            'wallet'=>$walletSnapshot['wallet'],
            'wallet_warning'=>$walletWarning,
            'workspace'=>$bootstrapWorkspace,
            'workspace_warning'=>$workspaceWarning,
            'settings'=>$bootstrapSettings,
            'settings_warning'=>$settingsWarning,
            'feature_flags'=>[
                'central_account'=>true,
                'profile_photo'=>$photoAvailable,
                'wallet_linked'=>$walletSnapshot['wallet_id']>0,
                'wallet_available'=>$walletSnapshot['wallet']!==null,
                'wallet_funding'=>$walletSnapshot['wallet']!==null && is_readable($root.'/includes/wallet-funding-service.php'),
                'wallet_purchases'=>false,
                'premium_wallet_purchase'=>true,
                'premium_analytics'=>true,
                'workspace_sync'=>$bootstrapWorkspace!==null,
                'study_progress_sync'=>true,
                'saved_resource_sync'=>true,
                'account_settings_sync'=>$bootstrapSettings!==null,
            ]
        ]]);
    }
    if($method==='GET'&&$route==='/wallet/history'){
        $walletId=centralLinkedWalletUser($pdo,$accountId);
        if($walletId<1)failure(409,'WALLET_LINK_REQUIRED','Your account needs a wallet link. Please contact support.');
        $before=$_GET['before']??null;
        if($before!==null&&(!is_string($before)||!preg_match('/^[1-9][0-9]{0,19}$/D',$before)))failure(422,'WALLET_CURSOR','Refresh the transaction history.');
        require_once $root.'/includes/central-wallet-bootstrap.php';
        $walletDb=nu_cwallet_pdo();
        $active=$walletDb->prepare("SELECT 1 FROM nu_cwallet_users WHERE id=? AND status='active'");
        $active->execute([$walletId]);
        if(!$active->fetchColumn())failure(409,'WALLET_UNAVAILABLE','Your wallet is not available. Please contact support.');
        response(['data'=>['account_id'=>(string)$accountId]+walletLedgerPage($walletDb,$walletId,50,$before)]);
    }
    // Only recognised money routes may enter the existing wallet gate.
    if(!(($method==='GET' && $route==='/wallet') || ($method==='POST' && $route==='/premium/purchase')))
        failure(503,'NOT_AVAILABLE','This feature is being connected to your central account. Please try again later.');
    // Wallet and purchase operations below this point require an established link.
    $walletSnapshot=optionalWalletSnapshot($pdo,$accountId);
    $walletId=(int)$walletSnapshot['wallet_id'];
    if ($walletId < 1) failure(409,'WALLET_LINK_REQUIRED','Your account needs a wallet link. Please contact support.');
    $result=$walletSnapshot['wallet'];
    if (!is_array($result)) failure(409,'WALLET_UNAVAILABLE','Your wallet is not available. Please contact support.');
    if(isset($companion) && $method==='POST' && $route==='/premium/purchase') {
        $plan=$body['plan_id']??null;$price=$body['expected_price_minor']??null;$currency=$body['expected_currency']??null;
        $requestKey=(string)($_SERVER['HTTP_IDEMPOTENCY_KEY']??'');
        if(!is_string($plan)||!is_int($price)||!is_string($currency))failure(422,'INVALID_PURCHASE','Refresh Premium plans and try again.');
        $purchase=$companion->purchase($accountId,$walletId,$plan,$price,$currency,$requestKey);
        $purchase['entitlement']=$companion->entitlement($accountId);
        response(['data'=>$purchase]);
    }
    if ($method==='GET' && $route==='/wallet') response(['data'=>$result]);
    failure(503,'NOT_AVAILABLE','This feature is being connected to your central account. Please try again later.');
} catch (NuFailure $e) {
    failure($e->status,$e->reason,$e->getMessage());
} catch (NuCompanionException $e) {
    failure($e->status,$e->reason,$e->getMessage());
} catch (InvalidArgumentException $e) {
    failure(422,'INVALID_PREFERENCE',$e->getMessage());
} catch (Throwable $e) {
    error_log('[CENTRAL MOBILE API] '.$e->getMessage());
    failure(503,'UNAVAILABLE','The account service is temporarily unavailable. Please try again shortly.');
}

