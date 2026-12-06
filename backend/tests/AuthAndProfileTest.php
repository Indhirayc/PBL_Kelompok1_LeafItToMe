<?php

declare(strict_types=1);

require __DIR__ . '/../src/Utils/Response.php';
require __DIR__ . '/../src/Utils/Validator.php';
require __DIR__ . '/../src/Utils/TokenGenerator.php';
require __DIR__ . '/../src/Repositories/UserRepository.php';
require __DIR__ . '/../src/Repositories/SessionRepository.php';
require __DIR__ . '/../src/Services/AuthService.php';
require __DIR__ . '/../src/Services/CloudinaryService.php';
require __DIR__ . '/../src/Services/PhotoStorageService.php';
require __DIR__ . '/../src/Middleware/AuthMiddleware.php';
require __DIR__ . '/../src/Controllers/AuthController.php';
require __DIR__ . '/../src/Controllers/ProfileController.php';

use LeafItToMe\Controllers\AuthController;
use LeafItToMe\Controllers\ProfileController;
use LeafItToMe\Middleware\AuthMiddleware;
use LeafItToMe\Repositories\SessionRepositoryInterface;
use LeafItToMe\Repositories\UserRepositoryInterface;
use LeafItToMe\Services\AuthService;
use LeafItToMe\Services\CloudinaryService;
use LeafItToMe\Services\PhotoStorageService;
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
        if ($fotoProfil === null) {
            $this->rows[$idPengguna]['foto_profil_public_id'] = null;
        }
        $this->rows[$idPengguna]['updated_at'] = $updatedAt;
        return $this->rows[$idPengguna];
    }

    public function updateProfilePhoto(
        string $idPengguna,
        ?string $fotoProfil,
        ?string $fotoProfilPublicId,
        string $updatedAt
    ): ?array {
        if (!isset($this->rows[$idPengguna]) || ($this->rows[$idPengguna]['deleted_at'] ?? null) !== null) {
            return null;
        }
        $this->rows[$idPengguna]['foto_profil'] = $fotoProfil;
        $this->rows[$idPengguna]['foto_profil_public_id'] = $fotoProfilPublicId;
        $this->rows[$idPengguna]['updated_at'] = $updatedAt;
        return $this->rows[$idPengguna];
    }

    public function updateTutorialCompleted(
        string $idPengguna,
        string $completedAt,
        string $updatedAt
    ): ?array {
        if (!isset($this->rows[$idPengguna]) || ($this->rows[$idPengguna]['deleted_at'] ?? null) !== null) {
            return null;
        }
        $this->rows[$idPengguna]['tutorial_completed_at'] ??= $completedAt;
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

// 12. Profile photo upload, replacement, failure preservation, delete & user isolation
$tempDir = sys_get_temp_dir() . DIRECTORY_SEPARATOR . 'leafittome_profile_test_' . bin2hex(random_bytes(4));
mkdir($tempDir, 0777, true);
$validPng = $tempDir . DIRECTORY_SEPARATOR . 'avatar.png';
// Minimal valid 1x1 PNG
file_put_contents($validPng, base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='));
$invalidTxt = $tempDir . DIRECTORY_SEPARATOR . 'not_image.txt';
file_put_contents($invalidTxt, 'hello world');

$cloudinaryCalls = [];
$shouldFailUpload = false;
$uploadCounter = 0;
$mockCloudinary = new CloudinaryService(
    cloudName: 'demo_cloud',
    apiKey: 'demo_key',
    apiSecret: 'demo_secret',
    httpTransport: function (string $url, array $postFields) use (&$cloudinaryCalls, &$shouldFailUpload, &$uploadCounter): array {
        $cloudinaryCalls[] = ['url' => $url, 'fields' => $postFields];
        if (str_ends_with($url, '/image/upload')) {
            if ($shouldFailUpload) {
                throw new HttpException(502, 'Simulasi upload gagal.');
            }
            $uploadCounter++;
            $publicId = $postFields['folder'] . '/' . $postFields['public_id'];
            return [
                'public_id' => $publicId,
                'secure_url' => "https://res.cloudinary.com/demo_cloud/image/upload/v{$uploadCounter}/{$publicId}.png",
                'format' => 'png',
            ];
        }
        if (str_ends_with($url, '/image/destroy')) {
            return ['result' => 'ok'];
        }
        return [];
    }
);
$photoStorage = new PhotoStorageService($tempDir);
$profilePhotoController = new ProfileController($users, $authService, $mockCloudinary, $photoStorage);

$userBId = $regB['user']['id_pengguna'];
$userB = $users->findActiveById($userBId);
assertTrue($userB !== null, 'User B exists for photo tests');

// 12a. Upload foto profil berhasil
[$up1Status, $up1Res] = $profilePhotoController->uploadPhoto($userB, [
    'photo' => [
        'error' => UPLOAD_ERR_OK,
        'tmp_name' => $validPng,
        'size' => filesize($validPng),
    ],
]);
assertTrue($up1Status === 200, 'Upload profile photo 200');
$firstUrl = $up1Res['user']['foto_profil'];
$firstPublicId = $up1Res['foto_profil_public_id'];
assertTrue(str_starts_with($firstUrl, 'https://res.cloudinary.com/demo_cloud/image/upload/'), 'Persistent HTTPS URL saved');
assertTrue(str_starts_with($firstPublicId, 'leafittome/profiles/' . $userBId . '/'), 'Public ID isolated per user');

// 12b. Upload file non-gambar ditolak (422) dan foto lama tetap utuh
assertHttpStatus(422, fn() => $profilePhotoController->uploadPhoto($userB, [
    'photo' => [
        'error' => UPLOAD_ERR_OK,
        'tmp_name' => $invalidTxt,
        'size' => filesize($invalidTxt),
    ],
]), 'Reject non-image file');
assertTrue($users->findActiveById($userBId)['foto_profil'] === $firstUrl, 'Old photo preserved after invalid MIME');

// 12c. Upload gagal di Cloudinary mempertahankan foto lama & tidak menghapus asset lama
$shouldFailUpload = true;
assertHttpStatus(502, fn() => $profilePhotoController->uploadPhoto($userB, [
    'photo' => [
        'error' => UPLOAD_ERR_OK,
        'tmp_name' => $validPng,
        'size' => filesize($validPng),
    ],
]), 'Cloudinary upload failure propagates 502');
assertTrue($users->findActiveById($userBId)['foto_profil'] === $firstUrl, 'Old photo URL preserved on upload failure');
assertTrue($users->findActiveById($userBId)['foto_profil_public_id'] === $firstPublicId, 'Old public_id preserved on upload failure');

// 12d. Penggantian foto berhasil -> DB diperbarui & asset lama milik user dihapus
$shouldFailUpload = false;
$cloudinaryCalls = [];
[$up2Status, $up2Res] = $profilePhotoController->uploadPhoto($userB, [
    'photo' => [
        'error' => UPLOAD_ERR_OK,
        'tmp_name' => $validPng,
        'size' => filesize($validPng),
    ],
]);
assertTrue($up2Status === 200, 'Replace profile photo 200');
$secondUrl = $up2Res['user']['foto_profil'];
$secondPublicId = $up2Res['foto_profil_public_id'];
assertTrue($secondUrl !== $firstUrl, 'New photo URL saved');
$destroyCalls = array_values(array_filter($cloudinaryCalls, fn($c) => str_ends_with($c['url'], '/image/destroy')));
assertTrue(count($destroyCalls) === 1 && $destroyCalls[0]['fields']['public_id'] === $firstPublicId, 'Old owned asset destroyed after replacement');

// 12e. Isolasi antar pengguna: user A tidak bisa menghapus asset milik user B maupun asset scan
$cloudinaryCalls = [];
$userAId = (string) $users->findActiveByEmail('bayu@example.com')['id_pengguna'];
assertTrue($mockCloudinary->destroyProfilePhotoIfOwned($userAId, $secondPublicId) === false, 'User A cannot destroy User B profile asset');
assertTrue($mockCloudinary->destroyProfilePhotoIfOwned($userAId, 'leafittome/scans/' . $userAId . '/scan_1') === false, 'Cannot destroy scan asset via profile destroy');
assertTrue(count($cloudinaryCalls) === 0, 'No Cloudinary destroy HTTP call made for unowned asset');

// 12f. Hapus foto profil mengosongkan referensi di DB & menghapus asset milik user
[$delStatus, $delRes] = $profilePhotoController->deletePhoto($userB);
assertTrue($delStatus === 200, 'Delete profile photo 200');
assertTrue($delRes['user']['foto_profil'] === '', 'foto_profil cleared in response');
assertTrue(($users->findActiveById($userBId)['foto_profil'] ?? null) === null, 'foto_profil cleared in DB');
assertTrue(($users->findActiveById($userBId)['foto_profil_public_id'] ?? null) === null, 'foto_profil_public_id cleared in DB');
$destroyCallsAfterDel = array_values(array_filter($cloudinaryCalls, fn($c) => str_ends_with($c['url'], '/image/destroy')));
assertTrue(count($destroyCallsAfterDel) === 1 && $destroyCallsAfterDel[0]['fields']['public_id'] === $secondPublicId, 'Owned asset destroyed on delete');

// 12g. Tutorial completion per akun: awalnya false -> PUT /api/profile tutorial_completed=true -> true pada me() dan show()
assertTrue($delRes['user']['tutorial_completed'] === false, 'Initial tutorial_completed is false');
[$tutStatus, $tutRes] = $profilePhotoController->update($userB, ['tutorial_completed' => true]);
assertTrue($tutStatus === 200 && $tutRes['user']['tutorial_completed'] === true, 'PUT /api/profile sets tutorial_completed true');
[$showBStatus, $showBRes] = $profilePhotoController->show($userB);
assertTrue($showBStatus === 200 && $showBRes['user']['tutorial_completed'] === true, 'GET /api/profile retains tutorial_completed true');
assertTrue(($users->findActiveById($userAId)['tutorial_completed_at'] ?? null) === null, 'Other user tutorial_completed_at remains null');

@unlink($validPng);
@unlink($invalidTxt);
@rmdir($tempDir);

echo "ALL_PHP_AUTH_PROFILE_TESTS_PASSED (20/20 scenarios)\n";
