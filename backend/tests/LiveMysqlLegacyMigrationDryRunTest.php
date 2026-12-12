<?php

declare(strict_types=1);

putenv('DB_HOST=' . (getenv('DB_HOST') ?: '127.0.0.1'));
putenv('DB_PORT=' . (getenv('DB_PORT') ?: '3306'));
putenv('DB_NAME=' . (getenv('DB_NAME') ?: 'leafittome_test'));
putenv('DB_USER=' . (getenv('DB_USER') ?: 'root'));
putenv('DB_PASS=' . (getenv('DB_PASS') !== false ? getenv('DB_PASS') : ''));

require __DIR__ . '/../config/database.php';
require __DIR__ . '/../src/Utils/Response.php';
require __DIR__ . '/../src/Utils/TokenGenerator.php';
require __DIR__ . '/../src/Repositories/UserRepository.php';
require __DIR__ . '/../src/Repositories/PlantRepository.php';
require __DIR__ . '/../src/Repositories/ScanRepository.php';
require __DIR__ . '/../src/Services/PhotoStorageService.php';
require __DIR__ . '/../src/Services/CloudinaryService.php';
require __DIR__ . '/../src/Services/LegacyPhotoMigrationService.php';

use LeafItToMe\Repositories\PdoUserRepository;
use LeafItToMe\Services\CloudinaryService;
use LeafItToMe\Services\LegacyPhotoMigrationService;
use LeafItToMe\Services\PhotoStorageService;

function assertSame7B(mixed $expected, mixed $actual, string $message): void
{
    if ($expected !== $actual) {
        fwrite(STDERR, "ASSERTION FAILED: $message\nExpected: " . var_export($expected, true) . "\nActual: " . var_export($actual, true) . "\n");
        exit(1);
    }
}

function assertTrue7B(bool $condition, string $message): void
{
    if (!$condition) {
        fwrite(STDERR, "ASSERTION FAILED: $message\n");
        exit(1);
    }
}

load_env_file(__DIR__ . '/../.env');
$pdo = db();
$pdo->exec('SET FOREIGN_KEY_CHECKS = 0');
$pdo->exec('TRUNCATE TABLE user_sessions');
$pdo->exec('TRUNCATE TABLE riwayat_pemindaian');
$pdo->exec('TRUNCATE TABLE tanaman');
$pdo->exec('TRUNCATE TABLE pengguna');
$pdo->exec('SET FOREIGN_KEY_CHECKS = 1');

$users = new PdoUserRepository($pdo);
$now = gmdate('Y-m-d H:i:s');
$users->create([
    'id_pengguna' => 'usr_mig_a',
    'nama' => 'Mig User A',
    'email' => 'mig_a@example.test',
    'no_telepon' => null,
    'foto_profil' => null,
    'password_hash' => password_hash('Secret123!', PASSWORD_BCRYPT),
    'role' => 'user',
    'created_at' => $now,
    'updated_at' => $now,
]);
$users->create([
    'id_pengguna' => 'usr_mig_b',
    'nama' => 'Mig User B',
    'email' => 'mig_b@example.test',
    'no_telepon' => null,
    'foto_profil' => null,
    'password_hash' => password_hash('Secret123!', PASSWORD_BCRYPT),
    'role' => 'user',
    'created_at' => $now,
    'updated_at' => $now,
]);

$tempStorageDir = sys_get_temp_dir() . DIRECTORY_SEPARATOR . 'leaf_f2c7b_' . bin2hex(random_bytes(4));
mkdir($tempStorageDir, 0750, true);
$photos = new PhotoStorageService($tempStorageDir);

// Create a real local PNG file for valid PHP local scan
$validPng = base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
$tmpSrc = $tempStorageDir . DIRECTORY_SEPARATOR . 'seed.png';
file_put_contents($tmpSrc, $validPng);
$validPhpRelPath = $photos->storeFromLocalPath('usr_mig_a', $tmpSrc, true);
unlink($tmpSrc);

