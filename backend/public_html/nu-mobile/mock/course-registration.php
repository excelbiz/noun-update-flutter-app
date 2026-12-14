<?php
declare(strict_types=1);

final class NuMockFailure extends RuntimeException
{
    public function __construct(public readonly int $status, public readonly string $reason, string $message)
    { parent::__construct($message); }
}

const NU_MOCK_SEMESTER_COURSE_LIMIT = 13;

function nu_mobile_mock_free_course(string $code): bool
{
    return preg_match('/\A(?:NOUN-)?GST[0-9]/i',trim($code))===1;
}

/** Website and app registration use the same semester rows and per-user lock. */
function nu_mobile_mock_register_course(PDO $bank,int $userId,int $courseId,?string $expectedSemester=null): array
{
    if ($userId<1 || $courseId<1) throw new NuMockFailure(422,'MOCK_COURSE','Choose a Mock e-Exam course.');
    $bank->beginTransaction();
    try {
        $user=$bank->prepare('SELECT is_premium,activated_semester FROM mock_users WHERE id=? FOR UPDATE');
        $user->execute([$userId]);
        $account=$user->fetch(PDO::FETCH_ASSOC);
        $semester=trim((string)$bank->query("SELECT setting_value FROM settings WHERE setting_key='current_semester' LIMIT 1")->fetchColumn());
        if ($semester==='') throw new NuMockFailure(503,'MOCK_SEMESTER','The website has not published the Mock semester.');
        if ($expectedSemester!==null && $expectedSemester!==$semester) {
            throw new NuMockFailure(409,'MOCK_SEMESTER_CHANGED','The Mock semester changed. Refresh your dashboard.');
        }
        if (!$account || (int)$account['is_premium']!==1 || trim((string)$account['activated_semester'])!==$semester) {
            throw new NuMockFailure(403,'MOCK_ACTIVATION_REQUIRED','Activate the current Mock semester before registering departmental courses.');
        }
        $course=$bank->prepare('SELECT name FROM courses WHERE id=? AND EXISTS(SELECT 1 FROM questions WHERE course_id=courses.id)');
        $course->execute([$courseId]);
        $code=$course->fetchColumn();
        if (!is_string($code)) throw new NuMockFailure(409,'MOCK_BANK','This course has no Mock questions available yet.');
        $chosen=$bank->prepare('SELECT DISTINCT course_id FROM user_semester_courses WHERE user_id=? AND semester_id=?');
        $chosen->execute([$userId,$semester]);
        $ids=array_map('intval',$chosen->fetchAll(PDO::FETCH_COLUMN));
        $already=in_array($courseId,$ids,true);
        $free=nu_mobile_mock_free_course($code);
        if (!$already && !$free) {
            if (count($ids)>=NU_MOCK_SEMESTER_COURSE_LIMIT) {
                throw new NuMockFailure(409,'MOCK_COURSE_LIMIT','You have already registered 13 courses for this semester.');
            }
            $bank->prepare('INSERT INTO user_semester_courses(user_id,course_id,semester_id) VALUES (?,?,?)')
                ->execute([$userId,$courseId,$semester]);
            $ids[]=$courseId;
        }
        $bank->commit();
        return ['success'=>true,'semester'=>$semester,'slots_used'=>count($ids),
            'message'=>$free ? 'This GST course is free to practise.' : 'Course registered for '.$semester.'.'];
    } catch (Throwable $error) {
        if ($bank->inTransaction()) $bank->rollBack();
        throw $error;
    }
}
