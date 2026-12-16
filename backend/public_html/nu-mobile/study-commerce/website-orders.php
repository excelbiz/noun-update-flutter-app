<?php
declare(strict_types=1);

require_once __DIR__.'/wallet.php';
require_once __DIR__.'/pdfs.php';
require_once __DIR__.'/exam-catalogue.php';

/** Paid website receipts and fulfilled website wallet order items. */
final class NuWebsiteExamOrders
{
    private const CART_LIMIT = 100;
    private readonly NuExamPdfs $pdfs;
    private readonly NuSummaryReader $reader;
    private readonly NuExamSummaryCatalogue $catalogue;

    public function __construct(
        private readonly PDO $db,
        private readonly ?string $verifiedEmail,
        private readonly array $config,
        private readonly int $account,
        private readonly ?PDO $wallet,
        private readonly int $walletUser,
    ) {
        $this->pdfs = new NuExamPdfs($config);
        $this->reader = new NuSummaryReader($config);
        $this->catalogue = new NuExamSummaryCatalogue($config);
    }

    private function rows(bool $walletOrder, ?int $orderId = null): array
    {
        if ($walletOrder) {
            if ($this->wallet === null || $this->walletUser < 1) return [];
            $db = $this->wallet;
            $sql = "SELECT id,metadata_json AS snapshot FROM nu_cwallet_orders
                WHERE wallet_user_id=? AND service_code='exam_summary' AND product_code='exam_summary_cart'
                AND status='fulfilled' AND amount_minor>0";
            $owner = $this->walletUser;
        } else {
            if ($this->verifiedEmail === null) return [];
            $db = $this->db;
            $sql = 'SELECT id,purchased_files AS snapshot FROM orders WHERE LOWER(TRIM(customer_email))=LOWER(?) AND amount_paid>0';
            $owner = $this->verifiedEmail;
        }
        try {
            $sql .= $orderId === null ? ' ORDER BY id DESC LIMIT 150' : ' AND id=? LIMIT 1';
            $statement = $db->prepare($sql);
            $statement->execute($orderId === null ? [$owner] : [$owner,$orderId]);
            return $statement->fetchAll(PDO::FETCH_ASSOC);
        } catch (PDOException $error) {
            if (!$walletOrder && $error->getCode()==='42S02') return [];
            throw $error;
        }
    }

    private function files(array $row, bool $walletOrder): array
    {
        $items = json_decode((string)$row['snapshot'], true, 32);
        if ($walletOrder) $items = $items['items'] ?? $this->deliveredItems((int)$row['id']);
        if (!is_array($items)) return [];
        $files = [];
        foreach (array_values(array_slice($items,0,self::CART_LIMIT)) as $index=>$item) {
            if (!is_array($item)) continue;
            $id = (int)($item['file_id'] ?? 0);
            $path = trim((string)($item['file_path'] ?? ''));
            if ($id < 1 && $path === '') continue;
            // Wallet-only receipts use the next 100 slots in the existing app route.
            $slot = $index + 1 + ($walletOrder ? self::CART_LIMIT : 0);
            $files[$slot] = [
                'name'=>mb_substr((string)($item['file_name'] ?? 'Exam Summary'),0,180),
                'file_id'=>$id,
                'file_path'=>NuSummaryReader::reference($path) ?? $path,
                'storage_type'=>$item['storage_type'] ?? null,
                'security_level'=>$item['security_level'] ?? null,
            ];
        }
        return $files;
    }

