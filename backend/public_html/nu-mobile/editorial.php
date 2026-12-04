<?php
declare(strict_types=1);

require_once __DIR__.'/content.php';

final class NuMobileEditorial
{
    public const CHANNELS = [
        'announcements' => 'Announcement Posts',
        'exams' => 'Exam Posts',
    ];

    public function __construct(private PDO $db, private string $siteUrl)
    {
    }

    public function recent(): array
    {
        return $this->db->query(
            'SELECT * FROM nu_mobile_editorial_posts ORDER BY updated_at DESC, id DESC LIMIT 75'
        )->fetchAll(PDO::FETCH_ASSOC);
    }

    public function read(string $channel, int $page, ?int $id): ?array
    {
        if (!isset(self::CHANNELS[$channel])) {
            return null;
        }
        $page = max(1, min(10000, $page));
        $where = "channel=? AND published_at<=UTC_TIMESTAMP()
            AND LOWER(title) NOT REGEXP '(^|[^[:alnum:]])pas([^[:alnum:]]|$)'";

        if ($id !== null) {
            $stmt = $this->db->prepare("SELECT * FROM nu_mobile_editorial_posts WHERE $where AND id=?");
            $stmt->execute([$channel, $id]);
            $row = $stmt->fetch(PDO::FETCH_ASSOC);
            return $row ? $this->article($row, true) : null;
        }

        $offset = ($page - 1) * 20;
        $stmt = $this->db->prepare("SELECT * FROM nu_mobile_editorial_posts
            WHERE $where ORDER BY published_at DESC, id DESC LIMIT 21 OFFSET $offset");
        $stmt->execute([$channel]);
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
        return [
            'items' => array_map(fn(array $row) => $this->article($row, false), array_slice($rows, 0, 20)),
            'page' => $page,
            'has_more' => count($rows) > 20,
        ];
    }

    private function article(array $row, bool $detail): array
    {
        $article = [
            'id' => (int)$row['id'],
            'category' => $row['channel'],
            'title' => $row['title'],
            'excerpt' => mb_substr($row['body'], 0, 200),
            'image_url' => $row['image_url'],
            'published_at' => str_replace(' ', 'T', $row['published_at']).'Z',
        ];
        if (!$detail) {
            return $article;
        }

        $blocks = [];
        foreach (preg_split('/\R\s*\R/u', $row['body']) ?: [] as $part) {
            if (trim($part) !== '') {
                $blocks[] = ['type' => 'paragraph', 'text' => $part];
            }
        }
        if ($row['source_url']) {
            $blocks[] = [
                'type' => 'paragraph',
                'text' => 'Read the source',
                'runs' => [['text' => 'Read the source', 'href' => $row['source_url']]],
            ];
        }
        return $article + ['content_text' => $row['body'], 'body_blocks' => $blocks];
    }

    /** Save under the dashboard's transaction so the post and its audit commit together. */
    public function save(
        int $id,
        int $revision,
        string $channel,
        string $title,
        string $body,
        ?string $source,
        ?string $image,
        bool $publish,
    ): array {
        $title = trim($title);
        $body = trim($body);
        if (!$this->db->inTransaction()) {
            throw new LogicException('Use the mobile administration transaction.');
        }
        if (!isset(self::CHANNELS[$channel])) {
            throw new InvalidArgumentException('Choose a post section.');
        }
        if ($id < 0 || $revision < 0 || ($id === 0 && $revision !== 0)) {
            throw new InvalidArgumentException('Reload the post editor.');
        }
        if ($title === '' || $body === '' || mb_strlen($title) > 180 || mb_strlen($body) > 12000) {
            throw new InvalidArgumentException('Enter a title and post within the stated limits.');
        }
        if (nu_pas_label($title)) {
            throw new InvalidArgumentException('Choose a topic available in the mobile app.');
        }
        if ($source !== null && (nu_post_href($source) === null || strlen($source) > 2048
            || !str_starts_with(strtolower($source), 'https://'))) {
            throw new InvalidArgumentException('Enter a valid HTTPS source link.');
        }
        $imageUrl = $image === null ? null : nu_post_image($image, $this->siteUrl);
        if ($image !== null && ($imageUrl === null || strlen($imageUrl) > 1024)) {
            throw new InvalidArgumentException('Enter an image path or URL on the NOUN Update website.');
        }

        $old = [];
        if ($id) {
            $stmt = $this->db->prepare('SELECT * FROM nu_mobile_editorial_posts WHERE id=? FOR UPDATE');
            $stmt->execute([$id]);
            $old = $stmt->fetch(PDO::FETCH_ASSOC) ?: [];
            if (!$old || (int)$old['revision'] !== $revision) {
                throw new InvalidArgumentException('This post has changed. Reload the dashboard and try again.');
            }
        }

        $new = [
            'channel' => $channel,
            'title' => $title,
            'body' => $body,
            'source_url' => $source,
            'image_url' => $imageUrl,
            'published_at' => $publish ? ($old['published_at'] ?? gmdate('Y-m-d H:i:s')) : null,
            'revision' => $revision + 1,
        ];
        if ($id) {
            $sql = 'UPDATE nu_mobile_editorial_posts SET channel=?,title=?,body=?,source_url=?,image_url=?,
                published_at=?,revision=?,updated_at=UTC_TIMESTAMP() WHERE id=?';
            $this->db->prepare($sql)->execute([...array_values($new), $id]);
        } else {
            $sql = 'INSERT INTO nu_mobile_editorial_posts
                (channel,title,body,source_url,image_url,published_at,revision,updated_at)
                VALUES(?,?,?,?,?,?,?,UTC_TIMESTAMP())';
            $this->db->prepare($sql)->execute(array_values($new));
            $id = (int)$this->db->lastInsertId();
        }
        return [$old, $new + ['id' => $id]];
    }
}
