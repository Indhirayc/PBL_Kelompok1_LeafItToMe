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
require __DIR__ . '/../src/Services/CloudinaryService.php';
require __DIR__ . '/../src/Services/SyncService.php';
require __DIR__ . '/../src/Middleware/AuthMiddleware.php';
require __DIR__ . '/../src/Controllers/AuthController.php';
require __DIR__ . '/../src/Controllers/ScanController.php';

use LeafItToMe\Controllers\AuthController;
use LeafItToMe\Controllers\ScanController;
use LeafItToMe\Middleware\AuthMiddleware;
use LeafItToMe\Repositories\PdoPlantRepository;
use LeafItToMe\Repositories\PdoScanRepository;
use LeafItToMe\Repositories\PdoSessionRepository;
use LeafItToMe\Repositories\PdoUserRepository;
use LeafItToMe\Services\AuthService;
use LeafItToMe\Services\CloudinaryService;
use LeafItToMe\Services\PhotoStorageService;
use LeafItToMe\Services\ScanService;
use LeafItToMe\Services\SyncService;
use LeafItToMe\Utils\HttpException;

function assertTrue5B(bool $cond, string $message): void
{
    if (!$cond) {
        throw new RuntimeException("ASSERTION FAILED: $message");
    }
}

function assertSame5B(mixed $expected, mixed $actual, string $message): void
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

$authService = new AuthService($userRepo, $sessionRepo, 3600, 'f2c5b-test-pepper');
$middleware = new AuthMiddleware($authService);
$authCtrl = new AuthController($authService);

$tempUploadDir = sys_get_temp_dir() . DIRECTORY_SEPARATOR . 'leafittome_f2c5b_' . bin2hex(random_bytes(4));
mkdir($tempUploadDir, 0750, true);

$testApiKey = 'test_api_key_5b';
$testApiSecret = 'super_secret_5b_never_expose';
$cloudinary = new CloudinaryService(
    cloudName: 'amoce42r',
    apiKey: $testApiKey,
    apiSecret: $testApiSecret,
    uploadFolder: 'leafittome/scans'
);

$scanService = new ScanService($pdo, $scanRepo, $plantRepo);
$photoService = new PhotoStorageService($tempUploadDir);
$scanCtrl = new ScanController($scanService, $photoService, $cloudinary);

// 1. Missing Bearer token -> 401
$unauth401 = false;
try {
    $middleware->authenticate(null);
} catch (HttpException $e) {
    $unauth401 = ($e->statusCode === 401);
}
assertTrue5B($unauth401, 'Missing Bearer token rejected with 401');

// Register User A & User B
[, $regA] = $authCtrl->register(['nama' => 'Deliv A', 'email' => 'deliv.a@example.com', 'password' => 'Password123']);
[, $regB] = $authCtrl->register(['nama' => 'Deliv B', 'email' => 'deliv.b@example.com', 'password' => 'Password123']);
$userA = $middleware->authenticate('Bearer ' . $regA['access_token'])['user'];
$userB = $middleware->authenticate('Bearer ' . $regB['access_token'])['user'];

// Create 3 scans for User A: private Cloudinary, legacy public upload, legacy private PHP
$scanCtrl->store($userA, ['id_riwayat' => 'scn-priv-1', 'nama_penyakit' => 'Late Blight', 'confidence_score' => 0.91]);
$scanCtrl->store($userA, ['id_riwayat' => 'scn-pub-legacy', 'nama_penyakit' => 'Healthy', 'confidence_score' => 0.97]);
$scanCtrl->store($userA, ['id_riwayat' => 'scn-php-legacy', 'nama_penyakit' => 'Leaf Mold', 'confidence_score' => 0.88]);

// Attach private Cloudinary metadata to scn-priv-1
$privPubId = 'leafittome/scans/' . $userA['id_pengguna'] . '/scn-priv-1_abcd1234';
$privStoredUrl = "https://res.cloudinary.com/amoce42r/image/private/v1/{$privPubId}.png";
$scanRepo->confirmCloudinaryUpload('scn-priv-1', $userA['id_pengguna'], $privPubId, $privStoredUrl, gmdate('Y-m-d H:i:s'));

