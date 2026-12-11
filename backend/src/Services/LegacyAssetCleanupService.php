<?php

declare(strict_types=1);

namespace LeafItToMe\Services;

use InvalidArgumentException;
use LeafItToMe\Utils\HttpException;
use PDO;

final class LegacyAssetCleanupService
{
    public const int MAX_CLEANUP_LIMIT = 3;

    public const string STATUS_READY_FOR_CLEANUP = 'READY_FOR_CLEANUP';
    public const string STATUS_BLOCKED = 'BLOCKED';
    public const string STATUS_CLEANED = 'CLEANED';
    public const string STATUS_ALREADY_CLEANED = 'ALREADY_CLEANED';
    public const string STATUS_FAILED = 'FAILED';

    /** @var callable(string, string): array{exists: bool, status: int, error: ?string} */
    private $cloudinaryAssetVerifier;

    /** @var callable(string): array{ok: bool, status: int, response: array<string, mixed>, error: ?string} */
    private $cloudinaryUploadDeleter;

    /** @var callable(string): array{status: int, body: string, content_type: string} */
    private $httpFetcher;

    public function __construct(
        private readonly PDO $pdo,
        private readonly CloudinaryService $cloudinary,
        private readonly string $cloudName,
        ?callable $cloudinaryAssetVerifier = null,
        ?callable $cloudinaryUploadDeleter = null,
        ?callable $httpFetcher = null
    ) {
        $this->cloudinaryAssetVerifier = $cloudinaryAssetVerifier
            ?? fn(string $deliveryType, string $publicId): array => $this->verifyCloudinaryAssetViaAdminApi($deliveryType, $publicId);
        $this->cloudinaryUploadDeleter = $cloudinaryUploadDeleter
            ?? fn(string $publicId): array => $this->deleteCloudinaryUploadAsset($publicId);
        $this->httpFetcher = $httpFetcher
            ?? fn(string $url): array => $this->fetchUrlBytes($url);
    }

