<?php

declare(strict_types=1);

require __DIR__ . '/../src/Utils/Response.php';
require __DIR__ . '/../src/Utils/Validator.php';
require __DIR__ . '/../src/Utils/TokenGenerator.php';
require __DIR__ . '/../src/Repositories/UserRepository.php';
require __DIR__ . '/../src/Repositories/SessionRepository.php';
require __DIR__ . '/../src/Services/AuthService.php';
require __DIR__ . '/../src/Middleware/AuthMiddleware.php';
require __DIR__ . '/../src/Controllers/AuthController.php';
require __DIR__ . '/../src/Controllers/ProfileController.php';

use LeafItToMe\Controllers\AuthController;
use LeafItToMe\Controllers\ProfileController;
use LeafItToMe\Middleware\AuthMiddleware;
use LeafItToMe\Repositories\SessionRepositoryInterface;
use LeafItToMe\Repositories\UserRepositoryInterface;
use LeafItToMe\Services\AuthService;
use LeafItToMe\Utils\HttpException;
use LeafItToMe\Utils\TokenGenerator;

final class InMemoryUserRepository implements UserRepositoryInterface
{
    /** @var array<string, array> */
    public array $rows = [];

    public function findActiveByEmail(string $email): ?array
    {
        foreach ($this->rows as $row) {
            if (($row['deleted_at'] ?? null) === null && strcasecmp($row['email'], $email) === 0) {
                return $row;
            }
        }
        return null;
    }

    public function findActiveById(string $idPengguna): ?array
    {
        $row = $this->rows[$idPengguna] ?? null;
        if ($row === null || ($row['deleted_at'] ?? null) !== null) {
            return null;
        }
        return $row;
    }

    public function emailExistsForOtherActiveUser(string $email, string $excludeUserId): bool
    {
        foreach ($this->rows as $id => $row) {
            if ($id !== $excludeUserId && ($row['deleted_at'] ?? null) === null && strcasecmp($row['email'], $email) === 0) {
                return true;
            }
        }
        return false;
    }

    public function create(array $user): void
    {
        $user['deleted_at'] = null;
        $this->rows[$user['id_pengguna']] = $user;
    }

    public function updateProfile(
        string $idPengguna,
        string $nama,
        string $email,
        ?string $noTelepon,
        ?string $fotoProfil,
        string $updatedAt
    ): ?array {
        if (!isset($this->rows[$idPengguna]) || ($this->rows[$idPengguna]['deleted_at'] ?? null) !== null) {
            return null;
        }
        $this->rows[$idPengguna]['nama'] = $nama;
        $this->rows[$idPengguna]['email'] = $email;
        $this->rows[$idPengguna]['no_telepon'] = $noTelepon;
        $this->rows[$idPengguna]['foto_profil'] = $fotoProfil;
        $this->rows[$idPengguna]['updated_at'] = $updatedAt;
        return $this->rows[$idPengguna];
    }

    public function updatePasswordHash(
        string $idPengguna,
        string $passwordHash,
        string $updatedAt
    ): bool {
        if (!isset($this->rows[$idPengguna]) || ($this->rows[$idPengguna]['deleted_at'] ?? null) !== null) {
            return false;
        }
        $this->rows[$idPengguna]['password_hash'] = $passwordHash;
        $this->rows[$idPengguna]['updated_at'] = $updatedAt;
        return true;
    }
}

final class InMemorySessionRepository implements SessionRepositoryInterface
{
    /** @var array<string, array> */
    public array $sessions = [];

    /** @var array<int, array> */
    public array $attempts = [];

    public function createSession(array $session): void
    {
        $session['revoked_at'] = null;
        $this->sessions[$session['token_hash']] = $session;
    }

    public function findByTokenHash(string $tokenHash): ?array
    {
        return $this->sessions[$tokenHash] ?? null;
    }

    public function touchLastUsed(string $idSession, string $timestamp): void
    {
        foreach ($this->sessions as &$session) {
            if ($session['id_session'] === $idSession) {
                $session['last_used_at'] = $timestamp;
            }
        }
    }

