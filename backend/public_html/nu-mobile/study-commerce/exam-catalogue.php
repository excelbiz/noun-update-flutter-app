<?php
declare(strict_types=1);

require_once __DIR__.'/summary-reader.php';

/** The same catalogue used by checkout, the reader, and Power Space. */
final class NuExamSummaryCatalogue
{
    private ?PDO $pdo = null;
    private ?array $storageColumns = null;

    public function __construct(private readonly array $config) {}

    public function connection(): PDO
    {
        return $this->pdo ??= nu_connect($this->config['content_db']);
    }

    public function storageColumns(): array
    {
        return $this->storageColumns ??= $this->connection()->query("SELECT COLUMN_NAME FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='files' AND COLUMN_NAME IN ('storage_type','security_level')")
            ->fetchAll(PDO::FETCH_COLUMN);
    }

    private function select(): string
    {
        $columns = $this->storageColumns();
        return 'SELECT id,name,price,file_path'
            .(in_array('storage_type',$columns,true) ? ',storage_type' : '')
            .(in_array('security_level',$columns,true) ? ',security_level' : '').' FROM files';
    }

    /** @return array<int,array> Rows keyed by the existing product ID. */
    public function rows(array $ids): array
    {
        if (!$ids) return [];
        $rows = [];
        foreach (array_chunk(array_values(array_unique($ids)), 150) as $batch) {
            $stmt = $this->connection()->prepare($this->select().' WHERE id IN ('.implode(',',array_fill(0,count($batch),'?')).') ORDER BY id');
            $stmt->execute($batch);
            foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $row) $rows[(int)$row['id']] = $row;
        }
        ksort($rows);
        return $rows;
    }

    public function search(string $query): array
    {
        if (ctype_digit($query)) return $this->rows([(int)$query]);
        if ($query==='') return [];
        $stmt = $this->connection()->prepare($this->select()." WHERE name LIKE ? ESCAPE '!' ORDER BY name,id LIMIT 25");
        $stmt->execute(['%'.strtr($query,['!'=>'!!','%'=>'!%','_'=>'!_']).'%']);
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }

    public function checkoutSource(array $row): string
    {
        if (NuSummaryReader::protectedRecord($row)) return (new NuSummaryReader($this->config))->catalogueSource((string)$row['file_path']);
        return (string)($this->config['exam_summary_local_files'][(int)$row['id']] ?? $row['file_path']);
    }

    /** Use the current protected master for the same proven purchase. */
    public function purchasedSource(array $snapshot, ?array $current): string
    {
        $path = (string)($snapshot['file_path'] ?? '');
        $saved = NuSummaryReader::reference($path);
        if ($saved!==null) return $saved;
        if ($current!==null && NuSummaryReader::protectedRecord($current)) {
            return $this->checkoutSource($current);
        }
        return NuSummaryReader::protectedRecord($snapshot) ? (new NuSummaryReader($this->config))->catalogueSource($path) : $path;
    }

    public function purchasedRows(array $ids): array
    {
        try {
            return $this->rows($ids);
        } catch (RuntimeException $error) {
            error_log('[MOBILE SUMMARY] Unable to read the current catalogue for an existing purchase: '.get_class($error));
            return [];
        }
    }
}
