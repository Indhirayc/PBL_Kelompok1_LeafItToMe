<?php

declare(strict_types=1);

// Configure test database environment before loading database.php
putenv('DB_HOST=' . (getenv('DB_HOST') ?: '127.0.0.1'));
putenv('DB_PORT=' . (getenv('DB_PORT') ?: '3306'));
putenv('DB_NAME=' . (getenv('DB_NAME') ?: 'leafittome_test'));
putenv('DB_USER=' . (getenv('DB_USER') ?: 'root'));
putenv('DB_PASS=' . (getenv('DB_PASS') !== false ? getenv('DB_PASS') : ''));

require __DIR__ . '/../config/database.php';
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
use LeafItToMe\Repositories\PdoSessionRepository;
use LeafItToMe\Repositories\PdoUserRepository;
use LeafItToMe\Services\AuthService;
use LeafItToMe\Utils\HttpException;
use LeafItToMe\Utils\TokenGenerator;

function assertTrueLive(bool $cond, string $message): void
{
    if (!$cond) {
        throw new RuntimeException("ASSERTION FAILED: $message");
    }
}

function assertSameLive(mixed $expected, mixed $actual, string $message): void
{
    if ($expected !== $actual) {
        throw new RuntimeException(
            "ASSERTION FAILED: $message (expected=" . var_export($expected, true)
            . ', actual=' . var_export($actual, true) . ')'
        );
    }
}

$pdo = db();

// Clean test tables in FK-safe order before running
$pdo->exec('DELETE FROM riwayat_pemindaian');
$pdo->exec('DELETE FROM tanaman');
$pdo->exec('DELETE FROM user_sessions');
$pdo->exec('DELETE FROM login_attempts');
$pdo->exec('DELETE FROM pengguna');

// =========================================================================
// SECTION 3: MySQL & PDO Verification
// =========================================================================

// 1. Database connection & active DB
$currentDb = $pdo->query('SELECT DATABASE()')->fetchColumn();
assertSameLive('leafittome_test', $currentDb, 'Connected to leafittome_test');

// 2. Charset utf8mb4
$charsetRow = $pdo->query("SHOW VARIABLES LIKE 'character_set_connection'")->fetch();
assertTrueLive(
    is_array($charsetRow) && $charsetRow['Value'] === 'utf8mb4',
    'Connection charset is utf8mb4'
);

// 3. PDO error mode & prepared statements
assertSameLive(PDO::ERRMODE_EXCEPTION, $pdo->getAttribute(PDO::ATTR_ERRMODE), 'PDO ERRMODE_EXCEPTION');
assertSameLive(false, (bool) $pdo->getAttribute(PDO::ATTR_EMULATE_PREPARES), 'PDO native prepared statements');

// 4. Table availability
$expectedTables = ['pengguna', 'user_sessions', 'login_attempts', 'tanaman', 'penyakit', 'riwayat_pemindaian'];
$actualTables = $pdo->query('SHOW TABLES')->fetchAll(PDO::FETCH_COLUMN);
foreach ($expectedTables as $table) {
    assertTrueLive(in_array($table, $actualTables, true), "Table $table exists");
}

// 5. Foreign key enforcement (insert session with nonexistent id_pengguna must fail)
$fkFailed = false;
try {
    $stmt = $pdo->prepare(
        'INSERT INTO user_sessions (id_session, id_pengguna, token_hash, expires_at, created_at)
         VALUES (:id_s, :id_u, :th, NOW(), NOW())'
    );
    $stmt->execute([
        ':id_s' => 'ses_fk_test',
        ':id_u' => 'usr_nonexistent_fk',
        ':th' => str_repeat('a', 64),
    ]);
} catch (PDOException $e) {
    $fkFailed = true;
}
assertTrueLive($fkFailed, 'Foreign key rejects orphan user_sessions row');

// 6. Transaction rollback & commit
$pdo->beginTransaction();
$stmt = $pdo->prepare(
    'INSERT INTO login_attempts (identifier, ip_address, attempted_at) VALUES (:id, :ip, NOW())'
);
$stmt->execute([':id' => 'tx_rollback@example.com', ':ip' => '127.0.0.1']);
$pdo->rollBack();
$countAfterRollback = (int) $pdo
    ->query("SELECT COUNT(*) FROM login_attempts WHERE identifier = 'tx_rollback@example.com'")
    ->fetchColumn();
assertSameLive(0, $countAfterRollback, 'Transaction rollback reverts insert');

$pdo->beginTransaction();
$stmt = $pdo->prepare(
    'INSERT INTO login_attempts (identifier, ip_address, attempted_at) VALUES (:id, :ip, NOW())'
);
$stmt->execute([':id' => 'tx_commit@example.com', ':ip' => '127.0.0.1']);
$pdo->commit();
$countAfterCommit = (int) $pdo
    ->query("SELECT COUNT(*) FROM login_attempts WHERE identifier = 'tx_commit@example.com'")
    ->fetchColumn();
