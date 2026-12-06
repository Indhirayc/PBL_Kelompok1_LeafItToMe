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
require __DIR__ . '/../src/Services/PlantService.php';
require __DIR__ . '/../src/Services/ScanService.php';
require __DIR__ . '/../src/Services/PhotoStorageService.php';
require __DIR__ . '/../src/Middleware/AuthMiddleware.php';
require __DIR__ . '/../src/Controllers/AuthController.php';
require __DIR__ . '/../src/Controllers/PlantController.php';
require __DIR__ . '/../src/Controllers/ScanController.php';

use LeafItToMe\Controllers\AuthController;
use LeafItToMe\Controllers\PlantController;
use LeafItToMe\Controllers\ScanController;
use LeafItToMe\Middleware\AuthMiddleware;
use LeafItToMe\Repositories\PdoPlantRepository;
use LeafItToMe\Repositories\PdoScanRepository;
use LeafItToMe\Repositories\PdoSessionRepository;
use LeafItToMe\Repositories\PdoUserRepository;
use LeafItToMe\Services\AuthService;
use LeafItToMe\Services\PhotoStorageService;
use LeafItToMe\Services\PlantService;
use LeafItToMe\Services\ScanService;
use LeafItToMe\Utils\HttpException;

function assertTrue3B(bool $cond, string $message): void
{
    if (!$cond) {
        throw new RuntimeException("ASSERTION FAILED: $message");
    }
}

function assertSame3B(mixed $expected, mixed $actual, string $message): void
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

$authService = new AuthService($userRepo, $sessionRepo, 3600, 'stage3b-test-pepper');
$middleware = new AuthMiddleware($authService);
$authCtrl = new AuthController($authService);

$tempUploadDir = sys_get_temp_dir() . DIRECTORY_SEPARATOR . 'leafittome_test_uploads_' . bin2hex(random_bytes(4));
mkdir($tempUploadDir, 0750, true);

$plantService = new PlantService($plantRepo);
$scanService = new ScanService($pdo, $scanRepo, $plantRepo);
$photoService = new PhotoStorageService($tempUploadDir);
$plantCtrl = new PlantController($plantService);
$scanCtrl = new ScanController($scanService, $photoService);

// 1. No token -> 401
$unauth401 = false;
try {
    $middleware->authenticate(null);
} catch (HttpException $e) {
    $unauth401 = ($e->statusCode === 401);
}
assertTrue3B($unauth401, 'Missing Bearer token rejected with 401');

// Register User A & User B
[, $regA] = $authCtrl->register(['nama' => 'User A', 'email' => 'a3b@example.com', 'password' => 'Password123']);
[, $regB] = $authCtrl->register(['nama' => 'User B', 'email' => 'b3b@example.com', 'password' => 'Password123']);
$userA = $middleware->authenticate('Bearer ' . $regA['access_token'])['user'];
$userB = $middleware->authenticate('Bearer ' . $regB['access_token'])['user'];

// 2. Reject client id_pengguna override
$overrideRejected = false;
try {
    $plantCtrl->store($userA, [
        'nama_tanaman' => 'Tomat Hijack',
        'id_pengguna' => $userB['id_pengguna'],
    ]);
} catch (HttpException $e) {
    $overrideRejected = ($e->statusCode === 422);
}
assertTrue3B($overrideRejected, 'Client id_pengguna override rejected with 422');

// 3. Plant CRUD
[$status, $createdPlantRes] = $plantCtrl->store($userA, [
    'id_tanaman' => 'TMT-001',
    'nama_tanaman' => 'Tomat Cherry',
    'lokasi' => 'Greenhouse A',
    'tanggal_tanam' => '2026-11-01',
    'status' => 'Sehat',
    'catatan' => 'Bibit unggul',
]);
assertSame3B(201, $status, 'POST /api/plants returns 201');
assertSame3B('TMT-001', $createdPlantRes['plant']['id_tanaman'], 'Plant ID preserved');

[$status, $listA] = $plantCtrl->index($userA);
assertSame3B(200, $status, 'GET /api/plants returns 200');
assertSame3B(1, count($listA['plants']), 'User A sees 1 plant');

[$status, $listB] = $plantCtrl->index($userB);
assertSame3B(0, count($listB['plants']), 'User B sees 0 plants');

