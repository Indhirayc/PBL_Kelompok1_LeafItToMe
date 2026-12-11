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
use LeafItToMe\Utils\HttpException;

function assertTrueF2C(bool $cond, string $message): void
{
    if (!$cond) {
        throw new RuntimeException("ASSERTION FAILED: $message");
    }
}

function assertSameF2C(mixed $expected, mixed $actual, string $message): void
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

$authService = new AuthService($userRepo, $sessionRepo, 3600, 'f2c1-test-pepper');
$middleware = new AuthMiddleware($authService);
$authCtrl = new AuthController($authService);

$tempUploadDir = sys_get_temp_dir() . DIRECTORY_SEPARATOR . 'leafittome_f2c1_' . bin2hex(random_bytes(4));
mkdir($tempUploadDir, 0750, true);

$testApiKey = 'test_api_key_12345';
$testApiSecret = 'super_secret_test_only_never_expose';
$cloudinaryService = new CloudinaryService(
    cloudName: 'amoce42r',
    apiKey: $testApiKey,
    apiSecret: $testApiSecret,
    uploadFolder: 'leafittome/scans'
);

$scanService = new ScanService($pdo, $scanRepo, $plantRepo);
$photoService = new PhotoStorageService($tempUploadDir);
$scanCtrl = new ScanController($scanService, $photoService, $cloudinaryService);

// Register User A & User B
[, $regA] = $authCtrl->register(['nama' => 'Cloud A', 'email' => 'cloud.a@example.com', 'password' => 'Password123']);
[, $regB] = $authCtrl->register(['nama' => 'Cloud B', 'email' => 'cloud.b@example.com', 'password' => 'Password123']);
$userA = $middleware->authenticate('Bearer ' . $regA['access_token'])['user'];
$userB = $middleware->authenticate('Bearer ' . $regB['access_token'])['user'];

// Create Scan for User A + Legacy private PHP scan for User A
$scanCtrl->store($userA, [
    'id_riwayat' => 'scn-cloud-1',
    'nama_penyakit' => 'Late Blight',
    'confidence_score' => 0.91,
]);
$scanCtrl->store($userA, [
    'id_riwayat' => 'scn-legacy-php',
    'nama_penyakit' => 'Healthy',
    'confidence_score' => 0.98,
]);

// 1 & 2. Signature generation + API Secret never appears in response
[$status, $sigRes] = $scanCtrl->requestImageSignature($userA, 'scn-cloud-1');
assertSameF2C(200, $status, 'Request signature returns 200');
assertSameF2C('amoce42r', $sigRes['cloud_name'], 'Cloud name is amoce42r');
assertSameF2C($testApiKey, $sigRes['api_key'], 'API key returned');
assertSameF2C('private', $sigRes['type'], 'Delivery type is private');
assertSameF2C('image', $sigRes['resource_type'], 'resource_type is image');
assertTrueF2C(str_starts_with($sigRes['folder'], 'leafittome/scans/' . $userA['id_pengguna']), 'User-scoped folder');
assertTrueF2C(str_starts_with($sigRes['public_id'], 'scn-cloud-1_'), 'Server-generated public_id');
assertTrueF2C(strlen($sigRes['signature']) === 40, 'SHA-1 40-char hex signature');
assertTrueF2C(!str_contains(json_encode($sigRes) ?: '', $testApiSecret), 'API Secret NEVER exposed in response');

// Verify upload signature matches official Cloudinary SHA-1 algorithm including type=private
$expectedUploadString = 'allowed_formats=' . $sigRes['allowed_formats']
    . '&folder=' . $sigRes['folder']
    . '&public_id=' . $sigRes['public_id']
    . '&timestamp=' . $sigRes['timestamp']
    . '&type=' . $sigRes['type']
    . $testApiSecret;
assertSameF2C(sha1($expectedUploadString), $sigRes['signature'], 'Upload signature matches official Cloudinary SHA-1 spec');

// 3. Cross-user signature request rejected -> 403
$sigForbidden = false;
try {
    $scanCtrl->requestImageSignature($userB, 'scn-cloud-1');
} catch (HttpException $e) {
    $sigForbidden = ($e->statusCode === 403);
}
assertTrueF2C($sigForbidden, 'User B cannot request signature for User A scan');