    /**
     * @return array{dry_run:bool, execute_cleanup:bool, confirm_db:?string, migration_log:?string, scan_ids:array<int, string>, limit:int, user_id:?string, audit_log:?string, help:bool}
     */
    public static function parseCliOptions(array $argv): array
    {
        $options = [
            'dry_run' => true,
            'execute_cleanup' => false,
            'confirm_db' => null,
            'migration_log' => null,
            'scan_ids' => [],
            'limit' => self::MAX_CLEANUP_LIMIT,
            'user_id' => null,
            'audit_log' => null,
            'help' => false,
        ];

        foreach (array_slice($argv, 1) as $arg) {
            if ($arg === '--help' || $arg === '-h') {
                $options['help'] = true;
                continue;
            }
            if ($arg === '--dry-run') {
                $options['dry_run'] = true;
                $options['execute_cleanup'] = false;
                continue;
            }
            if ($arg === '--execute-cleanup') {
                $options['execute_cleanup'] = true;
                $options['dry_run'] = false;
                continue;
            }
            if (str_starts_with($arg, '--confirm-db=')) {
                $db = trim(substr($arg, 13));
                if ($db === '') {
                    throw new InvalidArgumentException('Parameter --confirm-db tidak boleh kosong.');
                }
                $options['confirm_db'] = $db;
                continue;
            }
            if (str_starts_with($arg, '--migration-log=')) {
                $path = trim(substr($arg, 16));
                if ($path === '') {
                    throw new InvalidArgumentException('Parameter --migration-log tidak boleh kosong.');
                }
                $options['migration_log'] = $path;
                continue;
            }
            if (str_starts_with($arg, '--scan-ids=')) {
                $ids = array_values(array_unique(array_filter(
                    array_map('trim', explode(',', substr($arg, 11))),
                    static fn(string $v): bool => $v !== ''
                )));
                if ($ids === []) {
                    throw new InvalidArgumentException('Parameter --scan-ids wajib berisi minimal 1 scan ID.');
                }
                if (count($ids) > self::MAX_CLEANUP_LIMIT) {
                    throw new InvalidArgumentException('Cleanup dibatasi maksimal ' . self::MAX_CLEANUP_LIMIT . ' scan ID.');
                }
                $options['scan_ids'] = $ids;
                continue;
            }
            if (str_starts_with($arg, '--limit=')) {
                $raw = substr($arg, 8);
                if ($raw === '' || preg_match('/^\d+$/', $raw) !== 1) {
                    throw new InvalidArgumentException('Parameter --limit harus berupa bilangan bulat positif.');
                }
                $limit = (int) $raw;
                if ($limit < 1 || $limit > self::MAX_CLEANUP_LIMIT) {
                    throw new InvalidArgumentException('Parameter --limit cleanup harus bernilai antara 1 sampai ' . self::MAX_CLEANUP_LIMIT . '.');
                }
                $options['limit'] = $limit;
                continue;
            }
            if (str_starts_with($arg, '--user-id=')) {
                $uid = trim(substr($arg, 10));
                if ($uid === '') {
                    throw new InvalidArgumentException('Parameter --user-id tidak boleh kosong.');
                }
                $options['user_id'] = $uid;
                continue;
            }
            if (str_starts_with($arg, '--audit-log=')) {
                $log = trim(substr($arg, 12));
                if ($log === '') {
                    throw new InvalidArgumentException('Parameter --audit-log tidak boleh kosong.');
                }
                $options['audit_log'] = $log;
                continue;
            }

            throw new InvalidArgumentException("Parameter CLI cleanup tidak dikenal atau tidak valid: $arg");
        }

        if (!$options['help']) {
            if ($options['scan_ids'] === []) {
                throw new InvalidArgumentException('Parameter --scan-ids wajib diberikan sebagai allowlist.');
            }
            if ($options['migration_log'] === null) {
                throw new InvalidArgumentException('Parameter --migration-log wajib diberikan untuk verifikasi kandidat.');
            }
            if ($options['execute_cleanup']) {
                if ($options['confirm_db'] !== 'leafittome_test') {
                    throw new InvalidArgumentException('Mode --execute-cleanup wajib menyertakan --confirm-db=leafittome_test.');
                }
                if ($options['audit_log'] === null) {
                    throw new InvalidArgumentException('Mode --execute-cleanup wajib menyertakan --audit-log.');
                }
            }
        }

        return $options;
    }

    public function runDryRun(array $options): array
    {
        return $this->process($options, false);
    }

    public function runExecuteCleanup(array $options): array
    {
        if (!($options['execute_cleanup'] ?? false)) {
            throw new InvalidArgumentException('Mode execute-cleanup belum diaktifkan.');
        }
        if (($options['confirm_db'] ?? null) !== 'leafittome_test') {
            throw new InvalidArgumentException('Eksekusi ditolak: --confirm-db=leafittome_test wajib diberikan.');
        }
        $activeDb = (string) $this->pdo->query('SELECT DATABASE()')->fetchColumn();
        if ($activeDb !== 'leafittome_test') {
            throw new HttpException(403, "Eksekusi cleanup ditolak: database aktif ($activeDb) bukan leafittome_test.");
        }

        return $this->process($options, true);
    }

