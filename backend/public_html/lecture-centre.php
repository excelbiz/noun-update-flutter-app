<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Content-Type: text/html; charset=utf-8');
header('Referrer-Policy: strict-origin-when-cross-origin');
header('X-Content-Type-Options: nosniff');
header('Cache-Control: no-store');
require_once __DIR__.'/nu-mobile/youtube/catalog.php';
$filters=['category'=>'','course'=>'','q'=>'','page'=>1];
$list=['items'=>[],'page'=>1,'has_more'=>false];$current=null;$error='';
try {
    require_once __DIR__.'/includes/central-auth.php';
    $db=nu_auth_pdo();
    $filters=nu_yt_filter($_GET);
    $list=nu_yt_list($db,'website',$filters,24);
    if (isset($_GET['video'])) {
        $current=nu_yt_public_item($db,nu_yt_int($_GET['video'],1,PHP_INT_MAX),'website');
        if (!$current) {http_response_code(404);$error='This video is no longer available on the website.';}
    }
} catch(InvalidArgumentException $e) {http_response_code(422);$error=$e->getMessage();}
catch(Throwable $e) {http_response_code(503);$error='The lecture library is temporarily unavailable. Please try again later.';error_log('[WEBSITE YOUTUBE] '.get_class($e).' '.$e->getCode());}
function lecture_url(array $filters,array $extra=[]): string {
    $q=array_filter(array_replace($filters,$extra),static fn($v)=>$v!==''&&$v!==null);
    return '/lecture-centre.php'.($q?'?'.http_build_query($q):'');
}
?>
<!doctype html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title><?= $current?nu_yt_e($current['title']).' | ':'' ?>Lecture Centre | NOUN Update</title>
<meta name="description" content="Watch free NOUN course video lectures, educational videos and video podcasts from NOUN Update.">
<style>
:root{color-scheme:light;--green:#175a39;--gold:#b8923a;--ink:#1e3026;--line:#dbe5db}*{box-sizing:border-box}body{margin:0;background:#f6f8f4;color:var(--ink);font:16px/1.5 system-ui,-apple-system,sans-serif}a{color:var(--green)}header{background:#fff;border-bottom:1px solid var(--line)}.head{max-width:1200px;margin:auto;padding:16px 24px;display:flex;align-items:center;justify-content:space-between;gap:16px}.brand{text-decoration:none;color:var(--green);font-weight:850;font-size:20px;letter-spacing:-.4px}.home{font-size:14px;font-weight:600}main{max-width:1200px;margin:auto;padding:30px 24px 48px}h1{font-size:clamp(27px,4vw,40px);margin:0;color:var(--green);letter-spacing:-1px}h2{font-size:22px;margin:0 0 6px}p{margin:6px 0 16px}.muted{color:#57675d}.search{display:grid;grid-template-columns:minmax(140px,2fr) minmax(125px,1fr) minmax(130px,1fr) auto;gap:12px;background:#fff;padding:16px;border:1px solid var(--line);border-radius:12px;margin:24px 0}label{display:block;font-size:13px;font-weight:650;margin:0 0 4px}input,select{font:inherit;min-width:0;width:100%;border:1px solid #b8c8bd;background:#fff;color:var(--ink);padding:10px;border-radius:7px}button,.btn{display:inline-block;border:1px solid var(--green);background:var(--green);color:#fff;padding:10px 16px;border-radius:7px;text-decoration:none;font:600 14px/1.5 system-ui;cursor:pointer}.subtle{background:#fff;color:var(--green)}.actions{display:flex;align-items:end;gap:8px}.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(240px,1fr));gap:18px}.video{background:#fff;border:1px solid var(--line);border-radius:12px;overflow:hidden;text-decoration:none;color:var(--ink)}.video:hover,.video:focus-visible{border-color:var(--green);box-shadow:0 2px 12px #175a3918}.video img{display:block;width:100%;aspect-ratio:16/9;object-fit:cover;background:#e4ebe4}.info{padding:14px}.label{font-size:12px;color:var(--green);font-weight:650;letter-spacing:.2px}.info h3{font-size:16px;line-height:1.4;margin:6px 0}.info p{font-size:13px;margin:4px 0;display:-webkit-box;-webkit-box-orient:vertical;-webkit-line-clamp:2;overflow:hidden}.player{background:#fff;border:1px solid var(--line);padding:18px;border-radius:12px;margin:24px 0}.iframe{display:block;width:100%;min-width:200px;min-height:200px;aspect-ratio:16/9;border:0;background:#000}.watch{margin:14px 0 0}.watch a{font-weight:650}.pages{display:flex;align-items:center;gap:12px;margin:22px 0}.alert{background:#fff4dc;border:1px solid #e8c878;border-radius:8px;padding:14px;margin:16px 0}.empty{background:#fff;border:1px solid var(--line);padding:24px;border-radius:12px}.gold{width:44px;height:3px;background:var(--gold);margin:10px 0 12px}footer{border-top:1px solid var(--line);padding:20px 24px;text-align:center;color:#57675d;font-size:13px}@media(max-width:760px){.search{grid-template-columns:1fr 1fr}.search>div:first-child{grid-column:span 2}.actions{grid-column:span 2}main{padding:22px 16px}.head{padding:14px 16px}.player{padding:10px}.grid{grid-template-columns:repeat(auto-fill,minmax(210px,1fr));gap:12px}}@media(max-width:360px){main{padding:18px 8px}.grid{grid-template-columns:1fr}.player{padding:6px}}
</style></head>
<body><header><div class="head"><a class="brand" href="/">NOUN Update</a><a class="home" href="/">Back to website</a></div></header>
<main><h1>Lecture Centre</h1><div class="gold"></div><p class="muted">Free course lectures, NOUN Update videos and video podcasts.</p>
<?php if($error):?><p class="alert" role="alert"><?= nu_yt_e($error) ?></p><?php endif ?>
<?php if($current):?><section class="player" aria-labelledby="lecture-title">
<p class="label"><?= nu_yt_e(nu_yt_label($current)) ?></p><h2 id="lecture-title"><?= nu_yt_e($current['title']) ?></h2>
<iframe class="iframe" title="<?= nu_yt_e($current['title']) ?>" src="<?= nu_yt_e(nu_yt_embed($current['youtube_id'])) ?>" referrerpolicy="strict-origin-when-cross-origin" allow="accelerometer; encrypted-media; gyroscope; picture-in-picture; web-share; fullscreen" allowfullscreen></iframe>
<?php if($current['caption']!==''):?><p><?= nl2br(nu_yt_e($current['caption'])) ?></p><?php endif ?>
<p class="watch"><a href="<?= nu_yt_e(nu_yt_watch($current['youtube_id'])) ?>" target="_blank" rel="noopener">Watch on YouTube</a> · <a href="<?= nu_yt_e(lecture_url($filters)) ?>">Back to lectures</a></p>
</section><?php endif ?>
<form method="get" action="/lecture-centre.php" class="search">
<div><label for="q">Search lectures</label><input name="q" id="q" maxlength="100" value="<?= nu_yt_e($filters['q']) ?>" placeholder="Title or course code"></div>
<div><label for="course">Course code</label><input name="course" id="course" maxlength="16" value="<?= nu_yt_e($filters['course']) ?>" placeholder="PHS401"></div>
<div><label for="category">Category</label><select name="category" id="category"><option value="">All videos</option><?php foreach(nu_yt_categories() as $key=>$label):?><option value="<?= nu_yt_e($key) ?>" <?= $filters['category']===$key?'selected':'' ?>><?= nu_yt_e($label) ?></option><?php endforeach ?></select></div>
<div class="actions"><button>Search</button><a class="btn subtle" href="/lecture-centre.php">Reset</a></div></form>
<h2><?= $current?'More lectures':'Browse videos' ?></h2>
<?php if(!$list['items']):?><p class="empty"><?= $error?'Please refresh or return to the catalogue.':'No videos found. Try a different course or search.' ?></p><?php else:?>
<div class="grid"><?php foreach($list['items'] as $v):?><a class="video" href="<?= nu_yt_e(lecture_url($filters,['video'=>(int)$v['id']])) ?>">
<img src="<?= nu_yt_e(nu_yt_thumb($v['youtube_id'])) ?>" loading="lazy" alt="" width="320" height="180">
<div class="info"><span class="label"><?= nu_yt_e(nu_yt_label($v)) ?></span><h3><?= nu_yt_e($v['title']) ?></h3><?php if($v['caption']!==''):?><p class="muted"><?= nu_yt_e($v['caption']) ?></p><?php endif ?></div>
</a><?php endforeach ?></div><?php endif ?>
<nav class="pages" aria-label="Catalogue pages"><?php if($list['page']>1):?><a class="btn subtle" href="<?= nu_yt_e(lecture_url($filters,['page'=>$list['page']-1])) ?>">Previous</a><?php endif ?><span>Page <?= (int)$list['page'] ?></span><?php if($list['has_more']):?><a class="btn subtle" href="<?= nu_yt_e(lecture_url($filters,['page'=>$list['page']+1])) ?>">Next</a><?php endif ?></nav></main>
<footer>NOUN Update Educational Consultant</footer></body></html>