assertSameLive(1, $countAfterCommit, 'Transaction commit persists insert');
$pdo->exec("DELETE FROM login_attempts WHERE identifier = 'tx_commit@example.com'");

// =========================================================================
// SECTION 4: Live MySQL Auth & Profile Flow
// =========================================================================

$pepper = 'live-mysql-test-pepper';
$userRepo = new PdoUserRepository($pdo);
$sessionRepo = new PdoSessionRepository($pdo);
$authService = new AuthService($userRepo, $sessionRepo, 3600, $pepper);
$middleware = new AuthMiddleware($authService);
$authCtrl = new AuthController($authService);
$profileCtrl = new ProfileController($userRepo, $authService);

// 1-3. Register user A & inspect pengguna table directly
$plainPasswordA = 'Rahasia123!';
[$status, $regA] = $authCtrl->register([
    'nama' => 'Petani Tomat A',
    'email' => 'petani.a@example.com',
    'password' => $plainPasswordA,
    'no_telepon' => '0811111111',
]);
assertSameLive(201, $status, 'Register user A returns 201');
assertTrueLive(isset($regA['access_token']) && strlen($regA['access_token']) === 64, 'Token returned');

$stmtUser = $pdo->prepare('SELECT * FROM pengguna WHERE email = :email');
$stmtUser->execute([':email' => 'petani.a@example.com']);
$dbUserA = $stmtUser->fetch();
assertTrueLive(is_array($dbUserA), 'User A row exists in MySQL pengguna');
assertTrueLive($dbUserA['password_hash'] !== $plainPasswordA, 'Password is not stored in plaintext');
assertTrueLive(password_verify($plainPasswordA, $dbUserA['password_hash']), 'Stored password hash verifies');

// Unique constraint check on active_email
$uniqueFailed = false;
try {
    $pdo->prepare(
        'INSERT INTO pengguna (id_pengguna, nama, email, password_hash, role, created_at, updated_at)
         VALUES (:id, :nama, :email, :hash, :role, NOW(), NOW())'
    )->execute([
        ':id' => 'usr_dup_test',
        ':nama' => 'Dup',
        ':email' => 'petani.a@example.com',
        ':hash' => $dbUserA['password_hash'],
        ':role' => 'user',
    ]);
} catch (PDOException $e) {
    $uniqueFailed = true;
}
assertTrueLive($uniqueFailed, 'Unique constraint uq_pengguna_active_email rejects duplicate email');

// 4-6. Login user A & inspect user_sessions (raw token must NOT be stored)
[$status, $loginA] = $authCtrl->login([
    'email' => 'petani.a@example.com',
    'password' => $plainPasswordA,
], '10.0.0.1');
assertSameLive(200, $status, 'Login user A returns 200');
$tokenA = $loginA['access_token'];
$expectedHashA = TokenGenerator::hashToken($tokenA, $pepper);

$stmtSes = $pdo->prepare('SELECT * FROM user_sessions WHERE token_hash = :th');
$stmtSes->execute([':th' => $expectedHashA]);
$dbSessionA = $stmtSes->fetch();
assertTrueLive(is_array($dbSessionA), 'Session row exists in MySQL user_sessions by hash');
assertTrueLive($dbSessionA['token_hash'] !== $tokenA, 'Raw token is NOT stored in user_sessions');
assertSameLive($dbUserA['id_pengguna'], $dbSessionA['id_pengguna'], 'Session linked to user A');

// 7. GET /api/auth/me
$authUserAForMe = $middleware->authenticate("Bearer $tokenA")['user'];
[$status, $meA] = $authCtrl->me($authUserAForMe);
assertSameLive(200, $status, 'GET /api/auth/me returns 200');
assertSameLive('petani.a@example.com', $meA['user']['email'], '/api/auth/me returns user A');

// 8. GET /api/profile
$authUserA = $middleware->authenticate("Bearer $tokenA")['user'];
[$status, $profA] = $profileCtrl->show($authUserA);
assertSameLive(200, $status, 'GET /api/profile returns 200');
assertSameLive('Petani Tomat A', $profA['user']['nama'], '/api/profile returns user A name');

// 9. PUT /api/profile & verify persistence in MySQL
[$status, $updA] = $profileCtrl->update(
    $authUserA,
    ['nama' => 'Petani Tomat A Updated', 'no_telepon' => '0822222222']
);
assertSameLive(200, $status, 'PUT /api/profile returns 200');
assertSameLive('Petani Tomat A Updated', $updA['user']['nama'], 'Updated name returned');
$stmtUser->execute([':email' => 'petani.a@example.com']);
$dbUserAAfter = $stmtUser->fetch();
assertSameLive('Petani Tomat A Updated', $dbUserAAfter['nama'], 'Updated name persisted in MySQL');

