<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');
$root=dirname(__DIR__);
require_once $root.'/nu-mobile/admin-access.php';
$powerSpaceConnection=null;
$actor=nu_mobile_require_power_space_admin($root,$powerSpaceConnection);
if (!($powerSpaceConnection instanceof mysqli)) {
    // A partially installed hotfix must fail safely, not call the layout with null.
    nu_mobile_admin_page(503,'Power Space connection unavailable',
        'Install the matching administrator connection fix, then reopen Media Manager.',
        ['/power-space/'=>'Return to Power Space']);
}
require_once $root.'/includes/central-auth.php';
require_once $root.'/nu-mobile/media/service.php';
require_once $root.'/nu-mobile/youtube/catalog.php';
require_once $root.'/nu-mobile/semester-learning/service.php';
$csrf=nu_mobile_manager_csrf_token($actor);
function mh(mixed $v): string {return htmlspecialchars((string)$v,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8');}
function media_json(array $response,int $status=200): never {
    http_response_code($status);header('Content-Type: application/json; charset=utf-8');
    echo json_encode($response,JSON_INVALID_UTF8_SUBSTITUTE|JSON_UNESCAPED_SLASHES);exit;
}
function media_redirect(string $message,bool $ok=true): never {
    $_SESSION['nu_media_flash']=['message'=>$message,'ok'=>$ok];
    header('Location: youtube_uploads.php',true,303);exit;
}
function media_update_state(PDO $db,array $row,array $info): bool {
    $ready=nu_media_secure_ready($info);
    $state=$ready?'ready':(($info['requireSignedURLs']??false)!==true?'privacy-required':(string)($info['status']['state']??'processing'));
    $state=substr($state,0,24);
    nu_media_stmt($db,'UPDATE nu_media_stream_videos SET state=?,duration_seconds=?,upload_url=IF(?,NULL,upload_url),updated_at=UTC_TIMESTAMP() WHERE video_id=?',
      [$state,is_numeric($info['duration']??null)?(float)$info['duration']:null,(int)$ready,$row['video_id']]);
    if (!$ready) nu_media_stmt($db,'UPDATE nu_learning_videos SET published=0 WHERE id=?',[$row['video_id']]);
    return $ready;
}
function media_legacy(): void {
    // The existing website tables and old readers remain in their original database.
    require __DIR__.'/connection-string.php';
    $legacy=$connect??$conn??null;
    if (!($legacy instanceof mysqli)) throw new RuntimeException('Website database connection missing.');
    $category=(string)($_POST['category']??'');
    $label=nu_media_text($_POST['youtube_label']??null,180);
    $raw=nu_media_text($_POST['youtube_link']??null,4000);
    $schema=[
      'coursevideo'=>['course_videos_links','youtube_link','youtube_label'],
      'nounyoutube'=>['noun_videos_links','youtube_link','youtube_label'],
      'podcast'=>['noun_podcast_links','podcast_link','podcast_label']
    ][$category]??null;
    if (!$schema) throw new InvalidArgumentException('Choose a website media category.');
    $url=$category==='podcast'?nu_media_podcast($raw):nu_media_youtube($raw);
    [$table,$urlCol,$labelCol]=$schema;
    $date=date('Y-m-d');$time=date('h:i:sa');
    $ref=random_int(10000,99999);
    // All identifiers above come from a constant whitelist.
    $s=$legacy->prepare("INSERT INTO `$table` (`$urlCol`,`$labelCol`,ref_id,upload_date,upload_time) VALUES (?,?,?,?,?)");
    if (!$s) throw new RuntimeException('Could not prepare website insert.');
    $s->bind_param('ssiss',$url,$label,$ref,$date,$time);
    if (!$s->execute()) throw new RuntimeException('Could not publish website media.');
    $s->close();
}
function media_lesson(PDO $db): array {
    $course=NuSemesterLearning::code($_POST['course']??null);
    $module=filter_var($_POST['module']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1,'max_range'=>999]]);
    $unit=filter_var($_POST['unit']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1,'max_range'=>999]]);
    $title=nu_media_text($_POST['title']??null,240);
    if (!$module||!$unit) throw new InvalidArgumentException('Enter valid module and unit numbers.');
    if (!nu_media_stmt($db,'SELECT 1 FROM nu_learning_courses WHERE course_code=?',[$course])->fetchColumn())
        throw new InvalidArgumentException('Add this course to the Semester Learning catalogue first.');
    return [$course,$module,$unit,$title];
}
function media_create_hosted(PDO $db,bool $import): array {
    [$course,$module,$unit,$title]=media_lesson($db);
    $name=null;$size=null;$uid=null;$url=null;
    if (!$import) {
        $size=filter_var($_POST['size']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>12,'max_range'=>10000000000]]);
        $name=nu_media_text($_POST['filename']??null,255);
        if (!$size||!preg_match('/\.(mp4|mov|m4v|webm)$/i',$name)) throw new InvalidArgumentException('Select an MP4, MOV, M4V or WebM video up to 10 GB.');
    }
    $createdRemote=false;$db->beginTransaction();
    try {
        // Do not replace a local video or an earlier hosted lesson automatically.
        if (nu_media_stmt($db,'SELECT id FROM nu_learning_videos WHERE course_code=? AND module_number=? AND unit_number=?',[$course,$module,$unit])->fetchColumn())
            throw new InvalidArgumentException('A lesson already exists for this course, module and unit. Use its current manager.');
        nu_media_stmt($db,'INSERT INTO nu_learning_videos(course_code,module_number,unit_number,title,asset_key,offline_allowed,published) VALUES(?,?,?,?,?,0,0)',
          [$course,$module,$unit,$title,bin2hex(random_bytes(32))]);
        $id=(int)$db->lastInsertId();$state='pending';$duration=null;
        if ($import) {
            $uid=nu_media_uid($_POST['stream_uid']??null);
            $info=nu_media_cf_details($uid);
            if (($info['requireSignedURLs']??false)!==true)
                throw new InvalidArgumentException('Enable Require signed URLs on this video in Cloudflare before linking it.');
            $state=nu_media_secure_ready($info)?'ready':'processing';$duration=is_numeric($info['duration']??null)?(float)$info['duration']:null;
        } else {
            $r=nu_media_cf('POST','?direct_user=true',null,[
              'Tus-Resumable: 1.0.0','Upload-Length: '.$size,
              'Upload-Metadata: name '.base64_encode($course.' M'.$module.' U'.$unit.' '.$title).', requiresignedurls, maxdurationseconds '.base64_encode('7200'),
              'Content-Length: 0']);
            $uid=nu_media_uid($r['headers']['stream-media-id']??null);$createdRemote=true;
            $url=nu_media_upload_url((string)($r['headers']['location']??''));
        }
        nu_media_stmt($db,'INSERT INTO nu_media_stream_videos(video_id,stream_uid,state,upload_url,source_bytes,source_name,duration_seconds) VALUES(?,?,?,?,?,?,?)',
          [$id,$uid,$state,$url,$size,$name,$duration]);
        $db->commit();return ['id'=>$id,'url'=>$url,'size'=>$size,'name'=>$name];
    } catch(Throwable $e) {
        if($db->inTransaction())$db->rollBack();
        if($createdRemote&&$uid) {try {nu_media_cf('DELETE','/'.$uid);}catch(Throwable $ignored){error_log('[MEDIA STREAM] Orphaned upload '.$uid);}}
        throw $e;
    }
}
$db=null;$setupError='';$flash=$_SESSION['nu_media_flash']??null;unset($_SESSION['nu_media_flash']);
try {$db=nu_auth_pdo();} catch(Throwable $e){$setupError='The central account database is unavailable.';}
if (isset($_GET['photo_preview']) || isset($_GET['video_preview'])) {
    try {
        if (!$db) throw new RuntimeException();
        if (isset($_GET['photo_preview'])) nu_media_photo_send($db,nu_media_id($_GET['photo_preview']),true);
        $row=nu_media_hosted($db,nu_media_id($_GET['video_preview']));
        if (!$row) throw new RuntimeException();
        $player=nu_media_signed($row['stream_uid']);
        header('Content-Type: text/html; charset=utf-8');
        header('Referrer-Policy: no-referrer');
        echo '<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><title>Private lecture preview</title><iframe title="Private lecture preview" src="'.mh($player['iframe']).'" allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen style="width:100%;aspect-ratio:16/9;border:0"></iframe>';exit;
    } catch(Throwable $e){http_response_code(404);echo 'Protected preview is unavailable.';exit;}
}
if (($_SERVER['REQUEST_METHOD']??'GET')==='POST') {
    $action=(string)($_POST['action']??'');$ajax=in_array($action,['start_video','resume_video'],true);
    try {
        nu_mobile_manager_verify_csrf(is_string($_POST['csrf']??null)?$_POST['csrf']:'',$actor);
        if ($action==='legacy') {media_legacy();media_redirect('Website media published successfully.');}
        if (!$db) throw new NuFailure(503,'MEDIA_DB','The central account database is unavailable.');
        if ($action==='yt_save') {
            $edit=isset($_POST['catalog_id'])?nu_yt_int($_POST['catalog_id'],1,PHP_INT_MAX):null;
            nu_yt_save($db,$_POST,$actor,$edit);
            media_redirect(isset($_POST['published'])?'YouTube video published to selected destinations.':'YouTube video saved as a draft.');
        }
        if ($action==='yt_visibility') {
            nu_yt_publish($db,nu_yt_int($_POST['catalog_id']??null,1,PHP_INT_MAX),($_POST['visible']??'')==='1',$actor);
            media_redirect('YouTube publication updated.');
        }
        if ($action==='photo') {
            nu_media_photo_upload($db,$_FILES['photo']??[],nu_media_text($_POST['title']??null,240),nu_media_text($_POST['caption']??null,1000,false),isset($_POST['publish']));
            media_redirect('Mobile picture saved. '.(isset($_POST['publish'])?'It will appear on the updated app dashboard.':'It is a draft.'));
        }
        if ($action==='photo_visibility') {
            nu_media_stmt($db,'UPDATE nu_mobile_media_photos SET published=?,updated_at=UTC_TIMESTAMP() WHERE id=?',[(int)isset($_POST['publish']),nu_media_id($_POST['id']??null)]);
            media_redirect('Picture visibility updated.');
        }
        if ($action==='start_video') media_json(['ok'=>true]+media_create_hosted($db,false));
        if ($action==='import_video') {media_create_hosted($db,true);media_redirect('Cloudflare video linked as a draft. Refresh its state and publish when ready.');}
        if ($action==='resume_video') {
            $id=nu_media_id($_POST['id']??null);$row=nu_media_hosted($db,$id);
            if (!$row||!$row['upload_url']||(string)$row['source_bytes']!==(string)($_POST['size']??'')||$row['source_name']!==($_POST['filename']??''))
                throw new InvalidArgumentException('Select the same original file name and size to resume. If the upload expired, use Cloudflare to recover it.');
            media_json(['ok'=>true,'id'=>$id,'url'=>nu_media_upload_url($row['upload_url'])]);
        }
        if ($action==='discard_video') {
            $id=nu_media_id($_POST['id']??null);
            $db->beginTransaction();
            try {
                $draft=nu_media_stmt($db,'SELECT v.published,s.stream_uid FROM nu_learning_videos v JOIN nu_media_stream_videos s ON s.video_id=v.id WHERE v.id=? FOR UPDATE',[$id])->fetch(PDO::FETCH_ASSOC);
                if (!$draft||(int)$draft['published']!==0) throw new InvalidArgumentException('Unpublish the video before discarding a draft.');
                if (nu_media_stmt($db,'SELECT 1 FROM nu_learning_checks WHERE video_id=? LIMIT 1',[$id])->fetchColumn()
                    || nu_media_stmt($db,'SELECT 1 FROM nu_learning_check_results WHERE video_id=? LIMIT 1',[$id])->fetchColumn())
                    throw new InvalidArgumentException('This lesson has a knowledge check or student history. Keep it unpublished rather than discarding it.');
                nu_media_stmt($db,'DELETE FROM nu_media_stream_videos WHERE video_id=?',[$id]);
                nu_media_stmt($db,'DELETE FROM nu_learning_videos WHERE id=? AND published=0',[$id]);
                $db->commit();
            } catch(Throwable $e) {if($db->inTransaction())$db->rollBack();throw $e;}
            media_redirect('Draft unlinked. If no longer needed, delete its video from Cloudflare Stream manually (UID '.$draft['stream_uid'].') to stop storage usage.');
        }
        if (in_array($action,['refresh_video','publish_video','unpublish_video'],true)) {
            $id=nu_media_id($_POST['id']??null);$row=nu_media_hosted($db,$id);
            if (!$row) throw new InvalidArgumentException('Hosted lesson not found.');
            if ($action==='unpublish_video') {
                nu_media_stmt($db,'UPDATE nu_learning_videos SET published=0,updated_at=UTC_TIMESTAMP() WHERE id=?',[$id]);
                media_redirect('Lecture unpublished.');
            }
            $ready=media_update_state($db,$row,nu_media_cf_details($row['stream_uid']));
            if ($action==='publish_video') {
                if (!$ready) throw new InvalidArgumentException('Wait for processing and enable signed URLs before publishing.');
                nu_media_stmt($db,'UPDATE nu_learning_videos SET published=1,offline_allowed=0,updated_at=UTC_TIMESTAMP() WHERE id=?',[$id]);
                media_redirect('Protected Study Hub lecture published.');
            }
            media_redirect($ready?'Video is ready. You may preview and publish it.':'Video is processing or requires privacy settings.');
        }
        throw new InvalidArgumentException('Unknown media action. Reload the page.');
    } catch (InvalidArgumentException|NuFailure $e) {
        if ($ajax) media_json(['ok'=>false,'error'=>$e->getMessage()],422);
        media_redirect($e->getMessage(),false);
    } catch (Throwable $e) {
        error_log('[MEDIA ADMIN] '.get_class($e).' code '.$e->getCode());
        $message='Could not save. Check the database migration, legacy table columns, and private configuration.';
        if ($ajax) media_json(['ok'=>false,'error'=>$message],503);
        media_redirect($message,false);
    }
}
$photos=[];$videos=[];$configured=false;
try {nu_media_cf_config();$configured=true;}catch(Throwable $e){}
if ($db) try {
    $photos=$db->query('SELECT id,title,caption,published FROM nu_mobile_media_photos ORDER BY id DESC LIMIT 100')->fetchAll(PDO::FETCH_ASSOC);
    $videos=$db->query('SELECT v.id,v.course_code,v.module_number,v.unit_number,v.title,v.published,s.stream_uid,s.state,s.duration_seconds,s.upload_url IS NOT NULL AS resumable FROM nu_media_stream_videos s JOIN nu_learning_videos v ON v.id=s.video_id ORDER BY s.updated_at DESC LIMIT 100')->fetchAll(PDO::FETCH_ASSOC);
} catch(Throwable $e){$setupError='Import media-manager.sql into the central account database before publishing mobile content.';}
$ytError='';$ytEdit=null;$ytFilters=['q'=>'','category'=>'','course'=>'','page'=>1];
$ytList=['items'=>[],'page'=>1,'has_more'=>false];
try {
    if (!$db) throw new RuntimeException('Central database unavailable.');
    $ytFilters=nu_yt_filter(['q'=>$_GET['yt_q']??'','category'=>$_GET['yt_category']??'','page'=>$_GET['yt_page']??'1']);
    $ytList=nu_yt_list($db,'admin',$ytFilters,24);
    if (isset($_GET['yt_edit'])) {
        $ytEdit=nu_yt_select($db,nu_yt_int($_GET['yt_edit'],1,PHP_INT_MAX));
        if (!$ytEdit) throw new InvalidArgumentException('Video not found. Reset the search.');
    }
} catch(InvalidArgumentException $e){$ytError=$e->getMessage();}
catch(Throwable $e){$ytError='The YouTube catalogue is unavailable. Import youtube-lecture-centre.sql into the central account database.';}
// The authenticated mysqli handle is distinct from the Central Account PDO
// used for the video catalogue. Legacy header/sidebar includes require $conn
// in this page's scope; do not reopen the connection or replace the PDO handle.
$conn=$powerSpaceConnection;
include __DIR__.'/header.php';
?>
<body><div class="loader"></div><div id="app"><div class="main-wrapper main-wrapper-1"><div class="navbar-bg"></div>
<?php include __DIR__.'/notification-logout-sidebar.php'; ?>
<div class="main-content"><section class="section">
<nav aria-label="breadcrumb"><ol class="breadcrumb owl-red text-white-all"><li class="breadcrumb-item active"><i class="fas fa-photo-video"></i> Media Manager</li></ol></nav>
<style>
.media-panel .card-header h4{color:#135e3d!important}
.media-tabs{display:flex;flex-wrap:wrap;gap:8px;margin-bottom:16px}
.media-tabs a{border:1px solid #c8dccc;border-radius:6px;padding:9px 14px;color:#175d39;font-weight:600;background:#fff}
.media-controls{display:flex;flex-wrap:wrap;gap:6px;align-items:center}.media-controls form{margin:0}
.media-table td{vertical-align:middle!important}.media-progress{height:9px;border-radius:8px;overflow:hidden;background:#e2e9e3}.media-progress>div{height:100%;background:#208a50;width:0}
.media-thumb{width:84px;height:61px;object-fit:cover;border-radius:7px;background:#eff5ef}.media-input{margin-bottom:14px}
</style>
<div class="section-body media-panel container-fluid">
<div class="d-flex flex-wrap align-items-center justify-content-between mb-3"><div><h2 class="mb-1">Media Manager</h2><p class="text-muted mb-1">Publish YouTube lectures to both platforms, manage app pictures and optional private videos.</p></div><a class="btn btn-outline-success" href="semester-learning.php">Course catalogue &amp; lesson checks</a></div>
<?php if($flash):?><div class="alert alert-<?= $flash['ok']?'success':'danger' ?>" role="status"><?= mh($flash['message']) ?></div><?php endif ?>
<?php if($setupError):?><div class="alert alert-warning"><?= mh($setupError) ?></div><?php endif ?>
<nav class="media-tabs"><a href="#youtube-catalog">YouTube publishing</a><a href="#mobile-video">Optional private videos</a><a href="#mobile-pictures">Mobile pictures</a><a href="#website-media">Legacy website links</a></nav>

<div class="card" id="youtube-catalog"><div class="card-header"><h4>Publish YouTube videos to website &amp; app</h4></div><div class="card-body">
<p>Upload your original video in YouTube Studio, enable embedding, then paste its link below. Videos in this catalogue are free to watch using the official YouTube player. YouTube determines monetization eligibility and ad delivery.</p>
<p><a class="btn btn-outline-success" target="_blank" rel="noopener" href="/lecture-centre.php">Open public website Lecture Centre</a></p>
<?php if($ytError):?><div class="alert alert-warning"><?= mh($ytError) ?></div><?php endif ?>
<form method="post" action="youtube_uploads.php" id="yt-publish-form">
<input type="hidden" name="csrf" value="<?= mh($csrf) ?>"><input type="hidden" name="action" value="yt_save">
<?php if($ytEdit):?><input type="hidden" name="catalog_id" value="<?= (int)$ytEdit['id'] ?>"><h5>Editing video #<?= (int)$ytEdit['id'] ?> <a href="youtube_uploads.php#youtube-catalog" class="btn btn-sm btn-outline-secondary">Cancel edit</a></h5><?php endif ?>
<div class="row">
<div class="col-md-4 media-input"><label for="yt-category">Video category</label><select id="yt-category" name="category" class="form-control" required><?php foreach(nu_yt_categories() as $key=>$label):?><option value="<?= mh($key) ?>" <?= ($ytEdit['category']??'coursevideo')===$key?'selected':'' ?>><?= mh($label) ?></option><?php endforeach ?></select></div>
<div class="col-md-8 media-input"><label for="yt-link">YouTube link or embed code</label><textarea id="yt-link" name="youtube_link" class="form-control" rows="2" maxlength="5000" required placeholder="https://www.youtube.com/watch?v=…"><?= $ytEdit?mh(nu_yt_watch($ytEdit['youtube_id'])):'' ?></textarea><small class="text-muted">Accepts copied links, Shorts, video IDs and iframe embeds.</small></div>
</div>
<div id="yt-course-fields" class="row">
<div class="col-md-4 media-input"><label for="yt-course-code">Course code</label><input id="yt-course-code" name="course_code" class="form-control" maxlength="16" placeholder="PHS401" value="<?= mh($ytEdit['course_code']??'') ?>"></div>
<div class="col-md-4 media-input"><label for="yt-module">Module number</label><input id="yt-module" type="number" name="module_number" min="1" max="999" class="form-control" value="<?= mh($ytEdit['module_number']??'') ?>"></div>
<div class="col-md-4 media-input"><label for="yt-unit">Unit number</label><input id="yt-unit" type="number" name="unit_number" min="1" max="999" class="form-control" value="<?= mh($ytEdit['unit_number']??'') ?>"></div>
</div>
<div class="media-input"><label for="yt-title">Video title</label><input id="yt-title" name="title" class="form-control" maxlength="240" required placeholder="Introduction to environmental health" value="<?= mh($ytEdit['title']??'') ?>"></div>
<div class="media-input"><label for="yt-caption">Caption / description (optional)</label><textarea id="yt-caption" name="caption" class="form-control" rows="2" maxlength="1000"><?= mh($ytEdit['caption']??'') ?></textarea></div>
<div class="d-flex flex-wrap mb-3" style="gap:18px">
<label><input type="checkbox" name="website_enabled" value="1" <?= (!$ytEdit||$ytEdit['website_enabled'])?'checked':'' ?>> Website</label>
<label><input type="checkbox" name="mobile_enabled" value="1" <?= (!$ytEdit||$ytEdit['mobile_enabled'])?'checked':'' ?>> Mobile app</label>
<label><input type="checkbox" name="published" value="1" <?= (!$ytEdit||$ytEdit['published'])?'checked':'' ?>> Publish now (uncheck for draft)</label>
</div>
<button class="btn btn-success" <?= $ytError?'disabled':'' ?>><?= $ytEdit?'Save changes':'Save video' ?></button>
</form>
<hr><h5>Published and draft videos</h5>
<form method="get" action="youtube_uploads.php#youtube-catalog" class="row mb-3">
<div class="col-md-5 media-input"><label for="yt-q">Search title, course or video ID</label><input name="yt_q" id="yt-q" class="form-control" value="<?= mh($ytFilters['q']) ?>" maxlength="100"></div>
<div class="col-md-4 media-input"><label for="yt-filter-category">Category</label><select id="yt-filter-category" class="form-control" name="yt_category"><option value="">All categories</option><?php foreach(nu_yt_categories() as $key=>$label):?><option value="<?= mh($key) ?>" <?= $ytFilters['category']===$key?'selected':'' ?>><?= mh($label) ?></option><?php endforeach ?></select></div>
<div class="col-md-3 media-input d-flex align-items-end"><button class="btn btn-outline-success">Search</button><a href="youtube_uploads.php#youtube-catalog" class="btn btn-link">Reset</a></div>
</form>
<div class="table-responsive"><table class="table table-sm media-table"><thead><tr><th>Video</th><th>Destinations</th><th>Status</th><th>Actions</th></tr></thead><tbody>
<?php foreach($ytList['items'] as $v):?><tr>
<td><div class="d-flex align-items-center" style="gap:10px"><img class="media-thumb" loading="lazy" alt="" src="<?= mh(nu_yt_thumb($v['youtube_id'])) ?>"><div><strong><?= mh($v['title']) ?></strong><br><small><?= mh(nu_yt_label($v)) ?></small></div></div></td>
<td><?= $v['website_enabled']?'Website ':'' ?><?= $v['mobile_enabled']?'Mobile app':'' ?><?= (!$v['website_enabled']&&!$v['mobile_enabled'])?'None':'' ?></td><td><?= $v['published']?'Published':'Draft' ?></td>
<td><div class="media-controls"><a href="?yt_edit=<?= (int)$v['id'] ?>#youtube-catalog" class="btn btn-sm btn-outline-success">Edit</a><a target="_blank" rel="noopener" href="<?= mh(nu_yt_watch($v['youtube_id'])) ?>" class="btn btn-sm btn-outline-secondary">YouTube</a>
<?php if($v['published']&&$v['website_enabled']):?><a target="_blank" rel="noopener" href="/lecture-centre.php?video=<?= (int)$v['id'] ?>" class="btn btn-sm btn-outline-secondary">Website</a><?php endif ?>
<form method="post"><input type="hidden" name="csrf" value="<?= mh($csrf) ?>"><input type="hidden" name="action" value="yt_visibility"><input type="hidden" name="catalog_id" value="<?= (int)$v['id'] ?>"><input type="hidden" name="visible" value="<?= $v['published']?'0':'1' ?>"><button class="btn btn-sm btn-outline-<?= $v['published']?'danger':'success' ?>"><?= $v['published']?'Unpublish':'Publish' ?></button></form>
</div></td></tr><?php endforeach ?>
<?php if(!$ytList['items']):?><tr><td colspan="4" class="text-muted">No videos found.</td></tr><?php endif ?>
</tbody></table></div>
<div class="d-flex align-items-center" style="gap:12px"><?php if($ytList['page']>1):?><a class="btn btn-outline-secondary btn-sm" href="?<?= mh(http_build_query(['yt_q'=>$ytFilters['q'],'yt_category'=>$ytFilters['category'],'yt_page'=>$ytList['page']-1])) ?>#youtube-catalog">Previous</a><?php endif ?><span>Page <?= (int)$ytList['page'] ?></span><?php if($ytList['has_more']):?><a class="btn btn-outline-secondary btn-sm" href="?<?= mh(http_build_query(['yt_q'=>$ytFilters['q'],'yt_category'=>$ytFilters['category'],'yt_page'=>$ytList['page']+1])) ?>#youtube-catalog">Next</a><?php endif ?></div>
</div></div>
<script>
(function(){
const cat=document.getElementById('yt-category'), fields=document.getElementById('yt-course-fields');
if(!cat||!fields)return;
function sync(){const course=cat.value==='coursevideo';fields.style.display=course?'':'none';fields.querySelectorAll('input').forEach(el=>{el.disabled=!course;el.required=course;});}
cat.addEventListener('change',sync);sync();
})();
</script>

<div class="card" id="mobile-video"><div class="card-header"><h4>Optional private Study Hub videos (Cloudflare)</h4></div><div class="card-body">
<p>Upload directly to Cloudflare Stream without passing the video through cPanel. A lesson stays private until it has finished processing and you publish it.</p>
<?php if(!$configured):?><div class="alert alert-warning">Cloudflare Stream is not configured. Complete the private configuration instructions in the deployment package.</div><?php endif ?>
<form id="media-video-form" method="post">
<input type="hidden" name="csrf" value="<?= mh($csrf) ?>">
<div class="row"><div class="col-md-4 media-input"><label>Course code</label><input class="form-control" name="course" placeholder="PHS401" required maxlength="16"></div><div class="col-md-4 media-input"><label>Module</label><input class="form-control" type="number" name="module" min="1" max="999" required></div><div class="col-md-4 media-input"><label>Unit</label><input class="form-control" type="number" name="unit" min="1" max="999" required></div></div>
<div class="media-input"><label>Lecture title</label><input class="form-control" name="title" required maxlength="240"></div>
<div class="media-input"><label>Video file</label><input class="form-control" type="file" id="media-video-file" accept=".mp4,.mov,.m4v,.webm" required></div>
<button class="btn btn-success" type="submit" <?= $configured&&!$setupError?'':'disabled' ?>>Upload private video</button>
</form>
<div class="mt-3 media-progress" role="progressbar" aria-label="Upload progress"><div id="media-progress"></div></div><p id="media-upload-message" role="status" class="mt-2 text-muted"></p>
<details class="mt-3"><summary>Link a video already uploaded to Cloudflare</summary>
<form method="post" class="mt-3">
<input type="hidden" name="csrf" value="<?= mh($csrf) ?>"><input type="hidden" name="action" value="import_video">
<div class="row"><div class="col-md-4 media-input"><label>Course</label><input name="course" class="form-control" required placeholder="PHS401"></div><div class="col-md-4 media-input"><label>Module</label><input name="module" class="form-control" required type="number" min="1" max="999"></div><div class="col-md-4 media-input"><label>Unit</label><input name="unit" class="form-control" required type="number" min="1" max="999"></div></div>
<div class="media-input"><label>Title</label><input name="title" class="form-control" maxlength="240" required></div>
<div class="media-input"><label>Cloudflare video UID</label><input name="stream_uid" class="form-control" pattern="[a-f0-9]{32}" maxlength="32" required></div>
<button class="btn btn-outline-success" <?= $configured&&!$setupError?'':'disabled' ?>>Link as draft</button>
</form></details>
<hr><h5>Hosted lecture library</h5>
<div class="table-responsive"><table class="table table-sm media-table"><thead><tr><th>Lesson</th><th>State</th><th>Publication</th><th>Actions</th></tr></thead><tbody>
<?php foreach($videos as $v):?><tr><td><strong><?= mh($v['course_code']) ?> · M<?= (int)$v['module_number'] ?> U<?= (int)$v['unit_number'] ?></strong><br><?= mh($v['title']) ?><br><small>Lesson ID <?= (int)$v['id'] ?><br>Stream UID <?= mh($v['stream_uid']) ?></small></td><td><?= mh($v['state']) ?><?php if($v['duration_seconds']):?><br><small><?= round((float)$v['duration_seconds']/60,1) ?> min</small><?php endif ?></td><td><?= $v['published']?'Published':'Draft' ?></td><td><div class="media-controls">
<?php foreach(['refresh_video'=>'Refresh','publish_video'=>'Publish','unpublish_video'=>'Unpublish'] as $action=>$label):if($action==='publish_video'&&($v['published']||$v['state']!=='ready'))continue;if($action==='unpublish_video'&&!$v['published'])continue;?>
<form method="post"><input type="hidden" name="csrf" value="<?= mh($csrf) ?>"><input type="hidden" name="id" value="<?= (int)$v['id'] ?>"><input type="hidden" name="action" value="<?= mh($action) ?>"><button class="btn btn-sm btn-outline-success"><?= mh($label) ?></button></form><?php endforeach ?>
<?php if(!$v['published']):?><form method="post" onsubmit="return confirm('Unlink this unpublished draft? The video remains in Cloudflare. Delete it there only if it is no longer needed.');"><input type="hidden" name="csrf" value="<?= mh($csrf) ?>"><input type="hidden" name="id" value="<?= (int)$v['id'] ?>"><input type="hidden" name="action" value="discard_video"><button class="btn btn-sm btn-outline-danger">Discard draft</button></form><?php endif ?>
<?php if($v['state']==='ready'):?><a class="btn btn-sm btn-outline-secondary" target="_blank" rel="noopener noreferrer" href="?video_preview=<?= (int)$v['id'] ?>">Preview</a><?php endif ?>
<?php if($v['resumable']):?><label class="btn btn-sm btn-outline-secondary mb-0">Resume upload<input class="media-resume" type="file" data-id="<?= (int)$v['id'] ?>" accept=".mp4,.mov,.m4v,.webm" hidden></label><?php endif ?>
</div></td></tr><?php endforeach ?>
<?php if(!$videos):?><tr><td colspan="4" class="text-muted">No hosted videos yet.</td></tr><?php endif ?></tbody></table></div>
</div></div>

<div class="card" id="mobile-pictures"><div class="card-header"><h4>Official mobile pictures</h4></div><div class="card-body">
<p>Publish announcements, promotional graphics, events and other official NOUN Update pictures directly to the app dashboard.</p>
<form method="post" enctype="multipart/form-data"><input type="hidden" name="csrf" value="<?= mh($csrf) ?>"><input type="hidden" name="action" value="photo">
<div class="media-input"><label>Title</label><input class="form-control" name="title" maxlength="240" required></div>
<div class="media-input"><label>Caption (optional)</label><textarea name="caption" class="form-control" maxlength="1000" rows="3"></textarea></div>
<div class="media-input"><label>Picture (JPG, PNG or WebP · 8 MB max)</label><input class="form-control" type="file" name="photo" accept="image/jpeg,image/png,image/webp" required id="media-photo-file"><img id="media-photo-preview" hidden class="mt-2" style="max-width:260px;max-height:160px;object-fit:contain;border-radius:7px" alt="Selected picture preview"></div>
<label><input type="checkbox" name="publish" checked> Publish to the mobile dashboard immediately</label><br>
<button class="btn btn-success mt-2" <?= $setupError?'disabled':'' ?>>Save picture</button></form>
<hr><h5>Recent pictures</h5><div class="table-responsive"><table class="table table-sm media-table"><thead><tr><th>Picture</th><th>Title</th><th>Visibility</th><th>Action</th></tr></thead><tbody>
<?php foreach($photos as $p):?><tr><td><a href="?photo_preview=<?= (int)$p['id'] ?>" target="_blank" rel="noopener"><img class="media-thumb" src="?photo_preview=<?= (int)$p['id'] ?>" alt="<?= mh($p['title']) ?>"></a></td><td><?= mh($p['title']) ?><br><small><?= mh($p['caption']) ?></small></td><td><?= $p['published']?'Published':'Draft' ?></td><td><form method="post"><input type="hidden" name="csrf" value="<?= mh($csrf) ?>"><input type="hidden" name="action" value="photo_visibility"><input type="hidden" name="id" value="<?= (int)$p['id'] ?>"><?php if(!$p['published']):?><input type="hidden" name="publish" value="1"><?php endif ?><button class="btn btn-sm btn-outline-success"><?= $p['published']?'Unpublish':'Publish' ?></button></form></td></tr><?php endforeach ?>
<?php if(!$photos):?><tr><td colspan="4" class="text-muted">No pictures yet.</td></tr><?php endif ?></tbody></table></div></div></div>

<div class="card" id="website-media"><div class="card-header"><h4>Legacy website embeds (existing pages only)</h4></div><div class="card-body">
<p>Paste a standard YouTube share link, watch URL, Shorts link or embed URL. It will be converted to the correct embed URL before saving to the existing website tables.</p>
<form method="post" action="youtube_uploads.php"><input type="hidden" name="csrf" value="<?= mh($csrf) ?>"><input type="hidden" name="action" value="legacy">
<div class="media-input"><label>Website category</label><select name="category" class="form-control" required><option value="">Select category</option><option value="coursevideo">Course Video</option><option value="nounyoutube">NOUN YouTube</option><option value="podcast">Podcast</option></select></div>
<div class="media-input"><label>YouTube or podcast URL</label><textarea name="youtube_link" class="form-control" rows="2" placeholder="https://youtu.be/..." required></textarea></div>
<div class="media-input"><label>Caption / label</label><input name="youtube_label" class="form-control" maxlength="180" required></div>
<button class="btn btn-success">Publish website embed</button>
</form><small class="text-muted">YouTube videos must allow embedding; this publishes links, not video files to YouTube.</small>
</div></div>
</div></section><?php include __DIR__.'/sidebar-settings.php'; ?></div><?php include __DIR__.'/footer.php'; ?></div></div>
<?php include __DIR__.'/footer-js.php'; ?>
<script>
(function(){
 const form=document.getElementById('media-video-form'), input=document.getElementById('media-video-file'), message=document.getElementById('media-upload-message'), bar=document.getElementById('media-progress');
 const csrf=<?= json_encode($csrf,JSON_HEX_TAG|JSON_HEX_AMP|JSON_HEX_APOS|JSON_HEX_QUOT) ?>;
 let uploading=false;
 function say(s){message.textContent=s;}
 function progress(n,total){const p=Math.round(100*n/total);bar.style.width=p+'%';say('Uploading: '+p+'%');}
 async function ajax(fd){const r=await fetch('youtube_uploads.php',{method:'POST',body:fd,credentials:'same-origin'});const data=await r.json();if(!r.ok||!data.ok)throw new Error(data.error||'Upload could not start.');return data;}
 async function head(url){const r=await fetch(url,{method:'HEAD',headers:{'Tus-Resumable':'1.0.0'},cache:'no-store',credentials:'omit'});if(!r.ok)throw new Error('Upload session unavailable. Refresh and inspect the Cloudflare draft.');const raw=r.headers.get('Upload-Offset');if(raw===null||!/^\d+$/.test(raw))throw new Error('Invalid upload offset.');return Number(raw);}
 async function send(file,fd){if(uploading)return;uploading=true;const controls=[...form.querySelectorAll('button,input'),...document.querySelectorAll('.media-resume')];const previous=controls.map(c=>c.disabled);controls.forEach(c=>c.disabled=true);
 let id=null;
 try{say('Preparing private upload...');fd.set('csrf',csrf);fd.set('size',String(file.size));fd.set('filename',file.name);const result=await ajax(fd);id=result.id;
 const chunk=10*1024*1024;let offset=await head(result.url);if(offset>file.size)throw Error('File is not the original upload.');
 progress(offset,file.size);
 while(offset<file.size){
  const start=offset;const last=Math.min(start+chunk,file.size);
  let resolved=false;
  for(let attempt=0;attempt<4&&!resolved;attempt++){
   try{const r=await fetch(result.url,{method:'PATCH',credentials:'omit',headers:{'Tus-Resumable':'1.0.0','Upload-Offset':String(start),'Content-Type':'application/offset+octet-stream'},body:file.slice(start,last)});
   if(r.status!==204)throw Error('Chunk failed.');const raw=r.headers.get('Upload-Offset');if(raw===null||!/^\d+$/.test(raw))throw Error('Missing offset.');offset=Number(raw);resolved=offset===last;
   }catch(e){await new Promise(r=>setTimeout(r,800*(attempt+1)));try{offset=await head(result.url);if(offset>start&&offset<=file.size){resolved=true;}else if(offset!==start){throw Error('Invalid offset');}}catch(_){}}
  }
  if(!resolved||offset<=start||offset>file.size)throw Error('Connection interrupted. Reload and choose Resume upload beside your draft, using the same file.');
  progress(offset,file.size);
 }
 say('Upload complete. Cloudflare is processing your lecture. Reload this page, refresh the video state and publish when ready.');
 }catch(e){say((id?'Draft #'+id+' · ':'')+(e.message||'Upload failed.'));}finally{uploading=false;controls.forEach((c,i)=>c.disabled=previous[i]);}
 }
 form.addEventListener('submit',e=>{e.preventDefault();if(!input.files[0])return;const fd=new FormData(form);fd.set('action','start_video');send(input.files[0],fd);});
 document.querySelectorAll('.media-resume').forEach(el=>el.addEventListener('change',()=>{if(el.files[0]){const fd=new FormData();fd.set('action','resume_video');fd.set('id',el.dataset.id);send(el.files[0],fd);}}));
 const photo=document.getElementById('media-photo-file'),preview=document.getElementById('media-photo-preview');let old=null;
 photo.addEventListener('change',()=>{if(old)URL.revokeObjectURL(old);preview.hidden=!photo.files.length;if(photo.files.length){old=URL.createObjectURL(photo.files[0]);preview.src=old;}});
})();
</script>
</body></html>
