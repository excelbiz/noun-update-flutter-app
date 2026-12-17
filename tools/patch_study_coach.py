"""Apply small Study Coach hooks to supplied website copies without republishing private source."""
import argparse
from pathlib import Path


def replace_once(data: bytes, old: bytes, new: bytes) -> bytes:
    newline = b"\r\n" if b"\r\n" in data else b"\n"
    old = old.replace(b"\n", newline)
    if data.count(old) != 1:
        raise ValueError("Expected marker is missing or ambiguous; compare with the current website source.")
    return data.replace(old, new.replace(b"\n", newline), 1)


def patch_api(data: bytes) -> bytes:
    if b"nu_mobile_study_hub($pdo, $geminiApiKeys);" not in data:
        raise ValueError("Apply the verified 0.10.27 Study Hub bridge first.")
    if b"nu_study_coach_web($pdo);" in data:
        raise ValueError("The Study Coach website hook is already present.")
    dispatch = b"$action = $_GET['action'] ?? $_POST['action'] ?? '';"
    data = replace_once(data, dispatch, b"""if (($_GET['action'] ?? null) === 'nounStudyCoach') {
    require_once __DIR__ . '/nu-mobile/study-hub/coach-web.php';
    nu_study_coach_web($pdo);
}

""" + dispatch)
    data = replace_once(data, b"""        echo json_encode([
            'modules' => $modules,
            'points' => $points,
""", b"""        $coachSample = null;
        if (is_readable(__DIR__ . '/nu-mobile/study-hub/coach.php')) {
            try {
                require_once __DIR__ . '/nu-mobile/study-hub/coach.php';
                $coach = new NuStudyCoach($pdo);
                $coachSample = $coach->sample();
                if (($coachSample['course'] ?? null) !== $courseCode) $coachSample = null;
                if (!empty($gameState['unlimited_hearts'])) {
                    $coached = $coach->path($courseCode);
                    foreach ($modules as &$module) {
                        if (isset($coached[$module['id']])) $module['coach_revision'] = (int)$coached[$module['id']];
                    }
                    unset($module);
                }
            } catch (Throwable $coachError) {
                error_log('Study Coach metadata unavailable: ' . $coachError->getCode());
            }
        }
        echo json_encode([
            'modules' => $modules,
            'coach_sample' => $coachSample,
            'points' => $points,
""")
    start = data.index(b"function handle_mark_module_completed(")
    end = data.index(b"\nfunction handle_ask_ai_tutor(", start)
    segment = replace_once(data[start:end], b"""        $pdo->beginTransaction();
""", b"""        $pdo->beginTransaction();
        // Share the account lock with mobile and coached completions.
        $lock = $pdo->prepare("SELECT id FROM study_hub_users WHERE id=? FOR UPDATE");
        $lock->execute([$userId]);
        $lock->fetchColumn();
        $checkStmt->execute([$userId, $moduleId]);
        if ($checkStmt->fetch()) {
            $pdo->commit();
            echo json_encode(['success' => true, 'message' => 'Already completed.', 'points_awarded' => 0]);
            return;
        }
""")
    return data[:start] + segment + data[end:]


def patch_course(data: bytes) -> bytes:
    if b"action=nounStudyCoach" in data:
        raise ValueError("The course page already contains Study Coach navigation.")
    data = replace_once(data, b"""      renderLearningPath();
      updateCourseProgressUI();
    } catch (error) {
      console.error("Failed to load initial data:", error);
""", b"""      renderLearningPath();
      if (data.coach_sample && Number.isSafeInteger(Number(data.coach_sample.module))) {
        const sample = document.createElement('a');
        sample.className = 'btn btn-outline-success mb-3';
        sample.textContent = 'Try the free Study Coach lesson';
        sample.href = '/study-hub-api.php?action=nounStudyCoach&sample=1&module=' +
          encodeURIComponent(data.coach_sample.module);
        pathContainer.prepend(sample);
      }
      updateCourseProgressUI();
    } catch (error) {
      console.error("Failed to load initial data:", error);
""")
    return replace_once(data, b"""    const module = modules[index];

    if (module.module_type === 'quiz' && module.content?.includes("Unable to include the audio here")) {
""", b"""    const module = modules[index];
    if (Number(module.coach_revision) > 0) {
      window.location.assign('/study-hub-api.php?action=nounStudyCoach&module=' + encodeURIComponent(module.id));
      return;
    }

    if (module.module_type === 'quiz' && module.content?.includes("Unable to include the audio here")) {
""")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kind", choices=["api", "course"])
    parser.add_argument("original", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.original.resolve() == args.output.resolve():
        parser.error("Point the output at a new file so the original is available for rollback.")
    callback = patch_api if args.kind == "api" else patch_course
    args.output.write_bytes(callback(args.original.read_bytes()))
