<?php

declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
    fwrite(STDERR, "Script ini hanya dapat dijalankan melalui CLI.\n");
    exit(1);
}

require __DIR__ . '/../config/database.php';
require __DIR__ . '/../src/Utils/Response.php';
require __DIR__ . '/../src/Services/CloudinaryService.php';
require __DIR__ . '/../src/Services/LegacyAssetCleanupService.php';

use LeafItToMe\Services\CloudinaryService;
use LeafItToMe\Services\LegacyAssetCleanupService;

try {
    $options = LegacyAssetCleanupService::parseCliOptions($argv);
} catch (InvalidArgumentException $e) {
    fwrite(STDERR, 'Error: ' . $e->getMessage() . "\n");
    fwrite(STDERR, "Gunakan --help untuk melihat daftar parameter.\n");
    exit(2);
}

if ($options['help']) {
    echo <<<TEXT
LeafItToMe Legacy Cloudinary Asset Cleanup CLI (Stage F2C.7E)

Usage:
  php backend/scripts/cleanup_legacy_cloudinary_uploads.php [options]

Options:
  --dry-run                    Simulasi read-only tanpa menghapus asset (default).
  --execute-cleanup            Hapus asset upload lama tervalidasi (wajib --confirm-db=leafittome_test).
  --confirm-db=<db_name>       Konfirmasi database target (wajib leafittome_test saat --execute-cleanup).
  --migration-log=<path>       Path audit log hasil migrasi (wajib).
  --scan-ids=<id1,id2,...>     Allowlist scan IDs yang akan dibersihkan (wajib, maks. 3).
  --limit=<1..3>               Batas maksimal asset (default & maks: 3).
  --user-id=<id>               Filter/validasi kepemilikan user ID tertentu.
  --audit-log=<path>           Path penyimpanan audit log cleanup (wajib saat --execute-cleanup).
  --help, -h                   Tampilkan bantuan ini.

TEXT;
    exit(0);
}

load_env_file(__DIR__ . '/../.env');

$cloudName = env_value('CLOUDINARY_CLOUD_NAME', '');
$apiKey = env_value('CLOUDINARY_API_KEY', '');
$apiSecret = env_value('CLOUDINARY_API_SECRET', '');
$uploadFolder = env_value('CLOUDINARY_UPLOAD_FOLDER', 'leafittome/scans');

if ($options['audit_log'] === null) {
    $prefix = $options['execute_cleanup'] ? 'cleanup_execute_' : 'cleanup_dry_run_';
    $options['audit_log'] = __DIR__ . '/../storage/logs/' . $prefix . gmdate('Ymd_His') . '.json';
}

$pdo = db();
$cloudinary = new CloudinaryService($cloudName, $apiKey, $apiSecret, $uploadFolder);
$service = new LegacyAssetCleanupService($pdo, $cloudinary, $cloudName);

$report = $options['execute_cleanup']
    ? $service->runExecuteCleanup($options)
    : $service->runDryRun($options);

echo "=== LeafItToMe Legacy Asset Cleanup (" . strtoupper($report['mode']) . ") ===\n";
echo "Generated At       : {$report['generated_at']}\n";
echo "Audit Log          : {$options['audit_log']}\n";
echo "Total Candidates   : {$report['summary']['total_candidates']}\n";
echo "READY_FOR_CLEANUP  : {$report['summary']['READY_FOR_CLEANUP']}\n";
echo "CLEANED            : {$report['summary']['CLEANED']}\n";
echo "ALREADY_CLEANED    : {$report['summary']['ALREADY_CLEANED']}\n";
echo "BLOCKED            : {$report['summary']['BLOCKED']}\n";
echo "FAILED             : {$report['summary']['FAILED']}\n\n";

foreach ($report['records'] as $rec) {
    $reason = $rec['verification_result']['reason'] ?? '';
    $suffix = $reason !== '' ? " | reason=$reason" : '';
    echo "- {$rec['scan_id']} => {$rec['cleanup_status']}$suffix\n";
}
