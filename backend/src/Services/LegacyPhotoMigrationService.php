<?php

declare(strict_types=1);

namespace LeafItToMe\Services;

use InvalidArgumentException;
use LeafItToMe\Utils\HttpException;
use PDO;

final class LegacyPhotoMigrationService
{
    public const int DEFAULT_LIMIT = 25;
    public const int MAX_LIMIT = 500;
    public const int BATCH_EXECUTE_MAX_LIMIT = 5;

    public const string STATUS_READY = 'READY';
    public const string STATUS_ALREADY_PRIVATE = 'ALREADY_PRIVATE';
    public const string STATUS_NEEDS_REPAIR = 'NEEDS_REPAIR';
    public const string STATUS_BLOCKED = 'BLOCKED';
    public const string STATUS_NO_PHOTO = 'NO_PHOTO';
    public const string STATUS_MIGRATED = 'MIGRATED';
    public const string STATUS_PENDING_RECONCILIATION = 'PENDING_RECONCILIATION';
    public const string STATUS_FAILED = 'FAILED';

    /** @var callable(string, string): array{exists: bool, status: int, error: ?string} */
    private $cloudinaryAssetVerifier;

    /** @var callable(string, string, string): array{public_id: string, secure_url: string, version: int, format: string} */
    private $privateUploader;

    /** @var callable(string): string */
    private $sourceDownloader;

    public function __construct(
        private readonly PDO $pdo,
        private readonly CloudinaryService $cloudinary,
        private readonly PhotoStorageService $photos,
        private readonly string $cloudName,
        ?callable $cloudinaryAssetVerifier = null,
        ?callable $privateUploader = null,
        ?callable $sourceDownloader = null
    ) {
        $this->cloudinaryAssetVerifier = $cloudinaryAssetVerifier
            ?? fn(string $deliveryType, string $publicId): array => $this->verifyCloudinaryAssetViaAdminApi($deliveryType, $publicId);
        $this->privateUploader = $privateUploader
            ?? fn(string $localPath, string $userId, string $scanId): array => $this->uploadLocalFileAsPrivate($localPath, $userId, $scanId);
        $this->sourceDownloader = $sourceDownloader
            ?? fn(string $url): string => $this->downloadRemoteSourceToTempFile($url);
    }