    private function deliveredItems(int $orderId): ?array
    {
        try {
            $statement = $this->db->prepare("SELECT items_json FROM nu_exam_summary_deliveries
                WHERE central_order_id=? AND account_id=? AND wallet_user_id=? AND status='delivered' LIMIT 1");
            $statement->execute([$orderId,$this->account,$this->walletUser]);
            $items = json_decode((string)$statement->fetchColumn(),true,32);
            return is_array($items) ? $items : null;
        } catch (PDOException $error) {
            if ($error->getCode()==='42S02') return null;
            throw $error;
        }
    }

    private function purchases(): Generator
    {
        foreach ([false,true] as $walletOrder) {
            foreach ($this->rows($walletOrder) as $row) {
                foreach ($this->files($row,$walletOrder) as $slot=>$file) {
                    yield [$row['id'], $slot, $file];
                }
            }
        }
    }

    /** Read a licence reference from an existing website receipt. */
    private function licenceLink(string $path): ?array
    {
        $url = parse_url($path);
        if (!is_array($url) || ltrim($url['path'] ?? '', '/') !== 'download-summary.php') return null;
        if (isset($url['host']) || isset($url['scheme'])) {
            $site = strtolower((string)parse_url($this->config['site_url'],PHP_URL_HOST));
            $host = strtolower($url['host'] ?? '');
            if ($site === '' || preg_replace('/^www\./','',$host) !== preg_replace('/^www\./','',$site)
                || !in_array($url['scheme'] ?? '', ['https','http'], true)
                || isset($url['user']) || isset($url['pass']) || isset($url['port'])) return null;
        }
        parse_str($url['query'] ?? '',$query);
        return $query;
    }

    private function licence(array $file, array $link): array
    {
        $token = $link['license'] ?? null;
        if (!is_string($token) || !preg_match('/\A[A-Za-z0-9_-]{20,128}\z/',$token)) {
            throw new NuFailure(404,'ORDER_FILE_MISSING','This protected purchase is unavailable for your account.');
        }
        try {
            $statement = $this->db->prepare("SELECT file_id,master_key FROM nu_summary_licenses
                WHERE license_id=? AND account_id=? AND status='active' LIMIT 1");
            $statement->execute([$token,$this->account]);
            $licence = $statement->fetch(PDO::FETCH_ASSOC);
        } catch (PDOException $error) {
            if ($error->getCode()!=='42S02') throw $error;
            $licence = false;
        }
        if (!$licence || ($file['file_id']>0 && $file['file_id']!==(int)$licence['file_id'])) {
            throw new NuFailure(404,'ORDER_FILE_MISSING','This protected purchase is unavailable for your account.');
        }
        $file['file_id'] = (int)$licence['file_id'];
        $file['file_path'] = NuSummaryReader::source((string)$licence['master_key']);
        return $file;
    }

    public function catalogue(): array
    {
        $entries = [];
        $ids = [];
        $seen = [];
        foreach ($this->purchases() as [$order,$slot,$file]) {
            $id = $file['file_id'];
            $path = $file['file_path'];
            $identity = $id>0 ? 'file:'.$id : ($path!=='' ? 'path:'.$path : 'order:'.$order.':'.$slot);
            if (isset($seen[$identity])) continue;
            $seen[$identity] = true;
            if ($id>0) $ids[] = $id;
            $entries[] = [$order,$slot,$file];
            if (count($entries)>=150) break;
        }
        $current = $this->catalogue->purchasedRows($ids);
        $files = [];
        foreach ($entries as [$order,$slot,$file]) {
            $files[] = $this->entry((int)$order,$slot,$file,$current[$file['file_id']] ?? []);
        }
        return $files;
    }

    private function entry(int $order, int $slot, array $file, array $current): array
    {
        $base = '/exam-summaries/website/'.$order.'/'.$slot;
        $protected = NuSummaryReader::protectedRecord($file) || NuSummaryReader::protectedRecord($current)
            || $this->licenceLink($file['file_path']) !== null;
        return ['name'=>$file['name'],'order_id'=>$order,'file_id'=>$file['file_id'],
            'reader_path'=>$protected?$base:null,'pdf_path'=>$protected?null:$base.'/pdf'];
    }

    /** Match only paid files already accessible through this buyer's website shelf. */
    public function matchingFiles(array $cart, bool $firstOnly=false): array
    {
        if (!$cart) return [];
        $ids = array_column($cart,null,'file_id');
        $paths = [];
        foreach ($cart as $item) {
            if ($item['file_path']!=='') $paths[$item['file_path']][]=$item['file_id'];
        }
        $matches = [];
        foreach ($this->purchases() as [$order,$slot,$file]) {
            $link = $file['file_id']<1 ? $this->licenceLink($file['file_path']) : null;
            $matched = $paths[$file['file_path']] ?? [];
            $actualId = $file['file_id'];
            if ($link!==null) {
                try {
                    $actualId = $this->licence($file,$link)['file_id'];
                } catch (NuFailure $error) {
                    if ($error->reason!=='ORDER_FILE_MISSING') throw $error;
                }
            }
            if (isset($ids[$actualId])) $matched[]=$actualId;
            foreach ($matched as $id) {
                $matches[$id]??=array_replace($this->entry((int)$order,$slot,$file,$ids[$id]),['file_id'=>$id]);
                if ($firstOnly) return $matches;
            }
            if (count($matches)===count($ids)) break;
        }
        return $matches;
    }

    public function ownsAny(array $cart): bool
    {
        return (bool)$this->matchingFiles($cart,true);
    }

    private function ownedFile(int $order, int $slot): array
    {
        $walletOrder = $slot>self::CART_LIMIT;
        $row = $this->rows($walletOrder,$order)[0] ?? null;
        $file = $row===null ? null : ($this->files($row,$walletOrder)[$slot] ?? null);
        if ($file===null) throw new NuFailure(404,'ORDER_FILE_MISSING','This purchase is unavailable for your account.');
        $link = $this->licenceLink($file['file_path']);
        if ($link!==null) $file = $this->licence($file,$link);
        $id = $file['file_id'];
        $current = $id>0 ? $this->catalogue->purchasedRows([$id]) : [];
        $file['file_path'] = $this->catalogue->purchasedSource($file,$current[$id] ?? null);
        $file['current'] = $current[$id] ?? [];
        return $file;
    }

    public function read(int $order, int $slot, int $account, ?int $page, mixed $revision): array|string
    {
        $file = $this->ownedFile($order,$slot);
        return $this->reader->readPurchase($file['file_path'],$file['current'],$account,$page,$revision);
    }

    public function search(int $order,int $slot,array $body): array
    {
        $file=$this->ownedFile($order,$slot);
        return $this->reader->searchPurchase($file['file_path'],$file['current'],$body);
    }

    public function export(int $order,int $slot,string $password): array
    {
        $file=$this->ownedFile($order,$slot);
        return $this->reader->exportPurchase($file['file_path'],$file['current'],$this->account,$password);
    }

    public function document(int $order, int $slot): array
    {
        $file = $this->ownedFile($order,$slot);
        if (NuSummaryReader::isPrivate($file['file_path'])) {
            throw new NuFailure(409,'SUMMARY_READER_ONLY','Open this protected summary in the latest NOUN Update reader.');
        }
        return $this->pdfs->open($file['file_path']);
    }
}
