<?php

declare(strict_types=1);

putenv('DB_HOST=' . (getenv('DB_HOST') ?: '127.0.0.1'));
putenv('DB_PORT=' . (getenv('DB_PORT') ?: '3306'));
putenv('DB_NAME=' . (getenv('DB_NAME') ?: 'leafittome_test'));
putenv('DB_USER=' . (getenv('DB_USER') ?: 'root'));
putenv('DB_PASS=' . (getenv('DB_PASS') !== false ? getenv('DB_PASS') : ''));

require __DIR__ . '/../config/database.php';
require __DIR__ . '/../src/Utils/Response.php';
require __DIR__ . '/../src/Services/BackupService.php';

use LeafItToMe\Services\BackupService;
use LeafItToMe\Utils\HttpException;

function assertSame81(mixed $expected, mixed $actual, string $message): void
{
    if ($expected !== $actual) {
        fwrite(STDERR, "ASSERTION FAILED: $message\nExpected: " . var_export($expected, true) . "\nActual: " . var_export($actual, true) . "\n");
        exit(1);
    }
}

function assertTrue81(bool $condition, string $message): void
{
    if (!$condition) {
        fwrite(STDERR, "ASSERTION FAILED: $message\n");
        exit(1);
    }
}

load_env_file(__DIR__ . '/../.env');
$host = env_value('DB_HOST', '127.0.0.1');
$port = env_value('DB_PORT', '3306');
$user = env_value('DB_USER', 'root');
$pass = env_value('DB_PASS', '');

$tmpRoot = sys_get_temp_dir() . DIRECTORY_SEPARATOR . 'leaf_f2c81_' . bin2hex(random_bytes(4));
$srcPhotos = $tmpRoot . DIRECTORY_SEPARATOR . 'src_photos';
$outBackups = $tmpRoot . DIRECTORY_SEPARATOR . 'backups';
mkdir($srcPhotos . DIRECTORY_SEPARATOR . 'usr_test_1', 0750, true);
mkdir($outBackups, 0750, true);

$img1 = $srcPhotos . DIRECTORY_SEPARATOR . 'usr_test_1' . DIRECTORY_SEPARATOR . 'leaf1.jpg';
$img2 = $srcPhotos . DIRECTORY_SEPARATOR . 'usr_test_1' . DIRECTORY_SEPARATOR . 'leaf2.png';
file_put_contents($img1, "\xFF\xD8\xFF\xE0" . str_repeat('J', 40));
file_put_contents($img2, "\x89PNG\r\n\x1A\n" . str_repeat('P', 32));
$shaImg1 = (string) hash_file('sha256', $img1);
$shaImg2 = (string) hash_file('sha256', $img2);

$service = new BackupService();

// 1. Reject non-allowlisted production database
$rejected = false;
try {
    $service->backupMysqlDatabase('leafittome', $host, $port, $user, $pass, $outBackups);
} catch (HttpException $e) {
    $rejected = ($e->statusCode === 403);
}
assertTrue81($rejected, 'Non-allowlisted production database leafittome is rejected (403)');

// 2. MySQL backup on leafittome_test
$mysqlRes = $service->backupMysqlDatabase('leafittome_test', $host, $port, $user, $pass, $outBackups);
assertSame81('SUCCESS', $mysqlRes['status'], 'MySQL backup status is SUCCESS');
assertSame81('leafittome_test', $mysqlRes['database_name'], 'MySQL backup database_name is leafittome_test');
assertTrue81(is_file($mysqlRes['backup_path']) && $mysqlRes['file_size_bytes'] > 0, 'SQL backup file created and non-empty');
assertSame81(hash_file('sha256', $mysqlRes['backup_path']), $mysqlRes['sha256'], 'SQL SHA-256 matches');

// 3. Photo storage backup (preserves files, verifies count & SHA-256)
$photoRes = $service->backupPhotoStorage($srcPhotos, $outBackups);
assertSame81('SUCCESS', $photoRes['status'], 'Photo backup status is SUCCESS');
assertSame81(2, $photoRes['file_count'], 'Photo backup counted 2 files');
assertSame81(filesize($img1) + filesize($img2), $photoRes['total_bytes'], 'Photo total bytes matches');
assertTrue81(is_file($img1) && is_file($img2), 'Source photo files remain intact');
assertSame81($shaImg1, hash_file('sha256', $img1), 'Source leaf1.jpg SHA-256 unchanged');
assertSame81($shaImg2, hash_file('sha256', $img2), 'Source leaf2.png SHA-256 unchanged');
assertSame81($shaImg1, $photoRes['files'][0]['sha256'], 'Manifest leaf1.jpg SHA-256 matches');
assertSame81($shaImg2, $photoRes['files'][1]['sha256'], 'Manifest leaf2.png SHA-256 matches');