    /**
     * Mem-parsing dan memvalidasi opsi CLI. Default eksekusi selalu dry-run.
     *
     * @return array{dry_run:bool, execute:bool, confirm_db:?string, reconcile_from:?string, limit:int, user_id:?string, type:string, scan_id:?string, audit_log:?string, help:bool}
     */
    public static function parseCliOptions(array $argv): array
    {
        $options = [
            'dry_run' => true,
            'execute' => false,
            'confirm_db' => null,
            'reconcile_from' => null,
            'limit' => self::DEFAULT_LIMIT,
            'user_id' => null,
            'type' => 'all',
            'scan_id' => null,
            'scan_ids' => [],
            'audit_log' => null,
            'help' => false,
        ];

        $limitExplicit = false;

        foreach (array_slice($argv, 1) as $arg) {
            if ($arg === '--help' || $arg === '-h') {
                $options['help'] = true;
                continue;
            }
            if ($arg === '--dry-run') {
                $options['dry_run'] = true;
                $options['execute'] = false;
                continue;
            }
            if ($arg === '--execute') {
                $options['execute'] = true;
                $options['dry_run'] = false;
                continue;
            }
            if (str_starts_with($arg, '--confirm-db=')) {
                $confirmDb = trim(substr($arg, 13));
                if ($confirmDb === '') {
                    throw new InvalidArgumentException('Parameter --confirm-db tidak boleh kosong.');
                }
                $options['confirm_db'] = $confirmDb;
                continue;
            }
            if (str_starts_with($arg, '--reconcile-from=')) {
                $reconcilePath = trim(substr($arg, 17));
                if ($reconcilePath === '') {
                    throw new InvalidArgumentException('Parameter --reconcile-from tidak boleh kosong.');
                }
                $options['reconcile_from'] = $reconcilePath;
                continue;
            }
            if (str_starts_with($arg, '--limit=')) {
                $rawLimit = substr($arg, 8);
                if ($rawLimit === '' || preg_match('/^\d+$/', $rawLimit) !== 1) {
                    throw new InvalidArgumentException('Parameter --limit harus berupa bilangan bulat positif.');
                }
                $limit = (int) $rawLimit;
                if ($limit < 1 || $limit > self::MAX_LIMIT) {
                    throw new InvalidArgumentException('Parameter --limit harus bernilai antara 1 sampai ' . self::MAX_LIMIT . '.');
                }
                $options['limit'] = $limit;
                $limitExplicit = true;
                continue;
            }
            if (str_starts_with($arg, '--user-id=')) {
                $userId = trim(substr($arg, 10));
                if ($userId === '') {
                    throw new InvalidArgumentException('Parameter --user-id tidak boleh kosong.');
                }
                $options['user_id'] = $userId;
                continue;
            }
            if (str_starts_with($arg, '--type=')) {
                $type = strtolower(trim(substr($arg, 7)));
                if (!in_array($type, ['upload', 'php_local', 'all'], true)) {
                    throw new InvalidArgumentException('Parameter --type harus salah satu dari: upload, php_local, all.');
                }
                $options['type'] = $type;
                continue;
            }
            if (str_starts_with($arg, '--scan-id=')) {
                $scanId = trim(substr($arg, 10));
                if ($scanId === '') {
                    throw new InvalidArgumentException('Parameter --scan-id tidak boleh kosong.');
                }
                $options['scan_id'] = $scanId;
                continue;
            }
            if (str_starts_with($arg, '--scan-ids=')) {
                $rawIds = array_values(array_filter(array_map('trim', explode(',', substr($arg, 11))), static fn(string $v): bool => $v !== ''));
                if ($rawIds === []) {
                    throw new InvalidArgumentException('Parameter --scan-ids tidak boleh kosong.');
                }
                $options['scan_ids'] = $rawIds;
                continue;
            }
            if (str_starts_with($arg, '--audit-log=')) {
                $auditLog = trim(substr($arg, 12));
                if ($auditLog === '') {
                    throw new InvalidArgumentException('Parameter --audit-log tidak boleh kosong.');
                }
                $options['audit_log'] = $auditLog;
                continue;
            }

            throw new InvalidArgumentException("Parameter CLI tidak dikenal atau tidak valid: $arg");
        }

        if ($options['execute']) {
            if ($options['confirm_db'] !== 'leafittome_test') {
                throw new InvalidArgumentException(
                    'Mode --execute wajib menyertakan --confirm-db=leafittome_test.'
                );
            }
            if (!$limitExplicit) {
                $options['limit'] = self::BATCH_EXECUTE_MAX_LIMIT;
            } elseif ($options['limit'] > self::BATCH_EXECUTE_MAX_LIMIT) {
                throw new InvalidArgumentException(
                    'Mode --execute batch dibatasi maksimal ' . self::BATCH_EXECUTE_MAX_LIMIT . ' record (--limit<=5).'
                );
            }
            $hasFilter = ($options['scan_id'] !== null)
                || ($options['scan_ids'] !== [])
                || ($options['user_id'] !== null)
                || ($options['type'] !== 'all')
                || ($options['reconcile_from'] !== null);
            if (!$hasFilter) {
                throw new InvalidArgumentException(
                    'Mode --execute wajib menyertakan filter (--scan-id, --scan-ids, --user-id, --type, atau --reconcile-from).'
                );
            }
        }

        return $options;
    }