$fullPublicId = $sigRes['folder'] . '/' . $sigRes['public_id'];
$version = 1765000001;
$validResponseSig = sha1("public_id={$fullPublicId}&version={$version}{$testApiSecret}");
$validSecureUrl = "https://res.cloudinary.com/amoce42r/image/private/v{$version}/{$fullPublicId}.jpg";

// 4. Cross-user confirm upload rejected -> 403
$confirmForbidden = false;
try {
    $scanCtrl->confirmImageUpload($userB, 'scn-cloud-1', [
        'public_id' => $fullPublicId,
        'version' => $version,
        'signature' => $validResponseSig,
        'secure_url' => $validSecureUrl,
        'resource_type' => 'image',
        'format' => 'jpg',
    ]);
} catch (HttpException $e) {
    $confirmForbidden = ($e->statusCode === 403);
}
assertTrueF2C($confirmForbidden, 'User B cannot confirm upload for User A scan');

// 5. Invalid response signature rejected -> 422
$badSigRejected = false;
try {
    $scanCtrl->confirmImageUpload($userA, 'scn-cloud-1', [
        'public_id' => $fullPublicId,
        'version' => $version,
        'signature' => str_repeat('0', 40),
        'secure_url' => $validSecureUrl,
        'resource_type' => 'image',
        'format' => 'jpg',
    ]);
} catch (HttpException $e) {
    $badSigRejected = ($e->statusCode === 422);
}
assertTrueF2C($badSigRejected, 'Invalid Cloudinary response signature rejected with 422');

// 6. Mismatched public_id rejected -> 422
$badPublicIdRejected = false;
$wrongPublicId = $sigRes['folder'] . '/wrong_id';
try {
    $scanCtrl->confirmImageUpload($userA, 'scn-cloud-1', [
        'public_id' => $wrongPublicId,
        'version' => $version,
        'signature' => sha1("public_id={$wrongPublicId}&version={$version}{$testApiSecret}"),
        'secure_url' => "https://res.cloudinary.com/amoce42r/image/upload/v{$version}/{$wrongPublicId}.jpg",
        'resource_type' => 'image',
        'format' => 'jpg',
    ]);
} catch (HttpException $e) {
    $badPublicIdRejected = ($e->statusCode === 422);
}
assertTrueF2C($badPublicIdRejected, 'Mismatched public_id rejected with 422');

// 7. Non-Cloudinary host / wrong cloud_name rejected -> 422
$badHostRejected = false;
try {
    $scanCtrl->confirmImageUpload($userA, 'scn-cloud-1', [
        'public_id' => $fullPublicId,
        'version' => $version,
        'signature' => $validResponseSig,
        'secure_url' => 'https://evil.example.com/amoce42r/image/upload/photo.jpg',
        'resource_type' => 'image',
        'format' => 'jpg',
    ]);
} catch (HttpException $e) {
    $badHostRejected = ($e->statusCode === 422);
}
assertTrueF2C($badHostRejected, 'Non-Cloudinary host rejected with 422');

// 7b. Public /image/upload/ URL rejected for new private-authorized upload -> 422
$publicUploadRejected = false;
try {
    $scanCtrl->confirmImageUpload($userA, 'scn-cloud-1', [
        'public_id' => $fullPublicId,
        'version' => $version,
        'signature' => $validResponseSig,
        'secure_url' => "https://res.cloudinary.com/amoce42r/image/upload/v{$version}/{$fullPublicId}.jpg",
        'resource_type' => 'image',
        'format' => 'jpg',
    ]);
} catch (HttpException $e) {
    $publicUploadRejected = ($e->statusCode === 422);
}
assertTrueF2C($publicUploadRejected, 'Public /image/upload/ URL rejected for new private upload');

// Valid private confirm succeeds and persists to MySQL
[$status, $confirm1] = $scanCtrl->confirmImageUpload($userA, 'scn-cloud-1', [
    'public_id' => $fullPublicId,
    'version' => $version,
    'signature' => $validResponseSig,
    'secure_url' => $validSecureUrl,
    'resource_type' => 'image',
    'format' => 'jpg',
    'type' => 'private',
]);
assertSameF2C(200, $status, 'Valid private confirm returns 200');
assertSameF2C($validSecureUrl, $confirm1['cloud_image_url'], 'private secure_url saved');
assertSameF2C($fullPublicId, $confirm1['cloudinary_public_id'], 'cloudinary_public_id saved');

