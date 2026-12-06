<?php

declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
    fwrite(STDERR, "Script ini hanya dapat dijalankan melalui CLI.\n");
    exit(1);
}

require __DIR__ . '/../config/database.php';
require __DIR__ . '/../src/Utils/Response.php';
require __DIR__ . '/../src/Services/PhotoStorageService.php';
require __DIR__ . '/../src/Services/CloudinaryService.php';
require __DIR__ . '/../src/Services/LegacyPhotoMigrationService.php';

use LeafItToMe\Services\CloudinaryService;
use LeafItToMe\Services\LegacyPhotoMigrationService;
use LeafItToMe\Services\PhotoStorageService;

try {
    $options = LegacyPhotoMigrationService::parseCliOptions($argv);
} catch (InvalidArgumentException $e) {
    fwrite(STDERR, 'Error: ' . $e->getMessage() . "\n");
    fwrite(STDERR, "Gunakan --help untuk melihat daftar parameter.\n");
    exit(2);
}

if ($options['help']) {
    echo <<<TEXT
LeafItToMe Legacy Photo Migration CLI (Stage F2C.7C — Pilot Execute & Dry-Run)

Usage:
  php backend/scripts/migrate_legacy_photos_to_private.php [options]

Options:
  --dry-run                    Simulasi read-only tanpa mengubah DB/Cloudinary/file (default).
  --execute                    Eksekusi migrasi terkontrol (maks. 5 record, wajib --confirm-db=leafittome_test).
  --confirm-db=<db_name>       Konfirmasi database target (wajib leafittome_test saat --execute).
  --reconcile-from=<path>      Rekonsiliasi metadata DB dari audit log berstatus PENDING_RECONCILIATION.
  --limit=<1..500>             Batas record (default: 25 dry-run, maks 5 saat --execute).
  --user-id=<id>               Filter scan milik pengguna tertentu.
  --type=<jenis>               Filter sumber: upload | php_local | all (default: all).
  --scan-id=<id>               Filter satu ID scan tertentu.
  --scan-ids=<id1,id2,...>     Filter daftar ID scan tertentu.
  --audit-log=<path>           Simpan audit log JSON di luar webroot.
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
    $prefix = $options['execute'] ? 'migration_execute_' : 'migration_dry_run_';
    $options['audit_log'] = __DIR__ . '/../storage/logs/' . $prefix . gmdate('Ymd_His') . '.json';
}

$pdo = db();
$cloudinary = new CloudinaryService($cloudName, $apiKey, $apiSecret, $uploadFolder);
$photoDir = env_value('APP_SCAN_UPLOAD_DIR', __DIR__ . '/../storage/uploads/scans');
$photos = new PhotoStorageService($photoDir);
$service = new LegacyPhotoMigrationService($pdo, $cloudinary, $photos, $cloudName);

if ($options['execute'] && $options['reconcile_from'] !== null) {
    $recRes = $service->reconcilePendingFromAuditLog($options['reconcile_from']);
    echo "Reconciled pending records: {$recRes['reconciled']}\n";
    exit(0);
}

if ($options['execute']) {
    $report = $service->runExecute($options);
    echo "=== LeafItToMe Legacy Photo Migration (EXECUTE PILOT) ===\n";
    echo "Database          : {$report['database']}\n";
    echo "Generated At      : {$report['generated_at']}\n";
    echo "Audit Log         : {$options['audit_log']}\n";
    echo "Total Inspected   : {$report['summary']['total_inspected']}\n";
    echo "MIGRATED          : {$report['summary']['MIGRATED']}\n";
    echo "ALREADY_PRIVATE   : {$report['summary']['ALREADY_PRIVATE']}\n";
    echo "PENDING_RECONCILE : {$report['summary']['PENDING_RECONCILIATION']}\n";
    echo "NEEDS_REPAIR      : {$report['summary']['NEEDS_REPAIR']}\n";
    echo "BLOCKED           : {$report['summary']['BLOCKED']}\n";
    echo "FAILED            : {$report['summary']['FAILED']}\n\n";

    foreach ($report['records'] as $rec) {
        $reason = $rec['error_message'] !== null ? ' | reason=' . $rec['error_message'] : '';
        echo "- {$rec['scan_id']} [{$rec['old_delivery_type']}] => {$rec['migration_status']}$reason\n";
    }
    exit(0);
}

$report = $service->runDryRun($options);

echo "=== LeafItToMe Legacy Photo Migration (DRY-RUN) ===\n";
echo "Generated At      : {$report['generated_at']}\n";
echo "Audit Log         : {$options['audit_log']}\n";
echo "Total Inspected   : {$report['summary']['total_inspected']}\n";
echo "Estimated Uploads : {$report['summary']['estimated_uploads']}\n";
echo "READY             : {$report['summary']['READY']}\n";
echo "ALREADY_PRIVATE   : {$report['summary']['ALREADY_PRIVATE']}\n";
echo "NEEDS_REPAIR      : {$report['summary']['NEEDS_REPAIR']}\n";
echo "BLOCKED           : {$report['summary']['BLOCKED']}\n";
echo "NO_PHOTO          : {$report['summary']['NO_PHOTO']}\n\n";

foreach ($report['records'] as $rec) {
    $reason = $rec['error_message'] !== null ? ' | reason=' . $rec['error_message'] : '';
    echo "- {$rec['scan_id']} [{$rec['old_delivery_type']}] => {$rec['migration_status']}$reason\n";
}