    public function revokeByTokenHash(string $tokenHash, string $revokedAt): bool
    {
        if (!isset($this->sessions[$tokenHash]) || $this->sessions[$tokenHash]['revoked_at'] !== null) {
            return false;
        }
        $this->sessions[$tokenHash]['revoked_at'] = $revokedAt;
        return true;
    }

    public function countRecentFailedLogins(string $identifier, string $ipAddress, string $since): int
    {
        $count = 0;
        foreach ($this->attempts as $attempt) {
            if (
                $attempt['identifier'] === $identifier
                && $attempt['ip_address'] === $ipAddress
                && $attempt['attempted_at'] >= $since
            ) {
                $count++;
            }
        }
        return $count;
    }

    public function recordFailedLogin(string $identifier, string $ipAddress, string $attemptedAt): void
    {
        $this->attempts[] = [
            'identifier' => $identifier,
            'ip_address' => $ipAddress,
            'attempted_at' => $attemptedAt,
        ];
    }

    public function clearFailedLogins(string $identifier, string $ipAddress): void
    {
        $this->attempts = array_values(array_filter(
            $this->attempts,
            static fn(array $a): bool => !($a['identifier'] === $identifier && $a['ip_address'] === $ipAddress)
        ));
    }
}

function assertTrue(bool $condition, string $message): void
{
    if (!$condition) {
        fwrite(STDERR, "FAILED: $message\n");
        exit(1);
    }
}

function assertHttpStatus(int $expectedStatus, callable $fn, string $label): void
{
    try {
        $fn();
        fwrite(STDERR, "FAILED ($label): expected HttpException $expectedStatus, none thrown\n");
        exit(1);
    } catch (HttpException $e) {
        assertTrue(
            $e->statusCode === $expectedStatus,
            "$label: expected status $expectedStatus, got {$e->statusCode} ({$e->getMessage()})"
        );
    }
}

$users = new InMemoryUserRepository();
$sessions = new InMemorySessionRepository();
$authService = new AuthService($users, $sessions, 3600, 'test-pepper');
$middleware = new AuthMiddleware($authService);
$authController = new AuthController($authService);
$profileController = new ProfileController($users, $authService);

// 1. Register berhasil
[$status, $regA] = $authController->register([
    'nama' => 'Petani Bayu',
    'email' => 'bayu@example.com',
    'password' => 'Rahasia123',
]);
assertTrue($status === 201, 'Register status 201');
assertTrue(isset($regA['access_token']) && TokenGenerator::isValidTokenFormat($regA['access_token']), 'Access token 64-hex issued');
assertTrue(!isset($regA['user']['password']) && !isset($regA['user']['password_hash']), 'No password leaked in register response');
assertTrue(count($sessions->sessions) === 1, 'Session stored in user_sessions');
$storedHash = array_key_first($sessions->sessions);
assertTrue($storedHash !== $regA['access_token'], 'Plaintext token is NOT stored in DB');

// 2. Register email duplikat
assertHttpStatus(409, fn() => $authController->register([
    'nama' => 'Bayu Dua',
    'email' => 'BAYU@example.com',
    'password' => 'Rahasia123',
]), 'Duplicate email');

// 3. Register input tidak valid
assertHttpStatus(422, fn() => $authController->register([
    'nama' => 'Ab',
    'email' => 'invalid-email',
    'password' => 'short',
]), 'Invalid register input');
assertHttpStatus(422, fn() => $authController->register([
    'nama' => 'Petani Valid',
    'email' => 'valid@example.com',
    'password' => 'hanyaHuruf',
]), 'Password without digit');

// 4. Login berhasil
[$loginStatus, $loginA] = $authController->login([
    'email' => 'bayu@example.com',
    'password' => 'Rahasia123',
], '127.0.0.1');
assertTrue($loginStatus === 200, 'Login status 200');
$tokenA = $loginA['access_token'];

// 5. Login password salah & email tidak terdaftar
try {
    $authController->login([
        'email' => 'bayu@example.com',
        'password' => 'Salah1234',
    ], '127.0.0.1');
    assertTrue(false, 'Wrong password should throw');
} catch (HttpException $e) {
    assertTrue($e->statusCode === 401, 'Wrong password status 401');
    assertTrue($e->getMessage() === 'Email atau kata sandi salah.', 'Wrong password message');
}

