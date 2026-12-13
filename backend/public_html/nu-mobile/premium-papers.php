<?php
declare(strict_types=1);

/** Read the website's verified paper catalogue and existing purchases. */
function nu_mobile_premium_papers(PDO $accounts, int $accountId, string $route, string $root): never
{
    $download = preg_match('#^/premium-papers/([1-9][0-9]{0,9})/pdf$#D', $route, $paper) === 1;
    try {
        $features = json_decode((string)$accounts->query('SELECT features_json FROM nu_mobile_configuration WHERE id=1')->fetchColumn(), true);
        if (($features['premium_papers_browse'] ?? false) !== true) {
            if ($download) failure(503, 'PAPERS_DISABLED', 'Premium Papers are not available in the app yet.');
            response(['data' => ['enabled' => false, 'items' => [], 'has_more' => false]]);
        }
        $core = $root.'/includes/premium-pq-core.php';
        if (!is_file($core)) failure(503, 'PAPERS_UNAVAILABLE', 'Premium Papers could not connect to the website.');
        require_once $root.'/includes/central-wallet-bootstrap.php';
        require_once $core;
        $walletLink = $accounts->prepare('SELECT wallet_user_id FROM nu_account_wallet_links WHERE account_id=?');
        $walletLink->execute([$accountId]);
        $walletId = (int)$walletLink->fetchColumn();
        $db = ppq_db();

        if ($download) {
            if ($walletId < 1) failure(403, 'WALLET_LINK_REQUIRED', 'Link your Central Wallet to open purchased papers.');
            $id = (int)$paper[1];
            $check = $db->prepare('SELECT 1 FROM nu_ppq_purchases b
                JOIN nu_ppq_papers a ON a.id=b.paper_id AND a.active=1
                JOIN nu_ppq_delivery d ON d.paper_id=b.paper_id AND d.wallet_user_id=b.wallet_user_id
                WHERE b.wallet_user_id=? AND b.paper_id=?');
            $check->execute([$walletId, $id]);
            $delivery = $check->fetchColumn() ? ppq_delivery($db, $walletId, $id) : null;
            if (!$delivery) failure(404, 'PAPER_NOT_AVAILABLE', 'This protected copy is unavailable.');
            header('Cache-Control: private, no-store');
            ppq_download($delivery);
            exit;
        }

        $page = is_string($_GET['page'] ?? null) ? (int)$_GET['page'] : 1;
        $offset = (max(1, min(1000, $page)) - 1) * 24;
        $purchases = $route === '/premium-papers/purchases';
        $semesters = $db->query("SELECT DISTINCT semester FROM nu_ppq_courses
            WHERE eligible=1 AND semester REGEXP '^[0-9]{4}_[12]$' AND semester>='2026_1'
            ORDER BY semester DESC LIMIT 12")->fetchAll(PDO::FETCH_COLUMN);
        $arguments = [$walletId];
        $filters = $purchases ? 'AND b.paper_id IS NOT NULL' : 'AND c.eligible=1';
        if (!$purchases && $semesters) {
            $semester = $_GET['semester'] ?? $semesters[0];
            if (!is_string($semester) || !in_array($semester, $semesters, true)) {
                failure(422, 'INVALID_SEMESTER', 'Choose a semester from the paper catalogue.');
            }
            $query = is_string($_GET['q'] ?? null) ? mb_substr(trim($_GET['q']), 0, 80) : '';
            $search = '%'.strtr($query, ['!' => '!!', '%' => '!%', '_' => '!_']).'%';
            $filters .= " AND a.semester=? AND (a.course_code LIKE ? ESCAPE '!' OR c.title LIKE ? ESCAPE '!')";
            array_push($arguments, $semester, $search, $search);
        } elseif (!$purchases) {
            $filters .= ' AND 1=0';
        }
        $order = $purchases ? 'b.created_at DESC, a.id DESC' : 'a.course_code, a.id';
        $stmt = $db->prepare("SELECT a.id, a.semester, a.course_code, c.title, a.price_minor,
                a.page_count, a.question_count, b.paper_id AS owned, d.paper_id AS protected_id
            FROM nu_ppq_papers a
            LEFT JOIN nu_ppq_courses c ON c.semester=a.semester AND c.course_code=a.course_code
            LEFT JOIN nu_ppq_purchases b ON b.paper_id=a.id AND b.wallet_user_id=?
            LEFT JOIN nu_ppq_delivery d ON d.wallet_user_id=b.wallet_user_id AND d.paper_id=b.paper_id
            WHERE a.active=1 $filters ORDER BY $order LIMIT 25 OFFSET $offset");
        $stmt->execute($arguments);
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $items = array_map(static function(array $row): array {
            return [
                'id' => (int)$row['id'], 'course_code' => $row['course_code'],
                'title' => $row['title'] ?? $row['course_code'], 'semester' => $row['semester'],
                'price_kobo' => (int)$row['price_minor'], 'pages' => (int)$row['page_count'],
                'questions' => (int)$row['question_count'], 'purchased' => $row['owned'] !== null,
                'protected_ready' => $row['protected_id'] !== null,
            ];
        }, array_slice($rows, 0, 24));
        response(['data' => ['enabled' => true, 'semesters' => $semesters, 'items' => $items, 'has_more' => count($rows) > 24]]);
    } catch (Throwable $error) {
        error_log('[MOBILE PREMIUM PAPERS] '.get_class($error).' '.$error->getCode());
        failure(503, 'PAPERS_UNAVAILABLE', 'Premium Papers could not load. Try again shortly.');
    }
}
