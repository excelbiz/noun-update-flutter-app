<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');
header('Referrer-Policy: no-referrer');
function nu_send(array $data,int $status=200): never {
    http_response_code($status);echo json_encode(['data'=>$data],JSON_UNESCAPED_SLASHES|JSON_INVALID_UTF8_SUBSTITUTE);exit;
}
function nu_body(): array {
    if((int)($_SERVER['CONTENT_LENGTH']??0)>65536)throw new NuFailure(413,'TOO_LARGE','Request is too large.');
    $raw=file_get_contents('php://input',false,null,0,65537);
    if(strlen($raw?:'')>65536)throw new NuFailure(413,'TOO_LARGE','Request is too large.');
    try{$v=json_decode($raw?:'{}',true,64,JSON_THROW_ON_ERROR);}catch(Throwable $e){throw new NuFailure(400,'INVALID_JSON','Send a valid JSON object.');}
    if(!is_array($v)||array_is_list($v)&&$v!==[])throw new NuFailure(400,'INVALID_JSON','Send a JSON object.');return $v;
}
try {
    require_once dirname(__DIR__,2).'/nu-mobile/bootstrap.php';
    require_once dirname(__DIR__,2).'/nu-mobile/native.php';
    $method=$_SERVER['REQUEST_METHOD']??'GET';
    $path=parse_url($_SERVER['REQUEST_URI']??'',PHP_URL_PATH)?:'';
    $path='/'.trim(preg_replace('#^/api/v1(?:/index\.php)?#','',$path)??'','/');
    // Query-route fallback works on hosts where RewriteRule is unavailable.
    if(isset($_GET['route']))$path='/'.trim((string)$_GET['route'],'/');
    if($method==='GET'&&$path==='/')nu_send(['name'=>'NOUN Update mobile API','version'=>'1.0','health_url'=>'/api/v1/health','logo_url'=>$nuConfig['site_url'].'/images/logo.webp']);
    if($method==='GET'&&$path==='/services')nu_send(['items'=>nu_services($nuConfig)]);
    if($method==='GET'&&$path==='/project-writer'){
        require_once dirname(__DIR__,2).'/nu-mobile/writer.php';
        nu_send(nu_writer_config());
    }
    if ($method === 'GET' && ($path === '/past-questions' || $path === '/past-questions/pdf' || $path === '/tma-archive')) {
        require_once dirname(__DIR__,2).'/nu-mobile/past-questions/service.php';
        $code = nu_past_query($_GET['q']??'');
        $source = $path === '/tma-archive' ? null : nu_past_source($nuConfig);
        if ($path === '/tma-archive' || ($path === '/past-questions' && $source===null)) {
            require_once dirname(__DIR__,2).'/nu-mobile/tma/archive.php';
            nu_send(['items'=>nu_archive_search($code,$path==='/tma-archive')]);
        }
        if ($path === '/past-questions') nu_send(['items'=>array_values(nu_past_catalogue($nuConfig['root'],$source,$code))]);
        $pdf=nu_past_pdf($nuConfig['root'],$code,$_GET['document']??null,$source);
        header('Content-Type: application/pdf');
        header('Content-Disposition: inline');
        header('Content-Length: '.filesize($pdf));
        readfile($pdf);exit;
    }
    if($method==='GET' && preg_match('#^/pop-practice(?:/([a-z0-9][a-z0-9-]{1,79}))?$#D',$path,$popMatch)){
        require_once dirname(__DIR__,2).'/nu-mobile/pop-practice/service.php';
        $file=$nuConfig['pop_papers_file']??getenv('NU_POP_PAPERS_FILE');
        $pop=new NuPublishedPopPapers($nuConfig['root'],is_string($file)?$file:null);
        nu_send(isset($popMatch[1])?$pop->paper($popMatch[1]):$pop->catalogue(
            is_string($_GET['course']??null)?$_GET['course']:'',
            is_string($_GET['difficulty']??null)?$_GET['difficulty']:''));
    }
    if($method==='GET'&&preg_match('#^/information/([a-z-]+)$#D',$path,$m)){
        require_once dirname(__DIR__,2).'/nu-mobile/information.php';
        nu_send(nu_native_information($nuConfig,$m[1]));
    }
    // Public academic resources depend on their own source, never on wallet availability.
    if ($method==='GET'&&$path==='/exam-summaries') {
        nu_send(nu_exam_catalogue(nu_connect($nuConfig['content_db']),is_string($_GET['q']??null)?$_GET['q']:'',(int)($_GET['page']??1)));
    }
    if ($method==='GET'&&$path==='/course-summaries/catalogue') {
        require_once dirname(__DIR__,2).'/nu-mobile/study-commerce/courses.php';
        nu_send(nu_summary_catalogue(nu_summary_source($nuConfig),is_string($_GET['q']??null)?$_GET['q']:'',(int)($_GET['page']??1)));
    }
    if($method==='GET'&&$path==='/calendar'){
        $file=$nuConfig['root'].'/academic-calendar-core/calendar.php';
        if(!is_file($file))throw new NuFailure(503,'UNAVAILABLE','The calendar is temporarily unavailable.');
        require_once $file;
        $calendar=nac_public(nac_read());
        if(is_array($calendar['events']??null)){
            $calendar['events']=array_values(array_filter($calendar['events'],static fn($event)=>
                is_array($event)&&!nu_pas_label($event['title']??null)&&!nu_pas_label($event['category']??null)));
        }
        nu_send($calendar);
    }
    if($method==='GET'&&($path==='/materials'||preg_match('#^/materials/[0-9]+/pdf$#D',$path)||preg_match('#^/posts/[a-z]+(?:/[0-9]+)?$#D',$path))){
        $content=nu_connect($nuConfig['content_db']);
        if($method==='GET'&&$path==='/materials')nu_send(nu_materials($content,(string)($_GET['q']??''),(int)($_GET['page']??1)));
        if($method==='GET'&&preg_match('#^/materials/([0-9]+)/pdf$#D',$path,$m)){
            $file=nu_material_file($content,$nuConfig,(int)$m[1]);header('Content-Type: application/pdf');header('Content-Length: '.filesize($file));readfile($file);exit;
        }
        if($method==='GET'&&preg_match('#^/posts/([a-z]+)(?:/([0-9]+))?$#D',$path,$m)){
            nu_send(nu_posts($content,$nuConfig,$m[1],(int)($_GET['page']??1),isset($m[2])?(int)$m[2]:null));
        }
    }
    if($method==='GET'&&$path==='/academic/assessments'){
        if(($nuConfig['academic_classification_enabled']??false)!==true)
            throw new NuFailure(503,'ACADEMIC_CLASSIFICATION_SETUP','Assessment classifications are not available yet.');
        try{
            $raw=$_GET['courses']??'';
            if(!is_string($raw)||strlen($raw)>2200)throw new InvalidArgumentException('Send up to 60 exact course codes.');
            $codes=[];
            foreach(explode(',',$raw) as $value){
                $code=nu_exact_course_code($value);
                if($code===null)throw new InvalidArgumentException('Use valid course codes such as CIT411.');
                $codes[$code]=true;
            }
            if(count($codes)>60)throw new InvalidArgumentException('Check at most 60 courses at a time.');
            require_once dirname(__DIR__,2).'/nu-mobile/semester-learning/service.php';
            $semester=NuAssessmentClassifier::semester($_GET['semester']??nu_learning_current_semester($nuConfig));
            $programme=NuAssessmentClassifier::context($_GET['programme']??'');
            $faculty=NuAssessmentClassifier::context($_GET['faculty']??'');
        }catch(InvalidArgumentException $e){
            throw new NuFailure(422,'INVALID_ACADEMIC_CONTEXT',$e->getMessage());
        }
        try{
            $rules=new NuAcademicRulebook(nu_connect($nuConfig['content_db']));
            nu_send($rules->lookup(array_keys($codes),$semester,$programme,$faculty));
        }catch(Throwable $e){
            error_log('[MOBILE ACADEMICS] Lookup unavailable: '.get_class($e));
            throw new NuFailure(503,'ACADEMIC_CLASSIFICATION_SETUP','Assessment classifications are temporarily unavailable.');
        }
    }
    if($method==='GET' && $path==='/academic/semester'){
        require_once dirname(__DIR__,2).'/nu-mobile/semester-learning/service.php';
        header('Cache-Control: no-store');
        nu_send(['semester'=>nu_learning_current_semester($nuConfig)]);
    }
    if (($method==='GET'&&in_array($path,['/fees/options','/timetable','/timetable/general'],true))
        ||($method==='POST'&&$path==='/fees/calculate')) {
        $content=nu_connect($nuConfig['content_db']);
        if($path==='/fees/options')nu_send(nu_fee_options($content));
        if($path==='/fees/calculate')nu_send(nu_fees($content,nu_body()));
        $rules=null;
        if(($nuConfig['academic_classification_enabled']??false)===true){
            try{
                $rules=new NuAcademicRulebook($content);
                $rules->active();
            }catch(Throwable $e){
                $rules=null;
                error_log('[MOBILE ACADEMICS] Timetable labels unavailable: '.get_class($e));
            }
        }
        try{
            require_once dirname(__DIR__,2).'/nu-mobile/semester-learning/service.php';
            $semester=NuAssessmentClassifier::semester(nu_learning_current_semester($nuConfig));
            $faculty=NuAssessmentClassifier::context($_GET['faculty']??'');
            $programme=NuAssessmentClassifier::context($_GET['programme']??'');
        }catch(InvalidArgumentException $e){
            throw new NuFailure(422,'INVALID_ACADEMIC_CONTEXT',$e->getMessage());
        }
        $query=is_string($_GET['q']??null)?$_GET['q']:'';
        if($path==='/timetable/general')nu_send(nu_general_timetable($content,$query,(int)($_GET['page']??1),$rules,$semester));
        $raw=$_GET['courses']??'';
        if(!is_string($raw)||strlen($raw)>2200)throw new NuFailure(422,'INVALID_COURSE','Send up to 60 exact course codes.');
        nu_send(nu_timetable($content,$raw,$faculty,null,$rules,$programme,$semester,
            ($nuConfig['academic_timetable_legacy_batch_aliases']??true)===true));
    }
    if($method==='GET'&&preg_match('#^/study/([A-Z]{2,5}[0-9]{3})$#D',$path,$m)){
        $source=nu_connect($nuConfig['summary_db']??$nuConfig['wallet_db']);
        nu_send(nu_study(new NuStore($source,$source,$nuConfig),$m[1]));
    }
    $db=nu_connect($nuConfig['wallet_db']);
    $content=nu_connect($nuConfig['content_db']);
    $store=new NuStore($db,$content,$nuConfig);
    if($method==='GET'&&$path==='/health'){
        $store->transactional(['summary_users','summary_transactions','nu_app_sessions','nu_app_orders','nu_app_order_items','nu_app_quotes','nu_app_profiles','nu_app_resets','nu_app_study_state']);
        nu_send(['status'=>'ok','version'=>'1.0']);
    }
    $ip=(string)($_SERVER['REMOTE_ADDR']??'unknown');
    if($method==='POST'&&$path==='/auth/register')nu_send(nu_register($store,nu_body(),$ip));
    if($method==='POST'&&$path==='/auth/reset-request')nu_send(nu_reset_request($store,nu_body(),$ip));
    if($method==='POST'&&$path==='/auth/reset-finish')nu_send(nu_reset_finish($store,nu_body(),$ip));
    if($method==='POST'&&$path==='/auth/login'){$b=nu_body();nu_send($store->login((string)($b['email']??''),(string)($b['password']??''),$ip));}
    if($method==='POST'&&$path==='/auth/refresh'){$store->rate('refresh',$ip,60,900);$b=nu_body();nu_send($store->refresh((string)($b['refresh_token']??'')));}
    if($method==='GET'&&$path==='/download'){
        $file=$store->takeDownload((string)($_GET['ticket']??''));
        header('Content-Type: application/octet-stream');
        header('Content-Disposition: attachment; filename="'.preg_replace('/[^A-Za-z0-9._-]/','_',$file['name']).'"');
        header('Content-Length: '.filesize($file['path']));readfile($file['path']);exit;
    }
    $header=(string)($_SERVER['HTTP_AUTHORIZATION']??$_SERVER['REDIRECT_HTTP_AUTHORIZATION']??'');
    $token=preg_match('/^Bearer ([a-f0-9]+)$/D',$header,$m)?$m[1]:'';
    $u=$token!==''?$store->authenticate($token):null;
    if($method==='GET'&&$path==='/app/bootstrap'){
        nu_send(['profile'=>$u?$store->profile($u):null,'services'=>nu_services($nuConfig),
            'logo_url'=>$nuConfig['site_url'].'/images/logo.webp',
            'wallet'=>$u?$store->wallet((int)$u['id']):null,'feature_flags'=>['quizly'=>false,'live_content'=>true,'exam_summary_wallet'=>true,'course_summary_wallet'=>true]]);
    }
    if(!$u)throw new NuFailure(401,'LOGIN_REQUIRED','Sign in using your Course Summary account.');
    $uid=(int)$u['id'];
    if($method==='POST'&&$path==='/auth/logout'){$store->run('UPDATE nu_app_sessions SET revoked=1 WHERE id=?',[$u['session_id']]);nu_send(['signed_out'=>true]);}
    if($method==='GET'&&$path==='/profile')nu_send(nu_profile_details($store,$uid));
    if($method==='POST'&&$path==='/profile')nu_send(nu_profile_save($store,$uid,nu_body()));
    if(preg_match('#^/study/([A-Z]{2,5}[0-9]{3})/state$#D',$path,$m)){
        if($method==='GET'){$r=$store->row('SELECT state_json FROM nu_app_study_state WHERE user_id=? AND course_code=?',[$uid,$m[1]]);nu_send($r?json_decode($r['state_json'],true):[]);}
        if($method==='POST'){$b=nu_body();$store->rate('study-save',(string)$uid,120,900);$store->run('INSERT INTO nu_app_study_state(user_id,course_code,state_json) VALUES (?,?,?) ON DUPLICATE KEY UPDATE state_json=VALUES(state_json),updated_at=NOW()',[$uid,$m[1],json_encode($b,JSON_THROW_ON_ERROR)]);nu_send(['saved'=>true]);}
    }
    if($path==='/course-summary'){
        $allowed=['get_courses'=>'GET','check_access'=>'GET','summarize_init'=>'POST','summarize_section'=>'POST'];$action=(string)($_GET['action']??'');
        if(($allowed[$action]??null)!==$method)throw new NuFailure(404,'NOT_FOUND','Summary action unavailable.');
        $store->rate('course-summary',(string)$uid,60,900);$store->transactional(['summary_users','summary_transactions','user_summaries']);
        if($method==='POST'){$b=nu_body();if($action==='summarize_init'&&(!is_numeric($b['expected_price']??null)||(float)$b['expected_price']!== (float)max(0,(int)(env_value('SUMMARY_PRICE','500')??'500'))))throw new NuFailure(409,'PRICE_CHANGED','The summary price has changed. Review the current price and try again.');}
        $nuNativeUser=$u;$pdo=$db;require dirname(__DIR__,2).'/nu-mobile/course-actions.php';exit;
    }
    if($method==='GET'&&$path==='/wallet')nu_send($store->wallet($uid));
    if($method==='POST'&&$path==='/wallet/fund'){
        $store->rate('fund',(string)$uid,15,900);$b=nu_body();
        if(!is_int($b['amount_kobo']??null))throw new NuFailure(422,'INVALID_AMOUNT','amount_kobo must be an integer.');
        nu_send($store->fund($u,$b['amount_kobo'],(string)($_SERVER['HTTP_IDEMPOTENCY_KEY']??'')));
    }
    if($method==='POST'&&preg_match('#^/wallet/fund/(NUW-[0-9]+-[A-F0-9]{20})/verify$#D',$path,$m)){
        $store->rate('verify',(string)$uid,30,900);nu_send($store->verifyFunding($uid,$m[1]));
    }
    if($method==='POST'&&$path==='/exam-summaries/quote'){
        $store->rate('quote',(string)$uid,60,900);$b=nu_body();
        if(!is_array($b['file_ids']??null))throw new NuFailure(422,'INVALID_CART','file_ids must be an array.');
        nu_send($store->quote($uid,$b['file_ids']));
    }
    if($method==='POST'&&$path==='/exam-summaries/purchase'){
        $b=nu_body();nu_send($store->purchase($uid,(string)($b['quote_id']??''),(string)($_SERVER['HTTP_IDEMPOTENCY_KEY']??'')));
    }
    if($method==='GET'&&$path==='/orders')nu_send(['items'=>$store->run('SELECT id,reference,total_kobo,created_at FROM nu_app_orders WHERE user_id=? ORDER BY id DESC LIMIT 100',[$uid])->fetchAll()]);
    if($method==='GET'&&preg_match('#^/orders/([0-9]+)$#D',$path,$m))nu_send($store->order($uid,(int)$m[1]));
    if($method==='POST'&&preg_match('#^/downloads/([0-9]+)$#D',$path,$m))nu_send($store->downloadTicket($uid,(int)$m[1]));
    throw new NuFailure(404,'NOT_FOUND','API route not found.');
}catch(Throwable $e){
    $known=$e instanceof NuFailure;$status=$known?$e->status:503;
    $requestId=bin2hex(random_bytes(8));
    if(!$known)error_log('NU mobile request '.$requestId.' failed: '.get_class($e));
    http_response_code($status);
    if($status===429)header('Retry-After: 900');
    echo json_encode(['error'=>['code'=>$known?$e->reason:'SERVICE_UNAVAILABLE',
        'message'=>$known?$e->getMessage():'This service is temporarily unavailable. Please retry shortly.', 'request_id'=>$requestId]]);
}

