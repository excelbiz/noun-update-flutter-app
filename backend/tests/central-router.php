<?php
declare(strict_types=1);

// HTTP contract tests with an explicitly isolated authentication fixture.
// This does not test production credentials or replace central-auth.php.
$pdo = new PDO('mysql:host=127.0.0.1;port=3306;charset=utf8mb4', 'root', 'test-only-password', [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
$pdo->exec('CREATE DATABASE IF NOT EXISTS nu_mobile_router_test CHARACTER SET utf8mb4');
$pdo->exec('USE nu_mobile_router_test');
$pdo->exec("CREATE TABLE IF NOT EXISTS nu_accounts (id BIGINT UNSIGNED PRIMARY KEY, email VARCHAR(191) NOT NULL, email_verified_at TIMESTAMP NULL) ENGINE=InnoDB");
if(!$pdo->query("SHOW COLUMNS FROM nu_accounts LIKE 'status'")->fetch())$pdo->exec("ALTER TABLE nu_accounts ADD status VARCHAR(20) NOT NULL DEFAULT 'active'");
$pdo->exec(file_get_contents(dirname(__DIR__).'/sql/study-arena-0.10.41.sql'));
$pdo->exec(file_get_contents(dirname(__DIR__).'/sql/update-room-0.10.42.sql'));
$pdo->exec('DELETE FROM nu_arena_awards');
$pdo->exec('DELETE FROM nu_update_room_presence');
// Fixture values are synthetic awarded totals: no production rows or wallet credit.
$pdo->exec("INSERT INTO nu_arena_awards(match_id,account_id,rival_id,semester_key,course_code,alias,xp,reward_xp,day_key) VALUES
 ('aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',1,2,'2027_1','GST111','Fixture',8500,0,'2026-12-30'),
 ('bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',2,1,'2027_1','GST111','Other',250,0,'2026-12-30')");
$pdo->exec("INSERT IGNORE INTO nu_accounts (id,email) VALUES(1,'fixture@example.test'),(2,'other@example.test'),(3,'separate@example.test')");
$pdo->exec('CREATE TABLE IF NOT EXISTS nu_auth_sessions(token_hash CHAR(64) PRIMARY KEY, revoked_at DATETIME NULL, expires_at DATETIME NOT NULL)');
$pdo->exec('DELETE FROM nu_auth_sessions');
$pdo->exec('CREATE TABLE IF NOT EXISTS nu_auth_login_attempts(identifier_hash CHAR(64),attempted_at DATETIME DEFAULT CURRENT_TIMESTAMP)');
$pdo->exec('DELETE FROM nu_auth_login_attempts');
$pdo->prepare('INSERT INTO nu_auth_sessions(token_hash,expires_at) VALUES(?,NOW()+INTERVAL 1 DAY)')->execute([hash('sha256',str_repeat('a',64))]);
$pdo->exec('DROP TABLE IF EXISTS nu_mobile_profile_photos');
$pdo->exec('DROP TABLE IF EXISTS nu_mobile_editorial_posts');
$pdo->exec(file_get_contents(dirname(__DIR__).'/sql/companion.sql'));
$pdo->exec("UPDATE nu_mobile_configuration SET features_json=JSON_REMOVE(features_json,'$.premium_papers_browse') WHERE id=1");
$temp=sys_get_temp_dir().'/nu-central-router-'.bin2hex(random_bytes(8));
$root=$temp.'/public_html';
mkdir($root.'/api/central',0700,true);
mkdir($root.'/api/premium-tma',0700,true);
mkdir($temp.'/nounupdate-private/masters',0700,true);
mkdir($root.'/includes',0700,true);
mkdir($root.'/admin/mobile',0700,true);
mkdir($root.'/power-space',0700,true);
mkdir($root.'/sessions',0700,true);
copy(dirname(__DIR__).'/public_html/api/central/index.php',$root.'/api/central/index.php');
foreach (['admin/mobile/index.php','admin/mobile/academics.php','power-space/mobile-app-management.php','power-space/mobile-study-setup.php',
    'power-space/mobile-exam-summary-files.php','power-space/youtube_uploads.php','api/youtube-lectures.php'] as $path) {
    copy(dirname(__DIR__).'/public_html/'.$path, $root.'/'.$path);
}
foreach(['workspace','account-settings','profile-photo','companion','community','semester-learning'] as $module){
    mkdir($root.'/nu-mobile/'.$module,0700,true);
    copy(dirname(__DIR__).'/public_html/nu-mobile/'.$module.'/service.php',$root.'/nu-mobile/'.$module.'/service.php');
}
mkdir($root.'/nu-mobile/academic',0700,true);
mkdir($root.'/nu-mobile/study-commerce',0700,true);
mkdir($root.'/nu-mobile/tma',0700,true);
mkdir($root.'/nu-mobile/support',0700,true);
foreach (['mock','pop-practice','migrations','arena','youtube','media'] as $module) mkdir($root.'/nu-mobile/'.$module,0700,true);
foreach (['mock-native.sql','mock-website-sync.sql','pop-mobile-grading.sql'] as $migration) {
    copy(dirname(__DIR__).'/sql/'.$migration,$root.'/nu-mobile/migrations/'.$migration);
}
foreach (['arena/service.php','community/update-room.php','support/service.php','community/sharing.php','academic/course-code.php','academic/classification.php','content.php','core.php','bootstrap.php','editorial.php','account-auth.php',
    'premium-papers.php','paper-reader.php','render-paper.py','admin-access.php','study-commerce/wallet.php',
    'study-commerce/website-orders.php','study-commerce/pdfs.php','study-commerce/funding.php','study-commerce/summary-reader.php','study-commerce/exam-catalogue.php',
    'tma/solver.php','study-setup.php','companion/analytics.php','mock/service.php','mock/grade.php',
    'mock/course-registration.php','mock/website-account.php','mock/website-history.php',
    'pop-practice/cache.php','pop-practice/website-engine.php','youtube/catalog.php','media/service.php'] as $file) {
    copy(dirname(__DIR__).'/public_html/nu-mobile/'.$file,$root.'/nu-mobile/'.$file);
}
require_once dirname(__DIR__).'/public_html/nu-mobile/editorial.php';
file_put_contents($root.'/includes/central-auth.php', <<<'PHP'
<?php
const NU_AUTH_COOKIE='nu_fixture_session';
function nu_auth_pdo(): PDO {
    return new PDO('mysql:host=127.0.0.1;port=3306;dbname=nu_mobile_router_test;charset=utf8mb4','root','test-only-password',[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
}
function nu_auth_login(string $identifier,string $password,bool $remember): void {
    if($identifier!=='fixture@example.test'||$password!=='fixture-password')throw new RuntimeException('Invalid fixture login');
    setcookie(NU_AUTH_COOKIE,str_repeat('a',64),['httponly'=>true,'samesite'=>'Strict']);
}
function nu_auth_ip(): string { return '127.0.0.1'; }
function nu_auth_identifier_hash(string $id): string { return hash('sha256',$id); }
function nu_auth_record_attempt(PDO $pdo,string $id,bool $success): void {
    $pdo->prepare('INSERT INTO nu_auth_login_attempts(identifier_hash) VALUES(?)')->execute([nu_auth_identifier_hash($id)]);
}
function nu_auth_register(string $email,string $password,string $name): void {
    if ($email!=='new-student@example.test'||$password!=='fixture-new-password'||$name!=='New Student')
        throw new LogicException('Invalid fixture registration.');
    file_put_contents(dirname(__DIR__).'/registered-fixture',$email);
}
function nu_auth_request_password_reset(string $identifier): void {
    if ($identifier!=='fixture@example.test') throw new LogicException('Expected canonical fixture account.');
    file_put_contents(dirname(__DIR__).'/recovery-fixture',$identifier);
}
function nu_auth_reset_password(string $token,string $password): void {
    if ($token!==str_repeat('f',64)||$password!=='fixture-reset-password') throw new RuntimeException('Invalid fixture reset.');
    file_put_contents(dirname(__DIR__).'/reset-fixture','used');
}
function nu_current_account(bool $touch=true): ?array {
    return match($_COOKIE[NU_AUTH_COOKIE]??''){
        str_repeat('a',64)=>['id'=>1,'email'=>'fixture@example.test','display_name'=>'Fixture Student'],
        str_repeat('b',64)=>['id'=>2,'email'=>'other@example.test','display_name'=>'Other Student'],
        str_repeat('c',64)=>['id'=>3,'email'=>'separate@example.test','display_name'=>'Separate Student'],
        default=>null,
    };
}
function nu_auth_wallet_user_id(array $account): int { return $account['id']+100; }
PHP);
file_put_contents($root.'/includes/central-wallet-auth.php', <<<'PHP'
<?php
require_once __DIR__.'/central-auth.php';
function nu_wallet_csrf_token(string $scope): string {return 'fixture-'.$scope;}
function nu_wallet_verify_csrf(string $token,string $scope): void {
    if(!hash_equals(nu_wallet_csrf_token($scope),$token))throw new InvalidArgumentException('Invalid token.');
}
PHP);
file_put_contents($root.'/power-space/connection-string.php', <<<'PHP'
<?php
$GLOBALS['fixture_power_space_connection_loads']=($GLOBALS['fixture_power_space_connection_loads']??0)+1;
$conn=new mysqli('127.0.0.1','root','test-only-password','nu_mobile_router_test',3306);
PHP);
// Model the real shared header and sidebar: they use the page's existing mysqli
// handle, and must not create another connection or receive the Central PDO.
file_put_contents($root.'/power-space/header.php', <<<'PHP'
<?php
if(($GLOBALS['fixture_power_space_connection_loads']??0)!==1)throw new RuntimeException('Power Space opened the connection more than once');
if(!($conn instanceof mysqli))throw new RuntimeException('Power Space header lacks its mysqli connection');
$headerStmt=mysqli_prepare($conn,'SELECT id FROM admin_login WHERE username=?');
$headerUser='fixture-power-admin';mysqli_stmt_bind_param($headerStmt,'s',$headerUser);
mysqli_stmt_execute($headerStmt);mysqli_stmt_bind_result($headerStmt,$headerId);
if(!mysqli_stmt_fetch($headerStmt)||(int)$headerId!==51)throw new RuntimeException('Power Space header changed databases');
mysqli_stmt_close($headerStmt);
echo '<!doctype html><html><head><title>Fixture Power Space</title></head><!-- verified header connection -->';
PHP);
file_put_contents($root.'/power-space/notification-logout-sidebar.php', <<<'PHP'
<?php
if(!($conn instanceof mysqli))throw new RuntimeException('Power Space sidebar lacks its mysqli connection');
echo '<!-- verified sidebar connection -->';
PHP);
foreach (['sidebar-settings.php','footer.php','footer-js.php'] as $layout)file_put_contents($root.'/power-space/'.$layout,'');
$pdo->exec('CREATE TABLE IF NOT EXISTS admin_login (id INT PRIMARY KEY, username VARCHAR(80) UNIQUE)');
$pdo->exec("INSERT IGNORE INTO admin_login VALUES (51,'fixture-power-admin')");
$powerSession=str_repeat('a3',16);
$unknownSession=str_repeat('b2',16);
$legacySession=str_repeat('d4',16);
file_put_contents($root.'/sessions/sess_'.$powerSession,'username|'.serialize('fixture-power-admin'));
file_put_contents($root.'/sessions/sess_'.$unknownSession,'username|'.serialize('unknown'));
file_put_contents($root.'/sessions/sess_'.$legacySession,'admin_id|'.serialize(51));
putenv('NU_MOBILE_ADMIN_ACCOUNT_IDS');
// Emulate the deployed validation failure without installing wallet tables.
file_put_contents($root.'/includes/central-wallet-bootstrap.php', <<<'PHP'
<?php
function nu_cwallet_pdo(): PDO {
    if (!is_file(dirname(__DIR__).'/wallet-ready')) throw new RuntimeException('Fixture: wallet tables unavailable');
    return nu_auth_pdo();
}
PHP);
$socket=stream_socket_server('tcp://127.0.0.1:0',$errno,$errstr);
if(!$socket)throw new RuntimeException($errstr);
$address=stream_socket_get_name($socket,false);
fclose($socket);
$log=$root.'/server.log';
$process=proc_open([PHP_BINARY,'-d','session.save_path='.$root.'/sessions','-d','session.name=PHPSESSID','-S',$address,'-t',$root],
    [0=>['pipe','r'],1=>['file',$log,'a'],2=>['file',$log,'a']],$pipes);
if(!is_resource($process))throw new RuntimeException('HTTP test server did not start');
fclose($pipes[0]);
$checks=0;
function check(bool $ok,string $message): void {global $checks;if(!$ok)throw new RuntimeException($message);$checks++;echo "PASS: $message\n";}
function request(string $route,string $method='GET',array|string|null $body=null,bool $bearer=true,bool $cookie=false,string $media='application/json',string $identity='a',?string $etag=null,array $query=[],?string $requestKey=null): array {
    global $address;
    $headers=['Content-Type: '.$media,'Connection: close'];
    if($etag!==null)$headers[]='If-None-Match: '.$etag;
    if($requestKey!==null)$headers[]='Idempotency-Key: '.$requestKey;
    if($bearer)$headers[]='Authorization: Bearer '.str_repeat($identity,64);
    if($cookie)$headers[]='Cookie: nu_fixture_session='.str_repeat('a',64);
    $context=stream_context_create(['http'=>['method'=>$method,'header'=>implode("\r\n",$headers),'content'=>is_array($body)?json_encode($body):($body??''),'ignore_errors'=>true,'timeout'=>5]]);
    $response=file_get_contents('http://'.$address.'/api/central/index.php?'.http_build_query(['route'=>$route]+$query),false,$context);
    preg_match('/\s(\d{3})\s/',$http_response_header[0]??'',$match);
    $status=(int)($match[1]??0);
    $json=array_filter($http_response_header,static fn($h)=>stripos($h,'Content-Type: application/json')===0);
    return [$status,$json&&$status!==304?json_decode((string)$response,true,512,JSON_THROW_ON_ERROR):$response,$http_response_header];
}
function managementRequest(string $path, string $cookie='', ?array $fields=null): array {
    global $address;
    $headers=['Connection: close'];
    if($cookie!=='')$headers[]='Cookie: '.$cookie;
    if($fields!==null)$headers[]='Content-Type: application/x-www-form-urlencoded';
    $context=stream_context_create(['http'=>[
        'method'=>$fields===null?'GET':'POST', 'content'=>$fields===null?'':http_build_query($fields),
        'header'=>implode("\r\n",$headers),'ignore_errors'=>true,'follow_location'=>0,'timeout'=>5,
    ]]);
    $body=file_get_contents('http://'.$address.$path,false,$context);
    preg_match('/\s(\d{3})\s/',$http_response_header[0]??'',$match);
    return [(int)($match[1]??0),(string)$body,$http_response_header];
}
try{
    $ready=false;
    for($i=0;$i<50;$i++){
        $connection=@stream_socket_client('tcp://'.$address,$errno,$errstr,0.1);
        if($connection){fclose($connection);$ready=true;break;}
        usleep(100000);
    }
    check($ready,'HTTP server starts');
    [$status,$support]=request('/app/support/config',bearer:false);
    check($status===200&&$support['data']['whatsapp_number']==='2349166272869','Mobile support uses a public contact configuration with the official default');
    $pdo->exec(file_get_contents(dirname(__DIR__).'/sql/mobile-support-0.10.26.sql'));
    $supportRequest=['reference'=>'NU-APP-0123456789ABCDEF','category'=>'wallet','screen'=>'wallet_transaction','version'=>'0.10.26'];
    [$status]=request('/app/support/initiate','POST',$supportRequest,false);
    check($status===401,'Only an authenticated mobile account can record an initiation');
    for($retry=0;$retry<2;$retry++){
        [$status,$support]=request('/app/support/initiate','POST',$supportRequest);
        check($status===200&&$support['data']['status']==='initiated'&&$support['data']['source']==='mobile_app',
            'Mobile support retries record an initiation only');
    }
    check((int)$pdo->query('SELECT COUNT(*) FROM nu_mobile_support_events')->fetchColumn()===1,
        'A repeated support reference creates no duplicate event');
    [$status]=request('/workspace','GET',null,false,true);
    check($status===401,'Ambient website cookie cannot authenticate the mobile API');
    [$status,$response,$headers]=request('/auth/login','POST',['email'=>'fixture@example.test','password'=>'fixture-password'],false);
    check($status===200&&$response['data']['access_token']===str_repeat('a',64),'Login remains available without wallet tables');
    check(count(array_filter($headers,fn($h)=>stripos($h,'Set-Cookie:')===0))===0,'Mobile login returns a bearer token without setting browser cookies');
    check((int)$pdo->query('SELECT DATEDIFF(expires_at,NOW()) FROM nu_auth_sessions LIMIT 1')->fetchColumn()>=179,
        'A mobile sign-in receives the rolling session lifetime');
    [$status]=request('/auth/login','POST',['email'=>'fixture@example.test','password'=>'wrong'],false);
    check($status===401,'Invalid login is rejected');
    [$status,$registration]=request('/auth/register','POST',[
        'email'=>'new-student@example.test','password'=>'fixture-new-password','name'=>'New Student',
    ],false);
    check($status===201&&is_file($root.'/registered-fixture')&&!isset($registration['data']['access_token']),
        'Signup uses the website identity without creating a separate app login');
    [$status,$reset]=request('/auth/reset-request','POST',['email'=>'fixture@example.test'],false);
    check($status===200&&is_file($root.'/recovery-fixture')&&!isset($reset['data']['token']),
        'Recovery delegates to the website mailer and returns no reset token');
    [$status]=request('/auth/reset-finish','POST',['token'=>'12345678','password'=>'fixture-reset-password'],false);
    check($status===422&&!is_file($root.'/reset-fixture'),'A legacy eight-digit code cannot change a central password');
    [$status]=request('/auth/reset-finish','POST',['token'=>str_repeat('f',64),'password'=>'fixture-reset-password'],false);
    check($status===200&&is_file($root.'/reset-fixture'),'An emailed website token can change the same account password in the app');
    [$status,$response]=request('/workspace');
    check($status===200&&$response['data']['account_id']==='1','Bearer-authenticated workspace remains available without wallet tables');
    [$status,$response]=request('/app/bootstrap');
    check($status===200&&$response['data']['profile']['id']===1,'Bootstrap returns the authenticated central account');
    check($response['data']['wallet']===null&&!empty($response['data']['wallet_warning']),'Unavailable wallet is null with a warning, never a zero balance');
    check($response['data']['workspace']['account_id']==='1'&&isset($response['data']['settings']['settings']),'Bootstrap preserves workspace and appearance settings during wallet failure');
    check($response['data']['feature_flags']['wallet_funding']===false&&$response['data']['feature_flags']['wallet_available']===false,'Unavailable wallet does not advertise funding or an available balance');
    $currentWorkspace=$response['data']['workspace'];
    [$status]=request('/workspace','POST',[
        'base_revision'=>$currentWorkspace['revision'],'details'=>['Study centre'=>'Abeokuta Study Centre','Programme'=>'B.Sc Chemistry'],
        'courses'=>['CIT341'],'pins'=>[],
    ]);
    check($status===200,'Community course memberships use a committed student workspace');
    [$status,$community]=request('/community/rooms');
    check($status===200&&in_array('course-cit341',array_column($community['data']['rooms'],'id'),true)
        &&count($community['data']['rooms'])===4,'Community groups follow the signed-in student’s courses, centre and programme');
    [$status]=request('/community/rooms/general/messages');
    check($status===403,'Community chat requires acceptance of the group rules');
    [$status]=request('/community/terms','POST',['version'=>2]);
    check($status===200,'The signed-in student can accept the community rules');
    [$status,$directory]=request('/community/rooms');
    check($status===200&&$directory['data']['rooms'][0]['id']==='general'&&$directory['data']['rooms'][0]['title']==='Update Room'
        &&$directory['data']['update_room']['my_rank']['name']==='Veteran','Update Room keeps old room ID and actual rank');
    [$status]=request('/community/rooms/course-cit341/messages',identity:'b');
    check($status===404,'A student outside a course room cannot retrieve its messages');
    $chatBody=['request_id'=>str_repeat('4',32),'kind'=>'text','text'=>'Fixture course discussion'];
    $pdo->exec("UPDATE nu_mobile_configuration SET features_json=JSON_REMOVE(features_json,'$.mobile_release') WHERE id=1");
    [$status,$general]=request('/community/rooms/general/messages');
    check($status===200&&$general['data']['posting_enabled']===true,'General chat is writable independently of public posts');
    [$status,$sentGeneral]=request('/community/rooms/general/messages','POST',['request_id'=>md5('general-chat'),'kind'=>'text','text'=>'Welcome to Update Room','rank'=>['stage'=>15,'name'=>'Hall of Fame']]);
    check($status===200&&!empty($sentGeneral['data']['id'])&&$sentGeneral['data']['rank']['name']==='Veteran',
        'Update Room chat returns the server-awarded rank, ignores client spoofing');
    check((int)$pdo->query('SELECT COUNT(*) FROM nu_update_room_presence')->fetchColumn()===0,'Background reads do not advertise presence');
    [$status,$liveRoom]=request('/community/rooms/general/messages',query:['room_presence'=>'1']);
    check($status===200&&$liveRoom['data']['room_members'][0]['rank']['name']==='Veteran'
        &&$liveRoom['data']['items'][0]['rank']['name']==='Veteran','Update Room roster and message badges use actual Arena rank');
    [$status,$paused]=request('/community/rooms/general/messages','POST',['request_id'=>md5('public-post'),'kind'=>'text','text'=>'Public post','category'=>'post']);
    check($status===403&&$paused['error']['code']==='POSTING_PAUSED','Public posts still require moderation');
    $gate=$pdo->prepare("UPDATE nu_mobile_configuration SET features_json=JSON_SET(features_json,'$.mobile_release',CAST(? AS JSON)) WHERE id=1");
    $gate->execute([json_encode(['pause_general_chat'=>true])]);
    [$status,$general]=request('/community/rooms/general/messages');
    check($status===200&&$general['data']['posting_enabled']===false,'An administrator can pause General chat');
    [$status,$paused]=request('/community/rooms/general/messages','POST',$chatBody);
    check($status===403&&$paused['error']['code']==='POSTING_PAUSED','A paused General chat rejects new messages');
    $gate->execute([json_encode(['moderated_posts'=>true,'pause_pop'=>true])]);
    [$status,$paused]=request('/pop-bank/generate','POST',[]);
    check($status===503 && $paused['error']['code']==='SERVICE_PAUSED','Paused generation stops before provider access');
    $gate->execute([json_encode(['moderated_posts'=>true])]);
    [$status,$sent]=request('/community/rooms/course-cit341/messages','POST',$chatBody);
    $chatId=$sent['data']['id']??'';
    [$status,$retry]=request('/community/rooms/course-cit341/messages','POST',$chatBody);
    check($status===200&&$chatId!==''&&$retry['data']['id']===$chatId,'A retried student chat message is queued once');
    [$status,$history]=request('/community/rooms/course-cit341/messages');
    check($status===200&&count($history['data']['items'])===1&&$history['data']['items'][0]['mine']===true,
        'The private relay delivers a sent message to its course room');
    [$status,$report]=request('/community/rooms/course-cit341/report/'.$chatId,'POST',['reason'=>'Other']);
    check($status===200&&!empty($report['data']['reported']),'Community moderation accepts reports on a visible room message');
    $chat=static fn(string $seed,string $text,array $more=[]):array=>['request_id'=>md5($seed),'text'=>$text,'kind'=>'text']+$more;
    foreach (['https://external.example/path','external.example','https://nounupdate.com/resources/guide.pdf'] as $link) {
        [$status,$rejected]=request('/community/rooms/general/messages','POST',$chat($link,'Please check '.$link));
        check($status===422&&in_array($rejected['error']['code'],['COMMUNITY_LINK','COMMUNITY_DOCUMENT'],true),
            'External links and direct document shares are blocked in Community');
    }
    $boundary='community-check-boundary';
    $document='';
    foreach (['request_id'=>md5('document'),'kind'=>'image'] as $field=>$value) {
        $document.="--$boundary\r\nContent-Disposition: form-data; name=\"$field\"\r\n\r\n$value\r\n";
    }
    $document.="--$boundary\r\nContent-Disposition: form-data; name=\"media\"; filename=\"Summary.png\"\r\n"
        ."Content-Type: image/png\r\n\r\n%PDF-1.4\n%%EOF\r\n--$boundary--\r\n";
    [$status,$rejected]=request('/community/rooms/general/attachment','POST',$document,media:'multipart/form-data; boundary='.$boundary);
    check($status===422&&$rejected['error']['code']==='COMMUNITY_DOCUMENT','The upload endpoint rejects a document presented as an image');
    [$status,$original]=request('/community/rooms/course-cit341/messages','POST',$chat('site','Read https://elearn.nou.edu.ng/ and nounupdate.com'));
    check($status===200&&isset($original['data']['quote']['proof']),'A NOUN link sends successfully and gets a signed reply reference');
    [$status,$quoted]=request('/community/rooms/course-cit341/messages','POST',$chat('reply','Thank you',['reply'=>$original['data']['quote']]));
    check($status===200&&$quoted['data']['reply']['id']===$original['data']['id'],'Replies retain the original message reference and text');
    [$status]=request('/community/rooms/general/messages','POST',$chat('cross-room','Wrong group',['reply'=>$original['data']['quote']]));
    check($status===422,'A reply reference cannot be reused in a different chat');
    [$status]=request('/community/terms','POST',['version'=>2],identity:'b');
    check($status===200,'A second student can enter Community');
    [$status]=request('/community/terms','POST',['version'=>2],identity:'c');
    check($status===200,'A third student can enter Community');
    [$status,$shared]=request('/community/rooms/general/messages','POST',$chat('shared','Hello, students'),identity:'b');
    check($status===200,'Students can see a sender in a shared group');
    [$status,$direct]=request('/community/inbox','POST',['room'=>'general','message_id'=>$shared['data']['id']]);
    $directRoom=$direct['data']['id']??'';
    check($status===200&&($direct['data']['state']??'')==='pending','A private chat starts as a request from a shared group');
    [$status]=request('/community/rooms/'.$directRoom.'/messages','POST',$chat('intro','Hello, let us compare study notes.'));
    check($status===200,'The student can include one introduction in a private chat request');
    [$status]=request('/community/rooms/'.$directRoom.'/messages','POST',$chat('second-intro','Waiting for your answer'));
    check($status===403,'Extra messages wait for the student to accept the request');
    [$status]=request('/community/rooms/'.$directRoom.'/messages',identity:'c');
    check($status===404,'An unrelated student cannot read the private inbox');
    [$status,$inbox]=request('/community/rooms',identity:'b');
    check($status===200&&($inbox['data']['inbox'][0]['incoming']??false),'The recipient sees the request in their own inbox');
    [$status,$accepted]=request('/community/rooms/'.$directRoom.'/decision','POST',['decision'=>'accept'],identity:'b');
    check($status===200&&$accepted['data']['state']==='accepted','The recipient can accept a private conversation');
    [$status,$private]=request('/community/rooms/'.$directRoom.'/messages','POST',$chat('accepted','Nice to meet you'),identity:'b');
    check($status===200&&$private['data']['mine'],'Both members can now send messages');
    [$status]=request('/community/blocks','POST',['student_id'=>'1','blocked'=>true],identity:'b');
    check($status===200,'A student can block a private sender');
    [$status,$roomB]=request('/community/rooms/general/messages',identity:'b',query:['room_presence'=>'1']);
    check($status===200&&!in_array('1',array_column($roomB['data']['room_members'],'id'),true),'Blocked member hidden from room roster');
    [$status,$roomA]=request('/community/rooms/general/messages',query:['room_presence'=>'1']);
    check($status===200&&!in_array('2',array_column($roomA['data']['room_members'],'id'),true),'Room roster respects both directions of blocking');
    [$status]=request('/community/rooms/'.$directRoom.'/messages','POST',$chat('blocked','This message should be stopped'));
    check($status===403,'Blocking stops private messages at the server');
    $centre=array_column($community['data']['rooms'],null,'kind')['centre']['id'];
    [$status,$post]=request('/community/rooms/'.$centre.'/messages','POST',$chat('centre-post','Study centre orientation this week',['category'=>'post']));
    check($status===200,'Students can post to their own study centre');
    [$status]=request('/community/rooms/general/messages','POST',$chat('campus-status','Reviewing for class',['category'=>'status']));
    check($status===422,'A student must choose a specific group for a private status');
    $statusRoom='/community/rooms/course-cit341';
    [$status,$courier]=request($statusRoom.'/messages','POST',$chat('course-status','Reviewing for class',['category'=>'status']));
    check($status===200,'A student can publish a status for their own course');
    $statusId=$courier['data']['id'];
    [$status,$feed]=request('/community/updates');
    check($status===200&&count($feed['data']['posts'])===1&&count($feed['data']['statuses'])===1,'Community updates deliver study centre posts and active statuses separately');
    [$status,$feed]=request('/community/updates',identity:'c');
    check($status===200&&$feed['data']['posts']===[]&&$feed['data']['statuses']===[],'The old updates route cannot share scoped statuses outside their group');
    [$status,$privateFeed]=request('/community/statuses',identity:'c');
    check($status===200&&$privateFeed['data']['items']===[],'The home status feed is private to the selected group');
    [$status]=request($statusRoom.'/status/'.$statusId,identity:'c');
    check($status===404,'Opening a status directly also requires group membership');
    [$status]=request($statusRoom.'/media/'.$statusId,identity:'c');
    check($status===404,'Status attachments require the same group membership');
    foreach (['b','c'] as $groupMember) {
        [$status]=request('/workspace','POST',['base_revision'=>0,'details'=>[],'courses'=>['CIT341'],'pins'=>[]],identity:$groupMember);
        check($status===200,'The test member saves a course in their workspace');
    }
    [$status,$sharedFeed]=request('/community/statuses',identity:'c');
    check($status===200&&array_column($sharedFeed['data']['items'],'id')===[$statusId],'A signed-in peer in the same course receives the status');
    [$status,$verified]=request($statusRoom.'/status/'.$statusId,identity:'c');
    check($status===200&&$verified['data']['expires_at']===$verified['data']['time']+86400,'Authorised status details include the same 24-hour expiry as the feed');
    [$status,$blockedFeed]=request('/community/statuses',identity:'b');
    check($status===200&&$blockedFeed['data']['items']===[],'Blocking is respected even when both students share a course');
    [$status]=request($statusRoom.'/status-delete/'.$statusId,'POST',[],identity:'c');
    check($status===404,'A peer cannot delete another student’s status');
    [$status]=request($statusRoom.'/status-delete/'.$statusId,'POST',[]);
    check($status===200,'The author can delete their status');
    [$status,$removedFeed]=request('/community/statuses',identity:'c');
    check($status===200&&$removedFeed['data']['items']===[],'A deleted status disappears from peer status views');
    [$status,$reaction]=request('/community/rooms/'.$centre.'/react/'.$post['data']['id'],'POST',['reaction'=>'like']);
    check($status===200&&$reaction['data']['my_reaction']==='like'&&$reaction['data']['reaction_counts']['like']===1,
        'Likes are recorded and returned as a count without exposing reacting account IDs');
    [$status,$reaction]=request('/community/rooms/'.$centre.'/react/'.$post['data']['id'],'POST',['reaction'=>'love']);
    check($status===200&&isset($reaction['data']['reaction_counts']['love'])&&!isset($reaction['data']['reaction_counts']['like']),
        'Changing a reaction replaces the previous choice');
    [$status,$reaction]=request('/community/rooms/'.$centre.'/react/'.$post['data']['id'],'POST',['reaction'=>null]);
    check($status===200&&empty($reaction['data']['reaction_counts']),'A student can remove their own reaction');
    [$status,$publicChat]=request('/community/rooms/general/messages');
    check($status===200&&!in_array($courier['data']['id'],array_column($publicChat['data']['items'],'id'),true),
        'Community statuses stay separate from the group conversation');
    [$status,$response]=request('/wallet');
    check($status===503&&$response['error']['code']==='UNAVAILABLE','Wallet access fails closed when its validated database is unavailable');
    [$status,$response]=request('/unknown');
    check($status===503&&$response['error']['code']==='NOT_AVAILABLE','Unsupported routes do not enter the wallet gate');
    [$status,$response]=request('/posts/announcements','GET',null,false);
    check($status===503&&$response['error']['code']==='POSTS_UNAVAILABLE','An absent publishing table gives a retryable error');
    $migration=file_get_contents(dirname(__DIR__).'/sql/mobile-editorial.sql');
    $pdo->exec($migration);
    $pdo->exec($migration);
    $editorial=new NuMobileEditorial($pdo,'https://nounupdate.com');
    $pdo->beginTransaction();
    [, $announcement]=$editorial->save(0,0,'announcements','New library hours',"The centre opens at 8 am.\n\nBring your ID.",
        'https://nounupdate.com/library','/latestnews_images/library.webp',true);
    [, $exam]=$editorial->save(0,0,'exams','June timetable released','Check the schedule.',null,null,true);
    [, $draft]=$editorial->save(0,0,'announcements','Internal draft','Awaiting approval.',null,null,false);
    $pdo->commit();
    foreach (['announcements'=>$announcement,'exams'=>$exam] as $channel=>$post) {
        [$status,$response]=request('/posts/'.$channel,'GET',null,false);
        check($status===200&&array_column($response['data']['items'],'id')===[$post['id']],
            'Public feed shows only published posts in '.$channel);
    }
    [$status,$response]=request('/posts/announcements/'.$announcement['id'],'GET',null,false);
    $article=$response['data'];
    check($status===200&&$article['image_url']==='https://nounupdate.com/latestnews_images/library.webp'
        &&$article['body_blocks'][1]['text']==='Bring your ID.'
        &&$article['body_blocks'][2]['runs'][0]['href']==='https://nounupdate.com/library',
        'Published article includes the formatted body, same-site cover and clickable source');
    [$status]=request('/posts/announcements/'.$draft['id'],'GET',null,false);
    check($status===404,'Public detail route hides drafts');
    [$status]=request('/posts/announcements/'.$exam['id'],'GET',null,false);
    check($status===404,'Public detail route respects the post channel');
    [$status]=request('/posts/announcements','POST',['title'=>'Attempted public edit'],false);
    check($status===401,'Public feed cannot be used to write an announcement');
    $pdo->beginTransaction();
    [$previous,$unpublished]=$editorial->save($announcement['id'],$announcement['revision'],
        'announcements','New library hours','Return to the draft.',null,null,false);
    $pdo->commit();
    check((bool)$previous['published_at']&&$unpublished['published_at']===null,'The editor can unpublish a live announcement');
    $pdo->beginTransaction();
    $rejected=false;
    try {
        $editorial->save($announcement['id'],$announcement['revision'],
            'announcements','Stale edit','Do not publish.',null,null,true);
    } catch (InvalidArgumentException) {
        $rejected=true;
    } finally {
        $pdo->rollBack();
    }
    check($rejected,'A stale editor cannot republish a newer draft');
    [$status]=request('/posts/announcements/'.$announcement['id'],'GET',null,false);
    check($status===404,'Unpublished posts disappear from the public API');
    [, $bootstrap]=request('/app/bootstrap');
    check($bootstrap['data']['feature_flags']['profile_photo']===false,'Bootstrap works before the photo migration');
    $pdo->exec(file_get_contents(dirname(__DIR__).'/sql/profile-photo.sql'));
    [, $bootstrap]=request('/app/bootstrap');
    check($bootstrap['data']['feature_flags']['profile_photo']===true,'Photo migration enables uploads without altering the wallet');
    $img=imagecreatetruecolor(400,400);
    imagefill($img,0,0,imagecolorallocate($img,15,110,61));
    ob_start();imagejpeg($img);$photo=ob_get_clean();
    ob_start();imagepng($img);$png=ob_get_clean();
    ob_start();imagewebp($img);$webp=ob_get_clean();
    check(strlen($photo)<150000,'Valid JPEG fixture is below the upload limit');
    [$status]=request('/profile/photo','POST',$photo,false,true,'image/jpeg');
    check($status===401,'Ambient website cookies cannot update a mobile profile photo');
    foreach ([150000,150001] as $limit) {
        [$status,$data]=request('/profile/photo','POST',str_pad($photo,$limit,'x'),true,false,'image/jpeg');
        check($status===413&&$data['error']['code']==='PHOTO_TOO_LARGE',"Valid image of $limit bytes is rejected");
    }
    [$status]=request('/profile/photo','POST','not an image',true,false,'image/jpeg');
    check($status===422,'Invalid JPEG content is rejected');
    [$status]=request('/profile/photo','POST',$photo,true,false,'image/gif');
    check($status===415,'Unsupported content type is rejected');
    [$status]=request('/profile/photo','POST',$png,true,false,'image/jpeg');
    check($status===422,'Supported content with a mistaken MIME is rejected');
    [$status,$data]=request('/profile/photo','POST',str_pad($photo,149999,'x'),true,false,'image/jpeg');
    $rev=$data['data']['revision']??'';
    check($status===200&&preg_match('/^[a-f0-9]{32}$/',$rev)===1,'An image below 150 KB is accepted and receives a random revision');
    [$status,$data,$headers]=request('/profile/photo');
    check($status===200&&strlen($data)<140000&&!str_ends_with($data,'xxxxx')
        &&getimagesizefromstring($data)[0]===400&&getimagesizefromstring($data)[1]===400,
        'Stored response is newly encoded 400 × 400 JPEG and the original bytes are not retained');
    [$status]=request('/profile/photo','GET',null,true,false,'application/json','a','"'.$rev.'"');
    check($status===304,'Read cache can be revalidated with the current opaque ETag');
    [$status]=request('/profile/photo','GET',null,true,false,'application/json','b');
    check($status===404,'Another authenticated account cannot see this photo');
    request('/profile/photo','DELETE',null,true,false,'application/json','b');
    [$status]=request('/profile/photo');
    check($status===200,'Deleting from another account cannot remove this photo');
    [$status,$data]=request('/profile/photo','POST',$png,true,false,'image/png');
    $new=$data['data']['revision'];
    check($status===200&&$new!==$rev&&(int)$pdo->query('SELECT COUNT(*) FROM nu_mobile_profile_photos')->fetchColumn()===1,
        'PNG replacement supersedes the old photo without retaining another copy');
    [$status,$data]=request('/profile/photo','POST',$webp,true,false,'image/webp');
    $new=$data['data']['revision'];
    check($status===200,'A supported WebP photo can also be replaced');
    [, $bootstrap]=request('/app/bootstrap');
    check($bootstrap['data']['profile']['photo_revision']===$new,'A fresh session can discover the replaced photo from central bootstrap');
    request('/profile/photo','DELETE');
    [$status]=request('/profile/photo');
    check($status===404&&(int)$pdo->query('SELECT COUNT(*) FROM nu_mobile_profile_photos')->fetchColumn()===0,
        'An account can remove its own photo');

    [$status,$data]=request('/premium-papers/catalog');
    check($status===200&&$data['data']['enabled']===false&&$data['data']['items']===[],'Premium paper browsing starts disabled');
    [$status]=request('/premium-papers/catalog','GET',null,false,true);
    check($status===401,'A website cookie cannot open the mobile Premium Papers route');
    $pdo->exec("UPDATE nu_mobile_configuration SET features_json=JSON_SET(features_json,'$.premium_papers_browse',CAST('true' AS JSON)) WHERE id=1");
    [$status,$data]=request('/premium-papers/catalog');
    check($status===503&&$data['error']['code']==='PAPERS_UNAVAILABLE','Missing website paper service fails gracefully');
    foreach (['nu_account_wallet_links','nu_ppq_courses','nu_ppq_papers','nu_ppq_purchases','nu_ppq_delivery','orders',
        'nu_cwallet_users','nu_cwallet_accounts','nu_cwallet_orders','nu_cwallet_ledger','nu_mobile_paper_views',
        'nu_mobile_study_rate','nu_mobile_funding_requests','wallet_payment_intents','nutma_answer_requests','nu_mobile_mock_runs'] as $table) {
        $pdo->exec("DROP TABLE IF EXISTS $table");
    }
    $pdo->exec('CREATE TABLE nu_account_wallet_links(account_id INT PRIMARY KEY, wallet_user_id INT NOT NULL);
        CREATE TABLE nu_ppq_courses(semester CHAR(6), course_code VARCHAR(12), title VARCHAR(80), eligible BOOL);
        CREATE TABLE nu_ppq_papers(id INT PRIMARY KEY, semester CHAR(6), course_code VARCHAR(12),
            price_minor INT, page_count INT, question_count INT, active BOOL, safe_key CHAR(48));
        CREATE TABLE nu_ppq_purchases(paper_id INT, wallet_user_id INT, created_at DATETIME);
        CREATE TABLE nu_ppq_delivery(paper_id INT, wallet_user_id INT, private_file VARCHAR(100))');
    $pdo->exec("INSERT INTO nu_account_wallet_links VALUES (1,101),(2,102);
        INSERT INTO nu_ppq_courses VALUES ('2026_2','ACC311','Accounting',1),('2026_2','ACC318','Taxation',1),('2026_1','BIO411','Biology',1);
        INSERT INTO nu_ppq_papers VALUES (11,'2026_2','ACC311',20000,2,4,1,REPEAT('a',48)),
            (12,'2026_2','ACC318',21000,3,5,0,REPEAT('a',48)),(13,'2026_1','BIO411',20000,2,3,1,REPEAT('a',48));
        INSERT INTO nu_ppq_purchases VALUES (11,101,UTC_TIMESTAMP());
        INSERT INTO nu_ppq_delivery VALUES (11,101,'/private/test.pdf')");
    file_put_contents($root.'/includes/premium-pq-core.php', <<<'PHP'
<?php
function ppq_db(): PDO {
    if(!function_exists('nu_cwallet_pdo'))throw new LogicException('Missing website wallet bootstrap');
    return nu_auth_pdo();
}
function ppq_path(string $bucket,string $key): string { return dirname(__DIR__).'/file_storage/fixture.pdf'; }
function ppq_delivery(PDO $pdo,int $uid,int $id): array {
    if($uid!==101||$id!==11)throw new LogicException('Foreign entitlement reached website delivery');
    return ['fixture'=>true];
}
function ppq_download(array $row): never {
    header('Content-Type: application/pdf');
    echo '%PDF-fixture';
    exit;
}
PHP);
    [$status,$data]=request('/premium-papers/catalog',query:['q'=>'account']);
    $items=$data['data']['items']??[];
    check($status===200&&array_column($items,'id')===[11]
        &&$items[0]['price_kobo']===20000&&$items[0]['purchased']===true,
        'Catalogue searches published papers and recognises the existing website purchase');
    [$status,$data]=request('/premium-papers/purchases',identity:'b');
    check($status===200&&$data['data']['items']===[],'Another account cannot list the purchased paper');
    [$status]=request('/premium-papers/11/pdf',identity:'b');
    check($status===410,'The old mobile PDF route no longer returns a file');
    [$status]=request('/premium-papers/11/pdf');
    check($status===410,'Existing website purchases also use protected mobile reading');
    [$status]=request('/premium-papers/purchases','POST',['paper_ids'=>[11]]);
    check($status===405,'The browse adapter cannot accept payment or create an entitlement');

    $wallet=$pdo;
    require __DIR__.'/fixtures/study-wallet.php';
    $pdo->exec('CREATE TABLE nu_cwallet_users (id INT PRIMARY KEY,status VARCHAR(20)) ENGINE=InnoDB;
        INSERT INTO nu_cwallet_users VALUES(101,\'active\'),(102,\'active\');
        INSERT INTO nu_cwallet_accounts(wallet_user_id,balance_minor) VALUES(101,50000),(102,50000)');
    foreach (['study-commerce','mobile-paper-access','mobile-wallet-funding'] as $migrationName) {
        $pdo->exec(file_get_contents(dirname(__DIR__).'/sql/'.$migrationName.'.sql'));
    }
    mkdir($root.'/file_storage',0700,true);
    $python=getenv('NU_TEST_PYTHON')?:'/usr/bin/python3';
    $generator=proc_open([$python,'-c','import fitz, sys; d=fitz.open(); d.new_page(); d.new_page(); d.save(sys.argv[1])',$root.'/file_storage/fixture.pdf'],
        [0=>['file','/dev/null','r'],1=>['file','/dev/null','w'],2=>['file',$log,'a']],$unused);
    check(is_resource($generator)&&proc_close($generator)===0,'A clean two-page practice fixture exists for protected reading');
    $mockConnection=['host'=>'127.0.0.1','name'=>'nu_mobile_router_mock_test','user'=>'root','pass'=>'test-only-password'];
    file_put_contents($root.'/nu-mobile/config.local.php','<?php return '.var_export([
        'study_pdf_python'=>'/bin/false','premium_paper_python'=>$temp.'/example/bin/python',
        'mock_db'=>$mockConnection,'mock_attempt_db'=>$mockConnection,
    ],true).';');
    file_put_contents($root.'/includes/summary-private-storage.php','<?php function nu_summary_private_root(): string { return '
        .var_export($temp.'/nounupdate-private',true).'; } function nu_summary_private_config(): array { return '
        .var_export(['python'=>$python],true).'; }');
    [$status,$result]=request('/premium-papers/11/read');
    check($status===200&&$result['data']['pages']===2,'An existing website purchase opens in the reader without a second payment');
    check($result['data']['downloadable']===true,'A full website paper purchase retains protected download access');
    [$status,$copy]=request('/premium-papers/11/export','POST',['matric_number'=>'NOU233316694']);
    check($status===200&&str_starts_with($copy,'%PDF-')&&str_contains($copy,'/Encrypt'),
        'A full paper purchase exports an encrypted PDF without exposing its original');
    [$status,$result]=request('/premium-papers/13/buy','POST',['expected_price_kobo'=>100]);
    check($status===409&&$result['error']['code']==='PAPER_PRICE_CHANGED','The server rejects an unexpected paper price');
    [$status,$result]=request('/premium-papers/13/buy','POST',['expected_price_kobo'=>20000]);
    check($status===200&&$result['data']['charged_kobo']===20000,'Wallet purchase unlocks the protected reader');
    [$status,$result]=request('/premium-papers/13/buy','POST',['expected_price_kobo'=>20000]);
    check($status===200&&$result['data']['charged_kobo']===0
        &&(int)$pdo->query('SELECT balance_minor FROM nu_cwallet_accounts WHERE wallet_user_id=101')->fetchColumn()===30000,
        'Retrying a reader purchase does not debit twice');
    [$status,$result]=request('/premium-papers/13/read');
    $revision=$result['data']['revision']??'';
    check($status===200&&$result['data']['pages']===2,'The reader opens an owned paper with no document password');
    [$status,$jpeg]=request('/premium-papers/13/page/1',query:['revision'=>$revision]);
    check($status===200&&str_starts_with($jpeg,"\xff\xd8\xff"),'Reading reuses the website interpreter when both app paths fail');
    [$status,$packet]=request('/premium-papers/13/page/1',query:['revision'=>$revision,'format'=>'json']);
    check($status===200&&base64_decode($packet['data']['jpeg'],true)===$jpeg,
        'Paper pages have the same watermarked content over the authenticated JSON reader transport');
    [$status]=request('/premium-papers/13/page/1',identity:'b',query:['revision'=>$revision,'format'=>'json']);
    check($status===403,'Another account cannot read or fetch the buyer’s pages');
    [$status]=request('/premium-papers/13/pdf');
    check($status===410,'Reading access is served as protected pages only');
    [$status]=request('/premium-papers/13/export','POST',['matric_number'=>'NOU233316694']);
    check($status===403,'A reader-only purchase cannot export the premium paper');

    $pdo->exec('CREATE TABLE orders(id INT PRIMARY KEY,customer_email VARCHAR(191),amount_paid DECIMAL(10,2),purchased_files TEXT)');
    $pdo->exec('UPDATE nu_accounts SET email_verified_at=NOW()');
    $pdo->prepare('INSERT INTO orders VALUES(1,?,800,?)')->execute(['fixture@example.test',
        json_encode([['file_name'=>'Website summary','file_path'=>'file_storage/fixture.pdf']])]);
    [$status,$result]=request('/exam-summaries/website');
    check($status===200&&$result['data']['items'][0]['name']==='Website summary','The Central Account can see previously paid website summaries');
    [$status,$websitePdf]=request('/exam-summaries/website/1/1/pdf');
    check($status===200&&str_starts_with($websitePdf,'%PDF-'),'Website purchasers receive their own protected file');
    [$status]=request('/exam-summaries/website/1/1/pdf',identity:'b');
    check($status===404,'A website purchase cannot be accessed from a different verified email');
    $master=str_repeat('c',48);
    copy($root.'/file_storage/fixture.pdf',$temp.'/nounupdate-private/masters/'.$master.'.pdf');
    $pdo->prepare('UPDATE orders SET purchased_files=? WHERE id=1')->execute([json_encode([
        ['file_name'=>'Website summary','file_path'=>'file_storage/fixture.pdf'],
        ['file_name'=>'Protected website summary','file_path'=>$master,'file_id'=>82,'storage_type'=>'private_local','security_level'=>2],
    ],JSON_THROW_ON_ERROR)]);
    [$status,$result]=request('/exam-summaries/website');
    $reader=$result['data']['items'][1]['reader_path']??'';
    check($status===200&&$reader==='/exam-summaries/website/1/2'&&!str_contains(json_encode($result),$master),
        'A paid website summary uses the reader without disclosing its master key');
    [$status,$result]=request($reader.'/read');
    $revision=$result['data']['revision']??'';
    check($status===200&&$result['data']['pages']===2,'Private website summary opens with its original page count');
    [$status,$jpeg]=request($reader.'/page/2',query:['revision'=>$revision]);
    check($status===200&&str_starts_with($jpeg,"\xff\xd8\xff"),'A private summary returns the requested page');
    [$status]=request($reader.'/pdf');
    check($status===409,'Private summary master PDFs cannot be returned by the legacy route');

    $pdo->exec("CREATE TABLE wallet_payment_intents(id INT AUTO_INCREMENT PRIMARY KEY,intent_reference VARCHAR(100) UNIQUE,
        wallet_user_id INT,provider VARCHAR(20),purpose VARCHAR(20),status VARCHAR(20),currency CHAR(3),
        metadata_json JSON,expires_at DATETIME,credited_at DATETIME NULL) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");
    touch($root.'/wallet-ready');
    [$status,$ledger]=request('/wallet/history');
    check($status===200&&$ledger['data']['account_id']==='1'&&count($ledger['data']['items'])>=1,'Wallet history uses the actual posted central ledger');
    [$status,$otherLedger]=request('/wallet/history',identity:'b');
    check($status===200&&$otherLedger['data']['account_id']==='2'&&$otherLedger['data']['items']===[],'Wallet history is isolated to the authenticated account');
    [$status]=request('/wallet/history',query:['before'=>'bad']);
    check($status===422,'Invalid wallet history cursor is rejected');
    $walletRow=$pdo->query("SELECT id FROM nu_cwallet_accounts WHERE wallet_user_id=101")->fetchColumn();
    $entry=$pdo->prepare("INSERT INTO nu_cwallet_ledger(wallet_account_id,wallet_user_id,ledger_reference,entry_type,amount_minor,balance_before_minor,balance_after_minor,idempotency_key,description) VALUES(?,101,?,'credit',0,30000,30000,?,'Ledger paging fixture')");
    for($i=0;$i<51;$i++)$entry->execute([$walletRow,'page-fixture-'.$i,'page-fixture-'.$i]);
    [$status,$ledger]=request('/wallet/history');
    check($status===200&&count($ledger['data']['items'])===50&&is_string($ledger['data']['next_cursor']),'Wallet history returns a bounded page and cursor');
    [$status,$older]=request('/wallet/history',query:['before'=>$ledger['data']['next_cursor']]);
    check($status===200&&count($older['data']['items'])>=2&&$older['data']['next_cursor']===null&&!array_intersect(array_column($older['data']['items'],'id'),array_column($ledger['data']['items'],'id')),'Older wallet transactions paginate without duplicates');
    $pdo->exec("DELETE FROM nu_cwallet_ledger WHERE ledger_reference LIKE 'page-fixture-%'");

    $pdo->exec("CREATE TABLE nutma_answer_requests(id INT PRIMARY KEY,wallet_user_id INT,course_code VARCHAR(20),
        tma CHAR(1),state VARCHAR(20),encrypted_answer TEXT,created_at DATETIME DEFAULT CURRENT_TIMESTAMP)");
    $tmaAnswer=['answer_text'=>'Fixture TMA answer','answer_label'=>'B','confidence_score'=>91,'material_page'=>12];
    $pdo->prepare("INSERT INTO nutma_answer_requests(id,wallet_user_id,course_code,tma,state,encrypted_answer)
        VALUES(25,101,'GST101','2','complete',?)")->execute([json_encode($tmaAnswer,JSON_THROW_ON_ERROR)]);
    file_put_contents($temp.'/nounupdate-private/premium-tma-core.php', <<<'PHP'
<?php
const NUTMA_PRICE_MINOR=3000;
function nutma_decrypt(string $data): array { return json_decode($data,true,32,JSON_THROW_ON_ERROR); }
function nutma_public_answer(array $data): array { return $data; }
PHP);
    file_put_contents($root.'/api/premium-tma/answer.php', <<<'PHP'
<?php
$body=json_decode(file_get_contents('php://input'),true,32,JSON_THROW_ON_ERROR);
$account=nu_current_account();
if (!$account || nu_auth_wallet_user_id($account)!==101 || $body['tma']!=='2'
    || !hash_equals($_SESSION['nutma_csrf'],$_SERVER['HTTP_X_TMA_CSRF'])
    || (int)$_SERVER['HTTP_X_NOUN_TMA_EXPECTED_PRICE_MINOR']!==NUTMA_PRICE_MINOR) {
    http_response_code(403);
    echo '{"ok":false}';
    exit;
}
http_response_code(200);
echo '{"ok":true,"already_paid":true,"charged_minor":0,"answer":{"answer_text":"Fixture TMA answer","material_page":12}}';
exit;
PHP);
    [$status,$result]=request('/tma-solver/config');
    check($status===200&&$result['data']['amount_minor']===3000,'The mobile price uses the same website billing core');
    $input=['course_code'=>'GST101','tma'=>'2','question'=>'What is this fixture question?',
        'question_type'=>'auto','options'=>"Option A\nOption B",'expected_price_minor'=>2000];
    [$status,$result]=request('/tma-solver/answer','POST',$input);
    check($status===409&&$result['error']['code']==='TMA_PRICE_CHANGED','The mobile adapter rejects a stale TMA price');
    $input['expected_price_minor']=3000;
    [$status,$result,$headers]=request('/tma-solver/answer','POST',$input);
    check($status===200&&$result['data']['answer']['material_page']===12&&$result['data']['charged_minor']===0
        &&!array_filter($headers,static fn($header)=>str_starts_with($header,'Set-Cookie:')),
        'The in-app answer uses the authenticated website controller and returns its saved order');
    [$status,$result]=request('/tma-solver/history');
    check($status===200&&array_column($result['data']['items'],'id')===[25],'Saved TMA answers follow the same wallet identity');
    [$status,$result]=request('/tma-solver/history/25');
    check($status===200&&$result['data']['answer']['answer_text']==='Fixture TMA answer','A prior TMA answer opens without payment');
    [$status]=request('/tma-solver/history/25',identity:'b');
    check($status===404,'TMA history is private to the original wallet');
    file_put_contents($root.'/includes/wallet-funding-service.php', <<<'PHP'
<?php
final class WalletFundingService {
    public const MIN_AMOUNT_MINOR=10000;
    public const MAX_AMOUNT_MINOR=50000000;
    public function __construct(private PDO $pdo) {}
    public function liveGateways(): array {return [['code'=>'paystack','name'=>'Paystack','label'=>'Pay with Paystack']];}
    public function initialize(array $account,int $uid,string $provider,int $amount,?string $url,array $metadata): array {
        $ref='FIXTURE-WALLET-'.bin2hex(random_bytes(8));
        $this->pdo->prepare("INSERT INTO wallet_payment_intents(intent_reference,wallet_user_id,provider,purpose,status,currency,metadata_json,expires_at)
            VALUES(?,?,?,'wallet_funding','initialized','NGN',?,NOW()+INTERVAL 40 MINUTE)")->execute([$ref,$uid,$provider,json_encode($metadata)]);
        return ['intent_reference'=>$ref,'checkout_url'=>'https://checkout.paystack.com/fixture'];
    }
}
PHP);
    [$status,$result]=request('/wallet/methods');
    check($status===200&&array_column($result['data']['items'],'code')===['paystack'],'Wallet funding lists methods provided by the live website service');
    $funding=['provider'=>'paystack','amount_kobo'=>50000];
    [$status,$result]=request('/wallet/fund','POST',$funding,requestKey:'funding-test-same-request');
    $ref=$result['data']['reference']??'';
    check($status===200&&str_contains($ref,'FIXTURE-WALLET-'),'An explicit wallet action initializes the selected provider'
        .($status===200?'':' (HTTP '.$status.' '.($result['error']['code']??'unknown').')'));
    [$status,$result]=request('/wallet/fund','POST',$funding,requestKey:'funding-test-same-request');
    check($status===200&&$result['data']['reference']===$ref&&(int)$pdo->query('SELECT COUNT(*) FROM wallet_payment_intents')->fetchColumn()===1,
        'A retry reuses the same funding intent and checkout URL');
    [$status]=request('/wallet/fund/'.$ref.'/verify','POST',identity:'b');
    check($status===404,'Payment status is scoped to the original wallet');
    [$status,$result]=request('/wallet/fund/'.$ref.'/verify','POST',['credited'=>true]);
    check($status===200&&$result['data']['status']==='initialized'
        &&(int)$pdo->query('SELECT balance_minor FROM nu_cwallet_accounts WHERE wallet_user_id=101')->fetchColumn()===30000,
        'A client-reported payment cannot credit the wallet');

    $powerPage='/power-space/mobile-app-management.php';
    $centralPage='/admin/mobile/';
    $adminCookie='PHPSESSID='.$powerSession;
    [$status,,$headers]=managementRequest($powerPage);
    check($status===302&&in_array('Location: /power-space/',$headers,true),'The Power Space manager uses the Power Space sign-in');
    [$status]=managementRequest($powerPage,'nu_fixture_session='.str_repeat('a',64));
    check($status===302,'A Central Account session alone cannot enter the Power Space manager');
    [$status]=managementRequest($powerPage,'PHPSESSID='.$unknownSession);
    check($status===403,'The Power Space manager rejects a session missing from the administrator database');
    [$status,$html]=managementRequest($powerPage,$adminCookie);
    check($status===200&&str_contains($html,'Premium Papers'),'A verified Power Space administrator can open the mobile controls');
    [$status]=managementRequest($powerPage,'PHPSESSID='.$legacySession);
    check($status===200,'The existing numeric Power Space administrator session is supported');
    preg_match('/name="csrf" value="([a-f0-9]{64})"/',$html,$token);
    check(isset($token[1]),'The Power Space form uses a session-bound CSRF token');
    $auditCount=(int)$pdo->query('SELECT COUNT(*) FROM nu_mobile_admin_audit')->fetchColumn();
    $form=['action'=>'paper_catalogue','reason'=>'Test admin switch'];
    [$status,$html]=managementRequest($powerPage,$adminCookie,$form);
    check($status===200&&str_contains($html,'Reload Mobile App Management')
        &&(int)$pdo->query('SELECT COUNT(*) FROM nu_mobile_admin_audit')->fetchColumn()===$auditCount,
        'A Power Space write with no matching token is rejected before auditing');
    [$status,,$headers]=managementRequest($powerPage,$adminCookie,$form+['csrf'=>$token[1]]);
    $audit=$pdo->query('SELECT admin_id, action FROM nu_mobile_admin_audit ORDER BY id DESC LIMIT 1')->fetch(PDO::FETCH_ASSOC);
    check($status===303&&in_array('Location: '.$powerPage.'?saved=1#papers',$headers,true)
        &&$audit['admin_id']==='power-space:51'&&$audit['action']==='paper_catalogue',
        'An authorised setting change returns to Power Space and records the correct administrator namespace');
    [$status,$html]=managementRequest($centralPage,$adminCookie);
    check($status===401&&str_contains($html,$powerPage),'The original URL explains how to open Mobile App Management in Power Space');
    [$status,$html]=managementRequest($centralPage,'nu_fixture_session='.str_repeat('b',64));
    check($status===403&&str_contains($html,'Your Central Account ID is 2.'),'A signed-in Central Account sees only its own ID when access is denied');
    file_put_contents($root.'/nu-mobile/mobile-admin.local.php','<?php return ["1"];');
    [$status,$html]=managementRequest($centralPage,'nu_fixture_session='.str_repeat('a',64));
    check($status===200&&str_contains($html,'name="csrf" value="fixture-mobile-admin"'),'The private allowlist supports the existing direct Central Account page');
    [$status]=managementRequest('/admin/mobile/academics.php','nu_fixture_session='.str_repeat('b',64));
    check($status===403,'Academic rule management keeps the Central Account access boundary');

    foreach (['nu_mobile_router_mock_test','nu_mobile_router_pop_test'] as $database) {
        $pdo->exec("DROP DATABASE IF EXISTS `$database`");
        $pdo->exec("CREATE DATABASE `$database` CHARACTER SET utf8mb4");
    }
    $mockSetup=new PDO('mysql:host=127.0.0.1;dbname=nu_mobile_router_mock_test','root','test-only-password',
        [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
    $mockSetup->exec('CREATE TABLE courses(id INT PRIMARY KEY,name VARCHAR(64),title VARCHAR(120),units SMALLINT);
        CREATE TABLE questions(id INT PRIMARY KEY,course_id INT,question_type VARCHAR(20),options TEXT,answer TEXT);
        CREATE TABLE attempts(id INT AUTO_INCREMENT PRIMARY KEY,user_id INT,course_id INT,attempted_questions JSON,
            score INT,time_taken INT,attempt_date DATETIME DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB');
    $popSetup=new PDO('mysql:host=127.0.0.1;dbname=nu_mobile_router_pop_test','root','test-only-password',
        [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
    $popSetup->exec('CREATE TABLE extracted_texts(course_code VARCHAR(20),title VARCHAR(120),units SMALLINT);
        CREATE TABLE ai_question_cache(course_code VARCHAR(20),difficulty VARCHAR(12),question_text TEXT,model_answer TEXT,marking_scheme TEXT);
        CREATE TABLE user_exam_history(user_email VARCHAR(191),course_code VARCHAR(20),score INT,total_marks INT,
            difficulty VARCHAR(12),exam_details JSON,exam_date DATETIME)');
    file_put_contents($root.'/api/_bootstrap.php', <<<'PHP'
<?php
function db_connection(): mysqli {
    return new mysqli('127.0.0.1','root','test-only-password','nu_mobile_router_pop_test');
}
PHP);
    $setupPage='/power-space/mobile-study-setup.php';
    [$status]=managementRequest($setupPage);
    check($status===302,'The Study setup report requires a verified Power Space administrator');
    [$status]=managementRequest($setupPage,$adminCookie,['feature'=>'mock','csrf'=>str_repeat('0',64)]);
    check($status===403&&!$mockSetup->query("SHOW TABLES LIKE 'nu_mobile_mock_runs'")->fetchColumn(),
        'Invalid setup token cannot create tables');
    [$status,$html]=managementRequest($setupPage,$adminCookie);
    preg_match('/name="csrf" value="([a-f0-9]{64})"/',$html,$setupToken);
    check($status===200&&isset($setupToken[1])&&str_contains($html,'nu_mobile_router_mock_test')
        &&str_contains($html,'nu_mobile_router_pop_test')&&str_contains($html,'nu_mobile_pop_preparation_limits'),
        'Study setup identifies the websites used for Mock attempts and POP grading');
    $summaryFilesPage='/power-space/mobile-exam-summary-files.php';
    [$status]=managementRequest($summaryFilesPage);
    check($status===302&&str_contains($html,$summaryFilesPage),'Study setup links to the protected Exam Summary file check');
    [$status]=managementRequest($summaryFilesPage,$adminCookie,['file_id'=>82,'csrf'=>str_repeat('0',64)]);
    check($status===403,'Exam Summary master changes require the Power Space form token');

    $legacy=$temp.'/legacy-mobile';
    foreach (['mock','companion','pop-practice','academic'] as $directory) mkdir($legacy.'/'.$directory,0700,true);
    foreach (['bootstrap.php','core.php','content.php','config.local.php','study-setup.php','companion/analytics.php',
        'pop-practice/cache.php','pop-practice/website-engine.php','academic/course-code.php','academic/classification.php'] as $file) {
        copy($root.'/nu-mobile/'.$file,$legacy.'/'.$file);
    }
    file_put_contents($legacy.'/mock/service.php','<?php final class NuMobileMock {}');
    $legacyCheck=<<<'PHP'
require $argv[1].'/bootstrap.php';
require $argv[1].'/study-setup.php';
if (isset($nuConfig['mock_attempt_db'])) throw new RuntimeException('A duplicate Mock override would pin an older router to the wrong database.');
$accounts=new PDO('mysql:host=127.0.0.1;dbname=nu_mobile_router_test','root','test-only-password');
echo json_encode((new NuMobileStudySetup($argv[1],$accounts,$nuConfig))->check('mock'),JSON_THROW_ON_ERROR);
PHP;
    $legacyProcess=proc_open([PHP_BINARY,'-r',$legacyCheck,$legacy],
        [0=>['file','/dev/null','r'],1=>['pipe','w'],2=>['file',$log,'a']],$legacyPipes);
    if (!is_resource($legacyProcess)) throw new RuntimeException('Old Mock compatibility fixture did not start.');
    $legacyJson=stream_get_contents($legacyPipes[1]);
    fclose($legacyPipes[1]);
    check(proc_close($legacyProcess)===0&&json_decode($legacyJson,true)===[
        'database'=>'nu_mobile_router_mock_test','missing'=>['nu_mobile_mock_runs'],
    ],'Study setup finds the configured Mock database with older Mock PHP files');

    [$status,$result]=request('/mock/status');
    check($status===503&&$result['error']['code']==='MOCK_STORAGE_SETUP'
        &&str_contains($result['error']['message'],'Study setup'),'The app reports missing Mock storage before setup');
    [$status,$html]=managementRequest($setupPage,$adminCookie,['feature'=>'mock','csrf'=>$setupToken[1]]);
    check($status===200&&str_contains($html,'Mock e-Exam storage is ready')&&$mockSetup->query("SHOW TABLES LIKE 'nu_mobile_mock_runs'")->fetchColumn(),
        'The authorised setup request creates Mock storage in the configured question-bank database');
    $mockSetup->exec("INSERT INTO nu_mobile_mock_runs(id,account_id,course_id,course_code,course_title,mode,questions_json,
        answers_json,visited_json,started_at,question_count) VALUES(REPEAT('1',32),1,1,'GST101','Saved attempt','practice','[]','{}','[]',1,1)");
    [$status]=managementRequest($setupPage,$adminCookie,['feature'=>'mock','csrf'=>$setupToken[1]]);
    check($status===200&&(int)$mockSetup->query('SELECT COUNT(*) FROM nu_mobile_mock_runs')->fetchColumn()===1,
        'Repeating Mock setup preserves saved attempts');
    [$status,$result]=request('/mock/status');
    check($status===200&&$result['data']['attempt_storage']===true,'The existing app sees Mock storage on the next check');
    [$status,$html]=managementRequest($setupPage,$adminCookie,['feature'=>'mock_sync','csrf'=>$setupToken[1]]);
    check($status===200&&$mockSetup->query("SHOW TABLES LIKE 'nu_mobile_mock_site_attempts'")->fetchColumn(),
        'Power Space sets up result sync inside the existing website Mock database');
    [$status,$html]=managementRequest($setupPage,$adminCookie,['feature'=>'pop','csrf'=>$setupToken[1]]);
    check($status===200&&str_contains($html,'POP Exam Practice storage is ready')
        &&$popSetup->query("SHOW TABLES LIKE 'nu_mobile_pop_submissions'")->fetchColumn()
        &&$popSetup->query("SHOW TABLES LIKE 'nu_mobile_pop_preparation_limits'")->fetchColumn()
        &&!$mockSetup->query("SHOW TABLES LIKE 'nu_mobile_pop_submissions'")->fetchColumn(),
        'POP setup creates only its mobile tables in the website POP database');
    $pdo->exec('RENAME TABLE nu_mobile_router_mock_test.nu_mobile_mock_runs TO nu_mobile_router_test.nu_mobile_mock_runs');
    $pdo->exec("UPDATE nu_mobile_mock_runs SET finished_at=2,score=1 WHERE id=REPEAT('1',32)");
    [$status,$result]=request('/mock/history');
    check($status===200&&array_column($result['data']['items'],'course_code')===['GST101'],
        'Mobile Mock follows the existing Central Account attempts when the repeated quiz-bank setting would have hidden them');
    [$status,$result]=request('/mock/history',identity:'b');
    check($status===200&&$result['data']['items']===[],'The Central Account attempt store retains account ownership');

    // Reproduce production after both semester workspace migrations are active.
    $pdo->exec(file_get_contents(dirname(__DIR__).'/sql/semester-learning.sql'));
    $pdo->exec(file_get_contents(dirname(__DIR__).'/sql/workspace-semesters-0.10.39.sql'));
    $mockSetup->exec("CREATE TABLE IF NOT EXISTS settings (setting_key VARCHAR(80) PRIMARY KEY,setting_value VARCHAR(80) NOT NULL)");
    $mockSetup->exec("INSERT INTO settings(setting_key,setting_value) VALUES('current_semester','2027_1') ON DUPLICATE KEY UPDATE setting_value=VALUES(setting_value)");
    $pdo->prepare('UPDATE nu_mobile_student_workspaces SET details_json=?,courses_json=? WHERE account_id=1')->execute([
        json_encode(['Session'=>'2026_2','Semester'=>'Second Semester']),json_encode(['CIT341'])
    ]);
    $pdo->exec("INSERT INTO nu_learning_enrolments(account_id,semester_key,course_code) VALUES(1,'2027_1','GST111')");
    [$status,$result]=request('/app/bootstrap');
    $data=$result['data']??[];
    check($status===200&&$data['profile']['id']===1&&$data['workspace']['semester']==='2027_1'
        &&$data['workspace']['courses']===['GST111']&&$data['feature_flags']['workspace_sync']===true,
        'Authenticated bootstrap loads the configured semester with both migrations installed');
    check($data['workspace']['history'][0]['semester']==='2026_2'
        &&$data['workspace']['history'][0]['courses']===['CIT341'],
        'Bootstrap preserves archived courses rather than exposing them in the new semester');
    [$status,$result]=request('/workspace');
    check($status===200&&$result['data']['semester']==='2027_1'&&$result['data']['courses']===['GST111'],
        'The standalone workspace also loads the configured semester');
    [$status,$result]=request('/workspace/outcome','POST',['semester'=>'2026_2','course'=>'CIT341','outcome'=>'passed']);
    check($status===200&&$result['data']['history'][0]['outcomes']['CIT341']==='passed',
        'Archived course outcomes still work after semester configuration is loaded');
    $mockSetup->exec("UPDATE settings SET setting_value='invalid' WHERE setting_key='current_semester'");
    [$status,$result]=request('/app/bootstrap');
    $data=$result['data']??[];
    check($status===200&&$data['profile']['id']===1&&array_key_exists('workspace',$data)
        &&$data['workspace']===null&&is_string($data['workspace_warning'])
        &&$data['feature_flags']['workspace_sync']===false&&$data['feature_flags']['account_settings_sync']===true,
        'An unavailable semester controller does not invalidate the user account or settings');
    [$status,$result]=request('/workspace');
    check($status===503&&$result['error']['code']==='SEMESTER_UNAVAILABLE',
        'The workspace fails closed when there is no valid active semester');
    check(json_decode($pdo->query('SELECT courses_json FROM nu_mobile_student_workspaces WHERE account_id=1')->fetchColumn(),true)===['GST111'],
        'A controller outage never resets or rewrites selected courses');
    $mockSetup->exec("UPDATE settings SET setting_value='2027_1' WHERE setting_key='current_semester'");
    $pdo->exec('RENAME TABLE nu_mobile_account_settings TO nu_mobile_account_settings_outage');
    try {
        [$status,$result]=request('/app/bootstrap');
        $data=$result['data']??[];
        check($status===200&&$data['profile']['id']===1&&$data['workspace']['courses']===['GST111']
            &&array_key_exists('settings',$data)&&$data['settings']===null&&is_string($data['settings_warning'])
            &&$data['feature_flags']['account_settings_sync']===false,
            'Missing preference storage does not block sign-in or active courses');
    } finally {
        $pdo->exec('RENAME TABLE nu_mobile_account_settings_outage TO nu_mobile_account_settings');
    }
    [$status,$result]=request('/app/bootstrap');
    check($status===200&&$result['data']['workspace']['courses']===['GST111']
        &&$result['data']['workspace_warning']===null&&$result['data']['settings_warning']===null,
        'Authenticated bootstrap recovers automatically when optional services return');

    // Full administrator publication page, including the legacy shared layout.
    $pdo->exec(file_get_contents(dirname(__DIR__).'/sql/youtube-lecture-centre.sql'));
    $pdo->exec(file_get_contents(dirname(__DIR__).'/sql/media-manager.sql'));
    $ytPage='/power-space/youtube_uploads.php';
    [$status]=managementRequest($ytPage);
    check($status===302,'Media Manager still requires Power Space login');
    [$status]=managementRequest($ytPage,'PHPSESSID='.$unknownSession);
    check($status===403,'Media Manager rejects an unverified administrator');
    [$status,$html]=managementRequest($ytPage,$adminCookie);
    check($status===200&&str_contains($html,'verified header connection')&&str_contains($html,'verified sidebar connection')
        &&str_contains($html,'Publish YouTube videos to website &amp; app'),
        'Authenticated Media Manager shares the already verified mysqli handle with its header and sidebar');
    preg_match('/name="csrf" value="([a-f0-9]{64})"/',$html,$ytToken);
    check(isset($ytToken[1]),'Media Manager renders a session-bound CSRF token');
    $ytForm=['action'=>'yt_save','youtube_link'=>'AbcDEF12_-3','category'=>'coursevideo','course_code'=>'PHS401',
        'module_number'=>'1','unit_number'=>'1','title'=>'Fixture YouTube lecture','caption'=>'',
        'website_enabled'=>'1','mobile_enabled'=>'1','published'=>'1'];
    [$status]=managementRequest($ytPage,$adminCookie,$ytForm);
    check($status===303&&!(int)$pdo->query('SELECT COUNT(*) FROM nu_youtube_catalog')->fetchColumn(),
        'A missing CSRF token cannot publish a catalogue entry');
    [$status]=managementRequest($ytPage,$adminCookie,$ytForm+['csrf'=>$ytToken[1]]);
    check($status===303&&(int)$pdo->query('SELECT COUNT(*) FROM nu_youtube_catalog WHERE published=1 AND mobile_enabled=1 AND website_enabled=1')->fetchColumn()===1,
        'Verified Power Space administrator can publish to the existing shared catalogue');
    [$status,$html]=managementRequest($ytPage,$adminCookie);
    check($status===200&&str_contains($html,'Fixture YouTube lecture')&&str_contains($html,'verified header connection'),
        'Published catalogue remains visible on the repaired administration page');
    [$status,$json]=managementRequest('/api/youtube-lectures.php?course=PHS401');
    check($status===200&&json_decode($json,true)['data']['items'][0]['youtube_id']==='AbcDEF12_-3',
        'Mobile public catalogue receives the published lecture without changing authentication');

    echo "$checks central router checks passed.\n";
}catch(Throwable $error){
    fwrite(STDERR,implode('',array_slice(file($log)?:[],-12)));
    throw $error;
}finally{
    proc_terminate($process);proc_close($process);
    $files=new RecursiveIteratorIterator(new RecursiveDirectoryIterator($temp,FilesystemIterator::SKIP_DOTS),RecursiveIteratorIterator::CHILD_FIRST);
    foreach($files as $file){$file->isDir()?rmdir($file->getPathname()):unlink($file->getPathname());}
    rmdir($temp);
}

