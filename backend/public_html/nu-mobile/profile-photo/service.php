<?php
declare(strict_types=1);

final class NuProfilePhotoError extends RuntimeException
{
    public function __construct(public readonly int $status, public readonly string $reason, string $message)
    {
        parent::__construct($message);
    }
}

final class NuProfilePhoto
{
    public const MAX_BYTES = 150000; // Strict upper bound: exactly 150 KB is rejected.
    private const SIZE = 400;
    private const FORMATS = [
        'image/jpeg' => IMAGETYPE_JPEG,
        'image/png' => IMAGETYPE_PNG,
        'image/webp' => IMAGETYPE_WEBP,
    ];

    public function __construct(private readonly PDO $pdo) {}

    public function revision(int $accountId): ?string
    {
        $stmt = $this->pdo->prepare('SELECT revision FROM nu_mobile_profile_photos WHERE account_id = ?');
        $stmt->execute([$accountId]);
        $revision = $stmt->fetchColumn();
        return is_string($revision) ? $revision : null;
    }

    public function get(int $accountId): ?array
    {
        $stmt = $this->pdo->prepare('SELECT revision, photo_jpeg FROM nu_mobile_profile_photos WHERE account_id = ?');
        $stmt->execute([$accountId]);
        return $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    /** Replace the JPEG and its cache identity together; no original is retained. */
    public function replace(int $accountId, string $bytes, string $media): string
    {
        $jpeg = self::normalise($bytes, $media);
        $revision = bin2hex(random_bytes(16));
        $stmt = $this->pdo->prepare('INSERT INTO nu_mobile_profile_photos (account_id, revision, photo_jpeg)
            VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE revision = VALUES(revision), photo_jpeg = VALUES(photo_jpeg)');
        $stmt->bindValue(1, $accountId, PDO::PARAM_INT);
        $stmt->bindValue(2, $revision, PDO::PARAM_STR);
        $stmt->bindValue(3, $jpeg, PDO::PARAM_LOB);
        $stmt->execute();
        return $revision;
    }

    public function remove(int $accountId): void
    {
        $this->pdo->prepare('DELETE FROM nu_mobile_profile_photos WHERE account_id = ?')->execute([$accountId]);
    }

    public static function normalise(string $bytes, string $media): string
    {
        if (strlen($bytes) >= self::MAX_BYTES) {
            throw new NuProfilePhotoError(413, 'PHOTO_TOO_LARGE', 'Your photo must be smaller than 150 KB.');
        }
        if (!isset(self::FORMATS[$media])) {
            throw new NuProfilePhotoError(415, 'PHOTO_FORMAT', 'Choose a JPEG, PNG or WebP photo.');
        }
        // Validate the encoded header and constrain allocation before decoding.
        $info = @getimagesizefromstring($bytes);
        if (!$info || $info[2] !== self::FORMATS[$media] || $info[0] < 1 || $info[0] !== $info[1] || $info[0] > 800) {
            throw new NuProfilePhotoError(422, 'PHOTO_INVALID', 'Select a valid square photo and try again.');
        }
        if (!function_exists('imagecreatefromstring') || !function_exists('imagejpeg')) {
            throw new NuProfilePhotoError(503, 'PHOTO_UNAVAILABLE', 'Photo uploads are temporarily unavailable.');
        }
        $image = @imagecreatefromstring($bytes);
        if (!$image) {
            throw new NuProfilePhotoError(422, 'PHOTO_INVALID', 'This photo could not be read. Pick a different one.');
        }
        $output = imagecreatetruecolor(self::SIZE, self::SIZE);
        if (!$output) throw new RuntimeException('Photo canvas could not be allocated.');
        imagefill($output, 0, 0, imagecolorallocate($output, 245, 252, 248));
        if (!imagecopyresampled($output, $image, 0, 0, 0, 0, self::SIZE, self::SIZE, $info[0], $info[1])) {
            throw new RuntimeException('Photo could not be resized.');
        }
        // Writing fresh JPEG pixels also removes EXIF, GPS and any trailing data.
        foreach ([89, 83, 76, 67, 58, 45] as $quality) {
            ob_start();
            try { $ok = imagejpeg($output, null, $quality); }
            finally { $jpeg = ob_get_clean(); }
            if ($ok && is_string($jpeg) && strlen($jpeg) > 0 && strlen($jpeg) <= 140000) return $jpeg;
        }
        throw new NuProfilePhotoError(422, 'PHOTO_COMPRESS', 'This photo could not be compressed. Pick a different one.');
    }
}
