<?php
declare(strict_types=1);

require_once __DIR__.'/core.php';

/** Native forms delegate to the same identity, mailer and session policy as the website. */
function nu_mobile_account_form(PDO $pdo,string $route,array $body): array
{
    $identifier=$body['email']??null;
    $password=$body['password']??null;
    if ($route==='/auth/reset-request') {
        if (!is_string($identifier) || trim($identifier)==='' || strlen($identifier)>191) {
            throw new NuFailure(422,'ACCOUNT_IDENTIFIER','Enter the email or matric number on your NOUN Update account.');
        }
        nu_auth_request_password_reset(trim($identifier));
        return ['message'=>'If the account exists, NOUN Update will email its password reset link.'];
    }
    if (!is_string($password) || strlen($password)<8 || strlen($password)>72) {
        throw new NuFailure(422,'ACCOUNT_PASSWORD','Choose a password with at least eight characters and at most 72 bytes.');
    }
    if ($route==='/auth/reset-finish') {
        $token=$body['token']??null;
        if (!is_string($token) || !preg_match('/\A[a-f0-9]{64}\z/D',$token)) {
            throw new NuFailure(422,'ACCOUNT_RESET_LINK','Paste the full NOUN Update reset link from your email.');
        }
        try {
            nu_auth_reset_password($token,$password);
        } catch (RuntimeException $error) {
            throw new NuFailure(422,'ACCOUNT_RESET_FAILED','The reset link could not be used. Request a fresh email and try again.');
        }
        return ['message'=>'Your Central Account password was changed. Sign in with the new password.'];
    }

    $name=$body['name']??null;
    if (!is_string($identifier) || strlen($identifier)>191 || !filter_var(trim($identifier),FILTER_VALIDATE_EMAIL)
        || !is_string($name) || trim($name)==='' || mb_strlen(trim($name),'UTF-8')>120) {
        throw new NuFailure(422,'ACCOUNT_SIGNUP','Enter your name and a valid email address.');
    }
    // Reuse the existing audit store with a dedicated, IP-scoped signup key.
    // Successful audit flags keep this separate from the failed-login throttle.
    $throttle='mobile-signup:'.nu_auth_ip();
    $hash=nu_auth_identifier_hash($throttle);
    $lock=$pdo->prepare('SELECT GET_LOCK(?,3)');
    $lockKey='nu_signup_'.substr(hash('sha256',$throttle),0,42);
    $lock->execute([$lockKey]);
    if ((int)$lock->fetchColumn()!==1) {
        throw new NuFailure(429,'ACCOUNT_SIGNUP_BUSY','Try creating your account again in a moment.');
    }
    $lock->closeCursor();
    try {
        $count=$pdo->prepare('SELECT COUNT(*) FROM nu_auth_login_attempts
            WHERE identifier_hash=? AND attempted_at>=NOW()-INTERVAL 15 MINUTE');
        $count->execute([$hash]);
        if ((int)$count->fetchColumn()>=8) {
            throw new NuFailure(429,'ACCOUNT_SIGNUP_LIMIT','Please wait a few minutes before trying to create another account.');
        }
        nu_auth_record_attempt($pdo,$throttle,true);
        try {
            nu_auth_register(trim($identifier),$password,trim($name));
        } catch (InvalidArgumentException $error) {
            throw new NuFailure(422,'ACCOUNT_SIGNUP','Check your name, email address and password.');
        } catch (RuntimeException $error) {
            if (stripos($error->getMessage(),'already exists')!==false) {
                throw new NuFailure(409,'ACCOUNT_EXISTS','This email already has a Central Account. Sign in or use Forgot password.');
            }
            throw $error;
        }
        return ['message'=>'Your NOUN Update account is ready. Sign in with the email and password you created.'];
    } finally {
        try {
            $release=$pdo->prepare('SELECT RELEASE_LOCK(?)');
            $release->execute([$lockKey]);
            $release->closeCursor();
        } catch (PDOException $error) {
            error_log('[MOBILE AUTH] Signup lock release failed: '.$error->getCode());
        }
    }
}