$auditLogPath = $tempStorageDir . DIRECTORY_SEPARATOR . 'audit_dry_run.json';

$diseaseId = (string) $pdo->query('SELECT id_penyakit FROM penyakit LIMIT 1')->fetchColumn();

// Seed test records in leafittome_test:
$insertStmt = $pdo->prepare(
    "INSERT INTO riwayat_pemindaian (
        id_riwayat, id_pengguna, id_tanaman, id_penyakit, disease_label,
        foto_daun, cloud_image_url, cloudinary_public_id, confidence_score,
        tanggal_pemeriksaan, status_sinkronisasi, created_at, updated_at
    ) VALUES (?, ?, NULL, '$diseaseId', ?, ?, ?, ?, 0.9500, ?, 'synced', ?, ?)"
);

// 1. Private valid -> ALREADY_PRIVATE
$insertStmt->execute([
    'scn-priv-valid', 'usr_mig_a', 'Healthy', null,
    'https://res.cloudinary.com/amoce42r/image/private/v1/leafittome/scans/usr_mig_a/scn-priv-valid.jpg',
    'leafittome/scans/usr_mig_a/scn-priv-valid', $now, $now, $now,
]);
// 2. Private without public_id -> NEEDS_REPAIR
$insertStmt->execute([
    'scn-priv-no-pid', 'usr_mig_a', 'Healthy', null,
    'https://res.cloudinary.com/amoce42r/image/private/s--LeakedTok--/v1/leafittome/scans/usr_mig_a/no_pid.jpg',
    null, $now, $now, $now,
]);
// 3. Upload legacy whose asset is NOT found in Cloudinary -> BLOCKED
$insertStmt->execute([
    'scn-up-missing', 'usr_mig_a', 'Late Blight', null,
    'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/usr_mig_a/scn-up-missing.jpg',
    'leafittome/scans/usr_mig_a/scn-up-missing', $now, $now, $now,
]);
// 4. Upload legacy whose asset IS found (stubbed verifier) -> READY
$insertStmt->execute([
    'scn-up-ready', 'usr_mig_a', 'Late Blight', null,
    'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/usr_mig_a/scn-up-ready.jpg',
    'leafittome/scans/usr_mig_a/scn-up-ready', $now, $now, $now,
]);
// 5. PHP local missing file -> BLOCKED
$insertStmt->execute([
    'scn-php-missing', 'usr_mig_a', 'Leaf Mold', 'usr_mig_a/does_not_exist.png',
    '/api/scans/scn-php-missing/image', null, $now, $now, $now,
]);
// 6. PHP local valid file -> READY
$insertStmt->execute([
    'scn-php-valid', 'usr_mig_a', 'Leaf Mold', $validPhpRelPath,
    '/api/scans/scn-php-valid/image', null, $now, $now, $now,
]);
// 7. PHP local path traversal -> BLOCKED
$insertStmt->execute([
    'scn-php-traversal', 'usr_mig_a', 'Leaf Mold', '../../backend/.env',
    '/api/scans/scn-php-traversal/image', null, $now, $now, $now,
]);
// 8. User B scan for user isolation test
$insertStmt->execute([
    'scn-user-b', 'usr_mig_b', 'Healthy', null,
    'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/usr_mig_b/scn-user-b.jpg',
    'leafittome/scans/usr_mig_b/scn-user-b', $now, $now, $now,
]);

// Snapshot DB state before dry-run
$beforeRows = $pdo->query('SELECT id_riwayat, cloud_image_url, cloudinary_public_id, foto_daun FROM riwayat_pemindaian ORDER BY id_riwayat')->fetchAll(PDO::FETCH_ASSOC);

