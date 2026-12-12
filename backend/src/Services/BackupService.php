<?php

declare(strict_types=1);

namespace LeafItToMe\Services;

use InvalidArgumentException;
use LeafItToMe\Utils\HttpException;
use RuntimeException;

final class BackupService
{
    public const array ALLOWED_TEST_DATABASES = ['leafittome_test'];

    public function __construct(
        private readonly string $mysqldumpBinary = 'mysqldump'
    ) {
    }

    /**
     * Membuat backup SQL untuk database pengujian yang masuk allowlist menggunakan mysqldump
     * tanpa menuliskan password di argumen CLI maupun log.
     *
     * @return array{backup_id:string, timestamp_utc:string, database_name:string, backup_type:string, backup_filename:string, backup_path:string, file_size_bytes:int, sha256:string, status:string}
     */
    public function backupMysqlDatabase(
        string $dbName,
        string $host,
        string $port,
        string $user,
        string $password,
        string $outputDir
    ): array {
        $cleanDb = trim($dbName);
        if (!in_array($cleanDb, self::ALLOWED_TEST_DATABASES, true)) {
            throw new HttpException(
                403,
                "Backup ditolak: database '$cleanDb' tidak termasuk allowlist pengujian."
            );
        }

        if (!is_dir($outputDir) && !mkdir($outputDir, 0750, true) && !is_dir($outputDir)) {
            throw new RuntimeException('Gagal membuat direktori output backup MySQL.');
        }

        $nowUtc = gmdate('Y-m-d\TH:i:s\Z');
        $stamp = gmdate('Ymd_His');
        $backupId = 'bkp_mysql_' . $stamp . '_' . bin2hex(random_bytes(3));
        $filename = "{$cleanDb}_{$stamp}.sql";
        $targetPath = rtrim($outputDir, '/\\') . DIRECTORY_SEPARATOR . $filename;
        $partPath = $targetPath . '.' . bin2hex(random_bytes(3)) . '.part';

        $defaultsFile = tempnam(sys_get_temp_dir(), 'leaf_mycnf_');
        if ($defaultsFile === false) {
            throw new RuntimeException('Gagal membuat file konfigurasi sementara mysqldump.');
        }

        $escapeIni = static fn(string $val): string => '"' . str_replace(['\\', '"'], ['\\\\', '\\"'], $val) . '"';
        $cnfContent = "[client]\n"
            . 'user=' . $escapeIni($user) . "\n"
            . 'password=' . $escapeIni($password) . "\n";
        file_put_contents($defaultsFile, $cnfContent);
        @chmod($defaultsFile, 0600);

        $cmd = sprintf(
            '%s --defaults-extra-file=%s --host=%s --port=%s --single-transaction --routines --triggers %s',
            escapeshellarg($this->mysqldumpBinary),
            escapeshellarg($defaultsFile),
            escapeshellarg($host),
            escapeshellarg($port),
            escapeshellarg($cleanDb)
        );

        $descriptors = [
            0 => ['pipe', 'r'],
            1 => ['file', $partPath, 'w'],
            2 => ['pipe', 'w'],
        ];

        $exitCode = -1;
        $stderr = '';
        try {
            $process = proc_open($cmd, $descriptors, $pipes);
            if (!is_resource($process)) {
                throw new RuntimeException('Gagal menjalankan proses mysqldump.');
            }
            fclose($pipes[0]);
            $stderr = (string) stream_get_contents($pipes[2]);
            fclose($pipes[2]);
            $exitCode = proc_close($process);
        } finally {
            if (is_file($defaultsFile)) {
                @unlink($defaultsFile);
            }
        }

        if ($exitCode !== 0 || !is_file($partPath) || (filesize($partPath) ?: 0) <= 0) {
            if (is_file($partPath)) {
                @unlink($partPath);
            }
            $safeErr = trim(preg_replace('/password=\S+/i', 'password=[REDACTED]', $stderr) ?? $stderr);
            throw new RuntimeException("mysqldump gagal (exit=$exitCode): $safeErr");
        }

        if (!rename($partPath, $targetPath)) {
            @unlink($partPath);
            throw new RuntimeException('Gagal memindahkan file backup SQL sementara ke target.');
        }

        $size = (int) filesize($targetPath);
        $sha256 = (string) hash_file('sha256', $targetPath);

        return [
            'backup_id' => $backupId,
            'timestamp_utc' => $nowUtc,
            'database_name' => $cleanDb,
            'backup_type' => 'mysql',
            'backup_filename' => $filename,
            'backup_path' => $targetPath,
            'file_size_bytes' => $size,
            'sha256' => $sha256,
            'status' => 'SUCCESS',
        ];
    }

