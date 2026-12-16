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

$linked=new NuStudyHubMobile($hub,1,'one@example.test');
try {
    $linked->connect(['password'=>'incorrect'],'Existing student');
    throw new RuntimeException('Invalid Study Hub password was accepted.');
} catch (NuFailure $e) {
    check($e->reason==='HUB_PASSWORD','Existing Study Hub profile requires ownership proof');
}
$linked->connect(['password'=>'fixture-password'],'Existing student');
check($linked->id()===7,'Mobile links the original website Study Hub profile');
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