// Test 1 & 2: CLI option parsing (default dry-run, invalid flags rejected)
$defaultOpts = LegacyPhotoMigrationService::parseCliOptions(['script.php']);
assertSame7B(true, $defaultOpts['dry_run'], 'Default execution is dry-run');
assertSame7B(25, $defaultOpts['limit'], 'Default limit is 25');
assertSame7B('all', $defaultOpts['type'], 'Default type is all');

foreach ([
    ['script.php', '--unknown-flag'],
    ['script.php', '--limit=0'],
    ['script.php', '--limit=abc'],
    ['script.php', '--type=invalid'],
    ['script.php', '--user-id='],
    ['script.php', '--scan-id='],
    ['script.php', '--execute'],
    ['script.php', '--execute', '--confirm-db=leafittome', '--user-id=usr_mig_a'],
    ['script.php', '--execute', '--confirm-db=leafittome_test', '--limit=6', '--user-id=usr_mig_a'],
    ['script.php', '--execute', '--confirm-db=leafittome_test'],
] as $badArgv) {
    $threw = false;
    try {
        LegacyPhotoMigrationService::parseCliOptions($badArgv);
    } catch (InvalidArgumentException) {
        $threw = true;
    }
    assertTrue7B($threw, 'Invalid CLI args rejected: ' . implode(' ', $badArgv));
}

$testSecret = 'super_secret_never_logged_999';
$cloudinary = new CloudinaryService('amoce42r', 'pub_key_test', $testSecret, 'leafittome/scans');

// Verifier stub: only scn-up-ready exists in Cloudinary; scn-up-missing returns 404
$verifier = static function (string $deliveryType, string $publicId): array {
    if ($deliveryType === 'upload' && $publicId === 'leafittome/scans/usr_mig_a/scn-up-ready') {
        return ['exists' => true, 'status' => 200, 'error' => null];
    }
    return ['exists' => false, 'status' => 404, 'error' => 'Resource not found'];
};

$service = new LegacyPhotoMigrationService($pdo, $cloudinary, $photos, 'amoce42r', $verifier);

// Run dry-run for User A
$optsA = LegacyPhotoMigrationService::parseCliOptions([
    'script.php',
    '--user-id=usr_mig_a',
    '--limit=25',
    '--audit-log=' . $auditLogPath,
]);
$report1 = $service->runDryRun($optsA);

assertSame7B('dry_run', $report1['mode'], 'Report mode is dry_run');
assertSame7B(7, $report1['summary']['total_inspected'], 'User A has 7 scans (User B isolated)');
assertSame7B(2, $report1['summary']['READY'], 'User A has 2 READY scans (scn-up-ready, scn-php-valid)');
assertSame7B(2, $report1['summary']['estimated_uploads'], 'Estimated uploads == 2');
assertSame7B(1, $report1['summary']['ALREADY_PRIVATE'], '1 ALREADY_PRIVATE');
assertSame7B(1, $report1['summary']['NEEDS_REPAIR'], '1 NEEDS_REPAIR');
assertSame7B(3, $report1['summary']['BLOCKED'], '3 BLOCKED (missing upload, missing php, path traversal)');

$byId = [];
foreach ($report1['records'] as $rec) {
    $byId[$rec['scan_id']] = $rec;
}
assertSame7B('ALREADY_PRIVATE', $byId['scn-priv-valid']['migration_status'], 'Private valid skipped');
assertSame7B('NEEDS_REPAIR', $byId['scn-priv-no-pid']['migration_status'], 'Private without public_id -> NEEDS_REPAIR');
assertSame7B('BLOCKED', $byId['scn-up-missing']['migration_status'], 'Upload missing in Cloudinary -> BLOCKED');
assertSame7B('READY', $byId['scn-up-ready']['migration_status'], 'Upload verified in Cloudinary -> READY');
assertSame7B('BLOCKED', $byId['scn-php-missing']['migration_status'], 'PHP missing file -> BLOCKED');
assertSame7B('READY', $byId['scn-php-valid']['migration_status'], 'PHP valid file -> READY');
assertSame7B('BLOCKED', $byId['scn-php-traversal']['migration_status'], 'PHP path traversal -> BLOCKED');