    /**
     * Membuat backup direktori foto PHP lokal tanpa menghapus/memindahkan file asli,
     * menolak symbolic link yang mengarah keluar direktori storage, serta menghasilkan SHA-256 manifest.
     *
     * @return array{backup_id:string, timestamp_utc:string, backup_type:string, backup_filename:string, backup_dir:string, file_count:int, total_bytes:int, manifest_sha256:string, files:array<int, array{relative_path:string, size_bytes:int, sha256:string}>, status:string}
     */
    public function backupPhotoStorage(string $sourceDir, string $outputDir): array
    {
        $baseReal = realpath($sourceDir);
        if ($baseReal === false || !is_dir($baseReal)) {
            throw new HttpException(404, 'Direktori photo storage sumber tidak ditemukan.');
        }

        if (!is_dir($outputDir) && !mkdir($outputDir, 0750, true) && !is_dir($outputDir)) {
            throw new RuntimeException('Gagal membuat direktori output backup photo storage.');
        }

        $nowUtc = gmdate('Y-m-d\TH:i:s\Z');
        $stamp = gmdate('Ymd_His');
        $backupId = 'bkp_photos_' . $stamp . '_' . bin2hex(random_bytes(3));
        $folderName = "photos_{$stamp}";
        $targetRoot = rtrim($outputDir, '/\\') . DIRECTORY_SEPARATOR . $folderName;
        if (!is_dir($targetRoot) && !mkdir($targetRoot, 0750, true) && !is_dir($targetRoot)) {
            throw new RuntimeException('Gagal membuat subdirektori backup photo storage.');
        }

        $basePrefix = rtrim($baseReal, '/\\') . DIRECTORY_SEPARATOR;
        $iterator = new \RecursiveIteratorIterator(
            new \RecursiveDirectoryIterator($baseReal, \FilesystemIterator::SKIP_DOTS),
            \RecursiveIteratorIterator::SELF_FIRST
        );

        $files = [];
        $totalBytes = 0;

        foreach ($iterator as $item) {
            /** @var \SplFileInfo $item */
            $itemPath = $item->getPathname();
            if ($item->isLink()) {
                throw new HttpException(403, 'Symbolic link tidak diizinkan pada direktori photo storage.');
            }

            $realItem = realpath($itemPath);
            if ($realItem === false || !str_starts_with($realItem, $basePrefix)) {
                throw new HttpException(403, 'Path di luar direktori photo storage yang diizinkan ditolak.');
            }

            $rel = str_replace('\\', '/', substr($realItem, strlen($basePrefix)));
            if ($item->isDir()) {
                $destDir = $targetRoot . DIRECTORY_SEPARATOR . str_replace('/', DIRECTORY_SEPARATOR, $rel);
                if (!is_dir($destDir) && !mkdir($destDir, 0750, true) && !is_dir($destDir)) {
                    throw new RuntimeException("Gagal membuat direktori backup: $rel");
                }
                continue;
            }

            if (basename($rel) === '.gitkeep') {
                continue;
            }

            $destFile = $targetRoot . DIRECTORY_SEPARATOR . str_replace('/', DIRECTORY_SEPARATOR, $rel);
            $destParent = dirname($destFile);
            if (!is_dir($destParent) && !mkdir($destParent, 0750, true) && !is_dir($destParent)) {
                throw new RuntimeException("Gagal membuat direktori induk: $rel");
            }

            if (!copy($realItem, $destFile)) {
                throw new RuntimeException("Gagal menyalin file foto ke backup: $rel");
            }

            $srcSha = (string) hash_file('sha256', $realItem);
            $dstSha = (string) hash_file('sha256', $destFile);
            if ($srcSha !== $dstSha) {
                throw new RuntimeException("Checksum SHA-256 tidak cocok setelah penyalinan: $rel");
            }

            $size = (int) filesize($destFile);
            $totalBytes += $size;
            $files[] = [
                'relative_path' => $rel,
                'size_bytes' => $size,
                'sha256' => $dstSha,
            ];
        }

        usort($files, static fn(array $a, array $b): int => strcmp($a['relative_path'], $b['relative_path']));
        $manifestJson = (string) json_encode($files, JSON_UNESCAPED_SLASHES);

        return [
            'backup_id' => $backupId,
            'timestamp_utc' => $nowUtc,
            'backup_type' => 'php_photo_storage',
            'backup_filename' => $folderName,
            'backup_dir' => $targetRoot,
            'file_count' => count($files),
            'total_bytes' => $totalBytes,
            'manifest_sha256' => hash('sha256', $manifestJson),
            'files' => $files,
            'status' => 'SUCCESS',
        ];
    }

    /**
     * Menulis manifest backup JSON tanpa credential/secret.
     */
    public function writeManifest(string $manifestPath, array $manifest): void
    {
        $dir = dirname($manifestPath);
        if (!is_dir($dir) && !mkdir($dir, 0750, true) && !is_dir($dir)) {
            throw new RuntimeException('Gagal membuat direktori manifest backup.');
        }

        $encoded = json_encode($manifest, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);
        if (!is_string($encoded) || file_put_contents($manifestPath, $encoded . PHP_EOL, LOCK_EX) === false) {
            throw new RuntimeException('Gagal menulis file manifest backup.');
        }
    }

    /**
     * Evaluasi retensi dry-run (daily/weekly/monthly) tanpa menghapus file backup apa pun.
     *
     * @return array{dry_run:bool, total_manifests:int, keep:int, prune_candidates:array<int, string>}
     */
    public function evaluateRetentionDryRun(
        string $backupRootDir,
        int $dailyKeep = 7,
        int $weeklyKeep = 4,
        int $monthlyKeep = 3
    ): array {
        if ($dailyKeep < 1 || $weeklyKeep < 0 || $monthlyKeep < 0) {
            throw new InvalidArgumentException('Parameter retensi tidak valid.');
        }
        if (!is_dir($backupRootDir)) {
            return ['dry_run' => true, 'total_manifests' => 0, 'keep' => 0, 'prune_candidates' => []];
        }

        $manifests = glob(rtrim($backupRootDir, '/\\') . DIRECTORY_SEPARATOR . 'manifest_*.json') ?: [];
        rsort($manifests);
        $maxKeep = $dailyKeep + $weeklyKeep + $monthlyKeep;
        $prune = count($manifests) > $maxKeep ? array_map('basename', array_slice($manifests, $maxKeep)) : [];

        return [
            'dry_run' => true,
            'total_manifests' => count($manifests),
            'keep' => min(count($manifests), $maxKeep),
            'prune_candidates' => $prune,
        ];
    }
}
