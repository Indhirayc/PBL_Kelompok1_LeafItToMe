<?php

declare(strict_types=1);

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
require __DIR__ . '/../src/Repositories/PlantRepository.php';
require __DIR__ . '/../src/Repositories/ScanRepository.php';
require __DIR__ . '/../src/Services/AuthService.php';
require __DIR__ . '/../src/Services/SyncService.php';
require __DIR__ . '/../src/Middleware/AuthMiddleware.php';
require __DIR__ . '/../src/Controllers/AuthController.php';
require __DIR__ . '/../src/Controllers/SyncController.php';

use LeafItToMe\Controllers\AuthController;
use LeafItToMe\Controllers\SyncController;
use LeafItToMe\Middleware\AuthMiddleware;
use LeafItToMe\Repositories\PdoPlantRepository;
use LeafItToMe\Repositories\PdoScanRepository;
use LeafItToMe\Repositories\PdoSessionRepository;
use LeafItToMe\Repositories\PdoUserRepository;
use LeafItToMe\Services\AuthService;
use LeafItToMe\Services\SyncService;
use LeafItToMe\Utils\HttpException;

function assertTrue3C(bool $cond, string $message): void
{
    if (!$cond) {
        throw new RuntimeException("ASSERTION FAILED: $message");
    }
}

function assertSame3C(mixed $expected, mixed $actual, string $message): void
{
    if ($expected !== $actual) {
        throw new RuntimeException(
            "ASSERTION FAILED: $message (expected=" . var_export($expected, true)
            . ', actual=' . var_export($actual, true) . ')'
        );
    }
}

$pdo = db();
$pdo->exec('DELETE FROM riwayat_pemindaian');
$pdo->exec('DELETE FROM tanaman');
$pdo->exec('DELETE FROM user_sessions');
$pdo->exec('DELETE FROM login_attempts');
$pdo->exec('DELETE FROM pengguna');

$userRepo = new PdoUserRepository($pdo);
$sessionRepo = new PdoSessionRepository($pdo);
$plantRepo = new PdoPlantRepository($pdo);
$scanRepo = new PdoScanRepository($pdo);

$authService = new AuthService($userRepo, $sessionRepo, 3600, 'stage3c-test-pepper');
$middleware = new AuthMiddleware($authService);
$authCtrl = new AuthController($authService);
$syncService = new SyncService($pdo, $plantRepo, $scanRepo);
$syncCtrl = new SyncController($syncService);

// 1. Invalid token rejected
$invalid401 = false;
try {
    $middleware->authenticate('Bearer invalid_token_xyz');
} catch (HttpException $e) {
    $invalid401 = ($e->statusCode === 401);
}
assertTrue3C($invalid401, 'Invalid token rejected with 401');

// Register User A & User B
[, $regA] = $authCtrl->register(['nama' => 'Sync User A', 'email' => 'sync.a@example.com', 'password' => 'Password123']);
[, $regB] = $authCtrl->register(['nama' => 'Sync User B', 'email' => 'sync.b@example.com', 'password' => 'Password123']);
$userA = $middleware->authenticate('Bearer ' . $regA['access_token'])['user'];
$userB = $middleware->authenticate('Bearer ' . $regB['access_token'])['user'];

