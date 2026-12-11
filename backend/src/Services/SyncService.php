<?php

declare(strict_types=1);

namespace LeafItToMe\Services;

use DateTimeImmutable;
use DateTimeZone;
use LeafItToMe\Repositories\PlantRepositoryInterface;
use LeafItToMe\Repositories\ScanRepositoryInterface;
use LeafItToMe\Utils\HttpException;
use PDO;

final class SyncService
{
    public const int MAX_FUTURE_CLOCK_SKEW_SECONDS = 300; // 5 minutes

    /** @var callable(): DateTimeImmutable */
    private $nowProvider;

    public function __construct(
        private readonly PDO $pdo,
        private readonly PlantRepositoryInterface $plants,
        private readonly ScanRepositoryInterface $scans,
        ?callable $nowProvider = null
    ) {
        $this->nowProvider = $nowProvider ?? static fn (): DateTimeImmutable => new DateTimeImmutable('now', new DateTimeZone('UTC'));
    }

    public function pushBatch(string $userId, array $input): array
    {
        $plantItems = $input['plants'] ?? [];
        $scanItems = $input['scans'] ?? [];

        if (!is_array($plantItems) || !is_array($scanItems)) {
            throw new HttpException(422, 'Format payload plants dan scans harus berupa array.');
        }

        $plantResults = [];
        foreach ($plantItems as $item) {
            if (!is_array($item)) {
                $plantResults[] = [
                    'id' => '',
                    'status' => 'error',
                    'code' => 422,
                    'message' => 'Item tanaman harus berupa objek JSON.',
                ];
                continue;
            }
            $plantResults[] = $this->processPlantItem($userId, $item);
        }

        $scanResults = [];
        foreach ($scanItems as $item) {
            if (!is_array($item)) {
                $scanResults[] = [
                    'id' => '',
                    'status' => 'error',
                    'code' => 422,
                    'message' => 'Item scan harus berupa objek JSON.',
                ];
                continue;
            }
            $scanResults[] = $this->processScanItem($userId, $item);
        }

        return [
            'plants' => $plantResults,
            'scans' => $scanResults,
            'server_time' => $this->utcNowIso(),
        ];
    }

    public function pullChanges(string $userId, array $query): array
    {
        $limit = isset($query['limit']) && is_numeric($query['limit'])
            ? max(1, min(100, (int) $query['limit']))
            : 50;

        [$plantTs, $plantId] = $this->parseCursor($query['plant_cursor'] ?? null);
        [$scanTs, $scanId] = $this->parseCursor($query['scan_cursor'] ?? null);

        // Fetch limit + 1 to detect has_more accurately
        $rawPlants = $this->plants->findChangesSince($userId, $plantTs, $plantId, $limit + 1);
        $hasMorePlants = count($rawPlants) > $limit;
        if ($hasMorePlants) {
            $rawPlants = array_slice($rawPlants, 0, $limit);
        }

        $rawScans = $this->scans->findChangesSince($userId, $scanTs, $scanId, $limit + 1);
        $hasMoreScans = count($rawScans) > $limit;
        if ($hasMoreScans) {
            $rawScans = array_slice($rawScans, 0, $limit);
        }

        $nextPlantCursor = $query['plant_cursor'] ?? null;
        if ($rawPlants !== []) {
            $last = $rawPlants[count($rawPlants) - 1];
            $nextPlantCursor = ($last['sync_ts'] ?? $last['created_at']) . '|' . $last['id_tanaman'];
        }

        $nextScanCursor = $query['scan_cursor'] ?? null;
        if ($rawScans !== []) {
            $last = $rawScans[count($rawScans) - 1];
            $nextScanCursor = ($last['sync_ts'] ?? $last['created_at']) . '|' . $last['id_riwayat'];
        }

        return [
            'plants' => array_map(fn (array $row) => $this->formatPlant($row), $rawPlants),
            'scans' => array_map(fn (array $row) => $this->formatScan($row), $rawScans),
            'next_plant_cursor' => $nextPlantCursor,
            'next_scan_cursor' => $nextScanCursor,
            'has_more' => $hasMorePlants || $hasMoreScans,
            'server_time' => $this->utcNowIso(),
        ];
    }

