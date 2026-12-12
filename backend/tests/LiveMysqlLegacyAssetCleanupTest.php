<?php

declare(strict_types=1);

putenv('DB_HOST=' . (getenv('DB_HOST') ?: '127.0.0.1'));
putenv('DB_PORT=' . (getenv('DB_PORT') ?: '3306'));
putenv('DB_NAME=' . (getenv('DB_NAME') ?: 'leafittome_test'));
putenv('DB_USER=' . (getenv('DB_USER') ?: 'root'));
putenv('DB_PASS=' . (getenv('DB_PASS') !== false ? getenv('DB_PASS') : ''));

require __DIR__ . '/../config/database.php';
require __DIR__ . '/../src/Utils/Response.php';
require __DIR__ . '/../src/Repositories/UserRepository.php';
require __DIR__ . '/../src/Services/CloudinaryService.php';
require __DIR__ . '/../src/Services/LegacyAssetCleanupService.php';

use LeafItToMe\Repositories\PdoUserRepository;
use LeafItToMe\Services\CloudinaryService;
use LeafItToMe\Services\LegacyAssetCleanupService;

function assertSame7E(mixed $expected, mixed $actual, string $message): void
{
    if ($expected !== $actual) {
        fwrite(STDERR, "ASSERTION FAILED: $message\nExpected: " . var_export($expected, true) . "\nActual: " . var_export($actual, true) . "\n");
        exit(1);
    }
}

function assertTrue7E(bool $condition, string $message): void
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
    'id_pengguna' => 'usr_cln_a',
    'nama' => 'Cleanup A',
    'email' => 'cln_a@example.test',
    'no_telepon' => null,
    'foto_profil' => null,
    'password_hash' => password_hash('Secret123!', PASSWORD_BCRYPT),
    'role' => 'user',
    'created_at' => $now,
    'updated_at' => $now,
]);
$users->create([
    'id_pengguna' => 'usr_cln_b',
    'nama' => 'Cleanup B',
    'email' => 'cln_b@example.test',
    'no_telepon' => null,
    'foto_profil' => null,
    'password_hash' => password_hash('Secret123!', PASSWORD_BCRYPT),
    'role' => 'user',
    'created_at' => $now,
    'updated_at' => $now,
]);

$diseaseId = (string) $pdo->query('SELECT id_penyakit FROM penyakit LIMIT 1')->fetchColumn();
$ins = $pdo->prepare(
    "INSERT INTO riwayat_pemindaian (
        id_riwayat, id_pengguna, id_tanaman, id_penyakit, disease_label,
        cloud_image_url, cloudinary_public_id, confidence_score,
        tanggal_pemeriksaan, status_sinkronisasi, created_at, updated_at
    ) VALUES (?, ?, NULL, '$diseaseId', 'Late Blight', ?, ?, 0.9500, ?, 'synced', ?, ?)"
);

$ins->execute([
    'scn-cln-1', 'usr_cln_a',
    'https://res.cloudinary.com/amoce42r/image/private/v1/leafittome/scans/usr_cln_a/scn-cln-1_priv.jpg',
    'leafittome/scans/usr_cln_a/scn-cln-1_priv', $now, $now, $now,
]);
$ins->execute([
    'scn-cln-priv-src', 'usr_cln_a',
    'https://res.cloudinary.com/amoce42r/image/private/v1/leafittome/scans/usr_cln_a/scn-cln-priv-src_p.jpg',
    'leafittome/scans/usr_cln_a/scn-cln-priv-src_p', $now, $now, $now,
]);
$ins->execute([
    'scn-cln-other', 'usr_cln_b',
    'https://res.cloudinary.com/amoce42r/image/private/v1/leafittome/scans/usr_cln_b/scn-cln-other_p.jpg',
    'leafittome/scans/usr_cln_b/scn-cln-other_p', $now, $now, $now,
]);

$tmpDir = sys_get_temp_dir() . DIRECTORY_SEPARATOR . 'leaf_f2c7e_' . bin2hex(random_bytes(4));
mkdir($tmpDir, 0750, true);
$migLog = $tmpDir . DIRECTORY_SEPARATOR . 'mig.json';
$auditLog = $tmpDir . DIRECTORY_SEPARATOR . 'cleanup_audit.json';

