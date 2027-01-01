<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Cache-Control: no-store');
header('X-Frame-Options: DENY');
header('X-Content-Type-Options: nosniff');
$root=dirname(__DIR__);
require_once $root.'/nu-mobile/admin-access.php';
$actor=nu_mobile_require_power_space_admin($root);
require_once $root.'/includes/central-auth.php';
require_once $root.'/nu-mobile/bootstrap.php';
require_once $root.'/nu-mobile/semester-learning/service.php';
require_once $root.'/nu-mobile/media/service.php';
$db=nu_auth_pdo();
$csrf=nu_mobile_manager_csrf_token($actor);
if (isset($_GET['preview'])) {
    $id=filter_var($_GET['preview'],FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
    if (!$id) { http_response_code(404); exit; }
    try {
        if (nu_media_hosted($db,(int)$id)) {header('Location: youtube_uploads.php?video_preview='.(int)$id);exit;}
        $q=$db->prepare('SELECT asset_key FROM nu_learning_videos WHERE id=?'); $q->execute([$id]);
        $video=$q->fetch(PDO::FETCH_ASSOC);
        if (!$video) { http_response_code(404); exit; }
        NuSemesterLearning::stream($video);
    } catch (Throwable $e) { http_response_code(404); exit; }
}
$message='';
function slh(mixed $v): string { return htmlspecialchars((string)$v,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8'); }
try {
    if (($_SERVER['REQUEST_METHOD']??'GET')==='POST') {
        nu_mobile_manager_verify_csrf(is_string($_POST['csrf']??null)?$_POST['csrf']:'',$actor);
        $action=$_POST['action']??'';
        if ($action==='course') {
            $code=NuSemesterLearning::code($_POST['course']??null);
            $title=trim((string)($_POST['title']??''));
            if ($title==='' || strlen($title)>240) throw new InvalidArgumentException('Enter a course title of up to 240 bytes.');
            $db->prepare('INSERT INTO nu_learning_courses(course_code,title) VALUES(?,?) ON DUPLICATE KEY UPDATE title=VALUES(title)')
                ->execute([$code,$title]);
            $message='Course saved.';
        } elseif ($action==='import') {
            $csv=(string)($_POST['csv']??'');
            if (strlen($csv)>500000) throw new InvalidArgumentException('CSV is too large.');
            $file=fopen('php://temp','r+'); fwrite($file,$csv); rewind($file); $rows=[];
            while (($line=fgetcsv($file,0,',','"',''))!==false) {
                if ($line===[null] || $line===[]) continue;
                if (!$rows && ($line[0]??'')==='course_code' && ($line[1]??'')==='title') continue;
                if (count($line)!==2 || count($rows)>=3000) throw new InvalidArgumentException('Use up to 3,000 rows of code,title.');
                $code=NuSemesterLearning::code($line[0]); $title=trim((string)$line[1]);
                if ($title==='' || strlen($title)>240) throw new InvalidArgumentException('Check the course titles.');
                $rows[$code]=$title;
            }
            fclose($file);
            if (!$rows) throw new InvalidArgumentException('Provide at least one course.');
            $db->beginTransaction();
            try {
                $save=$db->prepare('INSERT INTO nu_learning_courses(course_code,title) VALUES(?,?) ON DUPLICATE KEY UPDATE title=VALUES(title)');
                foreach ($rows as $code=>$title) $save->execute([$code,$title]);
                $db->commit();
            } catch (Throwable $e) { if ($db->inTransaction()) $db->rollBack(); throw $e; }
            $message=count($rows).' courses imported.';
        } elseif ($action==='upload') {
            $code=NuSemesterLearning::code($_POST['course']??null);
            $check=$db->prepare('SELECT 1 FROM nu_learning_courses WHERE course_code=?'); $check->execute([$code]);
            if (!$check->fetchColumn()) throw new InvalidArgumentException('Add the course first.');
            $module=filter_var($_POST['module']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1,'max_range'=>999]]);
            $unit=filter_var($_POST['unit']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1,'max_range'=>999]]);
            $title=trim((string)($_POST['title']??''));
            $file=$_FILES['video']??null;
            if (!$module || !$unit || $title==='' || strlen($title)>240 || !is_array($file)
                || ($file['error']??UPLOAD_ERR_NO_FILE)!==UPLOAD_ERR_OK
                || ($file['size']??0)<12 || $file['size']>1000000000
                || !is_uploaded_file($file['tmp_name'])) throw new InvalidArgumentException('Check the lesson fields and MP4 upload (maximum 1 GB).');
            $hosted=nu_media_stmt($db,'SELECT s.video_id FROM nu_learning_videos v JOIN nu_media_stream_videos s ON s.video_id=v.id WHERE v.course_code=? AND v.module_number=? AND v.unit_number=?',[$code,$module,$unit])->fetchColumn();
            if ($hosted) throw new InvalidArgumentException('Manage this hosted lecture in Media Manager (YouTube Uploads).');
            $handle=fopen($file['tmp_name'],'rb'); $head=$handle?fread($handle,12):''; if ($handle) fclose($handle);
            if (substr((string)$head,4,4)!=='ftyp') throw new InvalidArgumentException('Upload an MP4 container.');
            $key=bin2hex(random_bytes(32)); $path=NuSemesterLearning::mediaRoot().'/'.$key.'.mp4';
            if (!move_uploaded_file($file['tmp_name'],$path)) throw new RuntimeException('Could not store the video.');
            chmod($path,0600);
            try {
                // New uploads remain drafts until explicitly published. Replacements retain the lesson ID.
                $db->prepare('INSERT INTO nu_learning_videos(course_code,module_number,unit_number,title,asset_key,offline_allowed,published)
                    VALUES(?,?,?,?,?,?,0) ON DUPLICATE KEY UPDATE title=VALUES(title),asset_key=VALUES(asset_key),
                    offline_allowed=VALUES(offline_allowed),published=0,updated_at=UTC_TIMESTAMP()')
                    ->execute([$code,$module,$unit,$title,$key,isset($_POST['offline'])?1:0]);
            } catch (Throwable $e) { @unlink($path); throw $e; }
            $message='Video saved as a draft. Preview the source before publishing.';
        } elseif ($action==='check') {
            $id=filter_var($_POST['id']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
            $question=trim((string)($_POST['question']??''));
            $explanation=trim((string)($_POST['explanation']??''));
            $options=array_values(array_filter(array_map('trim',explode("\n",(string)($_POST['options']??''))),static fn($v)=>$v!==''));
            $correct=filter_var($_POST['correct']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>0,'max_range'=>5]]);
            $exists=$db->prepare('SELECT 1 FROM nu_learning_videos WHERE id=?'); $exists->execute([$id]);
            if (!$id || !$exists->fetchColumn() || $question==='' || strlen($question)>4000 || $explanation===''
                || strlen($explanation)>4000 || count($options)<2 || count($options)>6 || $correct===false
                || !array_key_exists($correct,$options) || max(array_map('strlen',$options))>500)
                throw new InvalidArgumentException('Check the lesson ID, question, options and answer index.');
            $db->prepare('INSERT INTO nu_learning_checks(video_id,question,options_json,correct_index,explanation)
                VALUES(?,?,?,?,?) ON DUPLICATE KEY UPDATE question=VALUES(question),options_json=VALUES(options_json),
                correct_index=VALUES(correct_index),explanation=VALUES(explanation)')
                ->execute([$id,$question,json_encode($options,JSON_THROW_ON_ERROR),$correct,$explanation]);
            $message='Practice question saved.';
        } elseif ($action==='grant') {
            $account=filter_var($_POST['account']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
            $semester=NuSemesterLearning::semester($_POST['semester']??null);
            $note=trim((string)($_POST['note']??''));
            if (!$account || $note==='' || strlen($note)>240) throw new InvalidArgumentException('Enter an account ID and a verification reference or reason.');
            $check=$db->prepare('SELECT id FROM nu_accounts WHERE id=?'); $check->execute([$account]);
            if (!$check->fetchColumn()) throw new InvalidArgumentException('Account not found.');
            require_once $root.'/includes/central-wallet-bootstrap.php';
            $walletDb=nu_cwallet_pdo();
            $walletDb->prepare("INSERT INTO nu_learning_terms(account_id,semester_key,source,granted_by,note,activated_at)
                VALUES(?,?,'admin',?,?,UTC_TIMESTAMP()) ON DUPLICATE KEY UPDATE account_id=VALUES(account_id)")
                ->execute([$account,$semester,substr('power-space:'.$actor,0,80),$note]);
            $message='Semester access recorded. Existing access was kept unchanged.';
        } elseif ($action==='publish') {
            $id=filter_var($_POST['id']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
            if (!$id) throw new InvalidArgumentException('Invalid lesson.');
            if (nu_media_hosted($db,(int)$id)) throw new InvalidArgumentException('Publish or unpublish hosted videos in Media Manager.');
            $db->prepare('UPDATE nu_learning_videos SET published=?,updated_at=UTC_TIMESTAMP() WHERE id=?')
                ->execute([isset($_POST['publish'])?1:0,$id]);
            $message='Publication setting saved.';
        } else throw new InvalidArgumentException('Unknown action.');
    }
} catch (NuFailure|InvalidArgumentException $e) { $message=$e->getMessage(); }
catch (Throwable $e) { error_log('[SEMESTER ADMIN] '.get_class($e)); $message='Could not save. Check the database migration and private storage configuration.'; }
$videos=[];$requests=[];
try {
    $videos=$db->query('SELECT id,course_code,module_number,unit_number,title,published FROM nu_learning_videos ORDER BY updated_at DESC LIMIT 200')->fetchAll(PDO::FETCH_ASSOC);
    $requests=$db->query('SELECT semester_key,course_code,COUNT(*) AS total FROM nu_learning_requests GROUP BY semester_key,course_code ORDER BY total DESC LIMIT 100')->fetchAll(PDO::FETCH_ASSOC);
} catch (Throwable $e) { $message=$message?:'Import the semester learning tables first.'; }
?>
<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Semester Learning | Power Space</title>
<style>body{font:16px system-ui;background:#f3f7f1;color:#173829;margin:0}main{max-width:900px;margin:auto;padding:20px}section{background:white;padding:20px;margin:14px 0;border-radius:14px}input,button{font:inherit;padding:9px;margin:4px;border:1px solid #b7cabc;border-radius:7px}button{background:#075637;color:white;cursor:pointer}table{border-collapse:collapse;width:100%}td,th{text-align:left;padding:8px;border-bottom:1px solid #ddd}</style>
<main><a href="/power-space/mobile-app-management.php">Mobile App Management</a>
<p><a href="/power-space/mobile-push-notifications.php">Mobile push notifications</a></p><h1>Semester Learning</h1><p>The active semester is controlled in <a href="/mock_admin.php">Mock Admin → System Settings</a>.</p><p>Manage semester access and the optional private lecture library. Study Hub activation: <strong>₦<?= number_format(NuSemesterLearning::PRICE/100) ?> per semester</strong>. The public YouTube lecture catalogue is free; <a href="/power-space/youtube_uploads.php">publish YouTube lectures for the website and app</a>.</p>
<?php if ($message!==''): ?><section role="status"><?= slh($message) ?></section><?php endif ?>
<section><h2>Course catalogue</h2><form method="post">
<input type="hidden" name="csrf" value="<?= slh($csrf) ?>"><input type="hidden" name="action" value="course">
<label>Course code <input name="course" required placeholder="PHS401"></label>
<label>Title <input name="title" required maxlength="240"></label><button>Save course</button></form></section>
<section><h2>Import course catalogue</h2><form method="post">
<input type="hidden" name="csrf" value="<?= slh($csrf) ?>"><input type="hidden" name="action" value="import">
<label>CSV with course_code,title columns <textarea name="csv" rows="5" required placeholder="PHS401,Course title"></textarea></label>
<button>Import courses</button></form></section>
<section><h2>Upload private MP4 (optional)</h2><form method="post" enctype="multipart/form-data">
<input type="hidden" name="csrf" value="<?= slh($csrf) ?>"><input type="hidden" name="action" value="upload">
<label>Course <input name="course" required></label><label>Module <input name="module" type="number" min="1" required></label>
<label>Unit <input name="unit" type="number" min="1" required></label><label>Title <input name="title" maxlength="240" required></label>
<label>MP4 <input name="video" type="file" accept="video/mp4" required></label>
<label><input name="offline" type="checkbox" checked> Allow offline saving</label><button>Upload draft</button></form>
<p>Uploading the same course, module and unit replaces its video and returns it to draft.</p></section>
<section><h2>Recent lessons</h2><table><tr><th>Lesson</th><th>Publication</th></tr>
<?php foreach($videos as $v): ?><tr><td><?= slh('#'.$v['id'].' · '.$v['course_code'].' · M'.$v['module_number'].' U'.$v['unit_number'].' · '.$v['title']) ?></td>
<td><a href="?preview=<?= (int)$v['id'] ?>" target="_blank" rel="noopener">Preview</a><form method="post"><input type="hidden" name="csrf" value="<?= slh($csrf) ?>"><input type="hidden" name="action" value="publish">
<input type="hidden" name="id" value="<?= (int)$v['id'] ?>"><label><input type="checkbox" name="publish" <?= $v['published']?'checked':'' ?>> Published</label><button>Save</button></form></td></tr><?php endforeach ?></table></section>
<section><h2>Lesson knowledge check</h2><form method="post">
<input type="hidden" name="csrf" value="<?= slh($csrf) ?>"><input type="hidden" name="action" value="check">
<label>Video ID <input name="id" type="number" min="1" required></label>
<label>Question <textarea name="question" required></textarea></label>
<label>Options, one per line <textarea name="options" required></textarea></label>
<label>Correct option index, starting at 0 <input name="correct" type="number" min="0" max="5" required></label>
<label>Explanation <textarea name="explanation" required></textarea></label><button>Save question</button></form></section>
<section><h2>Grant verified semester access</h2>
<p>Use only after verifying an existing payment or approving complimentary access. This form does not collect payment.</p>
<form method="post"><input type="hidden" name="csrf" value="<?= slh($csrf) ?>"><input type="hidden" name="action" value="grant">
<label>Central account ID <input name="account" type="number" min="1" required></label>
<label>Semester <input name="semester" placeholder="2027_1" required></label>
<label>Verification reference or reason <input name="note" maxlength="240" required></label><button>Grant access</button></form></section>
<section><h2>Resource requests</h2><table><tr><th>Semester</th><th>Course</th><th>Students</th></tr>
<?php foreach($requests as $r): ?><tr><td><?= slh($r['semester_key']) ?></td><td><?= slh($r['course_code']) ?></td><td><?= (int)$r['total'] ?></td></tr><?php endforeach ?></table></section>
</main></html>