try {
    $authController->login([
        'email' => 'unknown@example.com',
        'password' => 'Rahasia123',
    ], '127.0.0.1');
    assertTrue(false, 'Unregistered email should throw');
} catch (HttpException $e) {
    assertTrue($e->statusCode === 401, 'Unregistered email status 401');
    assertTrue(
        $e->getMessage() === 'Email belum terdaftar. Silakan buat akun terlebih dahulu.',
        'Unregistered email message'
    );
}

// 6. Rate limiting setelah 5 kali gagal
for ($i = 0; $i < 4; $i++) {
    assertHttpStatus(401, fn() => $authController->login([
        'email' => 'bayu@example.com',
        'password' => 'Salah1234',
    ], '127.0.0.1'), "Wrong password attempt $i");
}
assertHttpStatus(429, fn() => $authController->login([
    'email' => 'bayu@example.com',
    'password' => 'Rahasia123',
], '127.0.0.1'), 'Rate limited after 5 failures');

// 7. Akses tanpa token & token tidak valid
assertHttpStatus(401, fn() => $middleware->authenticate(null), 'Missing token');
assertHttpStatus(401, fn() => $middleware->authenticate('Basic abc'), 'Non-Bearer header');
assertHttpStatus(401, fn() => $middleware->authenticate('Bearer not-a-valid-token'), 'Malformed token');
assertHttpStatus(401, fn() => $middleware->authenticate('Bearer ' . str_repeat('a', 64)), 'Unknown token');

// 8. Akses dengan token valid -> /api/auth/me & GET /api/profile
$authContext = $middleware->authenticate('Bearer ' . $tokenA);
[$meStatus, $meRes] = $authController->me($authContext['user']);
assertTrue($meStatus === 200 && $meRes['user']['email'] === 'bayu@example.com', 'GET /api/auth/me ok');

[$profStatus, $profRes] = $profileController->show($authContext['user']);
assertTrue($profStatus === 200 && $profRes['user']['nama'] === 'Petani Bayu', 'GET /api/profile ok');

// 9. PUT /api/profile berhasil & isolasi akun
[$regBStatus, $regB] = $authController->register([
    'nama' => 'Petani Anval',
    'email' => 'anval@example.com',
    'password' => 'AnvalPass1',
]);
assertTrue($regBStatus === 201, 'Register user B');

assertHttpStatus(422, fn() => $profileController->update($authContext['user'], [
    'id_pengguna' => $regB['user']['id_pengguna'],
    'nama' => 'Hack',
]), 'Reject id_pengguna modification');

assertHttpStatus(409, fn() => $profileController->update($authContext['user'], [
    'email' => 'anval@example.com',
]), 'Reject email owned by another user');

[$updStatus, $updRes] = $profileController->update($authContext['user'], [
    'nama' => 'Petani Bayu Terbarui',
    'no_telepon' => '08123456789',
]);
assertTrue($updStatus === 200 && $updRes['user']['nama'] === 'Petani Bayu Terbarui', 'PUT /api/profile ok');
assertTrue($users->findActiveById($regB['user']['id_pengguna'])['nama'] === 'Petani Anval', 'User B unaffected');

// 10. Token expired
$tokenAHash = TokenGenerator::hashToken($tokenA, 'test-pepper');
$sessions->sessions[$tokenAHash]['expires_at'] = gmdate('Y-m-d H:i:s', time() - 60);
assertHttpStatus(401, fn() => $middleware->authenticate('Bearer ' . $tokenA), 'Expired token rejected');

// Restore expiry for logout test
$sessions->sessions[$tokenAHash]['expires_at'] = gmdate('Y-m-d H:i:s', time() + 3600);

// 11. Logout & akses token yang sudah dicabut
$authForLogout = $middleware->authenticate('Bearer ' . $tokenA);
[$outStatus] = $authController->logout($authForLogout['token']);
assertTrue($outStatus === 200, 'Logout 200');
assertHttpStatus(401, fn() => $middleware->authenticate('Bearer ' . $tokenA), 'Revoked token rejected');

echo "ALL_PHP_AUTH_PROFILE_TESTS_PASSED (13/13 scenarios)\n";