// Attach legacy public upload metadata to scn-pub-legacy
$pubLegacyId = 'leafittome/scans/' . $userA['id_pengguna'] . '/scn-pub_legacy12';
$pubLegacyUrl = "https://res.cloudinary.com/amoce42r/image/upload/v1/{$pubLegacyId}.jpg";
$scanRepo->confirmCloudinaryUpload('scn-pub-legacy', $userA['id_pengguna'], $pubLegacyId, $pubLegacyUrl, gmdate('Y-m-d H:i:s'));

// Attach legacy private PHP photo to scn-php-legacy
$validPngBytes = base64_decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='
);
$tmpPng = $tempUploadDir . DIRECTORY_SEPARATOR . 'php_legacy.png';
file_put_contents($tmpPng, $validPngBytes);
$relPath = $photoService->storeFromLocalPath($userA['id_pengguna'], $tmpPng, true);
$scanService->attachPhotoForUser('scn-php-legacy', $userA['id_pengguna'], $relPath, '/api/scans/scn-php-legacy/image');

// 2 & 5. Scan owned by another user -> 403 (no URL returned)
$forbidden403 = false;
try {
    $scanCtrl->getImageUrl($userB, 'scn-priv-1');
} catch (HttpException $e) {
    $forbidden403 = ($e->statusCode === 403);
}
assertTrue5B($forbidden403, 'User B requesting image-url for User A scan rejected with 403');

// 3. Nonexistent scan -> 404
$notFound404 = false;
try {
    $scanCtrl->getImageUrl($userA, 'scn-does-not-exist');
} catch (HttpException $e) {
    $notFound404 = ($e->statusCode === 404);
}
assertTrue5B($notFound404, 'Nonexistent scan rejected with 404');

// 4, 8, 9, 10. Own private asset -> temporary signed delivery URL created, TTL=300s, no secret in response, not stored permanently in MySQL
[$status, $privRes] = $scanCtrl->getImageUrl($userA, 'scn-priv-1');
assertSame5B(200, $status, 'Owner gets 200 for private image-url');
assertSame5B('private', $privRes['delivery_type'], 'delivery_type is private');
assertTrue5B(is_string($privRes['expires_at']) && $privRes['expires_at'] !== '', 'expires_at provided');
assertTrue5B(str_starts_with($privRes['image_url'], 'https://api.cloudinary.com/v1_1/amoce42r/image/download?'), 'Signed download endpoint URL returned');
assertTrue5B(!str_contains(json_encode($privRes) ?: '', $testApiSecret), 'API Secret NEVER appears in response');

// Verify TTL & query signature
$queryStr = (string) parse_url($privRes['image_url'], PHP_URL_QUERY);
parse_str($queryStr, $qParams);
assertSame5B('private', $qParams['type'] ?? null, 'Query has type=private');
assertSame5B($privPubId, $qParams['public_id'] ?? null, 'Query uses server-stored public_id');
assertSame5B('png', $qParams['format'] ?? null, 'Query format matches stored extension');
$ttlDiff = ((int) $qParams['expires_at']) - ((int) $qParams['timestamp']);
assertSame5B(300, $ttlDiff, 'TTL is 300 seconds (5 minutes)');

// Verify SHA-1 signature matches canonical sorted params
$expectedSignStr = 'expires_at=' . $qParams['expires_at']
    . '&format=' . $qParams['format']
    . '&public_id=' . $qParams['public_id']
    . '&timestamp=' . $qParams['timestamp']
    . '&type=private'
    . $testApiSecret;
assertSame5B(sha1($expectedSignStr), $qParams['signature'] ?? null, 'Delivery download signature matches SHA-1 spec');

// Verify temporary signed URL was NOT persisted to MySQL cloud_image_url
$dbUrl = $pdo->query("SELECT cloud_image_url FROM riwayat_pemindaian WHERE id_riwayat = 'scn-priv-1'")->fetchColumn();
assertSame5B($privStoredUrl, $dbUrl, 'Temporary signed URL is NOT saved as permanent URL in MySQL');