// 2. Push batch with partial failure + identical timestamps for cursor pagination test
$sameTs = '2026-12-01T12:00:00Z';
[$status, $pushRes] = $syncCtrl->push($userA, [
    'plants' => [
        [
            'id_tanaman' => 'PLT-SYNC-1',
            'operation' => 'upsert',
            'nama_tanaman' => 'Tomat A1',
            'lokasi' => 'Bedeng 1',
            'tanggal_tanam' => '2026-11-01',
            'status' => 'Sehat',
            'updated_at' => $sameTs,
        ],
        [
            'id_tanaman' => 'PLT-SYNC-2',
            'operation' => 'upsert',
            'nama_tanaman' => 'Tomat A2',
            'lokasi' => 'Bedeng 2',
            'tanggal_tanam' => '2026-11-02',
            'status' => 'Sehat',
            'updated_at' => $sameTs,
        ],
        [
            'id_tanaman' => 'PLT-INVALID',
            'operation' => 'upsert',
            'nama_tanaman' => '', // invalid empty name
            'updated_at' => $sameTs,
        ],
    ],
    'scans' => [
        [
            'id_riwayat' => 'SCN-SYNC-1',
            'operation' => 'upsert',
            'id_tanaman' => null,
            'nama_penyakit' => 'Late Blight',
            'confidence_score' => 0.89,
            'tanggal_pemeriksaan' => '2026-12-01T12:05:00Z',
            'updated_at' => '2026-12-01T12:05:00Z',
        ],
    ],
]);
assertSame3C(200, $status, 'POST /api/sync/push returns 200');
assertSame3C('synced', $pushRes['plants'][0]['status'], 'Plant 1 synced');
assertSame3C('synced', $pushRes['plants'][1]['status'], 'Plant 2 synced');
assertSame3C('error', $pushRes['plants'][2]['status'], 'Invalid plant returns per-item error');
assertSame3C(422, $pushRes['plants'][2]['code'], 'Invalid plant returns 422');
assertSame3C('synced', $pushRes['scans'][0]['status'], 'Scan 1 synced');

// 3. Idempotency: re-push same items -> no duplicates
[$status, $pushDup] = $syncCtrl->push($userA, [
    'plants' => [
        [
            'id_tanaman' => 'PLT-SYNC-2',
            'operation' => 'upsert',
            'nama_tanaman' => 'Tomat A2',
            'lokasi' => 'Bedeng 2',
            'tanggal_tanam' => '2026-11-02',
            'status' => 'Sehat',
            'updated_at' => $sameTs,
        ],
    ],
    'scans' => [
        [
            'id_riwayat' => 'SCN-SYNC-1',
            'operation' => 'upsert',
            'id_tanaman' => null,
            'nama_penyakit' => 'Late Blight',
            'confidence_score' => 0.89,
            'tanggal_pemeriksaan' => '2026-12-01T12:05:00Z',
            'updated_at' => '2026-12-01T12:05:00Z',
        ],
    ],
]);
assertSame3C('synced', $pushDup['plants'][0]['status'], 'Idempotent plant re-push');
assertSame3C('synced', $pushDup['scans'][0]['status'], 'Idempotent scan re-push');

$plantCount = (int) $pdo->query("SELECT COUNT(*) FROM tanaman WHERE id_pengguna = '{$userA['id_pengguna']}'")->fetchColumn();
assertSame3C(2, $plantCount, 'No duplicate plants created');

// 4. Incremental Pull with Pagination & Identical Timestamps
[$status, $page1] = $syncCtrl->pull($userA, ['limit' => 1]);
assertSame3C(200, $status, 'Pull page 1 returns 200');
assertSame3C(1, count($page1['plants']), 'Page 1 returns 1 plant');
assertSame3C('PLT-SYNC-1', $page1['plants'][0]['id_tanaman'], 'Page 1 plant is PLT-SYNC-1');
assertSame3C(true, $page1['has_more'], 'has_more is true');

[$status, $page2] = $syncCtrl->pull($userA, [
    'limit' => 1,
    'plant_cursor' => $page1['next_plant_cursor'],
    'scan_cursor' => $page1['next_scan_cursor'],
]);
assertSame3C(1, count($page2['plants']), 'Page 2 returns PLT-SYNC-2 despite identical updated_at');
assertSame3C('PLT-SYNC-2', $page2['plants'][0]['id_tanaman'], 'Page 2 plant is PLT-SYNC-2');
assertSame3C(false, $page2['has_more'], 'has_more is false on final page');

