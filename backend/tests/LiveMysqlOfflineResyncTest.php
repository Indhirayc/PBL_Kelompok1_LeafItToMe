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
require __DIR__ . '/../src/Controllers/AuthController.php';
require __DIR__ . '/../src/Controllers/SyncController.php';

use LeafItToMe\Controllers\AuthController;
use LeafItToMe\Controllers\SyncController;
use LeafItToMe\Repositories\PdoPlantRepository;
use LeafItToMe\Repositories\PdoScanRepository;
use LeafItToMe\Repositories\PdoSessionRepository;
use LeafItToMe\Repositories\PdoUserRepository;
use LeafItToMe\Services\AuthService;
use LeafItToMe\Services\SyncService;

function assertTrueTest(bool $cond, string $msg): void
{
    if (!$cond) {
        throw new RuntimeException("ASSERTION FAILED: $msg");
    }
}

function assertSameTest(mixed $expected, mixed $actual, string $msg): void
{
    if ($expected !== $actual) {
        throw new RuntimeException(
            "ASSERTION FAILED: $msg (expected=" . var_export($expected, true)
            . ', actual=' . var_export($actual, true) . ')'
        );
    }
}

$pdo = db();
$dbName = (string) $pdo->query('SELECT DATABASE()')->fetchColumn();
if ($dbName !== 'leafittome_test') {
    throw new RuntimeException("Refusing to run destructive test setup on DB '$dbName'");
}

// Ensure leafittome_test has the latest columns from schema.sql without touching production DB.
$cols = $pdo->query("SHOW COLUMNS FROM pengguna")->fetchAll(PDO::FETCH_COLUMN);
if (!in_array('foto_profil_public_id', $cols, true)) {
    $pdo->exec('ALTER TABLE pengguna ADD COLUMN foto_profil_public_id VARCHAR(255) NULL DEFAULT NULL AFTER foto_profil');
}
if (!in_array('tutorial_completed_at', $cols, true)) {
    $pdo->exec('ALTER TABLE pengguna ADD COLUMN tutorial_completed_at DATETIME NULL DEFAULT NULL AFTER foto_profil_public_id');
}

$pdo->exec('DELETE FROM riwayat_pemindaian');
$pdo->exec('DELETE FROM tanaman');
$pdo->exec('DELETE FROM user_sessions');
$pdo->exec('DELETE FROM login_attempts');
$pdo->exec('DELETE FROM pengguna');

$userRepo = new PdoUserRepository($pdo);
$sessionRepo = new PdoSessionRepository($pdo);
$plantRepo = new PdoPlantRepository($pdo);
$scanRepo = new PdoScanRepository($pdo);

$authService = new AuthService($userRepo, $sessionRepo, 3600, 'offline-resync-test-pepper');
$authCtrl = new AuthController($authService);
$syncService = new SyncService($pdo, $plantRepo, $scanRepo);
$syncCtrl = new SyncController($syncService);

[, $regA] = $authCtrl->register([
    'nama' => 'Akun A',
    'email' => 'resync.a@example.com',
    'password' => 'Rahasia123',
]);
$userA = $regA['user'];

[, $regB] = $authCtrl->register([
    'nama' => 'Akun B',
    'email' => 'resync.b@example.com',
    'password' => 'Rahasia123',
]);
$userB = $regB['user'];

// 1. Seed 2 old scans for Akun A + 1 scan for Akun B via pushBatch.
[$st, $pushOld] = $syncCtrl->push($userA, [
    'plants' => [
        [
            'id_tanaman' => 'TMT-A1',
            'nama_tanaman' => 'Tomat A',
            'lokasi' => 'Kebun A',
            'tanggal_tanam' => '2026-12-01',
            'status' => 'Sehat',
            'operation' => 'upsert',
            'updated_at' => '2026-12-01T08:00:00Z',
        ],
    ],
    'scans' => [
        [
            'id_riwayat' => 'SCN-OLD-1',
            'id_tanaman' => 'TMT-A1',
            'nama_penyakit' => 'Bacterial Spot',
            'confidence_score' => 0.91,
            'tanggal_pemeriksaan' => '2026-12-01T09:00:00Z',
            'operation' => 'upsert',
            'updated_at' => '2026-12-01T09:00:00Z',
        ],
        [
            'id_riwayat' => 'SCN-OLD-2',
            'id_tanaman' => 'TMT-A1',
            'nama_penyakit' => 'Healthy',
            'confidence_score' => 0.96,
            'tanggal_pemeriksaan' => '2026-12-01T10:00:00Z',
            'operation' => 'upsert',
            'updated_at' => '2026-12-01T10:00:00Z',
        ],
    ],
]);
assertSameTest(200, $st, 'Push old scans A returns 200');
assertSameTest('synced', $pushOld['scans'][0]['status'], 'SCN-OLD-1 synced');
assertSameTest('synced', $pushOld['scans'][1]['status'], 'SCN-OLD-2 synced');