file_put_contents($migLog, json_encode([
    'mode' => 'execute_pilot',
    'records' => [
        [
            'scan_id' => 'scn-cln-1',
            'user_id' => 'usr_cln_a',
            'old_delivery_type' => 'upload',
            'old_public_id' => 'leafittome/scans/usr_cln_a/scn-cln-1_old',
            'old_cloud_image_url' => 'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/usr_cln_a/scn-cln-1_old.jpg',
            'new_public_id' => 'leafittome/scans/usr_cln_a/scn-cln-1_priv',
            'new_cloud_image_url' => 'https://res.cloudinary.com/amoce42r/image/private/v1/leafittome/scans/usr_cln_a/scn-cln-1_priv.jpg',
            'migration_status' => 'MIGRATED',
        ],
        [
            'scan_id' => 'scn-cln-priv-src',
            'user_id' => 'usr_cln_a',
            'old_delivery_type' => 'private',
            'old_public_id' => 'leafittome/scans/usr_cln_a/scn-cln-priv-src_p',
            'old_cloud_image_url' => 'https://res.cloudinary.com/amoce42r/image/private/v1/leafittome/scans/usr_cln_a/scn-cln-priv-src_p.jpg',
            'new_public_id' => 'leafittome/scans/usr_cln_a/scn-cln-priv-src_p',
            'new_cloud_image_url' => 'https://res.cloudinary.com/amoce42r/image/private/v1/leafittome/scans/usr_cln_a/scn-cln-priv-src_p.jpg',
            'migration_status' => 'MIGRATED',
        ],
        [
            'scan_id' => 'scn-cln-other',
            'user_id' => 'usr_cln_b',
            'old_delivery_type' => 'upload',
            'old_public_id' => 'leafittome/scans/usr_cln_b/scn-cln-other_old',
            'old_cloud_image_url' => 'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/usr_cln_b/scn-cln-other_old.jpg',
            'new_public_id' => 'leafittome/scans/usr_cln_b/scn-cln-other_p',
            'new_cloud_image_url' => 'https://res.cloudinary.com/amoce42r/image/private/v1/leafittome/scans/usr_cln_b/scn-cln-other_p.jpg',
            'migration_status' => 'MIGRATED',
        ],
    ],
]));

// 1-4: CLI option validation (default dry-run, DB confirmation, max 3, allowlist)
$defaultOpts = LegacyAssetCleanupService::parseCliOptions([
    'script.php',
    '--migration-log=' . $migLog,
    '--scan-ids=scn-cln-1',
]);
assertSame7E(true, $defaultOpts['dry_run'], 'Default is dry-run');
assertSame7E(false, $defaultOpts['execute_cleanup'], 'Default execute_cleanup is false');

foreach ([
    ['script.php', '--migration-log=' . $migLog], // missing scan-ids
    ['script.php', '--migration-log=' . $migLog, '--scan-ids=a,b,c,d'], // >3 scan ids
    ['script.php', '--migration-log=' . $migLog, '--scan-ids=a', '--limit=4'], // limit > 3
    ['script.php', '--execute-cleanup', '--migration-log=' . $migLog, '--scan-ids=a', '--audit-log=' . $auditLog], // missing confirm-db
    ['script.php', '--execute-cleanup', '--confirm-db=leafittome', '--migration-log=' . $migLog, '--scan-ids=a', '--audit-log=' . $auditLog], // wrong db
    ['script.php', '--execute-cleanup', '--confirm-db=leafittome_test', '--migration-log=' . $migLog, '--scan-ids=a'], // missing audit-log
] as $bad) {
    $threw = false;
    try {
        LegacyAssetCleanupService::parseCliOptions($bad);
    } catch (InvalidArgumentException) {
        $threw = true;
    }
    assertTrue7E($threw, 'Invalid cleanup CLI options rejected: ' . implode(' ', $bad));
}

$testSecret = 'cleanup_test_secret_987';
$cloudinary = new CloudinaryService('amoce42r', 'pub_key_7e', $testSecret, 'leafittome/scans');
$validJpegBytes = "\xFF\xD8\xFF\xE0" . str_repeat('A', 64);

$oldUploadDeleted = false;
$deleteCalls = 0;
$failNextDelete = false;

$verifier = static function (string $type, string $pid) use (&$oldUploadDeleted): array {
    if ($type === 'private' && $pid === 'leafittome/scans/usr_cln_a/scn-cln-1_priv') {
        return ['exists' => true, 'status' => 200, 'error' => null];
    }
    if ($type === 'upload' && $pid === 'leafittome/scans/usr_cln_a/scn-cln-1_old') {
        return $oldUploadDeleted
            ? ['exists' => false, 'status' => 404, 'error' => 'Resource not found']
            : ['exists' => true, 'status' => 200, 'error' => null];
    }
    return ['exists' => false, 'status' => 404, 'error' => 'Not found'];
};

