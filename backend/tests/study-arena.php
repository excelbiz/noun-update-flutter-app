<?php
declare(strict_types=1);
require_once __DIR__.'/../public_html/nu-mobile/arena/service.php';
function checkArena(bool $ok,string $message):void{if(!$ok)throw new RuntimeException($message);}
function rejectArena(callable $f,string $reason):void{
    try{$f();throw new RuntimeException("Expected $reason");}
    catch(NuFailure $e){checkArena($e->reason===$reason,"Expected $reason, got ".$e->reason);}
}
function fixtureDb(string $name):PDO{
    $p=new PDO('mysql:host=127.0.0.1;port=3306;charset=utf8mb4','root','test-only-password',[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,PDO::ATTR_EMULATE_PREPARES=>false]);
    $p->exec("DROP DATABASE IF EXISTS `$name`");$p->exec("CREATE DATABASE `$name` CHARACTER SET utf8mb4");$p->exec("USE `$name`");return $p;
}
function migrateArena(PDO $p,string $name):void{
    $raw=file_get_contents(__DIR__.'/../sql/'.$name);
    foreach(explode(';',preg_replace('/^--.*$/m','',$raw)) as $sql)if(trim($sql)!=='')$p->exec($sql);
}
$db=fixtureDb('nu_arena_test_central');$wallet=fixtureDb('nu_arena_test_wallet');$bank=fixtureDb('nu_arena_test_bank');
$db->exec("CREATE TABLE nu_accounts(id BIGINT UNSIGNED PRIMARY KEY,status VARCHAR(20),email_verified_at DATETIME NULL) ENGINE=InnoDB");
$db->exec("CREATE TABLE nu_account_wallet_links(account_id BIGINT UNSIGNED PRIMARY KEY,wallet_user_id BIGINT UNSIGNED) ENGINE=InnoDB");
migrateArena($db,'semester-learning.sql');migrateArena($db,'study-arena-0.10.41.sql');
migrateArena($wallet,'semester-learning-wallet.sql');require __DIR__.'/fixtures/study-wallet.php';
$wallet->exec("CREATE TABLE nu_cwallet_users(id BIGINT UNSIGNED PRIMARY KEY,status VARCHAR(20)) ENGINE=InnoDB");
$bank->exec("CREATE TABLE courses(id INT PRIMARY KEY,name VARCHAR(16)) ENGINE=InnoDB");
$bank->exec("CREATE TABLE questions(id INT AUTO_INCREMENT PRIMARY KEY,course_id INT,question_text TEXT,question_type VARCHAR(20),options TEXT,answer VARCHAR(80)) ENGINE=InnoDB");
$bank->exec("INSERT INTO courses VALUES(1,'GST111'),(2,'GST112')");
$stmt=$bank->prepare("INSERT INTO questions(course_id,question_text,question_type,options,answer) VALUES(1,?,'mcq',?,'A')");
for($i=1;$i<=40;$i++)$stmt->execute(["Sample course question $i?",json_encode(['alpha','beta','gamma','delta'])]);
for($i=1;$i<=3;$i++){
    $db->exec("INSERT INTO nu_accounts VALUES($i,'active',NOW())");
    $db->exec("INSERT INTO nu_account_wallet_links VALUES($i,$i)");
    $course=$i===3?'GST112':'GST111';
    $db->exec("INSERT INTO nu_learning_enrolments(account_id,semester_key,course_code) VALUES($i,'2027_1','$course')");
    $wallet->exec("INSERT INTO nu_learning_terms(account_id,semester_key,source) VALUES($i,'2027_1','test')");
    $wallet->exec("INSERT INTO nu_cwallet_users VALUES($i,'active')");
    $wallet->exec("INSERT INTO nu_cwallet_accounts(wallet_user_id,balance_minor) VALUES($i,10000)");
}
$a=new NuStudyArena($db,$wallet,$bank,1,'2027_1','Ada Student',true);
$b=new NuStudyArena($db,$wallet,$bank,2,'2027_1','Bola Student',true);
$c=new NuStudyArena($db,$wallet,$bank,3,'2027_1','Caro Student',true);
$ap=new NuStudyArena($db,$wallet,$bank,1,'2027_1','Ada',false);
$bp=new NuStudyArena($db,$wallet,$bank,2,'2027_1','Bola',false);
checkArena(count(NuStudyArena::LEVELS)===15&&NuStudyArena::rank(8500)['name']==='Veteran','Rank ladder');
checkArena(NuStudyArena::xp(10,8)===50&&NuStudyArena::xp(8,7)===40&&NuStudyArena::xp(6,5)===20&&NuStudyArena::xp(8,8)===15&&NuStudyArena::xp(6,8)===10&&NuStudyArena::xp(5,0)===0,'Score rules');
rejectArena(fn()=>$c->lobby('GST111',true),'ARENA_COURSE');
rejectArena(fn()=>NuStudyArena::pack([]),'ARENA_BANK');
$a->lobby('GST111',true);
rejectArena(fn()=>$a->invite('GST111','2'),'ARENA_OFFLINE');
$b->lobby('GST111',true);$l=$a->lobby('GST111',true);
checkArena(count($l['players'])===1&&$l['players'][0]['id']==='2','Only available course mates');
checkArena($l['claims_open']===false,'Claims off by default');
function matchArena(NuStudyArena $a,NuStudyArena $b):string{
    $a->lobby('GST111',true);$b->lobby('GST111',true);
    $id=$a->invite('GST111','2')['id'];
    checkArena($a->invite('GST111','2')['id']===$id,'Retry same invitation');
    rejectArena(fn()=>$a->decide($id,true),'ARENA_INVITE');
    $bv=$b->decide($id,true);$av=$a->view($id);
    checkArena(count($av['questions'])===10&&count($bv['questions'])===10,'Ten questions per player');
    checkArena(array_column($av['questions'],'question')===array_column($bv['questions'],'question'),'Equal question prompts');
    checkArena(!array_key_exists('correct',$av['questions'][0])&&!array_key_exists('answer',$av['questions'][0]),'No answer keys');
    $answersA=array_map(fn($q)=>array_search('alpha',$q['options'],true),$av['questions']);
    $answersB=[];foreach($bv['questions'] as $i=>$q)$answersB[]=$i<5?array_search('alpha',$q['options'],true):array_search('beta',$q['options'],true);
    $first=$a->submit($id,$answersA);
    checkArena($first['state']==='playing'&&$first['xp']===0,'Pair must finish');
    $b->submit($id,$answersB);
    $result=$a->view($id);checkArena($result['my_score']===10&&$result['other_score']===5&&$result['state']==='done','Server graded');
    checkArena($a->submit($id,array_fill(0,10,3))['my_score']===10,'Frozen first answers');
    return $id;
}
$id=matchArena($a,$b);
checkArena($a->view($id)['reward_xp']===50&&$a->view($id)['xp']===50,'Perfect qualified win');
rejectArena(fn()=>$c->view($id),'ARENA_MATCH');
$id2=matchArena($a,$b);
checkArena($a->view($id2)['reward_xp']===0&&$a->view($id2)['xp']===50,'Repeat rival only rank XP');
$id3=matchArena($a,$b);
checkArena($a->view($id3)['xp']===0,'Repeated rival rank cap');
// Play never earns redeemable XP; reset day state in test fixture only.
$db->exec("UPDATE nu_arena_awards SET day_key='2026-01-01'");
$playId=matchArena($ap,$bp);
checkArena($ap->view($playId)['reward_xp']===0&&$ap->view($playId)['xp']===50,'Play rank only');
rejectArena(fn()=>$ap->redeem(str_repeat('f',32)),'ARENA_RANK_ONLY');
rejectArena(fn()=>$a->redeem(str_repeat('1',32)),'ARENA_REWARDS_PAUSED');
// Inject synthetic historical awards in this isolated test database to exercise the full cap.
$aw=$db->prepare("INSERT INTO nu_arena_awards(match_id,account_id,rival_id,semester_key,course_code,alias,xp,reward_xp,day_key) VALUES(?,1,2,'2027_1','GST111','Ada',50,50,'2026-01-02')");
for($i=0;$i<205;$i++)$aw->execute([md5("fixture-$i")]);
$a->setBudget(50000,true,'test-admin');
$key=md5('claim-0');$r=$a->redeem($key);
checkArena($r['state']==='pending'&&$a->redeem($key)===$r,'Claim exactly once');
for($i=1;$i<10;$i++)$a->redeem(md5("claim-$i"));
rejectArena(fn()=>$a->redeem(md5('claim-over')),'ARENA_REWARD_XP');
checkArena($a->lobby('GST111',false)['reserved_minor']===50000,'Semester cap reserved');
$ref=$a->review($key,true,'test-admin','Verified game results');
checkArena($ref===$a->review($key,true,'test-admin','Retry same approval'),'Idempotent credit');
checkArena((int)$wallet->query("SELECT balance_minor FROM nu_cwallet_accounts WHERE wallet_user_id=1")->fetchColumn()===15000,'₦50 internal wallet credit');
checkArena((int)$wallet->query("SELECT COUNT(*) FROM nu_cwallet_ledger WHERE entry_type='credit' AND amount_minor=5000 AND service_code='study_arena_reward'")->fetchColumn()===1,'Single ledger credit');
checkArena($a->review(md5('claim-9'),false,'test-admin','Duplicate behaviour')==='Declined','Decline claim');
checkArena($a->lobby('GST111',false)['reserved_minor']===45000,'Decline releases budget');
echo "Study Arena: same-course matching, server marking, rank and reward limits, Play separation and exactly-once wallet credit passed.\n";
