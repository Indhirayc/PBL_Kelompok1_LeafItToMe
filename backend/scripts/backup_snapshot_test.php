<?php

declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
    fwrite(STDERR, "Script ini hanya dapat dijalankan melalui CLI.\n");
    exit(1);
}

require __DIR__ . '/../config/database.php';
require __DIR__ . '/../src/Utils/Response.php';
require __DIR__ . '/../src/Services/BackupService.php';

use LeafItToMe\Services\BackupService;
use LeafItToMe\Utils\HttpException;

load_env_file(__DIR__ . '/../.env');

$dbName = 'leafittome_test';
$outputDir = __DIR__ . '/../storage/backups';
$photoDir = env_value('APP_SCAN_UPLOAD_DIR', __DIR__ . '/../storage/uploads/scans');

foreach (array_slice($argv, 1) as $arg) {
    if ($arg === '--help' || $arg === '-h') {
        echo "Usage: php backend/scripts/backup_snapshot_test.php [--db=leafittome_test] [--output-dir=<path>]\n";
        exit(0);
    }
    if (str_starts_with($arg, '--db=')) {
        $dbName = trim(substr($arg, 5));
        continue;
    }
    if (str_starts_with($arg, '--output-dir=')) {
        $outputDir = trim(substr($arg, 13));
        continue;
    }
    fwrite(STDERR, "Unknown argument: $arg\n");
    exit(2);
}

$service = new BackupService();

try {
    $mysqlBackup = $service->backupMysqlDatabase(
        $dbName,
        env_value('DB_HOST', '127.0.0.1'),
        env_value('DB_PORT', '3306'),
        env_value('DB_USER', 'root'),
        env_value('DB_PASS', ''),
        $outputDir
    );
    $photoBackup = $service->backupPhotoStorage($photoDir, $outputDir);
} catch (HttpException|Throwable $e) {
    fwrite(STDERR, 'Backup gagal: ' . $e->getMessage() . "\n");
    exit(1);
}

$manifest = [
    'backup_id' => 'bkp_snap_' . gmdate('Ymd_His') . '_' . bin2hex(random_bytes(3)),
    'timestamp_utc' => gmdate('Y-m-d\TH:i:s\Z'),
    'database_name' => $mysqlBackup['database_name'],
    'backup_type' => 'full_snapshot',
    'backup_filename' => $mysqlBackup['backup_filename'],
    'file_size_bytes' => $mysqlBackup['file_size_bytes'],
    'sha256' => $mysqlBackup['sha256'],
    'photo_backup_dir' => $photoBackup['backup_filename'],
    'photo_file_count' => $photoBackup['file_count'],
    'photo_total_bytes' => $photoBackup['total_bytes'],
    'photo_manifest_sha256' => $photoBackup['manifest_sha256'],
    'photo_files' => $photoBackup['files'],
    'status' => 'SUCCESS',
];

$manifestPath = rtrim($outputDir, '/\\') . DIRECTORY_SEPARATOR . 'manifest_' . $manifest['backup_id'] . '.json';
$service->writeManifest($manifestPath, $manifest);
$retention = $service->evaluateRetentionDryRun($outputDir);

echo "=== LeafItToMe Snapshot Backup (TEST) ===\n";
echo "Backup ID       : {$manifest['backup_id']}\n";
echo "Database        : {$manifest['database_name']}\n";
echo "SQL File        : {$manifest['backup_filename']} ({$manifest['file_size_bytes']} bytes)\n";
echo "SQL SHA-256     : {$manifest['sha256']}\n";
echo "Photo Dir       : {$manifest['photo_backup_dir']} ({$manifest['photo_file_count']} files, {$manifest['photo_total_bytes']} bytes)\n";
echo "Manifest        : $manifestPath\n";
echo "Retention (Dry) : total={$retention['total_manifests']}, keep={$retention['keep']}, prune=" . count($retention['prune_candidates']) . "\n";