// 8. Idempotent retry of confirm
[$status, $confirmRetry] = $scanCtrl->confirmImageUpload($userA, 'scn-cloud-1', [
    'public_id' => $fullPublicId,
    'version' => $version,
    'signature' => $validResponseSig,
    'secure_url' => $validSecureUrl,
    'resource_type' => 'image',
    'format' => 'jpg',
    'type' => 'private',
]);
assertSameF2C(200, $status, 'Retry confirm is idempotent (200)');
assertSameF2C($validSecureUrl, $confirmRetry['cloud_image_url'], 'secure_url preserved on retry');

// 8b. Legacy /image/upload/ already-confirmed scan remains idempotent on confirm retry
$scanCtrl->store($userA, [
    'id_riwayat' => 'scn-legacy-upload',
    'nama_penyakit' => 'Healthy',
    'confidence_score' => 0.96,
]);
$legacyPubId = 'leafittome/scans/' . $userA['id_pengguna'] . '/legacy_u1';
$legacyUrl = "https://res.cloudinary.com/amoce42r/image/upload/v{$version}/{$legacyPubId}.jpg";
$legacySig = sha1("public_id={$legacyPubId}&version={$version}{$testApiSecret}");
$scanRepo->confirmCloudinaryUpload('scn-legacy-upload', $userA['id_pengguna'], $legacyPubId, $legacyUrl, gmdate('Y-m-d H:i:s'));
[$status, $legacyRetry] = $scanCtrl->confirmImageUpload($userA, 'scn-legacy-upload', [
    'public_id' => $legacyPubId,
    'version' => $version,
    'signature' => $legacySig,
    'secure_url' => $legacyUrl,
    'resource_type' => 'image',
    'format' => 'jpg',
]);
assertSameF2C(200, $status, 'Legacy /image/upload/ confirmed scan remains idempotent');
assertSameF2C($legacyUrl, $legacyRetry['cloud_image_url'], 'Legacy /image/upload/ URL preserved');

// 9. Legacy scan with private PHP photo remains accessible
$validPngBytes = base64_decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='
);
$tmpPng = $tempUploadDir . DIRECTORY_SEPARATOR . 'legacy.png';
file_put_contents($tmpPng, $validPngBytes);
$relPath = $photoService->storeFromLocalPath($userA['id_pengguna'], $tmpPng, true);
$scanService->attachPhotoForUser('scn-legacy-php', $userA['id_pengguna'], $relPath, '/api/scans/scn-legacy-php/image');
[$status, $legacyImg] = $scanCtrl->getImage($userA, 'scn-legacy-php');
assertSameF2C(200, $status, 'Legacy private PHP scan image remains accessible');
assertSameF2C('image/png', $legacyImg['mime'], 'Legacy private PHP image MIME valid');

// 10. Incomplete Cloudinary config returns safe 503 error
$incompleteCloudinary = new CloudinaryService(cloudName: 'amoce42r', apiKey: '', apiSecret: '');
$incompleteCtrl = new ScanController($scanService, $photoService, $incompleteCloudinary);
$config503 = false;
try {
    $incompleteCtrl->requestImageSignature($userA, 'scn-cloud-1');
} catch (HttpException $e) {
    $config503 = ($e->statusCode === 503);
}
assertTrueF2C($config503, 'Incomplete Cloudinary config returns safe 503');

// Cleanup temp dir
$it = new RecursiveIteratorIterator(
    new RecursiveDirectoryIterator($tempUploadDir, RecursiveDirectoryIterator::SKIP_DOTS),
    RecursiveIteratorIterator::CHILD_FIRST
);
foreach ($it as $fileinfo) {
    $fileinfo->isDir() ? rmdir($fileinfo->getRealPath()) : unlink($fileinfo->getRealPath());
}
rmdir($tempUploadDir);

echo "ALL_LIVE_MYSQL_CLOUDINARY_SIGNED_UPLOAD_TESTS_PASSED (10/10 scenarios)\n";
