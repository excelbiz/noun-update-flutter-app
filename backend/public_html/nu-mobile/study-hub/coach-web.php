<?php
declare(strict_types=1);

require_once __DIR__.'/mobile.php';

function nu_study_coach_web(PDO $db): never
{
    header('Cache-Control: private, no-store');
    $student = (int)($_SESSION['user_id'] ?? 0);
    if (!$student) {
        header('Location: /study-hub-login.php', true, 303);
        exit;
    }

    $coach = new NuStudyCoach($db);
    $hub = new NuStudyHubMobile($db, 0, null);
    $escape = static fn(mixed $value): string => htmlspecialchars((string)$value, ENT_QUOTES|ENT_SUBSTITUTE, 'UTF-8');
    $method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
    $audio = ($_GET['coach_action'] ?? null) === 'audio';
    $post = $method === 'POST' && !$audio;
    $lesson = $result = null;
    $errorText = '';
    $sample = ($_GET['sample'] ?? null) === '1' || !isset($_GET['module']);
    $scriptNonce = base64_encode(random_bytes(18));
    $route = '/study-hub-api.php?action=nounStudyCoach';
    $csrf = $_SESSION['nu_study_coach_csrf'] ??= bin2hex(random_bytes(32));
    $courseUrl = '/study-hub.php';
    $requestKey = bin2hex(random_bytes(16));
    $answered = null;

    try {
        if (!in_array($method,['GET','POST'],true) || ($audio && $method!=='GET')) {
            throw new NuFailure(405,'COACH_METHOD','Open the coached lesson to continue.');
        }
        $hub->checkOperational($student, $post?'recordQuizAttempt':'getCourseData');
        $module = filter_var($_GET['module'] ?? ($coach->sample()['module'] ?? null), FILTER_VALIDATE_INT, ['options'=>['min_range'=>1]]);
        if (!$module) throw new NuFailure(404,'COACH_UNAVAILABLE','This coached lesson is unavailable.');
        $membership = $sample ? [] : get_premium_status($db,$student);
        $row = $coach->access($hub,$student,$membership,$module,$sample);
        $courseUrl = '/course_view.php?code='.rawurlencode($row['course_code']);
        $revision = (int)$row['revision'];
        if ($audio) {
            if ((string)$revision !== ($_GET['revision'] ?? '') || $row['clip_state']!=='ready' ||
                !($file=NuStudyCoach::audioFile((string)$row['clip_key']))) {
                throw new NuFailure(404,'COACH_AUDIO','This recording is unavailable. The lesson transcript is available.');
            }
            // Browser replay may use byte ranges. Count range starts and full downloads.
            if (!isset($_SERVER['HTTP_RANGE']) || str_starts_with((string)$_SERVER['HTTP_RANGE'],'bytes=0-')) {
                $coach->event($row['course_code'],'audio_downloads');
            }
            NuStudyCoach::stream($file);
        }
        $lesson = $coach->lesson($row,$membership,$sample,$student);
        if ($post) {
            $verified = is_string($_POST['csrf'] ?? null) && hash_equals($csrf,$_POST['csrf']);
            $postedRevision = filter_var($_POST['revision']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>1]]);
            $answer = filter_var($_POST['answer']??null,FILTER_VALIDATE_INT,['options'=>['min_range'=>0]]);
            $key = $_POST['request_id']??null;
            if (!$verified || !$postedRevision || $answer===false || !is_string($key) || !preg_match('/\A[a-f0-9]{32}\z/D',$key)) {
                throw new NuFailure(422,'COACH_INPUT','Reopen the lesson and choose an answer.');
            }
            $requestKey = $key;
            $answered = $answer;
            $graded = $coach->grade($row,$postedRevision,$answer);
            $result = $sample ? ['correct'=>$graded['correct'],'explanation'=>$graded['explanation'],'points_awarded'=>0]
                : $hub->complete($student,$module,['request_id'=>$key],$graded);
            $requestKey = bin2hex(random_bytes(16));
        } else {
            if ($sample) $coach->event($row['course_code'],'sample_starts');
            $lastVisit = $_SESSION['nu_study_coach_visit_'.$row['course_code']]??null;
            if (is_string($lastVisit) && $lastVisit!==gmdate('Y-m-d')) $coach->event($row['course_code'],'return_visits');
            $_SESSION['nu_study_coach_visit_'.$row['course_code']] = gmdate('Y-m-d');
        }
    } catch (Throwable $error) {
        $errorText = $error instanceof NuFailure ? $error->getMessage() : 'Study Coach could not finish this request. Try again shortly.';
        http_response_code($error instanceof NuFailure ? $error->status : 503);
        if (!$error instanceof NuFailure) error_log('[WEBSITE STUDY COACH] '.get_class($error).' '.$error->getCode());
        if ($audio) {
            header('Content-Type: text/plain; charset=utf-8');
            echo $errorText;
            exit;
        }
    }
    $lessonUrl = $route.($lesson ? '&module='.$lesson['module'].($sample?'&sample=1':'') : '');
    header('Content-Type: text/html; charset=utf-8');
    header("Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-{$scriptNonce}'; media-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'");
    ?><!doctype html>
    <html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <meta name="robots" content="noindex,nofollow"><title><?= $escape($lesson['title']??'Study Coach') ?> | NOUN Update</title>
    <style>
    body{margin:0;background:#f3f8f3;color:#17372a;font:17px/1.55 system-ui,sans-serif}main{max-width:46rem;margin:auto;padding:1.25rem}
    header,section{margin:1rem 0;padding:1rem 1.25rem;border-radius:16px;background:white}header{background:#0c533b;color:#fff}
    h1,h2{line-height:1.2}.kicker{color:#f5ce62}.copy{white-space:pre-wrap}
    button,a{font:inherit}a{color:#035c3d}button{margin:.5rem 0;padding:.6rem 1rem;border-radius:8px;background:#075e40;color:white;border:0}
    label{display:block;margin:.5rem 0;padding:.5rem;border:1px solid #c1d7c8;border-radius:8px}audio{width:100%;max-width:27rem}
    .feedback{border-inline-start:4px solid #1e825c}.wrong{border-color:#b76b00}.message{background:#fff1cd;padding:.7rem}
    .head{display:flex;align-items:center;gap:1rem}.coach{position:relative;flex:0 0 52px;height:44px;border-radius:12px;background:#dff5de;border:3px solid #1a986e}
    .coach:before{content:"";position:absolute;top:10px;left:13px;width:6px;height:8px;border-radius:50%;background:#164632;box-shadow:19px 0 #164632}
    .coach:after{content:"";position:absolute;background:#e7b642;top:-3px;right:5px;width:7px;height:15px;border-radius:0 0 3px 3px}
    .coach.speaking{animation:coach-nod .7s ease-in-out infinite alternate}@keyframes coach-nod{to{transform:translateY(-4px) rotate(-4deg)}}
    @media(prefers-reduced-motion:reduce){.coach.speaking{animation:none}}
    </style>
    <main><a href="<?= $escape($courseUrl) ?>">Back to Study Hub learning path</a>
    <?php if ($errorText !== ''): ?><p role="status" class="message"><?= $escape($errorText) ?></p><?php endif; ?>
    <?php if ($lesson): ?>
    <header class="head"><span class="coach" aria-hidden="true"></span><div><span class="kicker"><?= $escape($lesson['course']) ?> · <?= $sample?'Free sample':'Study Coach' ?></span>
    <h1><?= $escape($lesson['title']) ?></h1></div></header>
    <section><h2>Introduction</h2><p class="copy"><?= $escape($lesson['introduction']) ?></p>
    <h2>The concept</h2><p class="copy"><?= $escape($lesson['explanation']) ?></p>
    <?php if ($lesson['audio']): ?>
    <audio controls preload="none" src="<?= $escape($lessonUrl.'&coach_action=audio&revision='.$lesson['revision']) ?>"></audio>
    <?php endif; ?>
    <h2>Transcript</h2><p class="copy"><?= $escape($lesson['transcript']) ?></p>
    <small><?= $escape($lesson['source']) ?></small></section>
    <?php if ($result): ?>
    <section class="feedback <?= $result['correct']?'':'wrong' ?>" aria-live="polite">
    <h2><?= $result['correct']?'Answer correct':'Try another approach' ?></h2>
    <p class="copy"><?= $escape($result['explanation']) ?></p>
    <?php if ($result['points_awarded']>0): ?><p><?= (int)$result['points_awarded'] ?> XP saved to your Study Hub account.</p><?php endif; ?>
    </section>
    <?php endif; ?>
    <?php if ($result && $result['correct']): ?>
    <section><details open><summary>Recap and next step</summary><p class="copy"><?= $escape($lesson['recap']) ?></p></details>
    <a href="<?= $escape($courseUrl) ?>"><?= $sample?'Back to Study Hub':'Continue learning' ?></a></section>
    <?php else: ?>
    <section><h2>Quick practice</h2><form method="post" action="<?= $escape($lessonUrl) ?>">
    <input type="hidden" name="csrf" value="<?= $escape($csrf) ?>"><input type="hidden" name="request_id" value="<?= $escape($requestKey) ?>">
    <input type="hidden" name="revision" value="<?= (int)$lesson['revision'] ?>">
    <fieldset><legend><?= $escape($lesson['question']) ?></legend>
    <?php foreach ($lesson['options'] as $index=>$option): ?>
    <label><input type="radio" name="answer" value="<?= (int)$index ?>" <?= $answered===$index?'checked':'' ?> required> <?= $escape($option) ?></label>
    <?php endforeach; ?></fieldset><button>Check answer</button></form></section>
    <?php endif; endif; ?>
    </main>
    <script nonce="<?= $escape($scriptNonce) ?>">
    const player=document.querySelector('audio'), coach=document.querySelector('.coach');
    if (player&&coach) {
      player.addEventListener('playing',()=>coach.classList.add('speaking'));
      for (const event of ['pause','waiting','ended','error']) player.addEventListener(event,()=>coach.classList.remove('speaking'));
    }
    </script></html><?php
    exit;
}