    /**
     * Menjalankan dry-run secara read-only terhadap database, storage PHP lokal, dan Cloudinary Admin API.
     */
    public function runDryRun(array $options): array
    {
        $limit = (int) ($options['limit'] ?? self::DEFAULT_LIMIT);
        $userId = $options['user_id'] ?? null;
        $typeFilter = (string) ($options['type'] ?? 'all');
        $scanId = $options['scan_id'] ?? null;
        $scanIds = is_array($options['scan_ids'] ?? null) ? $options['scan_ids'] : [];

        $where = ['r.deleted_at IS NULL'];
        $params = [];

        if (is_string($userId) && $userId !== '') {
            $where[] = 'r.id_pengguna = :user_id';
            $params[':user_id'] = $userId;
        }
        if (is_string($scanId) && $scanId !== '') {
            $where[] = 'r.id_riwayat = :scan_id';
            $params[':scan_id'] = $scanId;
        }
        if ($scanIds !== []) {
            $placeholders = [];
            foreach ($scanIds as $idx => $sid) {
                $ph = ':scan_id_' . $idx;
                $placeholders[] = $ph;
                $params[$ph] = $sid;
            }
            $where[] = 'r.id_riwayat IN (' . implode(', ', $placeholders) . ')';
        }

        $sql = 'SELECT r.id_riwayat, r.id_pengguna, r.foto_daun, r.cloud_image_url,
                       r.cloudinary_public_id, r.status_sinkronisasi, r.deleted_at,
                       p.id_pengguna AS owner_exists
                FROM riwayat_pemindaian r
                LEFT JOIN pengguna p ON p.id_pengguna = r.id_pengguna AND p.deleted_at IS NULL
                WHERE ' . implode(' AND ', $where) . '
                ORDER BY r.created_at ASC
                LIMIT ' . $limit;

        $stmt = $this->pdo->prepare($sql);
        $stmt->execute($params);
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);

        $summary = [
            'total_inspected' => 0,
            'estimated_uploads' => 0,
            self::STATUS_READY => 0,
            self::STATUS_ALREADY_PRIVATE => 0,
            self::STATUS_NEEDS_REPAIR => 0,
            self::STATUS_BLOCKED => 0,
            self::STATUS_NO_PHOTO => 0,
        ];
        $records = [];
        $nowIso = gmdate('Y-m-d\TH:i:s\Z');

        foreach ($rows as $row) {
            $classified = $this->classifyRow($row);
            $deliveryType = $classified['old_delivery_type'];

            if ($typeFilter === 'upload' && $deliveryType !== 'upload' && $deliveryType !== 'private') {
                continue;
            }
            if ($typeFilter === 'php_local' && $deliveryType !== 'php_local' && $deliveryType !== 'private') {
                continue;
            }

            $status = $classified['migration_status'];
            $summary['total_inspected']++;
            $summary[$status]++;
            if ($status === self::STATUS_READY) {
                $summary['estimated_uploads']++;
            }

            $records[] = [
                'scan_id' => (string) $row['id_riwayat'],
                'user_id' => (string) ($row['id_pengguna'] ?? ''),
                'old_delivery_type' => $deliveryType,
                'old_public_id' => $classified['old_public_id'],
                'old_cloud_image_url' => $classified['old_cloud_image_url'],
                'source_file' => $classified['source_file'],
                'new_public_id' => null,
                'new_cloud_image_url' => null,
                'migration_status' => $status,
                'error_message' => $classified['error_message'],
                'timestamp' => $nowIso,
            ];
        }

        $report = [
            'mode' => 'dry_run',
            'generated_at' => $nowIso,
            'filters' => [
                'limit' => $limit,
                'user_id' => $userId,
                'type' => $typeFilter,
                'scan_id' => $scanId,
            ],
            'summary' => $summary,
            'records' => $records,
        ];

        if (isset($options['audit_log']) && is_string($options['audit_log']) && $options['audit_log'] !== '') {
            $this->writeAuditLog($options['audit_log'], $report);
        }