// 5. Conflict Resolution: Server-Wins when client_updated_at < server_updated_at
[$status, $pushNewer] = $syncCtrl->push($userA, [
    'plants' => [[
        'id_tanaman' => 'PLT-SYNC-1',
        'operation' => 'upsert',
        'nama_tanaman' => 'Tomat A1 Server Newer',
        'updated_at' => '2026-12-01T13:00:00Z',
    ]],
]);
assertSame3C('synced', $pushNewer['plants'][0]['status'], 'Newer update succeeds');

[$status, $pushStale] = $syncCtrl->push($userA, [
    'plants' => [[
        'id_tanaman' => 'PLT-SYNC-1',
        'operation' => 'upsert',
        'nama_tanaman' => 'Tomat A1 Stale Offline',
        'updated_at' => '2026-12-01T12:30:00Z',
    ]],
]);
assertSame3C('conflict_server_wins', $pushStale['plants'][0]['status'], 'Stale client update does not overwrite newer server');
assertSame3C('Tomat A1 Server Newer', $pushStale['plants'][0]['record']['nama_tanaman'], 'Authoritative server record returned');

// 6. Soft Delete Tombstone + Delete-Wins protection
[$status, $pushDel] = $syncCtrl->push($userA, [
    'plants' => [[
        'id_tanaman' => 'PLT-SYNC-2',
        'operation' => 'delete',
        'deleted_at' => '2026-12-01T13:10:00Z',
    ]],
    'scans' => [[
        'id_riwayat' => 'SCN-SYNC-1',
        'operation' => 'delete',
        'deleted_at' => '2026-12-01T13:10:00Z',
    ]],
]);
assertSame3C('synced', $pushDel['plants'][0]['status'], 'Plant soft delete synced');
assertSame3C('synced', $pushDel['scans'][0]['status'], 'Scan soft delete synced');

// Attempt stale resurrection -> must return conflict_server_deleted
[$status, $pushResurrect] = $syncCtrl->push($userA, [
    'plants' => [[
        'id_tanaman' => 'PLT-SYNC-2',
        'operation' => 'upsert',
        'nama_tanaman' => 'Zombie Plant',
        'updated_at' => '2026-12-01T13:20:00Z',
    ]],
]);
assertSame3C('conflict_server_deleted', $pushResurrect['plants'][0]['status'], 'Deleted plant cannot be resurrected');

// Pull after previous cursor returns tombstones
[$status, $pullTombstone] = $syncCtrl->pull($userA, [
    'plant_cursor' => $page2['next_plant_cursor'],
    'scan_cursor' => $page2['next_scan_cursor'],
]);
assertTrue3C(count($pullTombstone['plants']) >= 1, 'Pull returns updated/deleted plants');
assertTrue3C(count($pullTombstone['scans']) >= 1, 'Pull returns deleted scan tombstone');

// 7. Cross-account isolation
[$status, $pullB] = $syncCtrl->pull($userB);
assertSame3C(0, count($pullB['plants']), 'User B pull receives 0 plants from User A');
assertSame3C(0, count($pullB['scans']), 'User B pull receives 0 scans from User A');

[$status, $pushHijack] = $syncCtrl->push($userB, [
    'plants' => [[
        'id_tanaman' => 'PLT-SYNC-1',
        'operation' => 'upsert',
        'nama_tanaman' => 'Hijack Attempt',
        'updated_at' => '2026-12-06T14:00:00Z',
    ]],
]);
assertSame3C('error', $pushHijack['plants'][0]['status'], 'User B pushing User A plant ID fails');
assertSame3C(403, $pushHijack['plants'][0]['code'], 'User B hijack rejected with 403');

// 8. Clock Skew Guard tests (fixed server UTC reference = 2026-12-06T07:00:00Z)
$fixedNow = new DateTimeImmutable('2026-12-06T07:00:00Z');
$skewService = new SyncService($pdo, $plantRepo, $scanRepo, static fn (): DateTimeImmutable => $fixedNow);
$skewCtrl = new SyncController($skewService);

