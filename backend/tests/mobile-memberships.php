<?php
declare(strict_types=1);

require_once dirname(__DIR__).'/public_html/nu-mobile/mobile-accounts.php';
require_once dirname(__DIR__).'/public_html/nu-mobile/study-hub/mobile.php';

$opts=[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC];
$base='mysql:host=127.0.0.1;port=3306;charset=utf8mb4';
$hub=new PDO($base,'root','test-only-password',$opts);
$wallet=new PDO($base,'root','test-only-password',$opts);
$auth=new PDO($base,'root','test-only-password',$opts);
foreach (['hub'=>$hub,'wallet'=>$wallet,'auth'=>$auth] as $label=>$db) {
    $schema='nu_mobile27_'.$label.'_test';
    $db->exec("DROP DATABASE IF EXISTS `{$schema}`");
    $db->exec("CREATE DATABASE `{$schema}`");
    $db->exec("USE `{$schema}`");
}

function check(bool $ok,string $label): void
{
    if (!$ok) throw new RuntimeException($label);
    echo "PASS: {$label}\n";
}

// Existing website function contracts. Production uses the unchanged Study Hub implementations.
function study_v29_setting(PDO $db,string $key,string $fallback): string { return $fallback; }
function study_v29_table_exists(PDO $db,string $name): bool {
    $query=$db->prepare('SELECT 1 FROM information_schema.TABLES WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME=?');
    $query->execute([$name]); return (bool)$query->fetchColumn();
}
function study_v29_action_feature(string $action): ?string { return null; }
function study_hub_premium_days(): int { return 30; }
function study_hub_premium_amount_kobo(): int { return 200000; }
function study_hub_repair_known_success_entitlement(PDO $db,int $id): void {}
function get_premium_status(PDO $db,int $id): array {
    $q=$db->prepare('SELECT expires_at FROM study_hub_subscriptions WHERE user_id=? AND expires_at>NOW() LIMIT 1');
    $q->execute([$id]); $value=$q->fetchColumn();
    return ['is_premium'=>$value!==false,'expires_at'=>$value?:null];
}
function study_hub_ensure_premium_delivery(PDO $db,int $id,string $ref,int $days,int $amount): array {
    $db->prepare('INSERT INTO study_hub_subscriptions(user_id,paystack_reference,expires_at) VALUES(?,?,DATE_ADD(NOW(),INTERVAL ? DAY))')
       ->execute([$id,$ref,$days]);
    return ['delivered'=>true];
}
function study_game_state(PDO $db,int $id,bool $lock=false): array {
    $db->prepare('INSERT IGNORE INTO study_hub_game_state(user_id) VALUES(?)')->execute([$id]);
    $stmt=$db->prepare('SELECT points FROM leaderboard WHERE user_id=?');
    $stmt->execute([$id]);
    return ['total_xp'=>(int)$stmt->fetchColumn(),'level'=>1,'unlimited_hearts'=>true];
}
function study_game_add_xp(PDO $db,int $id,int $points): void {}
function log_user_activity(PDO $db,int $id,string $type,string $code): void {}