$deleter = static function (string $pid) use (&$oldUploadDeleted, &$deleteCalls, &$failNextDelete): array {
    $deleteCalls++;
    if ($failNextDelete) {
        return ['ok' => false, 'status' => 500, 'response' => ['error' => 'Simulated failure'], 'error' => 'Simulated failure'];
    }
    $oldUploadDeleted = true;
    return ['ok' => true, 'status' => 200, 'response' => ['deleted' => [$pid => 'deleted']], 'error' => null];
};

$fetcher = static function (string $url) use (&$oldUploadDeleted, $validJpegBytes): array {
    if (str_contains($url, '/image/download')) {
        return ['status' => 200, 'body' => $validJpegBytes, 'content_type' => 'image/jpeg'];
    }
    if (str_contains($url, '/image/upload/')) {
        return $oldUploadDeleted
            ? ['status' => 404, 'body' => 'Not found', 'content_type' => 'text/plain']
            : ['status' => 200, 'body' => $validJpegBytes, 'content_type' => 'image/jpeg'];
    }
    return ['status' => 404, 'body' => '', 'content_type' => ''];
};

$service = new LegacyAssetCleanupService($pdo, $cloudinary, 'amoce42r', $verifier, $deleter, $fetcher);

// 5-7: Dry-run blocks private-source, blocks other user's scan, allows valid upload replacement
$dryReport = $service->runDryRun(LegacyAssetCleanupService::parseCliOptions([
    'script.php',
    '--migration-log=' . $migLog,
    '--scan-ids=scn-cln-1,scn-cln-priv-src,scn-cln-other',
    '--user-id=usr_cln_a',
    '--audit-log=' . $auditLog,
]));
assertSame7E(1, $dryReport['summary']['READY_FOR_CLEANUP'], 'Only scn-cln-1 is READY_FOR_CLEANUP');
assertSame7E(2, $dryReport['summary']['BLOCKED'], 'Private source and other-user scan are BLOCKED');
assertSame7E(0, $deleteCalls, 'Dry-run does not call deleter');

// 9: Failure handling on Cloudinary delete
$failNextDelete = true;
$failReport = $service->runExecuteCleanup(LegacyAssetCleanupService::parseCliOptions([
    'script.php',
    '--execute-cleanup',
    '--confirm-db=leafittome_test',
    '--migration-log=' . $migLog,
    '--scan-ids=scn-cln-1',
    '--user-id=usr_cln_a',
    '--audit-log=' . $auditLog,
]));
assertSame7E(1, $failReport['summary']['FAILED'], 'Cloudinary failure recorded as FAILED');
assertSame7E(false, $oldUploadDeleted, 'Old upload not marked deleted on failure');

// Execute cleanup succeeds & private replacement remains accessible
$failNextDelete = false;
$execReport = $service->runExecuteCleanup(LegacyAssetCleanupService::parseCliOptions([
    'script.php',
    '--execute-cleanup',
    '--confirm-db=leafittome_test',
    '--migration-log=' . $migLog,
    '--scan-ids=scn-cln-1',
    '--user-id=usr_cln_a',
    '--audit-log=' . $auditLog,
]));
assertSame7E(1, $execReport['summary']['CLEANED'], 'scn-cln-1 cleaned');
assertSame7E(true, $execReport['records'][0]['verification_result']['private_after_valid_image'], 'Private replacement remains valid after cleanup');

// 8: Idempotency (second dry-run/cleanup marks ALREADY_CLEANED without deleting private)
$idemReport = $service->runDryRun(LegacyAssetCleanupService::parseCliOptions([
    'script.php',
    '--migration-log=' . $migLog,
    '--scan-ids=scn-cln-1',
    '--user-id=usr_cln_a',
]));
assertSame7E(1, $idemReport['summary']['ALREADY_CLEANED'], 'Second run reports ALREADY_CLEANED');

// 10: Audit log contains no secrets or signed URLs
$auditRaw = (string) file_get_contents($auditLog);
assertTrue7E(!str_contains($auditRaw, $testSecret), 'Cleanup audit log does not contain API Secret');
assertTrue7E(!str_contains($auditRaw, 'api.cloudinary.com/v1_1/amoce42r/image/download'), 'Cleanup audit log does not contain signed URL');
assertTrue7E(!str_contains($auditRaw, '/s--'), 'Cleanup audit log does not contain /s-- token');

unlink($migLog);
unlink($auditLog);
rmdir($tmpDir);

echo "ALL_LIVE_MYSQL_LEGACY_ASSET_CLEANUP_TESTS_PASSED (11/11 scenarios)\n";