// 13. Register user B & verify cross-account isolation
[$status, $regB] = $authCtrl->register([
    'nama' => 'Petani Tomat B',
    'email' => 'petani.b@example.com',
    'password' => 'Rahasia456!',
]);
assertSameLive(201, $status, 'Register user B returns 201');
$tokenB = $regB['access_token'];

$authUserB = $middleware->authenticate("Bearer $tokenB")['user'];
[$status, $profB] = $profileCtrl->show($authUserB);
assertSameLive(200, $status, 'User B profile returns 200');
assertSameLive('petani.b@example.com', $profB['user']['email'], 'User B does not see User A data');
assertTrueLive($profB['user']['id_pengguna'] !== $dbUserA['id_pengguna'], 'Distinct user IDs');

// 10-11. Logout user A & verify revoked token rejected while user B stays active
[$status, $logoutA] = $authCtrl->logout($tokenA);
assertSameLive(200, $status, 'Logout user A returns 200');

$stmtSes->execute([':th' => $expectedHashA]);
$dbSessionAAfterLogout = $stmtSes->fetch();
assertTrueLive($dbSessionAAfterLogout['revoked_at'] !== null, 'revoked_at set in MySQL');

$revokedRejected = false;
try {
    $authUserARevoked = $middleware->authenticate("Bearer $tokenA")['user'];
    $profileCtrl->show($authUserARevoked);
} catch (HttpException $e) {
    $revokedRejected = ($e->statusCode === 401);
}
assertTrueLive($revokedRejected, 'Revoked token A rejected with 401');

// User B still works
$authUserBAgain = $middleware->authenticate("Bearer $tokenB")['user'];
[$status, $profBAgain] = $profileCtrl->show($authUserBAgain);
assertSameLive(200, $status, 'Logout A did not revoke User B session');

// 12. Expired token test in MySQL
$hashB = TokenGenerator::hashToken($tokenB, $pepper);
$pdo->prepare("UPDATE user_sessions SET expires_at = DATE_SUB(UTC_TIMESTAMP(), INTERVAL 5 MINUTE) WHERE token_hash = :th")
    ->execute([':th' => $hashB]);

$expiredRejected = false;
try {
    $authUserBExpired = $middleware->authenticate("Bearer $tokenB")['user'];
    $profileCtrl->show($authUserBExpired);
} catch (HttpException $e) {
    $expiredRejected = ($e->statusCode === 401);
}
assertTrueLive($expiredRejected, 'Expired token B rejected with 401');

// =========================================================================
// SECTION 5: Live MySQL Rate Limiting (5 attempts / 15 minutes -> HTTP 429)
// =========================================================================

$rateIp = '10.0.0.99';
for ($i = 1; $i <= 5; $i++) {
    $failed401 = false;
    try {
        $authCtrl->login([
            'email' => 'petani.a@example.com',
            'password' => 'WrongPassword1',
        ], $rateIp);
    } catch (HttpException $e) {
        $failed401 = ($e->statusCode === 401);
    }
    assertTrueLive($failed401, "Failed login attempt #$i returns 401");
}

$stmtAttempts = $pdo->prepare(
    'SELECT COUNT(*) FROM login_attempts WHERE identifier = :id AND ip_address = :ip'
);
$stmtAttempts->execute([':id' => 'petani.a@example.com', ':ip' => $rateIp]);
assertSameLive(5, (int) $stmtAttempts->fetchColumn(), '5 failed attempts persisted in MySQL login_attempts');

$locked429 = false;
try {
    $authCtrl->login([
        'email' => 'petani.a@example.com',
        'password' => $plainPasswordA, // Even with correct password, must be blocked!
    ], $rateIp);
} catch (HttpException $e) {
    $locked429 = ($e->statusCode === 429);
}
assertTrueLive($locked429, '6th attempt within 15 minutes returns HTTP 429 even with correct password');

// Simulate 16 minutes elapsed in MySQL
$pdo->prepare(
    'UPDATE login_attempts
     SET attempted_at = DATE_SUB(attempted_at, INTERVAL 16 MINUTE)
     WHERE identifier = :id AND ip_address = :ip'
)->execute([':id' => 'petani.a@example.com', ':ip' => $rateIp]);

[$status, $loginAfterWindow] = $authCtrl->login([
    'email' => 'petani.a@example.com',
    'password' => $plainPasswordA,
], $rateIp);
assertSameLive(200, $status, 'Login succeeds (200) after 15-minute lockout window expires');
assertTrueLive(isset($loginAfterWindow['access_token']), 'New token issued after lockout window');

echo "ALL_LIVE_MYSQL_AUTH_PROFILE_TESTS_PASSED (PDO + MySQL 8.0 + Auth + Profile + Isolation + RateLimiting)\n";