// 6. Legacy public upload asset remains compatible
[$status, $pubRes] = $scanCtrl->getImageUrl($userA, 'scn-pub-legacy');
assertSame5B(200, $status, 'Legacy public upload returns 200');
assertSame5B('upload', $pubRes['delivery_type'], 'delivery_type is upload');
assertSame5B($pubLegacyUrl, $pubRes['image_url'], 'Legacy upload URL returned');
assertSame5B(null, $pubRes['expires_at'], 'Legacy upload has no expires_at');

// 7. Legacy private PHP photo remains accessible via both image-url and binary getImage
[$status, $phpUrlRes] = $scanCtrl->getImageUrl($userA, 'scn-php-legacy');
assertSame5B(200, $status, 'Legacy PHP private returns 200 on image-url');
assertSame5B('php_private', $phpUrlRes['delivery_type'], 'delivery_type is php_private');
assertSame5B('/api/scans/scn-php-legacy/image', $phpUrlRes['image_url'], 'Legacy PHP relative path returned');

[$status, $phpBin] = $scanCtrl->getImage($userA, 'scn-php-legacy');
assertSame5B(200, $status, 'Legacy PHP binary getImage remains accessible');
assertSame5B('image/png', $phpBin['mime'], 'Legacy PHP binary MIME is image/png');