require __DIR__.'/fixtures/study-wallet.php';
$wallet->exec("CREATE TABLE nu_cwallet_users(id INT PRIMARY KEY,status VARCHAR(16) NOT NULL) ENGINE=InnoDB;
    INSERT INTO nu_cwallet_users VALUES(11,'active'),(12,'active');
    INSERT INTO nu_cwallet_accounts(wallet_user_id,balance_minor) VALUES(11,600000),(12,0)");
$auth->exec("CREATE TABLE nu_accounts(id INT PRIMARY KEY,email VARCHAR(191),created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    email_verified_at DATETIME,status VARCHAR(16) DEFAULT 'active') ENGINE=InnoDB;
    INSERT INTO nu_accounts(id,email,email_verified_at) VALUES(1,'one@example.test',NOW()),(2,'two@example.test',NOW());
    CREATE TABLE nu_account_wallet_links(account_id INT PRIMARY KEY,wallet_user_id INT UNIQUE) ENGINE=InnoDB;
    INSERT INTO nu_account_wallet_links VALUES(1,11),(2,12)");
$auth->exec(file_get_contents(dirname(__DIR__).'/sql/mobile-accounts-0.10.27.sql'));
$accounts=new NuMobileAccounts($auth);
$code=$accounts->referralStatus(1)['code'];
check($accounts->claim(2,$code)['claimed']==='pending','New signup claims one distinct referral');
$accounts->claim(2,$code);
check($accounts->referralStatus(1)['invite_count']===1,'Referral replay keeps one pending record');
$reward=$accounts->approveReferral($wallet,2,12,'100');
check($accounts->approveReferral($wallet,2,12,'500')===$reward,'Referral payout retries preserve the approved reference');
check((int)$wallet->query("SELECT balance_minor FROM nu_cwallet_accounts WHERE wallet_user_id=11")->fetchColumn()===610000,
    'One referral credit is visible in Central Wallet');
check($accounts->requestDeletion(2)['status']==='requested','The existing Central Account receives one deletion request');
check($accounts->requestDeletion(2)['status']==='requested','Deletion request can be retried safely');

$hub->exec(file_get_contents(dirname(__DIR__).'/sql/study-hub-mobile-0.10.27.sql'));
$hub->exec("CREATE TABLE study_hub_users(id INT AUTO_INCREMENT PRIMARY KEY,full_name VARCHAR(100),email VARCHAR(191) UNIQUE,password_hash VARCHAR(255),programme VARCHAR(100),level INT) ENGINE=InnoDB;
    CREATE TABLE study_hub_subscriptions(user_id INT,paystack_reference VARCHAR(191) UNIQUE,expires_at DATETIME) ENGINE=InnoDB;
    CREATE TABLE learning_modules(id INT PRIMARY KEY,course_code VARCHAR(16),module_title VARCHAR(100),module_type VARCHAR(16),content TEXT) ENGINE=InnoDB;
    CREATE TABLE user_progress(user_id INT,module_id INT,status VARCHAR(16),completed_at DATETIME,PRIMARY KEY(user_id,module_id)) ENGINE=InnoDB;
    CREATE TABLE user_streaks(user_id INT PRIMARY KEY,current_streak INT,last_login_date DATE) ENGINE=InnoDB;
    CREATE TABLE leaderboard(user_id INT PRIMARY KEY,points INT) ENGINE=InnoDB;
    CREATE TABLE study_hub_game_state(user_id INT PRIMARY KEY,lessons_completed INT DEFAULT 0,quizzes_completed INT DEFAULT 0,
        wrong_answers INT DEFAULT 0,correct_answers INT DEFAULT 0) ENGINE=InnoDB;
    CREATE TABLE study_hub_page_quiz_attempts(id INT AUTO_INCREMENT PRIMARY KEY,user_id INT,course_code VARCHAR(16),page_number INT,
        topic VARCHAR(180),question_text TEXT,is_correct TINYINT,answered_at DATETIME) ENGINE=InnoDB");
$hub->prepare("INSERT INTO study_hub_users VALUES(7,'Existing student','one@example.test',?,'Chemistry',300)")
   ->execute([password_hash('fixture-password',PASSWORD_DEFAULT)]);
$hub->exec("INSERT INTO user_streaks VALUES(7,2,CURDATE()-INTERVAL 1 DAY); INSERT INTO leaderboard VALUES(7,35)");
$hub->prepare("INSERT INTO learning_modules VALUES(1,'GST101','Lesson','lesson',?),(2,'GST101','Quiz','quiz',?)")->execute([
    json_encode(['explanation'=>'A real website lesson.']),
    json_encode(['questions'=>[['question'=>'Select the correct concept','options'=>['Correct','Incorrect'],'answer'=>'Correct','explanation'=>'Confirmed in the website lesson.']]])]);

$linked=new NuStudyHubMobile($hub,1,'one@example.test',true);
try {
    $linked->connect(['password'=>'incorrect'],'Existing student');
    throw new RuntimeException('Invalid Study Hub password was accepted.');
} catch (NuFailure $e) {
    check($e->reason==='HUB_PASSWORD','Existing Study Hub profile requires ownership proof');
}
$linked->connect(['password'=>'fixture-password'],'Existing student');
check($linked->id()===7,'Mobile links the original website Study Hub profile');
$legacyLink=new NuStudyHubMobile($hub,1,'one@example.test',false);
check($legacyLink->id()===7 && $legacyLink->status(null)['linked'] && !$legacyLink->status(null)['central_email_verified'],
    'A signed-in account keeps its proven Study Hub link even without the Central email verification flag');
try {
    (new NuStudyHubMobile($hub,1,'wrong@example.test'))->id();
    throw new RuntimeException('A different email accessed an established link.');
} catch (NuFailure $e) {
    check($e->reason==='HUB_LINK_CHANGED','A changed account email cannot use a previous Study Hub link');
}
try {
    (new NuStudyHubMobile($hub,9,'unverified@example.test'))->connect(['create'=>true],'Fixture');
    throw new RuntimeException('An unverified address could provision a new website profile.');
} catch (NuFailure $e) {
    check($e->reason==='HUB_VERIFY_EMAIL','Email confirmation is required to claim a new website profile');
}
$buyer=new NuStudyWallet($wallet,1,11);
check($linked->subscribe($buyer,7,200000,str_repeat('a',32))['active'],'₦2,000 wallet debit delivers existing website membership');
$linked->subscribe($buyer,7,200000,str_repeat('b',32));
check((int)$wallet->query("SELECT balance_minor FROM nu_cwallet_accounts WHERE wallet_user_id=11")->fetchColumn()===410000,
    'An already-active Study Hub account is not debited again');
check(str_contains($linked->module(7,1)['lesson']['explanation'],'website'),'Mobile serves the published Study Hub lesson');
$key=str_repeat('c',32);
$linked->complete(7,1,['request_id'=>$key]);
$linked->complete(7,1,['request_id'=>$key]);
check(!array_key_exists('answer',$linked->module(7,2)),'Quiz answer key is omitted before an attempt');
$linked->complete(7,2,['request_id'=>str_repeat('d',32),'answer'=>'Incorrect']);
check($linked->complete(7,2,['request_id'=>str_repeat('e',32),'answer'=>'Correct'])['game']['total_xp']===65,
    'Website leaderboard records only the two completed activities');
check((int)$hub->query("SELECT COUNT(*) FROM user_progress WHERE user_id=7")->fetchColumn()===2,
    'Website progress stores one completion per activity');
check((int)$hub->query('SELECT current_streak FROM user_streaks WHERE user_id=7')->fetchColumn()===3,
    'Mobile completion continues the existing website streak');

require_once dirname(__DIR__).'/public_html/nu-mobile/study-hub/coach-editor.php';
$hub->exec(file_get_contents(dirname(__DIR__).'/sql/study-hub-coach-0.10.28.sql'));
$hub->exec(file_get_contents(dirname(__DIR__).'/sql/study-hub-coach-0.10.28.sql'));
$hub->exec('ALTER TABLE study_hub_game_state ADD COLUMN hearts INT NOT NULL DEFAULT 5,ADD COLUMN heart_date DATE NULL');
$hub->prepare("INSERT INTO study_hub_users VALUES(8,'Web paid','existing@example.test',?,'',100)")
    ->execute([password_hash('website-only-password',PASSWORD_DEFAULT)]);
$hub->exec("INSERT INTO study_hub_subscriptions VALUES(8,'website-payment-only',DATE_ADD(NOW(),INTERVAL 25 DAY))");
$webPaid = new NuStudyHubMobile($hub,2,'existing@example.test');
check($webPaid->status(null)['can_connect'] && !$webPaid->status(null)['linked'] &&
    !array_key_exists('email_verified',$webPaid->status(null)),
    'A signed-in account can reach existing-profile linking without a verification prompt in older builds');
try {
    $webPaid->connect(['password'=>'incorrect'],'Web paid');
    throw new RuntimeException('An email match alone could claim a website-paid membership.');
} catch (NuFailure $e) {
    check($e->reason==='HUB_PASSWORD' && $e->status===403,'A bad Study Hub password keeps the Central sign-in valid without linking');
}
$webPaid->connect(['password'=>'website-only-password'],'Web paid');
check($webPaid->status(null)['active'],'App recognises a website-paid membership without a wallet transaction');
check($webPaid->subscribe(new NuStudyWallet($wallet,2,12),8,200000,str_repeat('b',32))['active'],
    'Website-paid member reaches existing access before any wallet debit');
check((int)$wallet->query("SELECT COUNT(*) FROM nu_cwallet_orders WHERE wallet_user_id=12")->fetchColumn()===0,
    'Activating existing website access creates no new order');
$coach = new NuStudyCoach($hub);
check($coach->sample()===null,'The additive migration ships with coaching disabled and no sample');
$storage = sys_get_temp_dir().'/nu-coach-fixture-'.bin2hex(random_bytes(8));
mkdir($storage,0700);
register_shutdown_function(static function () use ($storage): void {
    foreach (glob($storage.'/*') ?: [] as $path) unlink($path);
    rmdir($storage);
});
putenv('NU_STUDY_COACH_AUDIO_DIR='.$storage);
putenv('NU_STUDY_COACH_VOICE_PROFILE=fixture-ng');
check(NuStudyCoachEditor::azure()===null,'Paid generation requires an explicitly reviewed voice and region');
$editor = new NuStudyCoachEditor($hub);
$data = ['source'=>'Test fixture only','introduction'=>'Read the fixture introduction.','explanation'=>'Fixture concept.',
    'script'=>'Fixture English narration.','transcript'=>'Fixture English narration.','question'=>'Which fixture follows the rule?',
    'options'=>['The first fixture','The second fixture'],'feedback'=>['The first follows the stated rule.','The second omits the condition. Check the condition first.'],
    'correct_index'=>0,'recap'=>'Apply the rule to the next fixture.'];
// MPEG-2 Layer III frame structure only. This clip is a test fixture, never a published course asset.
$mono48frame = "\xff\xf3\x64\xc0".str_repeat("\0", 140);
$mono32frame = "\xff\xf3\x44\xc0".str_repeat("\0", 92);
NuStudyCoachEditor::validateMp3(str_repeat($mono32frame, 12));
NuStudyCoachEditor::validateMp3(str_repeat($mono48frame, 12));
check(true,'The server accepts bounded 32 and 48 kbps mono MPEG Layer III frames');
try {
    NuStudyCoachEditor::validateMp3(str_repeat(substr_replace($mono48frame,"\x00",3,1),12));
    throw new RuntimeException('Stereo was accepted.');
} catch (InvalidArgumentException) { check(true,'Stereo is rejected in the upload path'); }
try {
    NuStudyCoachEditor::validateMp3(str_repeat($mono48frame,12)."\x00");
    throw new RuntimeException('Trailing invalid bytes were accepted.');
} catch (InvalidArgumentException) { check(true,'Malformed audio is rejected'); }
try {
    NuStudyCoachEditor::draftContent($data+[]);
    NuStudyCoachEditor::draftContent(array_replace($data,['feedback'=>['A reason']]));
    throw new RuntimeException('Missing per-choice feedback was accepted.');
} catch (InvalidArgumentException) { check(true,'Each answer needs reviewed feedback before the draft can be saved'); }

for ($i=10;$i<20;$i++) {
    $hub->prepare("INSERT INTO learning_modules VALUES(?,'GST111',?,'lesson','{}')")->execute([$i,'Test-only lesson '.$i]);
    $revisions[$i]=$editor->saveDraft($i,$data,1);
    $editor->approve($revisions[$i],1,$i===10 || $i===11?'recording':'transcript',str_repeat($mono48frame,12));
}
check((int)$hub->query('SELECT COUNT(*) FROM study_hub_coach_clips')->fetchColumn()===1,
    'The same reviewed script and voice reuse one stored recording');
$editor->configure('GST111',10,true,0);
$coach = new NuStudyCoach($hub);
check($coach->sample()['module']===10 && count($coach->path('GST111'))===10 && $coach->path('GST101')===[],
    'Only the one approved pilot course is coached and it has one sample');
check($webPaid->path(8,'GST111')['modules'][0]['coach_revision']===$revisions[10],
    'Existing course path exposes the reviewed revision against the real learning module ID');
$member = get_premium_status($hub,8);
$sample = $coach->access($webPaid,null,[],10,true);
$sampleLesson = $coach->lesson($sample,[],true,null);
check($sampleLesson['audio']['bytes']===1728 && isset($sampleLesson['transcript']) && !isset($sampleLesson['correct_index'],$sampleLesson['feedback']),
    'The free sample includes the reviewed transcript and recording reference with answer keys protected');
try {
    $coach->access($webPaid,null,[],11,true);
    throw new RuntimeException('An ordinary lesson was exposed for free.');
} catch (NuFailure $e) { check($e->reason==='COACH_UNAVAILABLE','The sample flag cannot open a different paid lesson'); }
try {
    $coach->access($webPaid,8,['is_premium'=>false],10,false);
    throw new RuntimeException('An expired membership opened a paid lesson.');
} catch (NuFailure $e) { check($e->reason==='HUB_MEMBERSHIP','Expired members retain access to the free sample only'); }
check(NuStudyCoach::offlineSeconds(['is_premium'=>true,'expires_at'=>date('c',time()+60)],false) <= 60 &&
    NuStudyCoach::offlineSeconds($member,false)===86400, 'Offline access ends at the earlier of membership expiry and 24 hours');
$question = $coach->access($webPaid,8,$member,10,false);
$wrong = $coach->grade($question,$revisions[10],1);
check($wrong['correct']===false && $wrong['explanation']===$data['feedback'][1],'Wrong choice returns the reviewed explanation for that choice');
$wrongKey=['request_id'=>str_repeat('1',32)];
$webPaid->complete(8,10,$wrongKey,$wrong);
$webPaid->complete(8,10,$wrongKey,$wrong);
check((int)$hub->query("SELECT COUNT(*) FROM study_hub_page_quiz_attempts WHERE user_id=8")->fetchColumn()===1,
    'Interrupted answer retry stores one website quiz attempt');
$right=$coach->grade($question,$revisions[10],0);
$rightKey=['request_id'=>str_repeat('2',32)];
check($webPaid->complete(8,10,$rightKey,$right)['points_awarded']===15,'A correct coached answer writes original progress and XP');
$webPaid->complete(8,10,$rightKey,$right);
$webPaid->complete(8,10,['request_id'=>str_repeat('3',32)],$right);
check((int)$hub->query("SELECT points FROM leaderboard WHERE user_id=8")->fetchColumn()===15 &&
    (int)$hub->query("SELECT COUNT(*) FROM user_progress WHERE user_id=8 AND module_id=10")->fetchColumn()===1,
    'New and replayed request IDs cannot award points twice for the same website module');
check($webPaid->path(8,'GST111')['modules'][0]['complete']==1,
    'The site and app read the resulting completion from the same progress table');
$hub->exec("INSERT INTO user_progress(user_id,module_id,status,completed_at) VALUES(8,11,'completed',NOW())");
$existing = $coach->access($webPaid,8,$member,11,false);
check($coach->lesson($existing,$member,false,8)['completed']===true,
    'Progress previously written by the website is recognised by the app coach');
$revisedData=array_replace($data,['script'=>'Second reviewed English fixture.','transcript'=>'Second reviewed English fixture.']);
$edited = $editor->saveDraft(12,$revisedData,1);
$editor->approve($edited,1,'transcript');
check($coach->lesson($coach->access($webPaid,8,$member,12,false),$member,false,8)['audio']===null,
    'A published lesson remains usable without audio');
try {
    $coach->grade($coach->published(12),$revisions[12],0);
    throw new RuntimeException('A stale answer was accepted.');
} catch (NuFailure $e) { check($e->reason==='COACH_REVISED','A queued answer for a replaced revision cannot overwrite new progress'); }
$editor->rollback($revisions[12],1);
check((int)$coach->published(12)['revision']===$revisions[12],'Rollback restores the prior reviewed revision');
putenv('NU_STUDY_COACH_AZURE_VOICE=en-NG-EzinneNeural');
putenv('NU_STUDY_COACH_AZURE_REGION=eastus');
putenv('NU_STUDY_COACH_AZURE_MICROUSD_PER_MILLION=15000000');
putenv('NU_STUDY_COACH_AZURE_APPROVED_PROFILE=en-NG:fixture-ng:en-NG-EzinneNeural:eastus:S0');
putenv('NU_STUDY_COACH_AZURE_KEY=fixture-only-no-network');
$queued = $editor->saveDraft(12,$revisedData,1);
try {
    $editor->approve($queued,1,'generate');
    throw new RuntimeException('The zero cap allowed a job.');
} catch (InvalidArgumentException $e) { check(str_contains($e->getMessage(),'cap'),'The generation cap blocks new reservations'); }
check(is_file(NuStudyCoach::audioFile($sample['clip_key'])),'Exceeding the cap leaves existing recordings available');
$editor->configure('GST111',10,true,1000000);
$editor->approve($queued,1,'generate');
$reused=$editor->saveDraft(13,$revisedData,1);
$editor->approve($reused,1,'generate');
check((int)$hub->query("SELECT COUNT(*) FROM study_hub_coach_clips WHERE source='azure'")->fetchColumn()===1,
    'Approved revisions with unchanged narration share one synthesis reservation');
$calls=0;
$fake=static function (array $config,string $script) use (&$calls,$mono48frame): string {
    $calls++;
    return str_repeat($mono48frame,12);
};
check($editor->runOne(NuStudyCoachEditor::azure(),$fake)==='ready' && $editor->runOne(NuStudyCoachEditor::azure(),$fake)==='empty' && $calls===1,
    'The approved generation job can call the provider only once');
check((int)$coach->published(12)['revision']===$revisions[12],'Generated audio waits for admin review before replacing the live revision');
$editor->rollback($queued,1);
check((int)$coach->published(12)['revision']===$queued,'Admin can activate the reviewed recording');
check((int)$hub->query('SELECT SUM(completions) FROM study_hub_coach_events')->fetchColumn()===1,
    'Completion telemetry counts an actual progress change once');

$interrupted = $editor->saveDraft(13,array_replace($data,['script'=>'New fixture to interrupt.']),1);
$editor->approve($interrupted,1,'generate');
$uncertain = static function () use (&$calls): string { $calls++; throw new RuntimeException('Fixture connection dropped'); };
check($editor->runOne(NuStudyCoachEditor::azure(),$uncertain)==='uncertain' &&
    $editor->runOne(NuStudyCoachEditor::azure(),$fake)==='empty' && $calls===2,
    'An uncertain provider response keeps its cost reserved and is never sent again automatically');

for ($repeat=0;$repeat<8;$repeat++) {
    $replayLesson = $coach->lesson($coach->access($webPaid,null,[],10,true),[],true,null);
    check(NuStudyCoach::audioFile($sample['clip_key'])!==null && $replayLesson['audio']!==null, 'Existing recording is ready for replay');
}
check($calls===2 && (int)$hub->query("SELECT COUNT(*) FROM study_hub_coach_clips WHERE source='azure'")->fetchColumn()===2,
    'Opening and replaying the lesson cannot create jobs or incur generation spend');
$editor->configure('GST111',10,false,0);
check((new NuStudyCoach($hub))->sample()===null && $webPaid->status(null)['active'],
    'Turning off coaching leaves existing website memberships active');

$hub->exec("CREATE TABLE extracted_texts(id INT AUTO_INCREMENT PRIMARY KEY,course_code VARCHAR(16),title VARCHAR(120)) ENGINE=InnoDB;
    INSERT INTO extracted_texts(course_code,title) VALUES('GST111','Fixture Communication Course'),('CIT301','Fixture Study Course')");
$insertModule=$hub->prepare("INSERT INTO learning_modules VALUES(?,'CIT301',?,?,?)");
$insertModule->execute([30,'Question without a key','quiz',json_encode(['questions'=>[['question'=>'Incomplete fixture','options'=>['A','B']]]])]);
$insertModule->execute([31,'A readable follow-up','lesson',json_encode(['explanation'=>'Verified fixture text.'])]);
$insertModule->execute([32,'A letter-key question','quiz',json_encode(['questions'=>[['question'=>'Which is the definition?',
    'options'=>['B'=>['text'=>'Expected definition'],'A'=>['text'=>'An unrelated definition']],'answer'=>'B',
    'explanation'=>'The expected definition names the concept.']]])]);
$insertModule->execute([33,'A numeric option','quiz',json_encode(['question_text'=>'How many fixture items?',
    'options'=>['1','2','3','4'],'correct_answer'=>'2'])]);

$path=$webPaid->path(8,'CIT301');
check(($path['modules'][0]['needs_review']??false) && !array_key_exists('quiz_content',$path['modules'][1]),
    'Incomplete questions are marked for review without exposing their private source');
check($webPaid->nextActivity(8,[['course_code'=>'CIT301','last_completed'=>null]])['module']===31,
    'An ungradable question does not block a student from the next readable activity');
try{
    $webPaid->complete(8,30,['request_id'=>str_repeat('4',32),'answer'=>'A']);
    throw new RuntimeException('A missing answer key awarded credit.');
}catch(NuFailure $e){
    check($e->reason==='HUB_QUIZ_REVIEW','Incomplete keys can never award XP');
}
$webPaid->complete(8,31,['request_id'=>str_repeat('5',32)]);
$quiz=$webPaid->module(8,32);
check($quiz['options']===['Expected definition','An unrelated definition']&&!array_key_exists('correct_answer',$quiz),
    'Old letter-keyed option objects load as choices without disclosing the answer');
$wrongAnswer=$webPaid->complete(8,32,['request_id'=>str_repeat('6',32),'answer'=>'An unrelated definition']);
check(!$wrongAnswer['correct']&&$wrongAnswer['correct_answer']==='Expected definition',
    'A checked wrong answer returns the marked choice and reviewed explanation');
$rightAnswer=$webPaid->complete(8,32,['request_id'=>str_repeat('7',32),'answer'=>'Expected definition']);
check($rightAnswer['correct']&&$rightAnswer['points_awarded']===15,
    'The correct choice from a keyed legacy quiz unlocks the course path');
$numeric=$webPaid->complete(8,33,['request_id'=>str_repeat('8',32),'answer'=>'2']);
check($numeric['correct'],'A matching numeric option is graded as text before interpreting indexes');
$report=$webPaid->progress(8);
$progress=array_column($report['courses'],null,'course_code')['CIT301'];
check($progress['title']==='Fixture Study Course'&&(int)$progress['completed']===3&&
    $progress['quizzes_completed']===2&&$progress['answered']===3&&$progress['correct']===2,
    'Mobile analytics returns titled courses with real completions, checks passed and quiz accuracy');
check(array_sum((array)$report['weekly_activity'])>=3&&count($report['recent'])>0&&
    isset($report['today'],$report['total_xp'],$report['streak']),
    'Mobile analytics carries dated activity, recent completions and the existing XP and streak');
$hub->exec("CREATE TABLE study_hub_flashcards(user_id INT,course_code VARCHAR(20),state VARCHAR(16),due_at DATETIME)");
$hub->exec("CREATE TABLE study_hub_mistakes(user_id INT,course_code VARCHAR(20),status VARCHAR(16),next_review_at DATETIME)");
$hub->exec("INSERT INTO study_hub_flashcards VALUES
    (8,'CIT301','review',NOW()-INTERVAL 1 DAY),(8,'CIT301','new',NOW()-INTERVAL 1 DAY),
    (8,'CIT301','suspended',NOW()-INTERVAL 1 DAY),(8,'CIT301','review',NOW()+INTERVAL 1 DAY),
    (1,'CIT302','review',NOW()-INTERVAL 1 DAY)");
$hub->exec("INSERT INTO study_hub_mistakes VALUES
    (8,'CIT301','learning',NOW()-INTERVAL 1 DAY),(8,'CIT301','mastered',NOW()-INTERVAL 1 DAY),
    (8,'CIT301','reviewing',NOW()+INTERVAL 1 DAY),(1,'CIT302','learning',NOW()-INTERVAL 1 DAY)");
$revision=$webPaid->revisionPlan(8);
check($revision['counts_ready']&&$revision['items']===[['course'=>'CIT301','cards'=>1,'mistakes'=>1]],
    'The daily plan counts only due review work owned by the current student');
