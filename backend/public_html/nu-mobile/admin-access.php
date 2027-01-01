<?php
declare(strict_types=1);

function nu_mobile_admin_id(mixed $value): ?string
{
    if (!is_int($value) && !is_string($value)) return null;
    $id = trim((string)$value);
    return preg_match('/\A[1-9][0-9]*\z/', $id) === 1 ? $id : null;
}

function nu_mobile_central_admin_ids(): array
{
    $env = getenv('NU_MOBILE_ADMIN_ACCOUNT_IDS');
    if ($env !== false) {
        $values = explode(',', $env);
    } else {
        $config = __DIR__.'/mobile-admin.local.php';
        try {
            $values = is_file($config) ? require $config : [];
        } catch (Throwable) {
            error_log('[MOBILE ADMIN] Unable to read the local admin configuration.');
            return [];
        }
    }
    if (!is_array($values)) return [];
    return array_filter(array_map('nu_mobile_admin_id', $values), static fn($id) => $id !== null);
}

function nu_mobile_admin_page(int $status, string $title, string $message, array $links): never
{
    http_response_code($status);
    header('Content-Type: text/html; charset=utf-8');
    $escape = static fn(string $value): string => htmlspecialchars($value, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    ?><!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title><?= $escape($title) ?> | NOUN Update</title>
<style>
body{margin:0;background:#f4f7f2;color:#173a2a;font:16px system-ui,sans-serif}
main{max-width:32rem;margin:12vh auto;padding:1.5rem}
a{display:inline-block;margin:8px 12px 0 0;color:#005538;font-weight:600}
</style>
<main>
<h1><?= $escape($title) ?></h1>
<p><?= $escape($message) ?></p>
<?php foreach($links as $href=>$label): ?>
<a href="<?= $escape($href) ?>"><?= $escape($label) ?></a>
<?php endforeach; ?>
</main>
</html><?php
    exit;
}

function nu_mobile_require_central_admin(string $page): array
{
    $account = nu_current_account(true);
    $id = nu_mobile_admin_id($account['id'] ?? null);
    if ($id === null) {
        nu_mobile_admin_page(
            401, 'Sign in to Mobile App Management',
            'Use your NOUN Update Central Account or open Mobile App Management through Power Space.',
            [
                '/power-space/mobile-app-management.php' => 'Open in Power Space',
                '/account/login.php?return='.rawurlencode($page) => 'Sign in to your Central Account',
            ]
        );
    }
    if (!in_array($id, nu_mobile_central_admin_ids(), true)) {
        nu_mobile_admin_page(
            403, 'Mobile administrator access required',
            'Your Central Account ID is '.$id.'. A site owner can approve that ID for this page. Power Space administrators can open Mobile App Management from their dashboard.',
            ['/power-space/mobile-app-management.php' => 'Open Mobile App Management in Power Space']
        );
    }
    return $account;
}

/**
 * Verify against the existing Power Space database. A caller that renders the
 * legacy Power Space layout may request the same verified mysqli connection.
 * Existing callers do not need to supply the optional reference.
 */
function nu_mobile_require_power_space_admin(string $root, ?mysqli &$verifiedConnection = null): string
{
    $verifiedConnection = null;
    if (session_status() !== PHP_SESSION_ACTIVE) session_start();
    $username = $_SESSION['username'] ?? '';
    $username = is_string($username) ? trim($username) : '';
    $sessionId = nu_mobile_admin_id($_SESSION['admin_id'] ?? $_SESSION['admin']['id'] ?? null);
    $identity = $username !== '' ? $username : $sessionId;
    if ($identity === null) {
        if (in_array($_SERVER['REQUEST_METHOD'] ?? 'GET', ['GET', 'HEAD'], true)) {
            header('Location: /power-space/', true, 302);
            exit;
        }
        nu_mobile_admin_page(401, 'Sign in to Power Space',
            'Open Mobile App Management after signing in.', ['/power-space/' => 'Go to Power Space']);
    }

    try {
        $connection = $root.'/power-space/connection-string.php';
        if (!is_file($connection)) throw new RuntimeException('Missing Power Space connection.');
        require $connection;
        if (!(($conn ?? null) instanceof mysqli)) throw new RuntimeException('Invalid Power Space connection.');

        $stmt = $conn->prepare($username !== ''
            ? 'SELECT id FROM admin_login WHERE username=? LIMIT 1'
            : 'SELECT id FROM admin_login WHERE id=? LIMIT 1');
        if (!$stmt) throw new RuntimeException('Could not prepare verification.');
        $stmt->bind_param('s', $identity);
        if (!$stmt->execute()) throw new RuntimeException('Could not verify administrator.');
        $id = null;
        $stmt->bind_result($id);
        $adminId = $stmt->fetch() ? nu_mobile_admin_id($id) : null;
        $stmt->close();
    } catch (Throwable $e) {
        error_log('[MOBILE ADMIN] Power Space verification unavailable: '.get_class($e));
        nu_mobile_admin_page(503, 'Power Space verification unavailable',
            'The administrator database could not be reached. Reopen Power Space and try again.',
            ['/power-space/' => 'Go to Power Space']);
    }

    if ($adminId === null) {
        nu_mobile_admin_page(403, 'Power Space administrator access required',
            'Sign in again with the administrator account you use for Power Space.',
            ['/power-space/' => 'Go to Power Space']);
    }
    // Transfer the verified connection only after the administrator lookup succeeds.
    $verifiedConnection = $conn;
    return $adminId;
}

function nu_mobile_manager_csrf_token(?string $powerSpaceId): string
{
    if ($powerSpaceId === null) return nu_wallet_csrf_token('mobile-admin');

    $key = 'nu_mobile_power_space_admin_csrf';
    $stored = $_SESSION[$key] ?? [];
    if (($stored['id'] ?? null) !== $powerSpaceId || !is_string($stored['token'] ?? null)) {
        $_SESSION[$key] = ['id' => $powerSpaceId, 'token' => bin2hex(random_bytes(32))];
    }
    return $_SESSION[$key]['token'];
}

function nu_mobile_manager_verify_csrf(string $token, ?string $powerSpaceId): void
{
    if ($powerSpaceId === null) {
        nu_wallet_verify_csrf($token, 'mobile-admin');
        return;
    }
    if (!hash_equals(nu_mobile_manager_csrf_token($powerSpaceId), $token)) {
        throw new InvalidArgumentException('Reload Mobile App Management before saving changes.');
    }
}