        return $report;
    }

    /**
     * Menjalankan migrasi pilot terkontrol (--execute) maksimal 2 record pada leafittome_test.
     */
    public function runExecute(array $options): array
    {
        if (!($options['execute'] ?? false)) {
            throw new InvalidArgumentException('Mode execute belum diaktifkan.');
        }
        if (($options['confirm_db'] ?? null) !== 'leafittome_test') {
            throw new InvalidArgumentException('Eksekusi ditolak: --confirm-db=leafittome_test wajib diberikan.');
        }
        $activeDb = (string) $this->pdo->query('SELECT DATABASE()')->fetchColumn();
        if ($activeDb !== 'leafittome_test') {
            throw new HttpException(403, "Eksekusi ditolak: database aktif ($activeDb) bukan leafittome_test.");
        }

        $auditLogPath = (string) ($options['audit_log'] ?? '');
        if (trim($auditLogPath) === '') {
            throw new InvalidArgumentException('Eksekusi wajib menyertakan path --audit-log.');
        }

        $limit = min(self::BATCH_EXECUTE_MAX_LIMIT, max(1, (int) ($options['limit'] ?? self::BATCH_EXECUTE_MAX_LIMIT)));
        $userId = $options['user_id'] ?? null;
        $typeFilter = (string) ($options['type'] ?? 'all');
        $scanId = $options['scan_id'] ?? null;
        $scanIds = is_array($options['scan_ids'] ?? null) ? $options['scan_ids'] : [];

        $where = ['r.deleted_at IS NULL'];
        $params = [];
        if (is_string($userId) && $userId !== '') {
            $where[] = 'r.id_pengguna = :user_id';
            $params[':user_id'] = $userId;
        }
        if (is_string($scanId) && $scanId !== '') {
            $where[] = 'r.id_riwayat = :scan_id';
            $params[':scan_id'] = $scanId;
        }
        if ($scanIds !== []) {
            $placeholders = [];
            foreach ($scanIds as $idx => $sid) {
                $ph = ':scan_id_' . $idx;
                $placeholders[] = $ph;
                $params[$ph] = $sid;
            }
            $where[] = 'r.id_riwayat IN (' . implode(', ', $placeholders) . ')';
        }

        $sql = 'SELECT r.id_riwayat, r.id_pengguna, r.foto_daun, r.cloud_image_url,
                       r.cloudinary_public_id, r.status_sinkronisasi, r.deleted_at,
                       p.id_pengguna AS owner_exists
                FROM riwayat_pemindaian r
                LEFT JOIN pengguna p ON p.id_pengguna = r.id_pengguna AND p.deleted_at IS NULL
                WHERE ' . implode(' AND ', $where) . '
                ORDER BY r.created_at ASC
                LIMIT ' . $limit;

        $stmt = $this->pdo->prepare($sql);
        $stmt->execute($params);
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);

        $summary = [
            'total_inspected' => 0,
            self::STATUS_MIGRATED => 0,
            self::STATUS_ALREADY_PRIVATE => 0,
            self::STATUS_PENDING_RECONCILIATION => 0,
            self::STATUS_NEEDS_REPAIR => 0,
            self::STATUS_BLOCKED => 0,
            self::STATUS_NO_PHOTO => 0,
            self::STATUS_FAILED => 0,
        ];
        $records = [];
        $nowIso = gmdate('Y-m-d\TH:i:s\Z');

        foreach ($rows as $row) {
            $classified = $this->classifyRow($row);
            $deliveryType = $classified['old_delivery_type'];
            if ($typeFilter === 'upload' && $deliveryType !== 'upload' && $deliveryType !== 'private') {
                continue;
            }
            if ($typeFilter === 'php_local' && $deliveryType !== 'php_local' && $deliveryType !== 'private') {
                continue;
            }

            $summary['total_inspected']++;
            $status = $classified['migration_status'];
            $entry = [
                'scan_id' => (string) $row['id_riwayat'],
                'user_id' => (string) ($row['id_pengguna'] ?? ''),
                'old_delivery_type' => $deliveryType,
                'old_public_id' => $classified['old_public_id'],
                'old_cloud_image_url' => $classified['old_cloud_image_url'],
                'source_file' => $classified['source_file'],
                'new_public_id' => null,
                'new_cloud_image_url' => null,
                'migration_status' => $status,
                'error_message' => $classified['error_message'],
                'timestamp' => $nowIso,
            ];

            if ($status !== self::STATUS_READY) {
                $summary[$status]++;
                $records[] = $entry;
                continue;
            }

            $tempFile = null;
            $uploaded = null;
            try {
                if ($deliveryType === 'upload') {
                    $tempFile = ($this->sourceDownloader)((string) $row['cloud_image_url']);
                    $localPath = $tempFile;
                } else {
                    $resolved = $this->photos->resolveSafeFile((string) $row['foto_daun']);
                    $localPath = $resolved['path'];
                }

                $uploaded = ($this->privateUploader)(
                    $localPath,
                    (string) $row['id_pengguna'],
                    (string) $row['id_riwayat']
                );
                $normalizedUrl = $this->cloudinary->normalizePrivateSecureUrl($uploaded['secure_url']);
                $entry['new_public_id'] = $uploaded['public_id'];
                $entry['new_cloud_image_url'] = $normalizedUrl;

                $this->persistMigratedMetadata(
                    (string) $row['id_riwayat'],
                    (string) $row['id_pengguna'],
                    $uploaded['public_id'],
                    $normalizedUrl
                );

                $entry['migration_status'] = self::STATUS_MIGRATED;
                $entry['error_message'] = null;
                $summary[self::STATUS_MIGRATED]++;
            } catch (\Throwable $e) {
                if ($uploaded !== null && $entry['new_public_id'] !== null) {
                    $entry['migration_status'] = self::STATUS_PENDING_RECONCILIATION;
                    $entry['error_message'] = 'Upload private berhasil tetapi transaksi DB gagal: ' . $e->getMessage();
                    $summary[self::STATUS_PENDING_RECONCILIATION]++;
                } else {
                    $entry['migration_status'] = self::STATUS_FAILED;
                    $entry['error_message'] = $e->getMessage();
                    $summary[self::STATUS_FAILED]++;
                }
            } finally {
                if ($tempFile !== null && is_file($tempFile)) {
                    @unlink($tempFile);
                }
            }

            $records[] = $entry;
        }

        $report = [
            'mode' => 'execute_pilot',
            'database' => $activeDb,
            'generated_at' => $nowIso,
            'filters' => [
                'limit' => $limit,
                'user_id' => $userId,
                'type' => $typeFilter,
                'scan_id' => $scanId,
            ],
            'summary' => $summary,
            'records' => $records,
        ];

        $this->writeAuditLog($auditLogPath, $report);
        return $report;
    }

    /**
     * Merekonsiliasi metadata DB dari audit log apabila upload private sudah sukses namun transaksi DB sempat gagal.
     */
    public function reconcilePendingFromAuditLog(string $auditLogPath): array
    {
        $activeDb = (string) $this->pdo->query('SELECT DATABASE()')->fetchColumn();
        if ($activeDb !== 'leafittome_test') {
            throw new HttpException(403, "Rekonsiliasi ditolak: database aktif ($activeDb) bukan leafittome_test.");
        }
        if (!is_file($auditLogPath)) {
            throw new HttpException(404, 'File audit log rekonsiliasi tidak ditemukan.');
        }

        $decoded = json_decode((string) file_get_contents($auditLogPath), true);
        $records = is_array($decoded) ? ($decoded['records'] ?? []) : [];
        $reconciled = 0;

        foreach ($records as $rec) {
            if (($rec['migration_status'] ?? '') !== self::STATUS_PENDING_RECONCILIATION) {
                continue;
            }
            $scanId = (string) ($rec['scan_id'] ?? '');
            $userId = (string) ($rec['user_id'] ?? '');
            $newPid = (string) ($rec['new_public_id'] ?? '');
            $newUrl = (string) ($rec['new_cloud_image_url'] ?? '');
            if ($scanId === '' || $userId === '' || $newPid === '' || $newUrl === '') {
                continue;
            }
            $normalizedUrl = $this->cloudinary->normalizePrivateSecureUrl($newUrl);
            $this->persistMigratedMetadata($scanId, $userId, $newPid, $normalizedUrl);
            $reconciled++;
        }

        return ['reconciled' => $reconciled];
    }

    private function persistMigratedMetadata(
        string $scanId,
        string $userId,
        string $newPublicId,
        string $normalizedPrivateUrl
    ): void {
        $this->pdo->beginTransaction();
        try {
            $stmt = $this->pdo->prepare(
                'UPDATE riwayat_pemindaian
                 SET cloudinary_public_id = :public_id,
                     cloud_image_url = :cloud_image_url,
                     pending_cloudinary_public_id = NULL,
                     cloudinary_signature_expires_at = NULL,
                     updated_at = :updated_at
                 WHERE id_riwayat = :id_riwayat
                   AND id_pengguna = :id_pengguna
                   AND deleted_at IS NULL'
            );
            $stmt->execute([
                ':public_id' => $newPublicId,
                ':cloud_image_url' => $normalizedPrivateUrl,
                ':updated_at' => gmdate('Y-m-d H:i:s'),
                ':id_riwayat' => $scanId,
                ':id_pengguna' => $userId,
            ]);
            if ($stmt->rowCount() < 1) {
                throw new HttpException(404, 'Baris scan target tidak ditemukan saat update transaksi.');
            }
            $this->pdo->commit();
        } catch (\Throwable $e) {
            if ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }
            throw $e;
        }
    }

    private function downloadRemoteSourceToTempFile(string $url): string
    {
        $tempPath = tempnam(sys_get_temp_dir(), 'leaf_mig_src_');
        if ($tempPath === false) {
            throw new HttpException(500, 'Gagal membuat file sementara untuk unduhan sumber.');
        }

        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_FOLLOWLOCATION => false,
            CURLOPT_TIMEOUT => 30,
        ]);
        $bytes = curl_exec($ch);
        $status = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        $err = curl_error($ch);
        curl_close($ch);

        if ($status !== 200 || !is_string($bytes) || $bytes === '') {
            @unlink($tempPath);
            throw new HttpException(502, "Gagal mengunduh asset sumber Cloudinary (HTTP $status $err).");
        }

        if (strlen($bytes) > PhotoStorageService::MAX_FILE_SIZE_BYTES) {
            @unlink($tempPath);
            throw new HttpException(413, 'Ukuran asset sumber melebihi 5 MB.');
        }

        file_put_contents($tempPath, $bytes);
        $finfo = new \finfo(FILEINFO_MIME_TYPE);
        $mime = $finfo->file($tempPath);
        if (!in_array($mime, ['image/jpeg', 'image/png', 'image/webp'], true)) {
            @unlink($tempPath);
            throw new HttpException(422, 'MIME asset sumber tidak valid.');
        }

        return $tempPath;
    }

    /**
     * @return array{public_id: string, secure_url: string, version: int, format: string}
     */
    private function uploadLocalFileAsPrivate(string $localPath, string $userId, string $scanId): array
    {
        $signed = $this->cloudinary->createSignedUploadParams($userId, $scanId);
        $ch = curl_init($signed['upload_url']);
        curl_setopt_array($ch, [
            CURLOPT_POST => true,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_TIMEOUT => 30,
            CURLOPT_POSTFIELDS => [
                'file' => new \CURLFile($localPath),
                'api_key' => $signed['api_key'],
                'timestamp' => (string) $signed['timestamp'],
                'signature' => $signed['signature'],
                'public_id' => $signed['public_id'],
                'folder' => $signed['folder'],
                'allowed_formats' => $signed['allowed_formats'],
                'type' => $signed['type'],
            ],
        ]);
        $raw = curl_exec($ch);
        $status = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        $err = curl_error($ch);
        curl_close($ch);

        $decoded = is_string($raw) ? json_decode($raw, true) : null;
        if ($status !== 200 || !is_array($decoded)) {
            $msg = is_array($decoded) ? ($decoded['error']['message'] ?? '') : '';
            throw new HttpException(502, "Upload private ke Cloudinary gagal (HTTP $status $msg $err).");
        }

        return $this->cloudinary->verifyUploadResponse($decoded, $signed['expected_public_id'], false);
    }

    public function classifyRow(array $row): array
    {
        $userId = trim((string) ($row['id_pengguna'] ?? ''));
        $ownerExists = $row['owner_exists'] !== null;
        $rawUrl = trim((string) ($row['cloud_image_url'] ?? ''));
        $publicId = trim((string) ($row['cloudinary_public_id'] ?? ''));
        $fotoDaun = trim((string) ($row['foto_daun'] ?? ''));
        $sanitizedUrl = self::sanitizeUrlForLog($rawUrl);

        if ($rawUrl === '' && $fotoDaun === '') {
            return [
                'migration_status' => self::STATUS_NO_PHOTO,
                'old_delivery_type' => 'none',
                'old_public_id' => null,
                'old_cloud_image_url' => null,
                'source_file' => null,
                'error_message' => null,
            ];
        }

        if ($userId === '' || !$ownerExists) {
            return [
                'migration_status' => self::STATUS_BLOCKED,
                'old_delivery_type' => $this->detectDeliveryType($rawUrl, $fotoDaun),
                'old_public_id' => $publicId !== '' ? $publicId : null,
                'old_cloud_image_url' => $sanitizedUrl,
                'source_file' => $fotoDaun !== '' ? $fotoDaun : null,
                'error_message' => 'Pemilik scan tidak valid atau pengguna tidak aktif.',
            ];
        }

        // 1. Private Cloudinary
        if (str_contains($rawUrl, '/image/private/')) {
            if ($publicId === '') {
                return [
                    'migration_status' => self::STATUS_NEEDS_REPAIR,
                    'old_delivery_type' => 'private',
                    'old_public_id' => null,
                    'old_cloud_image_url' => $sanitizedUrl,
                    'source_file' => null,
                    'error_message' => 'URL private tidak memiliki cloudinary_public_id.',
                ];
            }
            return [
                'migration_status' => self::STATUS_ALREADY_PRIVATE,
                'old_delivery_type' => 'private',
                'old_public_id' => $publicId,
                'old_cloud_image_url' => $sanitizedUrl,
                'source_file' => null,
                'error_message' => null,
            ];
        }

        // 2. Legacy Cloudinary upload
        if (str_starts_with($rawUrl, 'https://') || str_starts_with($rawUrl, 'http://')) {
            $parts = parse_url($rawUrl);
            $scheme = strtolower((string) ($parts['scheme'] ?? ''));
            $host = strtolower((string) ($parts['host'] ?? ''));
            $path = (string) ($parts['path'] ?? '');
            $expectedPrefix = '/' . $this->cloudName . '/image/upload/';

            if ($scheme !== 'https' || $host !== 'res.cloudinary.com' || !str_starts_with($path, $expectedPrefix)) {
                return [
                    'migration_status' => self::STATUS_BLOCKED,
                    'old_delivery_type' => 'upload',
                    'old_public_id' => $publicId !== '' ? $publicId : null,
                    'old_cloud_image_url' => $sanitizedUrl,
                    'source_file' => null,
                    'error_message' => 'URL bukan berasal dari host/path upload Cloudinary yang dikonfigurasi.',
                ];
            }

            if ($publicId === '') {
                return [
                    'migration_status' => self::STATUS_NEEDS_REPAIR,
                    'old_delivery_type' => 'upload',
                    'old_public_id' => null,
                    'old_cloud_image_url' => $sanitizedUrl,
                    'source_file' => null,
                    'error_message' => 'URL upload legacy tidak memiliki cloudinary_public_id.',
                ];
            }

            if (!str_contains($publicId, $userId) || !str_contains($rawUrl, $publicId)) {
                return [
                    'migration_status' => self::STATUS_BLOCKED,
                    'old_delivery_type' => 'upload',
                    'old_public_id' => $publicId,
                    'old_cloud_image_url' => $sanitizedUrl,
                    'source_file' => null,
                    'error_message' => 'Kepemilikan atau konsistensi cloudinary_public_id tidak cocok dengan scan.',
                ];
            }

            $assetCheck = ($this->cloudinaryAssetVerifier)('upload', $publicId);
            if (!($assetCheck['exists'] ?? false)) {
                return [
                    'migration_status' => self::STATUS_BLOCKED,
                    'old_delivery_type' => 'upload',
                    'old_public_id' => $publicId,
                    'old_cloud_image_url' => $sanitizedUrl,
                    'source_file' => null,
                    'error_message' => 'Asset upload tidak ditemukan di Cloudinary (' . ($assetCheck['error'] ?? ('HTTP ' . ($assetCheck['status'] ?? 0))) . ').',
                ];
            }

            return [
                'migration_status' => self::STATUS_READY,
                'old_delivery_type' => 'upload',
                'old_public_id' => $publicId,
                'old_cloud_image_url' => $sanitizedUrl,
                'source_file' => null,
                'error_message' => null,
            ];
        }

        // 3. PHP local storage
        if ($fotoDaun !== '' || str_starts_with($rawUrl, '/api/scans/')) {
            if ($fotoDaun === '') {
                return [
                    'migration_status' => self::STATUS_BLOCKED,
                    'old_delivery_type' => 'php_local',
                    'old_public_id' => null,
                    'old_cloud_image_url' => $sanitizedUrl,
                    'source_file' => null,
                    'error_message' => 'Path file foto PHP lokal kosong.',
                ];
            }

            try {
                $resolved = $this->photos->resolveSafeFile($fotoDaun);
                $size = filesize($resolved['path']);
                if ($size === false || $size <= 0 || $size > PhotoStorageService::MAX_FILE_SIZE_BYTES) {
                    throw new HttpException(422, 'Ukuran file foto lokal tidak valid.');
                }
            } catch (HttpException $e) {
                return [
                    'migration_status' => self::STATUS_BLOCKED,
                    'old_delivery_type' => 'php_local',
                    'old_public_id' => null,
                    'old_cloud_image_url' => $sanitizedUrl,
                    'source_file' => $fotoDaun,
                    'error_message' => $e->getMessage(),
                ];
            }

            return [
                'migration_status' => self::STATUS_READY,
                'old_delivery_type' => 'php_local',
                'old_public_id' => null,
                'old_cloud_image_url' => $sanitizedUrl,
                'source_file' => $fotoDaun,
                'error_message' => null,
            ];
        }

        return [
            'migration_status' => self::STATUS_BLOCKED,
            'old_delivery_type' => 'unknown',
            'old_public_id' => $publicId !== '' ? $publicId : null,
            'old_cloud_image_url' => $sanitizedUrl,
            'source_file' => null,
            'error_message' => 'Format sumber foto tidak dikenali.',
        ];
    }

    public static function sanitizeUrlForLog(?string $url): ?string
    {
        if ($url === null || trim($url) === '') {
            return null;
        }
        $clean = CloudinaryService::stripPrivateDeliveryTokenIfPresent(trim($url)) ?? trim($url);
        $clean = preg_replace('/([?&](?:signature|api_key|token)=)[^&]+/i', '$1[REDACTED]', $clean) ?? $clean;
        return $clean;
    }

    public function writeAuditLog(string $path, array $report): void
    {
        $dir = dirname($path);
        if (!is_dir($dir) && !mkdir($dir, 0750, true) && !is_dir($dir)) {
            throw new HttpException(500, 'Gagal membuat direktori audit log migrasi.');
        }

        $encoded = json_encode($report, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);
        if (!is_string($encoded)) {
            throw new HttpException(500, 'Gagal melakukan serialisasi audit log migrasi.');
        }

        if (file_put_contents($path, $encoded . PHP_EOL, LOCK_EX) === false) {
            throw new HttpException(500, 'Gagal menulis file audit log migrasi.');
        }
    }

    private function detectDeliveryType(string $rawUrl, string $fotoDaun): string
    {
        if (str_contains($rawUrl, '/image/private/')) {
            return 'private';
        }
        if (str_contains($rawUrl, '/image/upload/')) {
            return 'upload';
        }
        if ($fotoDaun !== '' || str_starts_with($rawUrl, '/api/scans/')) {
            return 'php_local';
        }
        return 'unknown';
    }

    /**
     * @return array{exists: bool, status: int, error: ?string}
     */
    private function verifyCloudinaryAssetViaAdminApi(string $deliveryType, string $publicId): array
    {
        $apiKey = env_value('CLOUDINARY_API_KEY', '');
        $apiSecret = env_value('CLOUDINARY_API_SECRET', '');
        if ($this->cloudName === '' || $apiKey === '' || $apiSecret === '') {
            return ['exists' => false, 'status' => 503, 'error' => 'Kredensial Cloudinary belum lengkap'];
        }

        $encodedPid = implode('/', array_map('rawurlencode', explode('/', $publicId)));
        $url = 'https://api.cloudinary.com/v1_1/' . rawurlencode($this->cloudName) . "/resources/image/$deliveryType/$encodedPid";

        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_USERPWD => $apiKey . ':' . $apiSecret,
            CURLOPT_TIMEOUT => 20,
        ]);
        $raw = curl_exec($ch);
        $status = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        $err = curl_error($ch);
        curl_close($ch);

        if ($status === 200) {
            return ['exists' => true, 'status' => 200, 'error' => null];
        }

        $decoded = is_string($raw) ? json_decode($raw, true) : null;
        $msg = is_array($decoded) ? ($decoded['error']['message'] ?? null) : null;
        return [
            'exists' => false,
            'status' => $status,
            'error' => is_string($msg) && $msg !== '' ? $msg : ($err !== '' ? $err : "HTTP $status"),
        ];
    }
}