// Account B scan
$syncCtrl->push($userB, [
    'scans' => [
        [
            'id_riwayat' => 'SCN-B-1',
            'nama_penyakit' => 'Healthy',
            'confidence_score' => 0.99,
            'tanggal_pemeriksaan' => '2026-12-01T11:00:00Z',
            'operation' => 'upsert',
            'updated_at' => '2026-12-01T11:00:00Z',
        ],
    ],
]);

// 2. Simulate local delete of SCN-OLD-1 (no delete pushed), offline scan SCN-OFFLINE-1, then re-login & push + full resync (scan_cursor = null).
[$st2, $pushOffline] = $syncCtrl->push($userA, [
    'scans' => [
        [
            'id_riwayat' => 'SCN-OFFLINE-1',
            'id_tanaman' => 'TMT-A1',
            'nama_penyakit' => 'Late Blight',
            'confidence_score' => 0.89,
            'tanggal_pemeriksaan' => '2026-12-06T12:00:00Z',
            'operation' => 'upsert',
            'updated_at' => '2026-12-06T12:00:00Z',
        ],
    ],
]);
assertSameTest(200, $st2, 'Push offline scan returns 200');

[$st3, $fullPullA] = $syncCtrl->pull($userA, ['limit' => 50]);
assertSameTest(200, $st3, 'Full resync pull A returns 200');
$pulledIdsA = array_map(static fn ($r) => $r['id_riwayat'], $fullPullA['scans']);
assertSameTest(['SCN-OLD-1', 'SCN-OLD-2', 'SCN-OFFLINE-1'], $pulledIdsA, 'Full resync restores SCN-OLD-1, SCN-OLD-2, and includes SCN-OFFLINE-1 without Account B');
foreach ($fullPullA['scans'] as $s) {
    assertSameTest(null, $s['deleted_at'], 'Active scans have deleted_at=null');
}

// 3. Permanent delete of SCN-OLD-2 sets deleted_at in MySQL.
$syncCtrl->push($userA, [
    'scans' => [
        [
            'id_riwayat' => 'SCN-OLD-2',
            'operation' => 'delete',
            'deleted_at' => '2026-12-06T13:00:00Z',
            'updated_at' => '2026-12-06T13:00:00Z',
        ],
    ],
]);
[, $pullAfterPerm] = $syncCtrl->pull($userA, ['limit' => 50]);
$permRow = array_values(array_filter($pullAfterPerm['scans'], static fn ($r) => $r['id_riwayat'] === 'SCN-OLD-2'));
assertTrueTest(count($permRow) === 1 && $permRow[0]['deleted_at'] !== null, 'Permanently deleted scan has deleted_at set in MySQL');

// 4. Pagination > 50 items (seed 55 more scans -> total 58 scans for Account A, pull across 2 pages with limit=50).
$bulk = [];
for ($i = 1; $i <= 55; $i++) {
    $id = sprintf('SCN-BULK-%02d', $i);
    $bulk[] = [
        'id_riwayat' => $id,
        'id_tanaman' => 'TMT-A1',
        'nama_penyakit' => 'Healthy',
        'confidence_score' => 0.90,
        'tanggal_pemeriksaan' => '2026-12-06T14:00:00Z',
        'operation' => 'upsert',
        'updated_at' => '2026-12-06T14:00:00Z',
    ];
}
$syncCtrl->push($userA, ['scans' => $bulk]);

[, $page1] = $syncCtrl->pull($userA, ['limit' => 50]);
assertSameTest(50, count($page1['scans']), 'Page 1 returns 50 scans');
assertTrueTest($page1['has_more'] === true, 'Page 1 has_more is true');

[, $page2] = $syncCtrl->pull($userA, [
    'limit' => 50,
    'plant_cursor' => $page1['next_plant_cursor'],
    'scan_cursor' => $page1['next_scan_cursor'],
]);
assertSameTest(8, count($page2['scans']), 'Page 2 returns remaining 8 scans (total 58)');
assertTrueTest($page2['has_more'] === false, 'Page 2 has_more is false');

$allIds = array_merge(
    array_map(static fn ($r) => $r['id_riwayat'], $page1['scans']),
    array_map(static fn ($r) => $r['id_riwayat'], $page2['scans'])
);
assertSameTest(58, count(array_unique($allIds)), 'All 58 Account A scans retrieved with zero duplication');
assertTrueTest(!in_array('SCN-B-1', $allIds, true), 'Account B scan never leaked to Account A');

echo "ALL REAL PHP + MYSQL OFFLINE RESYNC TESTS PASSED!\n";