// Cross-user isolation on plant GET/PUT/DELETE -> 403
foreach (['show', 'update', 'destroy'] as $op) {
    $forbidden403 = false;
    try {
        if ($op === 'show') {
            $plantCtrl->show($userB, 'TMT-001');
        } elseif ($op === 'update') {
            $plantCtrl->update($userB, 'TMT-001', ['nama_tanaman' => 'Hack']);
        } else {
            $plantCtrl->destroy($userB, 'TMT-001');
        }
    } catch (HttpException $e) {
        $forbidden403 = ($e->statusCode === 403);
    }
    assertTrue3B($forbidden403, "User B plant $op rejected with 403");
}

[$status, $updPlant] = $plantCtrl->update($userA, 'TMT-001', [
    'nama_tanaman' => 'Tomat Cherry Updated',
    'status' => 'Perlu Perhatian',
]);
assertSame3B(200, $status, 'PUT /api/plants/{id} returns 200');
assertSame3B('Perlu Perhatian', $updPlant['plant']['status'], 'Plant status updated in MySQL');

// 4. Scan CRUD + FK validation + Transaction last_inspection_at
$badPlant422 = false;
try {
    $scanCtrl->store($userA, [
        'id_tanaman' => 'TMT-NONEXISTENT',
        'nama_penyakit' => 'Late Blight',
        'confidence_score' => 0.91,
    ]);
} catch (HttpException $e) {
    $badPlant422 = ($e->statusCode === 422);
}
assertTrue3B($badPlant422, 'Unknown id_tanaman rejected with 422');

$badDisease422 = false;
try {
    $scanCtrl->store($userA, [
        'id_tanaman' => 'TMT-001',
        'nama_penyakit' => 'Penyakit Fiktif',
        'confidence_score' => 0.91,
    ]);
} catch (HttpException $e) {
    $badDisease422 = ($e->statusCode === 422);
}
assertTrue3B($badDisease422, 'Unknown disease rejected with 422');

$crossPlant403 = false;
try {
    $scanCtrl->store($userB, [
        'id_tanaman' => 'TMT-001',
        'nama_penyakit' => 'Healthy',
        'confidence_score' => 0.95,
    ]);
} catch (HttpException $e) {
    $crossPlant403 = ($e->statusCode === 403);
}
assertTrue3B($crossPlant403, 'User B creating scan on User A plant rejected with 403');

[$status, $scan1] = $scanCtrl->store($userA, [
    'id_riwayat' => 'scn-001',
    'id_tanaman' => 'TMT-001',
    'nama_penyakit' => 'Late Blight',
    'confidence_score' => 0.925,
    'tanggal_pemeriksaan' => '2026-12-06T10:00:00Z',
    'catatan' => 'Bercak di daun bawah',
]);
assertSame3B(201, $status, 'POST /api/scans with plant returns 201');
assertSame3B('P002', $scan1['scan']['id_penyakit'], 'Disease resolved to P002');

// Verify atomic last_inspection_at update on tanaman
[$status, $plantAfterScan] = $plantCtrl->show($userA, 'TMT-001');
assertSame3B('2026-12-06 10:00:00', $plantAfterScan['plant']['last_inspection_at'], 'Plant last_inspection_at updated atomically');

// Scan without plant (nullable id_tanaman)
[$status, $scan2] = $scanCtrl->store($userA, [
    'id_riwayat' => 'scn-002',
    'id_tanaman' => null,
    'nama_penyakit' => 'Healthy',
    'confidence_score' => 0.99,
    'tanggal_pemeriksaan' => '2026-12-06T11:00:00Z',
]);
assertSame3B(201, $status, 'POST /api/scans without plant returns 201');
assertSame3B(null, $scan2['scan']['id_tanaman'], 'Nullable id_tanaman preserved');

// Pagination & ordering
[$status, $scanPage] = $scanCtrl->index($userA, ['limit' => 1, 'offset' => 0]);
assertSame3B(200, $status, 'GET /api/scans returns 200');
assertSame3B(2, $scanPage['pagination']['total'], 'Total scans = 2');
assertSame3B('scn-002', $scanPage['scans'][0]['id_riwayat'], 'Ordered by tanggal_pemeriksaan DESC');