[$status, $skewBatch] = $skewCtrl->push($userA, [
    'plants' => [
        // Normal timestamp
        [
            'id_tanaman' => 'PLT-SKEW-NORM',
            'operation' => 'upsert',
            'nama_tanaman' => 'Normal TS',
            'updated_at' => '2026-12-06T06:55:00Z',
        ],
        // Future within tolerance (+3m -> kept)
        [
            'id_tanaman' => 'PLT-SKEW-TOL',
            'operation' => 'upsert',
            'nama_tanaman' => 'Within Tolerance',
            'updated_at' => '2026-12-06T07:03:00Z',
        ],
        // Future exceeding tolerance (+2h -> clamped to 07:00:00)
        [
            'id_tanaman' => 'PLT-SKEW-CLAMP',
            'operation' => 'upsert',
            'nama_tanaman' => 'Far Future',
            'updated_at' => '2026-12-06T09:00:00Z',
        ],
        // Historical past timestamp
        [
            'id_tanaman' => 'PLT-SKEW-PAST',
            'operation' => 'upsert',
            'nama_tanaman' => 'Past TS',
            'updated_at' => '2026-12-05T10:00:00Z',
        ],
        // Different timezone (+07:00 -> normalized to UTC 06:30:00)
        [
            'id_tanaman' => 'PLT-SKEW-TZ',
            'operation' => 'upsert',
            'nama_tanaman' => 'Timezone +07',
            'updated_at' => '2026-12-06T13:30:00+07:00',
        ],
        // Invalid timestamp -> 422 error without breaking valid items
        [
            'id_tanaman' => 'PLT-SKEW-BAD',
            'operation' => 'upsert',
            'nama_tanaman' => 'Invalid TS',
            'updated_at' => 'not-a-timestamp',
        ],
    ],
]);
assertSame3C(200, $status, 'Skew batch returns 200');
assertSame3C('2026-12-06 06:55:00', $skewBatch['plants'][0]['record']['updated_at'], 'Normal timestamp kept');
assertSame3C('2026-12-06 07:03:00', $skewBatch['plants'][1]['record']['updated_at'], 'Future +3m within tolerance kept');
assertSame3C('2026-12-06 07:00:00', $skewBatch['plants'][2]['record']['updated_at'], 'Future +2h clamped to server time');
assertSame3C('2026-12-05 10:00:00', $skewBatch['plants'][3]['record']['updated_at'], 'Past timestamp kept');
assertSame3C('2026-12-06 06:30:00', $skewBatch['plants'][4]['record']['updated_at'], 'Timezone +07:00 normalized to UTC');
assertSame3C('error', $skewBatch['plants'][5]['status'], 'Invalid timestamp returns item error');
assertSame3C(422, $skewBatch['plants'][5]['code'], 'Invalid timestamp returns 422');

// Conflict after clamping: server edit at 07:01:00 vs buggy client claiming year 2099 (clamped to 07:00:00) -> server wins!
[, $serverAt0701] = $skewCtrl->push($userA, [
    'plants' => [[
        'id_tanaman' => 'PLT-SKEW-CLAMP',
        'operation' => 'upsert',
        'nama_tanaman' => 'Server Edit 07:01',
        'updated_at' => '2026-12-06T07:01:00Z',
    ]],
]);
assertSame3C('synced', $serverAt0701['plants'][0]['status'], 'Server edit at 07:01 accepted');

[, $buggy2099] = $skewCtrl->push($userA, [
    'plants' => [[
        'id_tanaman' => 'PLT-SKEW-CLAMP',
        'operation' => 'upsert',
        'nama_tanaman' => 'Buggy 2099 Clock',
        'updated_at' => '2099-01-01T00:00:00Z',
    ]],
]);
assertSame3C('conflict_server_wins', $buggy2099['plants'][0]['status'], 'Clamped 2099 client loses to newer 07:01 server edit');
assertSame3C('Server Edit 07:01', $buggy2099['plants'][0]['record']['nama_tanaman'], 'Server data preserved');

echo "ALL_LIVE_MYSQL_SYNC_TESTS_PASSED\n";
