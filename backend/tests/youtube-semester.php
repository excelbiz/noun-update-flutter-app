<?php
declare(strict_types=1);
require_once __DIR__.'/../public_html/nu-mobile/semester-learning/service.php';
require_once __DIR__.'/../public_html/nu-mobile/youtube/catalog.php';
require_once __DIR__.'/../public_html/nu-mobile/media/service.php';
function ytCheck(bool $condition,string $message):void {if(!$condition)throw new RuntimeException($message);echo "PASS: $message\n";}
function ytDb(string $name):PDO {
    $p=new PDO('mysql:host=127.0.0.1;port=3306;charset=utf8mb4','root','test-only-password',[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,PDO::ATTR_EMULATE_PREPARES=>false]);
    $p->exec("DROP DATABASE IF EXISTS ".$name);$p->exec("CREATE DATABASE ".$name." CHARACTER SET utf8mb4");$p->exec("USE ".$name);return $p;
}
function ytMigration(PDO $p,string $name):void{
    foreach(explode(';',preg_replace('/^--.*$/m','',file_get_contents(__DIR__.'/../sql/'.$name))) as $sql)if(trim($sql)!=='')$p->exec($sql);
}
$db=ytDb('nu_youtube_learning_test');$bank=ytDb('nu_youtube_learning_bank_test');$wallet=ytDb('nu_youtube_learning_wallet_test');
ytMigration($db,'semester-learning.sql');ytMigration($db,'youtube-lecture-centre.sql');ytMigration($wallet,'semester-learning-wallet.sql');
require __DIR__.'/fixtures/study-wallet.php';
$wallet->exec("CREATE TABLE nu_cwallet_users(id BIGINT UNSIGNED PRIMARY KEY,status VARCHAR(20)) ENGINE=InnoDB");
$wallet->exec("INSERT INTO nu_cwallet_users VALUES(1,'active'),(2,'active')");
$wallet->exec("INSERT INTO nu_cwallet_accounts(wallet_user_id,balance_minor) VALUES(1,500000),(2,500000)");
$bank->exec("CREATE TABLE settings(setting_key VARCHAR(80) PRIMARY KEY,setting_value VARCHAR(80)); INSERT INTO settings VALUES('current_semester','2027_1')");
$db->exec("INSERT INTO nu_learning_enrolments(account_id,semester_key,course_code) VALUES(1,'2027_1','PHS401')");
$db->exec("INSERT INTO nu_learning_videos(course_code,module_number,unit_number,title,asset_key,published) VALUES('PHS401',1,1,'Private fixture',REPEAT('a',64),1),('GST111',1,1,'Other private fixture',REPEAT('b',64),1)");
$learning=new NuSemesterLearning($db,$bank,1);
$buyer=new NuStudyWallet($wallet,1,1);
$base=['category'=>'coursevideo','course_code'=>'PHS401','module_number'=>'1','unit_number'=>'1','title'=>'Public course fixture','caption'=>'','website_enabled'=>'1','mobile_enabled'=>'1','published'=>'1'];
$both=nu_yt_save($db,['youtube_link'=>'AbcDEF12_-3']+$base,'fixture',null);
$web=nu_yt_save($db,['youtube_link'=>'AbcDEF12_-4','mobile_enabled'=>'0']+$base,'fixture',null);
$mobile=nu_yt_save($db,['youtube_link'=>'AbcDEF12_-5','website_enabled'=>'0']+$base,'fixture',null);
$draft=nu_yt_save($db,['youtube_link'=>'AbcDEF12_-6','published'=>'0']+$base,'fixture',null);
$other=nu_yt_save($db,['youtube_link'=>'AbcDEF12_-7','course_code'=>'GST111']+$base,'fixture',null);
ytCheck(array_map('intval',array_column(nu_yt_list($db,'mobile',['course'=>'PHS401'])['items'],'id'))===[$both,$mobile],'Guest mobile catalogue displays only mobile-visible matching lectures');
ytCheck(array_map('intval',array_column(nu_yt_list($db,'website',['course'=>'PHS401'])['items'],'id'))===[$both,$web],'Website flag works independently');
ytCheck(nu_yt_public_item($db,$draft,'mobile')===null,'Draft cannot be fetched directly');
nu_yt_publish($db,$both,false,'fixture');
ytCheck(nu_yt_public_item($db,$both,'mobile')===null&&nu_yt_public_item($db,$both,'website')===null,'Unpublishing hides from both destinations');
ytCheck($learning->status($wallet)['price_kobo']===200000&&!$learning->status($wallet)['active'],'Unactivated student gets new price');
ytCheck($learning->lessons($wallet,true)['items']===[],'Private lectures do not leak to unactivated accounts');
try {$learning->purchase($buyer,'2027_1',700000,str_repeat('a',32));throw new RuntimeException('Old price accepted');}
catch(NuFailure $e){ytCheck($e->reason==='PRICE_CHANGED','Old quote rejected without a debit');}
ytCheck((int)$wallet->query('SELECT balance_minor FROM nu_cwallet_accounts WHERE wallet_user_id=1')->fetchColumn()===500000,'Incorrect quote does not change wallet');
$learning->purchase($buyer,'2027_1',200000,str_repeat('b',32));
$learning->purchase($buyer,'2027_1',200000,str_repeat('c',32));
ytCheck((int)$wallet->query('SELECT balance_minor FROM nu_cwallet_accounts WHERE wallet_user_id=1')->fetchColumn()===300000,'₦2,000 charged once per semester');
ytCheck((int)$wallet->query('SELECT COUNT(*) FROM nu_cwallet_ledger')->fetchColumn()===1,'One debit recorded');
ytCheck(count($learning->lessons($wallet,true)['items'])===1&&$learning->lessons($wallet,true)['items'][0]['provider']==='local','Private library works without optional media tables and only for selected courses');
ytCheck(nu_media_hosted($db,1)===null,'Old local playback works before optional migration');
ytMigration($db,'media-manager.sql');
$db->exec("INSERT INTO nu_media_stream_videos(video_id,stream_uid,state) VALUES(1,REPEAT('a',32),'ready')");
ytCheck($learning->lessons($wallet,true)['items'][0]['provider']==='cloudflare'&&$learning->lessons($wallet,false)['items']===[],'Optional protected streams remain distinct and are excluded on older apps');
$bank->exec("UPDATE settings SET setting_value='2027_2'");
ytCheck(!$learning->status($wallet)['active']&&$learning->status($wallet)['courses']===[],'Next semester requires separate activation and course selection');
ytCheck(nu_yt_public_item($db,$mobile,'mobile')!==null,'Public YouTube catalogue is independent of semester and payment');
