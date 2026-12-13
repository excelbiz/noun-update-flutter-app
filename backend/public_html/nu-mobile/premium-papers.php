<?php
declare(strict_types=1);

require_once __DIR__.'/study-commerce/wallet.php';
require_once __DIR__.'/paper-reader.php';

/** Read website purchases and sell access to the in-app reader. */
function nu_mobile_premium_papers(PDO $accounts, int $accountId, string $route, string $root, array $config, array $body): never
{
    $individual = preg_match('#^/premium-papers/([1-9][0-9]{0,9})/(pdf|read|buy|page/([1-9][0-9]?))$#D', $route, $paper) === 1;
    try {
        $features = json_decode((string)$accounts->query('SELECT features_json FROM nu_mobile_configuration WHERE id=1')->fetchColumn(), true);
        if (($features['premium_papers_browse'] ?? false) !== true) {
            if ($individual) failure(503, 'PAPERS_DISABLED', 'Premium Papers are not available in the app yet.');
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
        $buyer = new NuStudyWallet($db,$accountId,$walletId);
        $reader = new NuMobilePaperReader((string)($config['premium_paper_python']??''));
        $viewTable = $buyer->row("SELECT 1 FROM information_schema.TABLES WHERE TABLE_SCHEMA=DATABASE()
            AND TABLE_NAME='nu_mobile_paper_views' AND ENGINE='InnoDB'")!==null;
        $viewSales = $reader->available() && $walletId>0 && $viewTable
            && $buyer->checkoutReady(['nu_mobile_paper_views','nu_mobile_study_rate']);
        $exportIds = is_array($config['premium_paper_pdf_sale_ids']??null) ? $config['premium_paper_pdf_sale_ids'] : [];
        $viewJoin = $viewTable ? 'LEFT JOIN nu_mobile_paper_views v ON v.wallet_user_id=? AND v.paper_id=a.id' : '';
        $viewColumn = $viewTable ? 'v.paper_id' : 'NULL';
        $walletArgs = $viewTable ? [$walletId,$walletId] : [$walletId];

        if ($individual) {
            if ($walletId < 1) failure(403, 'WALLET_LINK_REQUIRED', 'Link your Central Wallet to open or purchase papers.');
            $id = (int)$paper[1];
            $item=$buyer->row("SELECT a.*,c.eligible,b.paper_id AS pdf_purchase,d.paper_id AS protected_id,$viewColumn AS view_purchase
                FROM nu_ppq_papers a LEFT JOIN nu_ppq_courses c ON c.semester=a.semester AND c.course_code=a.course_code
                LEFT JOIN nu_ppq_purchases b ON b.paper_id=a.id AND b.wallet_user_id=?
                LEFT JOIN nu_ppq_delivery d ON d.paper_id=b.paper_id AND d.wallet_user_id=b.wallet_user_id
                $viewJoin WHERE a.id=? AND a.active=1",[...$walletArgs,$id]);
            if (!$item) failure(404,'PAPER_NOT_AVAILABLE','This paper is unavailable.');
            if ($paper[2]==='pdf') {
                $delivery = $item['protected_id']!==null ? ppq_delivery($db,$walletId,$id) : null;
                if (!$delivery) failure(404,'PAPER_DOWNLOAD_REQUIRED','A paid PDF copy is required to download this paper.');
                header('Cache-Control: private, no-store');
                ppq_download($delivery);
                exit;
            }
            $owned = $item['pdf_purchase']!==null || $item['view_purchase']!==null;
            if ($paper[2]==='buy') {
                if ($owned) response(['data'=>['purchased'=>true,'charged_kobo'=>0]]);
                if (!$viewSales || (int)$item['eligible']!==1) failure(503,'PAPER_SALES_UNAVAILABLE','In-app reading purchases are unavailable for this paper.');
                $price=(int)$item['price_minor'];
                if ($price<1 || $price>2000000 || ($body['expected_price_kobo']??null)!==$price) {
                    failure(409,'PAPER_PRICE_CHANGED','Review the current price before buying access.');
                }
                $buyer->wallet();
                $buyer->rate('paper-checkout',15);
                $reader->page($item,1,$walletId);
                $charged=$buyer->purchase(['nu_mobile_paper_views'],function (array $wallet) use ($buyer,$id,$price,$item,$walletId): int {
                    if ($buyer->row('SELECT paper_id FROM nu_mobile_paper_views WHERE wallet_user_id=? AND paper_id=?',[$walletId,$id])
                        || $buyer->row('SELECT paper_id FROM nu_ppq_purchases WHERE wallet_user_id=? AND paper_id=?',[$walletId,$id])) return 0;
                    $latest=$buyer->row('SELECT a.price_minor,a.safe_key,c.eligible FROM nu_ppq_papers a
                        JOIN nu_ppq_courses c ON c.semester=a.semester AND c.course_code=a.course_code WHERE a.id=? AND a.active=1 FOR UPDATE',[$id]);
                    if (!$latest || (int)$latest['eligible']!==1 || (int)$latest['price_minor']!==$price || $latest['safe_key']!==$item['safe_key']) {
                        throw new NuFailure(409,'PAPER_CHANGED','The paper changed. Refresh it to confirm your purchase.');
                    }
                    $order=$buyer->debit($wallet,'mobile_ppq_read',(string)$id,$price,'ppq-read:'.$walletId.':'.$id,
                        'Premium Past Question reading · '.$item['course_code'],['paper_id'=>$id,'access'=>'view']);
                    $buyer->run('INSERT INTO nu_mobile_paper_views(wallet_user_id,paper_id,order_id) VALUES(?,?,?)',[$walletId,$id,$order]);
                    return $price;
                });
                response(['data'=>['purchased'=>true,'charged_kobo'=>$charged]]);
            }
            if (!$owned) failure(403,'PAPER_PURCHASE_REQUIRED','Buy access to read this paper.');
            if (!$reader->available()) failure(503,'PAPER_READER_SETUP','The protected reader is temporarily unavailable.');
            $revision=substr(hash('sha256',(string)$item['safe_key']),0,16);
            if ($paper[2]==='read') response(['data'=>['pages'=>(int)$item['page_count'],'revision'=>$revision]]);
            if (($_GET['revision']??null)!==$revision) failure(409,'PAPER_CHANGED','This paper changed. Reopen it to read the current copy.');
            $buyer->rate('paper-pages',180);
            $image=$reader->page($item,(int)$paper[3],$walletId);
            header('Cache-Control: private, no-store');
            header('Content-Type: image/jpeg');
            header('Content-Length: '.strlen($image));
            echo $image;
            exit;
        }

        $page = is_string($_GET['page'] ?? null) ? (int)$_GET['page'] : 1;
        $offset = (max(1, min(1000, $page)) - 1) * 24;
        $purchases = $route === '/premium-papers/purchases';
        $semesters = $db->query("SELECT DISTINCT semester FROM nu_ppq_courses
            WHERE eligible=1 AND semester REGEXP '^[0-9]{4}_[12]$' AND semester>='2026_1'
            ORDER BY semester DESC LIMIT 12")->fetchAll(PDO::FETCH_COLUMN);
        $arguments = $walletArgs;
        $filters = $purchases ? "AND (b.paper_id IS NOT NULL OR $viewColumn IS NOT NULL)" : 'AND c.eligible=1';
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
        $order = $purchases ? ($viewTable ? 'COALESCE(b.created_at,v.created_at) DESC, a.id DESC' : 'b.created_at DESC, a.id DESC') : 'a.course_code, a.id';
        $stmt = $db->prepare("SELECT a.id, a.semester, a.course_code, c.title, a.price_minor,
                a.page_count, a.question_count, b.paper_id AS pdf_purchase, d.paper_id AS protected_id,
                $viewColumn AS view_purchase
            FROM nu_ppq_papers a
            LEFT JOIN nu_ppq_courses c ON c.semester=a.semester AND c.course_code=a.course_code
            LEFT JOIN nu_ppq_purchases b ON b.paper_id=a.id AND b.wallet_user_id=?
            LEFT JOIN nu_ppq_delivery d ON d.wallet_user_id=b.wallet_user_id AND d.paper_id=b.paper_id
            $viewJoin
            WHERE a.active=1 $filters ORDER BY $order LIMIT 25 OFFSET $offset");
        $stmt->execute($arguments);
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $items = array_map(static function(array $row) use ($viewSales,$reader,$exportIds): array {
            $owned = $row['pdf_purchase']!==null || $row['view_purchase']!==null;
            return [
                'id' => (int)$row['id'], 'course_code' => $row['course_code'],
                'title' => $row['title'] ?? $row['course_code'], 'semester' => $row['semester'],
                'price_kobo' => (int)$row['price_minor'], 'pages' => (int)$row['page_count'],
                'questions' => (int)$row['question_count'], 'purchased' => $owned,
                'view_ready' => $owned && $reader->available(),
                'view_for_sale' => !$owned && $viewSales && (int)$row['price_minor']>0,
                'pdf_for_sale' => $row['pdf_purchase']===null && in_array((int)$row['id'],$exportIds,true),
                'protected_ready' => $row['protected_id'] !== null,
            ];
        }, array_slice($rows, 0, 24));
        response(['data' => ['enabled' => true, 'semesters' => $semesters, 'items' => $items, 'has_more' => count($rows) > 24]]);
    } catch (NuFailure $error) {
        throw $error;
    } catch (Throwable $error) {
        error_log('[MOBILE PREMIUM PAPERS] '.get_class($error).' '.$error->getCode());
        failure(503, 'PAPERS_UNAVAILABLE', 'Premium Papers could not load. Try again shortly.');
    }
}