    private function process(array $options, bool $execute): array
    {
        $migrationMap = $this->loadValidatedMigrationLog((string) $options['migration_log']);
        $scanIds = array_slice((array) $options['scan_ids'], 0, (int) $options['limit']);
        $filterUserId = $options['user_id'] ?? null;
        $nowIso = gmdate('Y-m-d\TH:i:s\Z');

        $summary = [
            'total_candidates' => 0,
            self::STATUS_READY_FOR_CLEANUP => 0,
            self::STATUS_CLEANED => 0,
            self::STATUS_ALREADY_CLEANED => 0,
            self::STATUS_BLOCKED => 0,
            self::STATUS_FAILED => 0,
        ];
        $records = [];
        $halted = false;

        foreach ($scanIds as $scanId) {
            $summary['total_candidates']++;
            if ($halted) {
                $records[] = [
                    'scan_id' => $scanId,
                    'user_id' => $filterUserId ?? '',
                    'old_public_id' => null,
                    'new_private_public_id' => null,
                    'old_delivery_type' => null,
                    'new_delivery_type' => 'private',
                    'cleanup_status' => self::STATUS_BLOCKED,
                    'cloudinary_response' => null,
                    'timestamp' => $nowIso,
                    'verification_result' => ['reason' => 'Dihentikan karena kegagalan pada asset sebelumnya.'],
                ];
                $summary[self::STATUS_BLOCKED]++;
                continue;
            }

            $eval = $this->evaluateCandidate($scanId, $migrationMap, $filterUserId);
            $entry = [
                'scan_id' => $scanId,
                'user_id' => $eval['user_id'],
                'old_public_id' => $eval['old_public_id'],
                'new_private_public_id' => $eval['new_private_public_id'],
                'old_delivery_type' => $eval['old_delivery_type'],
                'new_delivery_type' => 'private',
                'cleanup_status' => $eval['status'],
                'cloudinary_response' => null,
                'timestamp' => $nowIso,
                'verification_result' => $eval['verification'],
            ];

            if (!$execute || $eval['status'] !== self::STATUS_READY_FOR_CLEANUP) {
                $summary[$eval['status']]++;
                $records[] = $entry;
                continue;
            }

            // Execute cleanup for this single validated upload asset
            $oldPubId = (string) $eval['old_public_id'];
            $oldUploadUrl = (string) $eval['old_cloud_image_url'];
            $newPrivPubId = (string) $eval['new_private_public_id'];
            $privFormat = (string) $eval['private_format'];
            $expectedSha = (string) $eval['private_sha256'];

            $deleteRes = ($this->cloudinaryUploadDeleter)($oldPubId);
            $entry['cloudinary_response'] = $deleteRes['response'];

            if (!($deleteRes['ok'] ?? false)) {
                $entry['cleanup_status'] = self::STATUS_FAILED;
                $entry['verification_result']['delete_error'] = $deleteRes['error'] ?? 'Cloudinary delete failed';
                $summary[self::STATUS_FAILED]++;
                $records[] = $entry;
                $halted = true;
                continue;
            }

            // Verify old upload asset is no longer found via Admin API
            $oldCheckAfter = ($this->cloudinaryAssetVerifier)('upload', $oldPubId);
            $entry['verification_result']['old_admin_api_after'] = $oldCheckAfter['status'];

            // Verify old public delivery URL HTTP response
            $oldPublicFetch = ($this->httpFetcher)($oldUploadUrl);
            $entry['verification_result']['old_public_url_http_after'] = $oldPublicFetch['status'];

            // Verify private replacement still serves HTTP 200 + valid JPEG + matching SHA-256
            $privVerify = $this->verifyPrivateSignedDelivery($newPrivPubId, $privFormat);
            $entry['verification_result']['private_after_http'] = $privVerify['http'];
            $entry['verification_result']['private_after_valid_image'] = $privVerify['valid_image'];
            $entry['verification_result']['private_after_sha256'] = $privVerify['sha256'];
            $entry['verification_result']['sha256_preserved'] = ($expectedSha !== '' && $privVerify['sha256'] === $expectedSha);

            if ($oldCheckAfter['exists'] || !$privVerify['ok']) {
                $entry['cleanup_status'] = self::STATUS_FAILED;
                $summary[self::STATUS_FAILED]++;
                $records[] = $entry;
                $halted = true;
                continue;
            }

            $entry['cleanup_status'] = self::STATUS_CLEANED;
            $summary[self::STATUS_CLEANED]++;
            $records[] = $entry;
        }

        $report = [
            'mode' => $execute ? 'execute_cleanup' : 'dry_run_cleanup',
            'generated_at' => $nowIso,
            'filters' => [
                'scan_ids' => $scanIds,
                'limit' => (int) $options['limit'],
                'user_id' => $filterUserId,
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
     * @return array<string, array<string, mixed>>
     */
    private function loadValidatedMigrationLog(string $path): array
    {
        if (!is_file($path)) {
            throw new HttpException(404, 'File migration audit log tidak ditemukan.');
        }
        $decoded = json_decode((string) file_get_contents($path), true);
        if (!is_array($decoded) || !is_array($decoded['records'] ?? null)) {
            throw new HttpException(422, 'Format migration audit log tidak valid.');
        }
        $map = [];
        foreach ($decoded['records'] as $rec) {
            if (is_array($rec) && isset($rec['scan_id'])) {
                $map[(string) $rec['scan_id']] = $rec;
            }
        }
        return $map;
    }

    private function evaluateCandidate(string $scanId, array $migrationMap, ?string $filterUserId): array
    {
        $mig = $migrationMap[$scanId] ?? null;
        if ($mig === null) {
            return $this->blocked($filterUserId ?? '', null, null, null, 'Scan ID tidak ditemukan dalam migration audit log.');
        }

        $migStatus = (string) ($mig['migration_status'] ?? '');
        if ($migStatus !== 'MIGRATED') {
            return $this->blocked(
                (string) ($mig['user_id'] ?? ''),
                $mig['old_public_id'] ?? null,
                $mig['new_public_id'] ?? null,
                $mig['old_delivery_type'] ?? null,
                "Status migrasi bukan MIGRATED ($migStatus)."
            );
        }

        $oldDeliveryType = (string) ($mig['old_delivery_type'] ?? '');
        if ($oldDeliveryType !== 'upload') {
            return $this->blocked(
                (string) ($mig['user_id'] ?? ''),
                $mig['old_public_id'] ?? null,
                $mig['new_public_id'] ?? null,
                $oldDeliveryType,
                "Hanya asset Cloudinary upload lama yang dapat dibersihkan (ditemukan: $oldDeliveryType)."
            );
        }

        $stmt = $this->pdo->prepare(
            'SELECT r.id_riwayat, r.id_pengguna, r.cloud_image_url, r.cloudinary_public_id,
                    r.pending_cloudinary_public_id, r.deleted_at
             FROM riwayat_pemindaian r
             WHERE r.id_riwayat = :id_riwayat AND r.deleted_at IS NULL
             LIMIT 1'
        );
        $stmt->execute([':id_riwayat' => $scanId]);
        $row = $stmt->fetch(PDO::FETCH_ASSOC);

        if ($row === false) {
            return $this->blocked((string) ($mig['user_id'] ?? ''), $mig['old_public_id'] ?? null, $mig['new_public_id'] ?? null, $oldDeliveryType, 'Scan tidak ditemukan atau sudah soft-deleted.');
        }

        $dbUserId = (string) $row['id_pengguna'];
        $migUserId = (string) ($mig['user_id'] ?? '');
        if ($dbUserId === '' || $dbUserId !== $migUserId || ($filterUserId !== null && $dbUserId !== $filterUserId)) {
            return $this->blocked($dbUserId, $mig['old_public_id'] ?? null, $mig['new_public_id'] ?? null, $oldDeliveryType, 'Kepemilikan scan tidak cocok.');
        }

        if (trim((string) ($row['pending_cloudinary_public_id'] ?? '')) !== '') {
            return $this->blocked($dbUserId, $mig['old_public_id'] ?? null, $mig['new_public_id'] ?? null, $oldDeliveryType, 'Scan masih memiliki pending_cloudinary_public_id.');
        }

        $oldPublicId = trim((string) ($mig['old_public_id'] ?? ''));
        $newPrivatePublicId = trim((string) ($mig['new_public_id'] ?? ''));
        $dbPrivatePublicId = trim((string) ($row['cloudinary_public_id'] ?? ''));
        $dbCloudUrl = trim((string) ($row['cloud_image_url'] ?? ''));

        if ($oldPublicId === '' || $newPrivatePublicId === '' || $oldPublicId === $newPrivatePublicId) {
            return $this->blocked($dbUserId, $oldPublicId !== '' ? $oldPublicId : null, $newPrivatePublicId !== '' ? $newPrivatePublicId : null, $oldDeliveryType, 'Public ID lama/baru tidak valid.');
        }

        if ($dbPrivatePublicId !== $newPrivatePublicId) {
            return $this->blocked($dbUserId, $oldPublicId, $newPrivatePublicId, $oldDeliveryType, 'cloudinary_public_id di MySQL tidak cocok dengan asset private baru.');
        }

        if (!str_contains($dbCloudUrl, '/image/private/') || str_contains($dbCloudUrl, '/s--')) {
            return $this->blocked($dbUserId, $oldPublicId, $newPrivatePublicId, $oldDeliveryType, 'cloud_image_url di MySQL belum berupa URL private ternormalisasi.');
        }

        $privExt = pathinfo((string) parse_url($dbCloudUrl, PHP_URL_PATH), PATHINFO_EXTENSION) ?: 'jpg';

        // Check private replacement in Cloudinary
        $privCheck = ($this->cloudinaryAssetVerifier)('private', $newPrivatePublicId);
        if (!($privCheck['exists'] ?? false)) {
            return $this->blocked($dbUserId, $oldPublicId, $newPrivatePublicId, $oldDeliveryType, 'Asset private pengganti tidak ditemukan di Cloudinary.');
        }

        // Check signed delivery + valid image
        $privDelivery = $this->verifyPrivateSignedDelivery($newPrivatePublicId, $privExt);
        if (!$privDelivery['ok']) {
            return $this->blocked($dbUserId, $oldPublicId, $newPrivatePublicId, $oldDeliveryType, 'Signed delivery asset private gagal diverifikasi.');
        }

        // Check old upload asset existence in Cloudinary
        $oldCheck = ($this->cloudinaryAssetVerifier)('upload', $oldPublicId);
        if (!($oldCheck['exists'] ?? false)) {
            return [
                'status' => self::STATUS_ALREADY_CLEANED,
                'user_id' => $dbUserId,
                'old_public_id' => $oldPublicId,
                'new_private_public_id' => $newPrivatePublicId,
                'old_delivery_type' => $oldDeliveryType,
                'old_cloud_image_url' => (string) ($mig['old_cloud_image_url'] ?? ''),
                'private_format' => $privExt,
                'private_sha256' => $privDelivery['sha256'],
                'verification' => [
                    'old_upload_exists' => false,
                    'private_exists' => true,
                    'private_http' => $privDelivery['http'],
                    'private_sha256' => $privDelivery['sha256'],
                    'reason' => 'Asset upload lama sudah tidak ditemukan di Cloudinary; replacement private valid.',
                ],
            ];
        }

        // Compare source upload SHA-256 vs private replacement SHA-256
        $oldCloudUrl = (string) ($mig['old_cloud_image_url'] ?? '');
        $oldFetch = ($this->httpFetcher)($oldCloudUrl);
        $oldSha = ($oldFetch['status'] === 200 && $oldFetch['body'] !== '') ? hash('sha256', $oldFetch['body']) : '';
        if ($oldSha !== '' && $oldSha !== $privDelivery['sha256']) {
            return $this->blocked($dbUserId, $oldPublicId, $newPrivatePublicId, $oldDeliveryType, 'Checksum SHA-256 asset private tidak cocok dengan asset upload sumber.');
        }

        return [
            'status' => self::STATUS_READY_FOR_CLEANUP,
            'user_id' => $dbUserId,
            'old_public_id' => $oldPublicId,
            'new_private_public_id' => $newPrivatePublicId,
            'old_delivery_type' => $oldDeliveryType,
            'old_cloud_image_url' => $oldCloudUrl,
            'private_format' => $privExt,
            'private_sha256' => $privDelivery['sha256'],
            'verification' => [
                'old_upload_exists' => true,
                'private_exists' => true,
                'private_http' => $privDelivery['http'],
                'private_valid_image' => $privDelivery['valid_image'],
                'private_sha256' => $privDelivery['sha256'],
                'sha256_match' => $oldSha === $privDelivery['sha256'],
            ],
        ];
    }

    private function blocked(string $userId, ?string $oldPid, ?string $newPid, ?string $oldType, string $reason): array
    {
        return [
            'status' => self::STATUS_BLOCKED,
            'user_id' => $userId,
            'old_public_id' => $oldPid,
            'new_private_public_id' => $newPid,
            'old_delivery_type' => $oldType,
            'old_cloud_image_url' => '',
            'private_format' => 'jpg',
            'private_sha256' => '',
            'verification' => ['reason' => $reason],
        ];
    }

    /**
     * @return array{ok: bool, http: int, valid_image: bool, sha256: string}
     */
    private function verifyPrivateSignedDelivery(string $publicId, string $format): array
    {
        $signed = $this->cloudinary->createSignedPrivateDownloadUrl($publicId, $format);
        $fetch = ($this->httpFetcher)($signed['image_url']);
        $bytes = $fetch['body'];
        $isValidImage = strlen($bytes) >= 3 && (
            substr($bytes, 0, 3) === "\xFF\xD8\xFF" ||
            substr($bytes, 0, 4) === "\x89PNG" ||
            substr($bytes, 0, 4) === 'RIFF'
        );
        return [
            'ok' => ($fetch['status'] === 200 && $isValidImage),
            'http' => $fetch['status'],
            'valid_image' => $isValidImage,
            'sha256' => $bytes !== '' ? hash('sha256', $bytes) : '',
        ];
    }

    private function writeAuditLog(string $path, array $report): void
    {
        $dir = dirname($path);
        if (!is_dir($dir) && !mkdir($dir, 0750, true) && !is_dir($dir)) {
            throw new HttpException(500, 'Gagal membuat direktori audit log cleanup.');
        }
        $encoded = json_encode($report, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);
        if (!is_string($encoded) || file_put_contents($path, $encoded . PHP_EOL, LOCK_EX) === false) {
            throw new HttpException(500, 'Gagal menulis file audit log cleanup.');
        }
    }

    /**
     * @return array{exists: bool, status: int, error: ?string}
     */
    private function verifyCloudinaryAssetViaAdminApi(string $deliveryType, string $publicId): array
    {
        $apiKey = env_value('CLOUDINARY_API_KEY', '');
        $apiSecret = env_value('CLOUDINARY_API_SECRET', '');
        $encodedPid = implode('/', array_map('rawurlencode', explode('/', $publicId)));
        $url = 'https://api.cloudinary.com/v1_1/' . rawurlencode($this->cloudName) . "/resources/image/$deliveryType/$encodedPid";

        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_USERPWD => "$apiKey:$apiSecret",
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
        return [
            'exists' => false,
            'status' => $status,
            'error' => is_array($decoded) ? ($decoded['error']['message'] ?? "HTTP $status") : ($err ?: "HTTP $status"),
        ];
    }

    /**
     * @return array{ok: bool, status: int, response: array<string, mixed>, error: ?string}
     */
    private function deleteCloudinaryUploadAsset(string $publicId): array
    {
        $apiKey = env_value('CLOUDINARY_API_KEY', '');
        $apiSecret = env_value('CLOUDINARY_API_SECRET', '');
        $url = 'https://api.cloudinary.com/v1_1/' . rawurlencode($this->cloudName)
            . '/resources/image/upload?public_ids[]=' . rawurlencode($publicId) . '&invalidate=true';

        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_CUSTOMREQUEST => 'DELETE',
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_USERPWD => "$apiKey:$apiSecret",
            CURLOPT_TIMEOUT => 20,
        ]);
        $raw = curl_exec($ch);
        $status = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        $err = curl_error($ch);
        curl_close($ch);

        $decoded = is_string($raw) ? json_decode($raw, true) : null;
        $deletedMap = is_array($decoded) ? ($decoded['deleted'] ?? []) : [];
        $ok = ($status === 200 && (($deletedMap[$publicId] ?? '') === 'deleted'));

        return [
            'ok' => $ok,
            'status' => $status,
            'response' => is_array($decoded) ? $decoded : ['raw_status' => $status],
            'error' => $ok ? null : ($err ?: "Cloudinary delete HTTP $status"),
        ];
    }

    /**
     * @return array{status: int, body: string, content_type: string}
     */
    private function fetchUrlBytes(string $url): array
    {
        if (trim($url) === '') {
            return ['status' => 0, 'body' => '', 'content_type' => ''];
        }
        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_TIMEOUT => 20,
        ]);
        $raw = curl_exec($ch);
        $status = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        $ct = (string) curl_getinfo($ch, CURLINFO_CONTENT_TYPE);
        curl_close($ch);
        return ['status' => $status, 'body' => is_string($raw) ? $raw : '', 'content_type' => $ct];
    }
}