// Update scan
[$status, $scan1Updated] = $scanCtrl->update($userA, 'scn-001', [
    'catatan' => 'Sudah disemprot fungisida',
    'confidence_score' => 0.94,
]);
assertSame3B(200, $status, 'PUT /api/scans/{id} returns 200');
assertSame3B('Sudah disemprot fungisida', $scan1Updated['scan']['catatan'], 'Scan catatan updated');

// 5. Photo storage: valid PNG, invalid MIME, oversized > 5MB, path traversal, auth isolation
$validPngBytes = base64_decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='
);
$tmpPng = $tempUploadDir . DIRECTORY_SEPARATOR . 'sample.png';
file_put_contents($tmpPng, $validPngBytes);

$storedRelPath = $photoService->storeFromLocalPath($userA['id_pengguna'], $tmpPng, true);
assertTrue3B(str_ends_with($storedRelPath, '.png'), 'Stored random PNG filename');
assertTrue3B(!str_contains($storedRelPath, 'sample.png'), 'Original client filename not used');
$scanService->attachPhotoForUser('scn-001', $userA['id_pengguna'], $storedRelPath, '/api/scans/scn-001/image');

[$status, $servedFile] = $scanCtrl->getImage($userA, 'scn-001');
assertSame3B(200, $status, 'Owner can fetch scan image');
assertSame3B('image/png', $servedFile['mime'], 'Served MIME is image/png');

// User B cannot fetch User A's scan image
$imgForbidden403 = false;
try {
    $scanCtrl->getImage($userB, 'scn-001');
} catch (HttpException $e) {
    $imgForbidden403 = ($e->statusCode === 403);
}
assertTrue3B($imgForbidden403, 'User B fetching User A scan image rejected with 403');

// Fake image (plain text disguised as .jpg) rejected by finfo -> 422
$fakeJpg = $tempUploadDir . DIRECTORY_SEPARATOR . 'fake.jpg';
file_put_contents($fakeJpg, 'not an image at all');
$mimeRejected = false;
try {
    $photoService->storeFromLocalPath($userA['id_pengguna'], $fakeJpg, true);
} catch (HttpException $e) {
    $mimeRejected = ($e->statusCode === 422);
}
assertTrue3B($mimeRejected, 'Fake image MIME rejected with 422');

// Oversized file (> 5 MB) rejected -> 413
$bigFile = $tempUploadDir . DIRECTORY_SEPARATOR . 'big.png';
file_put_contents($bigFile, str_repeat('A', PhotoStorageService::MAX_FILE_SIZE_BYTES + 10));
$sizeRejected = false;
try {
    $photoService->storeFromLocalPath($userA['id_pengguna'], $bigFile, true);
} catch (HttpException $e) {
    $sizeRejected = ($e->statusCode === 413);
}
assertTrue3B($sizeRejected, 'Oversized photo (> 5MB) rejected with 413');

// Path traversal rejected -> 403
$traversalRejected = false;
try {
    $photoService->resolveSafeFile('../etc/passwd');
} catch (HttpException $e) {
    $traversalRejected = ($e->statusCode === 403);
}
assertTrue3B($traversalRejected, 'Path traversal rejected with 403');

// 6. Soft delete scan & plant
[$status, ] = $scanCtrl->destroy($userA, 'scn-001');
assertSame3B(200, $status, 'DELETE /api/scans/{id} returns 200');
[$status, $afterDelScan] = $scanCtrl->index($userA);
assertSame3B(1, $afterDelScan['pagination']['total'], 'Soft-deleted scan excluded from active list');

[$status, ] = $plantCtrl->destroy($userA, 'TMT-001');
assertSame3B(200, $status, 'DELETE /api/plants/{id} returns 200');
[$status, $afterDelPlant] = $plantCtrl->index($userA);
assertSame3B(0, count($afterDelPlant['plants']), 'Soft-deleted plant excluded from active list');

// Cleanup temp upload dir
$it = new RecursiveIteratorIterator(
    new RecursiveDirectoryIterator($tempUploadDir, RecursiveDirectoryIterator::SKIP_DOTS),
    RecursiveIteratorIterator::CHILD_FIRST
);
foreach ($it as $fileinfo) {
    $fileinfo->isDir() ? rmdir($fileinfo->getRealPath()) : unlink($fileinfo->getRealPath());
}
rmdir($tempUploadDir);

echo "ALL_LIVE_MYSQL_PLANT_SCAN_PHOTO_TESTS_PASSED\n";