// 4. Write manifest & verify no credentials
$manifestPath = $outBackups . DIRECTORY_SEPARATOR . 'manifest_test.json';
$manifest = [
    'backup_id' => 'bkp_test_01',
    'timestamp_utc' => gmdate('Y-m-d\TH:i:s\Z'),
    'database_name' => $mysqlRes['database_name'],
    'backup_type' => 'full_snapshot',
    'backup_filename' => $mysqlRes['backup_filename'],
    'file_size_bytes' => $mysqlRes['file_size_bytes'],
    'sha256' => $mysqlRes['sha256'],
    'photo_file_count' => $photoRes['file_count'],
    'photo_total_bytes' => $photoRes['total_bytes'],
    'photo_files' => $photoRes['files'],
    'status' => 'SUCCESS',
];
$service->writeManifest($manifestPath, $manifest);
$manifestRaw = (string) file_get_contents($manifestPath);
$apiSecret = env_value('CLOUDINARY_API_SECRET', '');
if ($apiSecret !== '') {
    assertTrue81(!str_contains($manifestRaw, $apiSecret), 'Manifest does not contain API Secret');
}
if ($pass !== '') {
    assertTrue81(!str_contains($manifestRaw, $pass), 'Manifest does not contain DB password');
}

// 5. Simulate backup failure (invalid mysqldump binary)
$failingService = new BackupService('nonexistent_mysqldump_binary_xyz');
$failedCaught = false;
try {
    $failingService->backupMysqlDatabase('leafittome_test', $host, $port, $user, $pass, $outBackups);
} catch (RuntimeException) {
    $failedCaught = true;
}
assertTrue81($failedCaught, 'Failed mysqldump throws RuntimeException cleanly');

// 6. Isolated restore test into a separate temporary database (NOT leafittome_test, NOT leafittome)
$restoreDb = 'leafittome_restore_verify_tmp';
$rootPdo = new PDO("mysql:host=$host;port=$port;charset=utf8mb4", $user, $pass, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
$rootPdo->exec("DROP DATABASE IF EXISTS `$restoreDb`");
$rootPdo->exec("CREATE DATABASE `$restoreDb` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci");
try {
    $sqlContent = (string) file_get_contents($mysqlRes['backup_path']);
    $restorePdo = new PDO("mysql:host=$host;port=$port;dbname=$restoreDb;charset=utf8mb4", $user, $pass, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
    // Execute via mysql CLI with defaults-extra-file so triggers/delimiters import cleanly
    $cnf = tempnam(sys_get_temp_dir(), 'leaf_rst_');
    file_put_contents($cnf, "[client]\nuser=\"$user\"\npassword=\"$pass\"\n");
    $cmd = sprintf('mysql --defaults-extra-file=%s --host=%s --port=%s %s < %s', escapeshellarg($cnf), escapeshellarg($host), escapeshellarg($port), escapeshellarg($restoreDb), escapeshellarg($mysqlRes['backup_path']));
    exec($cmd, $outLines, $rstCode);
    @unlink($cnf);
    assertSame81(0, $rstCode, 'SQL backup restored cleanly into isolated database');
    $tablesCount = (int) $restorePdo->query('SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = ' . $restorePdo->quote($restoreDb))->fetchColumn();
    assertTrue81($tablesCount >= 5, 'Restored database contains LeafItToMe tables');
} finally {
    $rootPdo->exec("DROP DATABASE IF EXISTS `$restoreDb`");
}

// 7. Retention dry-run never deletes manifests
$ret = $service->evaluateRetentionDryRun($outBackups, 1, 0, 0);
assertSame81(true, $ret['dry_run'], 'Retention evaluation is dry-run');
assertTrue81(is_file($manifestPath), 'Manifest file is NOT deleted by retention dry-run');

// Cleanup temp directory
$it = new RecursiveIteratorIterator(
    new RecursiveDirectoryIterator($tmpRoot, RecursiveDirectoryIterator::SKIP_DOTS),
    RecursiveIteratorIterator::CHILD_FIRST
);
foreach ($it as $fileinfo) {
    $fileinfo->isDir() ? rmdir($fileinfo->getRealPath()) : unlink($fileinfo->getRealPath());
}
rmdir($tmpRoot);

echo "ALL_LIVE_MYSQL_BACKUP_AND_RECOVERY_TESTS_PASSED (7/7 scenarios)\n";