// Test 10 & 11: DB unchanged and local file still intact
$afterRows = $pdo->query('SELECT id_riwayat, cloud_image_url, cloudinary_public_id, foto_daun FROM riwayat_pemindaian ORDER BY id_riwayat')->fetchAll(PDO::FETCH_ASSOC);
assertSame7B($beforeRows, $afterRows, 'Dry-run did not modify MySQL database');
assertTrue7B(is_file($tempStorageDir . DIRECTORY_SEPARATOR . str_replace('/', DIRECTORY_SEPARATOR, $validPhpRelPath)), 'Dry-run did not delete local PHP file');

// Test 12: Audit log has no secret, no signed URL, no /s--...--/
assertTrue7B(is_file($auditLogPath), 'Audit log written outside webroot');
$auditRaw = (string) file_get_contents($auditLogPath);
assertTrue7B(!str_contains($auditRaw, $testSecret), 'Audit log does not contain API Secret');
assertTrue7B(!str_contains($auditRaw, '/s--'), 'Audit log does not contain /s--...--/ token');
assertTrue7B(!str_contains($auditRaw, 'api.cloudinary.com/v1_1/amoce42r/image/download'), 'Audit log does not contain signed download URL');

// Test 13: Repeated dry-run gives consistent summary & statuses
$report2 = $service->runDryRun($optsA);
assertSame7B($report1['summary'], $report2['summary'], 'Repeated dry-run summary is consistent');

// Test 14: Valid --execute options parsing & stubbed pilot execution + reconciliation
$execOpts = LegacyPhotoMigrationService::parseCliOptions([
    'script.php',
    '--execute',
    '--confirm-db=leafittome_test',
    '--scan-id=scn-php-valid',
    '--audit-log=' . $tempStorageDir . DIRECTORY_SEPARATOR . 'exec_stub.json',
]);
assertSame7B(true, $execOpts['execute'], 'Execute flag enabled');
assertSame7B(false, $execOpts['dry_run'], 'Dry-run false in execute mode');
assertSame7B(5, $execOpts['limit'], 'Batch execute default limit is 5');

$stubUploader = static function (string $localPath, string $userId, string $scanId): array {
    return [
        'public_id' => "leafittome/scans/$userId/{$scanId}_priv",
        'secure_url' => "https://res.cloudinary.com/amoce42r/image/private/s--StubTok--/v1/leafittome/scans/$userId/{$scanId}_priv.png",
        'version' => 1,
        'format' => 'png',
    ];
};
$execService = new LegacyPhotoMigrationService($pdo, $cloudinary, $photos, 'amoce42r', $verifier, $stubUploader);
$execReport = $execService->runExecute($execOpts);
assertSame7B(1, $execReport['summary']['MIGRATED'], 'Stubbed pilot execute migrated 1 scan');
$migratedUrl = (string) $pdo->query("SELECT cloud_image_url FROM riwayat_pemindaian WHERE id_riwayat = 'scn-php-valid'")->fetchColumn();
assertTrue7B(str_contains($migratedUrl, '/image/private/') && !str_contains($migratedUrl, '/s--'), 'Migrated URL is normalized private URL');

// Cleanup temp storage dir
$it = new RecursiveIteratorIterator(
    new RecursiveDirectoryIterator($tempStorageDir, RecursiveDirectoryIterator::SKIP_DOTS),
    RecursiveIteratorIterator::CHILD_FIRST
);
foreach ($it as $fileinfo) {
    $fileinfo->isDir() ? rmdir($fileinfo->getRealPath()) : unlink($fileinfo->getRealPath());
}
rmdir($tempStorageDir);

echo "ALL_LIVE_MYSQL_LEGACY_MIGRATION_DRY_RUN_TESTS_PASSED (13/13 scenarios)\n";