    private function processPlantItem(string $userId, array $item): array
    {
        $id = $this->extractString($item, ['id_tanaman', 'id']) ?? '';
        if ($id === '' || preg_match('/^[A-Za-z0-9_-]{3,64}$/', $id) !== 1) {
            return [
                'id' => $id,
                'status' => 'error',
                'code' => 422,
                'message' => 'ID tanaman tidak valid atau kosong.',
            ];
        }

        $operation = strtolower($this->extractString($item, ['operation']) ?? 'upsert');
        if (!in_array($operation, ['upsert', 'delete'], true)) {
            return [
                'id' => $id,
                'status' => 'error',
                'code' => 422,
                'message' => 'Operasi sync tanaman tidak valid.',
            ];
        }

        $this->pdo->beginTransaction();
        try {
            $any = $this->plants->findAnyById($id);
            if ($any !== null && $any['id_pengguna'] !== $userId) {
                $this->pdo->rollBack();
                return [
                    'id' => $id,
                    'status' => 'error',
                    'code' => 403,
                    'message' => 'Anda tidak memiliki akses ke tanaman ini.',
                ];
            }

            $existing = $this->plants->findRawByIdForUser($id, $userId);
            $nowSql = $this->utcNowSql();

            if ($operation === 'delete') {
                $deletedAt = $this->validateAndClampClientTimestamp(
                    $item['deleted_at'] ?? $item['updated_at'] ?? null,
                    $nowSql
                );
                if ($existing !== null && $existing['deleted_at'] === null) {
                    $this->plants->softDeleteForUser($id, $userId, $deletedAt);
                    $existing = $this->plants->findRawByIdForUser($id, $userId);
                }
                $this->pdo->commit();
                return [
                    'id' => $id,
                    'status' => 'synced',
                    'record' => $existing !== null ? $this->formatPlant($existing) : null,
                ];
            }

            // Upsert: Delete-Wins tombstone check
            if ($existing !== null && $existing['deleted_at'] !== null) {
                $this->pdo->commit();
                return [
                    'id' => $id,
                    'status' => 'conflict_server_deleted',
                    'record' => $this->formatPlant($existing),
                ];
            }

            $nama = $this->extractString($item, ['nama_tanaman', 'name']);
            if ($nama === null || mb_strlen($nama) > 120) {
                $this->pdo->rollBack();
                return [
                    'id' => $id,
                    'status' => 'error',
                    'code' => 422,
                    'message' => 'Nama tanaman wajib diisi (maks 120 karakter).',
                ];
            }

            $clientUpdatedAt = $this->validateAndClampClientTimestamp($item['updated_at'] ?? null, $nowSql);
            if ($existing !== null) {
                $serverUpdatedAt = (string) ($existing['updated_at'] ?? $existing['created_at']);
                if ($clientUpdatedAt < $serverUpdatedAt) {
                    $this->pdo->commit();
                    return [
                        'id' => $id,
                        'status' => 'conflict_server_wins',
                        'record' => $this->formatPlant($existing),
                    ];
                }
            }

            $lokasi = $this->extractString($item, ['lokasi', 'location']);
            $tanggalTanam = $this->parseDate($item['tanggal_tanam'] ?? $item['planted_at'] ?? $item['planted_date'] ?? null);
            $lastInspection = $this->parseOptionalDateTime($item['last_inspection_at'] ?? $item['last_inspection_date'] ?? null);
            $status = $this->extractString($item, ['status']) ?? 'Sehat';
            $catatan = $this->extractString($item, ['catatan', 'note']);
            $imagePath = $this->extractString($item, ['image_path']);

            if ($existing === null) {
                $createdAt = $this->parseDateTime($item['created_at'] ?? null, $clientUpdatedAt);
                $this->plants->create([
                    'id_tanaman' => $id,
                    'id_pengguna' => $userId,
                    'nama_tanaman' => $nama,
                    'lokasi' => $lokasi,
                    'tanggal_tanam' => $tanggalTanam,
                    'status' => $status,
                    'last_inspection_at' => $lastInspection,
                    'catatan' => $catatan,
                    'image_path' => $imagePath,
                    'status_sinkronisasi' => 'synced',
                    'created_at' => $createdAt,
                    'updated_at' => $clientUpdatedAt,
                ]);
            } else {
                $this->plants->updateForUser($id, $userId, [
                    'nama_tanaman' => $nama,
                    'lokasi' => $lokasi,
                    'tanggal_tanam' => $tanggalTanam,
                    'status' => $status,
                    'last_inspection_at' => $lastInspection,
                    'catatan' => $catatan,
                    'image_path' => $imagePath,
                    'updated_at' => $clientUpdatedAt,
                ]);
            }

            $saved = $this->plants->findRawByIdForUser($id, $userId);
            $this->pdo->commit();
            return [
                'id' => $id,
                'status' => 'synced',
                'record' => $saved !== null ? $this->formatPlant($saved) : null,
            ];
        } catch (\Throwable $e) {
            if ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }
            return [
                'id' => $id,
                'status' => 'error',
                'code' => 422,
                'message' => $e->getMessage(),
            ];
        }
    }

    private function processScanItem(string $userId, array $item): array
    {
        $id = $this->extractString($item, ['id_riwayat', 'id']) ?? '';
        if ($id === '' || preg_match('/^[A-Za-z0-9_-]{3,64}$/', $id) !== 1) {
            return [
                'id' => $id,
                'status' => 'error',
                'code' => 422,
                'message' => 'ID riwayat scan tidak valid atau kosong.',
            ];
        }

        $operation = strtolower($this->extractString($item, ['operation']) ?? 'upsert');
        if (!in_array($operation, ['upsert', 'delete'], true)) {
            return [
                'id' => $id,
                'status' => 'error',
                'code' => 422,
                'message' => 'Operasi sync scan tidak valid.',
            ];
        }

        $this->pdo->beginTransaction();
        try {
            $any = $this->scans->findAnyById($id);
            if ($any !== null && $any['owner_id'] !== $userId) {
                $this->pdo->rollBack();
                return [
                    'id' => $id,
                    'status' => 'error',
                    'code' => 403,
                    'message' => 'Anda tidak memiliki akses ke riwayat pemindaian ini.',
                ];
            }

            $existing = $this->scans->findRawByIdForUser($id, $userId);
            $nowSql = $this->utcNowSql();

            if ($operation === 'delete') {
                $deletedAt = $this->validateAndClampClientTimestamp(
                    $item['deleted_at'] ?? $item['updated_at'] ?? null,
                    $nowSql
                );
                if ($existing !== null && $existing['deleted_at'] === null) {
                    $this->scans->softDeleteForUser($id, $userId, $deletedAt);
                    $existing = $this->scans->findRawByIdForUser($id, $userId);
                }
                $this->pdo->commit();
                return [
                    'id' => $id,
                    'status' => 'synced',
                    'record' => $existing !== null ? $this->formatScan($existing) : null,
                ];
            }

            // Delete-Wins tombstone protection
            if ($existing !== null && $existing['deleted_at'] !== null) {
                $this->pdo->commit();
                return [
                    'id' => $id,
                    'status' => 'conflict_server_deleted',
                    'record' => $this->formatScan($existing),
                ];
            }

            $idTanaman = $this->extractString($item, ['id_tanaman', 'plant_id']);
            if ($idTanaman !== null) {
                $ownedPlant = $this->plants->findActiveByIdForUser($idTanaman, $userId);
                if ($ownedPlant === null) {
                    $anyPlant = $this->plants->findAnyById($idTanaman);
                    if ($anyPlant !== null && $anyPlant['id_pengguna'] !== $userId) {
                        $this->pdo->rollBack();
                        return [
                            'id' => $id,
                            'status' => 'error',
                            'code' => 403,
                            'message' => 'Tanaman tujuan bukan milik akun Anda.',
                        ];
                    }
                    // If plant was deleted on server, detach plant reference cleanly (matches ON DELETE SET NULL)
                    if ($anyPlant !== null && $anyPlant['deleted_at'] !== null) {
                        $idTanaman = null;
                    } else {
                        $this->pdo->rollBack();
                        return [
                            'id' => $id,
                            'status' => 'error',
                            'code' => 422,
                            'message' => 'Tanaman tujuan tidak ditemukan.',
                        ];
                    }
                }
            }

            $diseaseInput = $this->extractString($item, ['id_penyakit', 'label_code', 'disease_label', 'nama_penyakit']);
            $disease = $diseaseInput !== null ? $this->scans->resolveDisease($diseaseInput) : null;
            if ($disease === null) {
                $this->pdo->rollBack();
                return [
                    'id' => $id,
                    'status' => 'error',
                    'code' => 422,
                    'message' => 'Identitas penyakit tidak valid atau tidak dikenali.',
                ];
            }

            $confRaw = $item['confidence_score'] ?? $item['confidence'] ?? null;
            if (!is_numeric($confRaw) || (float) $confRaw < 0.0 || (float) $confRaw > 1.0) {
                $this->pdo->rollBack();
                return [
                    'id' => $id,
                    'status' => 'error',
                    'code' => 422,
                    'message' => 'confidence_score harus bernilai 0.0 sampai 1.0.',
                ];
            }
            $confidence = number_format((float) $confRaw, 4, '.', '');

            $scannedAt = $this->validateAndClampClientTimestamp(
                $item['tanggal_pemeriksaan'] ?? $item['scanned_at'] ?? null,
                $nowSql
            );
            $clientUpdatedAt = $this->validateAndClampClientTimestamp($item['updated_at'] ?? null, $scannedAt);
            $catatan = $this->extractString($item, ['catatan', 'notes']);
            $cloudImageUrl = $this->extractString($item, ['cloud_image_url']);
            if ($cloudImageUrl !== null && class_exists(CloudinaryService::class, false)) {
                $cloudImageUrl = CloudinaryService::stripPrivateDeliveryTokenIfPresent($cloudImageUrl);
            }

            if ($existing !== null) {
                $serverUpdatedAt = (string) ($existing['updated_at'] ?? $existing['created_at']);
                if ($clientUpdatedAt < $serverUpdatedAt) {
                    $this->pdo->commit();
                    return [
                        'id' => $id,
                        'status' => 'conflict_server_wins',
                        'record' => $this->formatScan($existing),
                    ];
                }

                $this->scans->updateForUser($id, $userId, [
                    'id_tanaman' => $idTanaman,
                    'id_penyakit' => $disease['id_penyakit'],
                    'disease_label' => $diseaseInput,
                    'confidence_score' => $confidence,
                    'tanggal_pemeriksaan' => $scannedAt,
                    'catatan' => $catatan,
                    'updated_at' => $clientUpdatedAt,
                ]);
            } else {
                $this->scans->create([
                    'id_riwayat' => $id,
                    'id_pengguna' => $userId,
                    'id_tanaman' => $idTanaman,
                    'id_penyakit' => $disease['id_penyakit'],
                    'disease_label' => $diseaseInput,
                    'foto_daun' => null,
                    'cloud_image_url' => $cloudImageUrl,
                    'confidence_score' => $confidence,
                    'tanggal_pemeriksaan' => $scannedAt,
                    'catatan' => $catatan,
                    'status_sinkronisasi' => 'synced',
                    'synced_at' => $nowSql,
                    'created_at' => $scannedAt,
                    'updated_at' => $clientUpdatedAt,
                ]);
            }

            if ($idTanaman !== null) {
                $this->plants->touchLastInspectionForUser($idTanaman, $userId, $scannedAt, $nowSql);
            }

            $saved = $this->scans->findRawByIdForUser($id, $userId);
            $this->pdo->commit();
            return [
                'id' => $id,
                'status' => 'synced',
                'record' => $saved !== null ? $this->formatScan($saved) : null,
            ];
        } catch (\Throwable $e) {
            if ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }
            return [
                'id' => $id,
                'status' => 'error',
                'code' => 422,
                'message' => $e->getMessage(),
            ];
        }
    }

    /**
     * @return array{0: ?string, 1: ?string}
     */
    private function parseCursor(mixed $cursor): array
    {
        if (!is_string($cursor) || trim($cursor) === '') {
            return [null, null];
        }
        $trimmed = trim($cursor);
        if (str_contains($trimmed, '|')) {
            [$tsRaw, $idRaw] = explode('|', $trimmed, 2);
            return [$this->parseDateTime($tsRaw, $this->utcNowSql()), trim($idRaw)];
        }
        return [$this->parseDateTime($trimmed, $this->utcNowSql()), null];
    }

    private function extractString(array $input, array $keys): ?string
    {
        foreach ($keys as $key) {
            if (isset($input[$key]) && is_string($input[$key])) {
                $trimmed = trim($input[$key]);
                return $trimmed === '' ? null : $trimmed;
            }
        }
        return null;
    }

    private function parseDate(mixed $value): ?string
    {
        if ($value === null || (is_string($value) && trim($value) === '')) {
            return null;
        }
        if (!is_string($value)) {
            throw new HttpException(422, 'Format tanggal tidak valid.');
        }
        return (new DateTimeImmutable(trim($value)))->setTimezone(new DateTimeZone('UTC'))->format('Y-m-d');
    }

    private function validateAndClampClientTimestamp(mixed $value, string $default): string
    {
        if ($value === null || (is_string($value) && trim($value) === '')) {
            return $default;
        }
        if (!is_string($value)) {
            throw new HttpException(422, 'Format waktu tidak valid.');
        }

        try {
            $dt = (new DateTimeImmutable(trim($value)))->setTimezone(new DateTimeZone('UTC'));
        } catch (\Throwable) {
            throw new HttpException(422, 'Format waktu tidak valid.');
        }

        $serverNow = ($this->nowProvider)()->setTimezone(new DateTimeZone('UTC'));
        $maxAllowed = $serverNow->modify('+' . self::MAX_FUTURE_CLOCK_SKEW_SECONDS . ' seconds');
        if ($dt > $maxAllowed) {
            // Clock skew guard: normalize future timestamp exceeding +5m to server UTC time
            return $serverNow->format('Y-m-d H:i:s');
        }

        return $dt->format('Y-m-d H:i:s');
    }

    private function parseDateTime(mixed $value, string $default): string
    {
        if ($value === null || (is_string($value) && trim($value) === '')) {
            return $default;
        }
        if (!is_string($value)) {
            throw new HttpException(422, 'Format waktu tidak valid.');
        }
        try {
            return (new DateTimeImmutable(trim($value)))->setTimezone(new DateTimeZone('UTC'))->format('Y-m-d H:i:s');
        } catch (\Throwable) {
            throw new HttpException(422, 'Format waktu tidak valid.');
        }
    }

    private function parseOptionalDateTime(mixed $value): ?string
    {
        if ($value === null || (is_string($value) && trim($value) === '')) {
            return null;
        }
        if (!is_string($value)) {
            return null;
        }
        try {
            return (new DateTimeImmutable(trim($value)))->setTimezone(new DateTimeZone('UTC'))->format('Y-m-d H:i:s');
        } catch (\Throwable) {
            return null;
        }
    }

    private function utcNowSql(): string
    {
        return ($this->nowProvider)()->setTimezone(new DateTimeZone('UTC'))->format('Y-m-d H:i:s');
    }

    private function utcNowIso(): string
    {
        return ($this->nowProvider)()->setTimezone(new DateTimeZone('UTC'))->format(DATE_ATOM);
    }

    private function formatPlant(array $row): array
    {
        return [
            'id_tanaman' => $row['id_tanaman'],
            'id_pengguna' => $row['id_pengguna'],
            'nama_tanaman' => $row['nama_tanaman'],
            'lokasi' => $row['lokasi'],
            'tanggal_tanam' => $row['tanggal_tanam'],
            'status' => $row['status'] ?? 'Sehat',
            'last_inspection_at' => $row['last_inspection_at'] ?? null,
            'catatan' => $row['catatan'] ?? null,
            'image_path' => $row['image_path'] ?? null,
            'status_sinkronisasi' => $row['status_sinkronisasi'] ?? 'synced',
            'created_at' => $row['created_at'],
            'updated_at' => $row['updated_at'],
            'deleted_at' => $row['deleted_at'],
        ];
    }

    private function formatScan(array $row): array
    {
        return [
            'id_riwayat' => $row['id_riwayat'],
            'id_pengguna' => $row['id_pengguna'],
            'id_tanaman' => $row['id_tanaman'],
            'nama_tanaman' => $row['nama_tanaman'] ?? null,
            'lokasi' => $row['lokasi_tanaman'] ?? null,
            'id_penyakit' => $row['id_penyakit'],
            'label_code' => $row['label_code'] ?? null,
            'nama_penyakit' => $row['nama_penyakit'] ?? $row['disease_label'],
            'disease_label' => $row['disease_label'] ?? ($row['nama_penyakit'] ?? null),
            'foto_daun' => $row['foto_daun'] ?? null,
            'cloud_image_url' => class_exists(CloudinaryService::class, false)
                ? CloudinaryService::stripPrivateDeliveryTokenIfPresent($row['cloud_image_url'] ?? null)
                : ($row['cloud_image_url'] ?? null),
            'confidence_score' => (float) $row['confidence_score'],
            'tanggal_pemeriksaan' => $row['tanggal_pemeriksaan'],
            'catatan' => $row['catatan'] ?? null,
            'status_sinkronisasi' => $row['status_sinkronisasi'] ?? 'synced',
            'created_at' => $row['created_at'],
            'updated_at' => $row['updated_at'],
            'deleted_at' => $row['deleted_at'],
        ];
    }
}