// 8. Private URL without cloudinary_public_id MUST be rejected (422), never categorized as upload
$scanCtrl->store($userA, ['id_riwayat' => 'scn-priv-no-pid', 'nama_penyakit' => 'Late Blight', 'confidence_score' => 0.90]);
$pdo->exec("UPDATE riwayat_pemindaian
    SET cloud_image_url = 'https://res.cloudinary.com/amoce42r/image/private/v1765000000/leafittome/scans/usr-a/missing_pid.jpg',
        cloudinary_public_id = NULL
    WHERE id_riwayat = 'scn-priv-no-pid'");
$missingPidStatus = null;
try {
    $scanCtrl->getImageUrl($userA, 'scn-priv-no-pid');
} catch (HttpException $e) {
    $missingPidStatus = $e->statusCode;
}
assertSame5B(422, $missingPidStatus, 'Private URL without cloudinary_public_id is rejected with 422');

// 9. Stage F2C.6C: Private URL normalization, foreign host rejection, confirm idempotency, API protection, and data remediation
$rawTokenUrl = 'https://res.cloudinary.com/amoce42r/image/private/s--AbCdEf12--/v1/' . $privPubId . '.png';
assertSame5B($privStoredUrl, $cloudinary->normalizePrivateSecureUrl($rawTokenUrl), 'Private URL with /s--...--/ is normalized');
assertSame5B($privStoredUrl, $cloudinary->normalizePrivateSecureUrl($privStoredUrl), 'Private URL without /s--...--/ remains valid');
assertSame5B($pubLegacyUrl, CloudinaryService::stripPrivateDeliveryTokenIfPresent($pubLegacyUrl), 'Legacy upload URL is untouched');
assertSame5B('/api/scans/scn-php-legacy/image', CloudinaryService::stripPrivateDeliveryTokenIfPresent('/api/scans/scn-php-legacy/image'), 'PHP local URL is untouched');

$foreignHostStatus = null;
try {
    $cloudinary->normalizePrivateSecureUrl('https://evil.example.com/amoce42r/image/private/s--xx--/v1/test.jpg');
} catch (HttpException $e) {
    $foreignHostStatus = $e->statusCode;
}
assertSame5B(422, $foreignHostStatus, 'Foreign hostname is rejected with 422');

// Confirm upload with /s--...--/ stores normalized URL AND remains idempotent on retry
$scanCtrl->store($userA, ['id_riwayat' => 'scn-norm-confirm', 'nama_penyakit' => 'Healthy', 'confidence_score' => 0.95]);
[$sigStatus, $sigPayload] = $scanCtrl->requestImageSignature($userA, 'scn-norm-confirm');
assertSame5B(200, $sigStatus, 'Signature for scn-norm-confirm returns 200');
$normFullPublicId = $sigPayload['folder'] . '/' . $sigPayload['public_id'];
$normVersion = 1765001234;
$normRespSig = sha1("public_id={$normFullPublicId}&version={$normVersion}{$testApiSecret}");
$normRawSecureUrl = "https://res.cloudinary.com/amoce42r/image/private/s--TokEn999--/v{$normVersion}/{$normFullPublicId}.jpg";
$normExpectedUrl = "https://res.cloudinary.com/amoce42r/image/private/v{$normVersion}/{$normFullPublicId}.jpg";

$confirmBody = [
    'public_id' => $normFullPublicId,
    'version' => $normVersion,
    'signature' => $normRespSig,
    'secure_url' => $normRawSecureUrl,
    'resource_type' => 'image',
    'format' => 'jpg',
    'type' => 'private',
];
[$cStatus1, $cRes1] = $scanCtrl->confirmImageUpload($userA, 'scn-norm-confirm', $confirmBody);
assertSame5B(200, $cStatus1, 'Confirm with /s--...--/ succeeds');
assertSame5B($normExpectedUrl, $cRes1['cloud_image_url'], 'Confirmed cloud_image_url is normalized');

// Idempotent retry with the same /s--...--/ payload
[$cStatus2, $cRes2] = $scanCtrl->confirmImageUpload($userA, 'scn-norm-confirm', $confirmBody);
assertSame5B(200, $cStatus2, 'Idempotent confirm retry with /s--...--/ succeeds');
assertSame5B($normExpectedUrl, $cRes2['cloud_image_url'], 'Idempotent confirm retry returns normalized URL');

// Simulate legacy DB row still containing /s--...--/ and verify /scans, /sync/pull, and remediation
$pdo->prepare('UPDATE riwayat_pemindaian SET cloud_image_url = ? WHERE id_riwayat = ?')
    ->execute([$normRawSecureUrl, 'scn-norm-confirm']);

[$listStatus, $listPayload] = $scanCtrl->index($userA);
assertSame5B(200, $listStatus, 'GET /scans returns 200');
$listedItem = null;
foreach ($listPayload['scans'] as $s) {
    if ($s['id_riwayat'] === 'scn-norm-confirm') {
        $listedItem = $s;
        break;
    }
}
assertTrue5B($listedItem !== null && !str_contains((string) $listedItem['cloud_image_url'], '/s--'), 'GET /scans never exposes /s--...--/');

$syncService = new SyncService($pdo, $plantRepo, $scanRepo);
$pullA = $syncService->pullChanges($userA['id_pengguna'], []);
$pulledNorm = null;
foreach ($pullA['scans'] as $s) {
    if ($s['id_riwayat'] === 'scn-norm-confirm') {
        $pulledNorm = $s;
        break;
    }
}
assertTrue5B($pulledNorm !== null && !str_contains((string) $pulledNorm['cloud_image_url'], '/s--'), 'GET /sync/pull never exposes /s--...--/');

$pullB = $syncService->pullChanges($userB['id_pengguna'], []);
assertSame5B(0, count($pullB['scans']), 'User B pull does not receive User A scans');

// Idempotent existing-data remediation
$rem1 = $cloudinary->remediateStoredPrivateUrls($pdo);
assertSame5B(1, $rem1['updated'], 'Remediation updates exactly 1 private row with token');
assertSame5B(1, $rem1['skipped_missing_public_id'], 'Remediation skips private row without public_id');
$rem2 = $cloudinary->remediateStoredPrivateUrls($pdo);
assertSame5B(0, $rem2['updated'], 'Second remediation run is idempotent (0 updates)');

// Cleanup temp dir
$it = new RecursiveIteratorIterator(
    new RecursiveDirectoryIterator($tempUploadDir, RecursiveDirectoryIterator::SKIP_DOTS),
    RecursiveIteratorIterator::CHILD_FIRST
);
foreach ($it as $fileinfo) {
    $fileinfo->isDir() ? rmdir($fileinfo->getRealPath()) : unlink($fileinfo->getRealPath());
}
rmdir($tempUploadDir);

echo "ALL_LIVE_MYSQL_CLOUDINARY_SIGNED_DELIVERY_TESTS_PASSED (10/10 scenarios)\n";
