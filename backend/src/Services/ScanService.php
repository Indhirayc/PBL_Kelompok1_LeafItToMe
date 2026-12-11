<?php

declare(strict_types=1);

namespace LeafItToMe\Services;

use DateTimeImmutable;
use DateTimeZone;
use LeafItToMe\Repositories\PlantRepositoryInterface;
use LeafItToMe\Repositories\ScanRepositoryInterface;
use LeafItToMe\Utils\HttpException;
use LeafItToMe\Utils\TokenGenerator;
use PDO;

final class ScanService
{
    public function __construct(
        private readonly PDO $pdo,
        private readonly ScanRepositoryInterface $scans,
        private readonly PlantRepositoryInterface $plants
    ) {
    }

    public function listForUser(
        string $userId,
        int $limit = 50,
        int $offset = 0,
        ?string $plantId = null
    ): array {
        $safeLimit = max(1, min(100, $limit));
        $safeOffset = max(0, $offset);

        $rows = $this->scans->findAllByUser($userId, $safeLimit, $safeOffset, $plantId);
        $total = $this->scans->countAllByUser($userId, $plantId);

        return [
            'scans' => array_map(fn (array $row) => $this->formatScan($row), $rows),
            'pagination' => [
                'limit' => $safeLimit,
                'offset' => $safeOffset,
                'total' => $total,
            ],
        ];
    }

    public function getForUser(string $idRiwayat, string $userId): array
    {
        $row = $this->requireOwnedScan($idRiwayat, $userId);
        return $this->formatScan($row);
    }

    public function createForUser(string $userId, array $input): array
    {
        $this->rejectClientOwnerOverride($input);

        $idTanaman = $this->optionalString($input, ['id_tanaman', 'plant_id']);
        if ($idTanaman !== null) {
            $this->requireOwnedPlantForScan($idTanaman, $userId);
        }

        $diseaseInput = $this->requireDiseaseIdentifier($input);
        $disease = $this->scans->resolveDisease($diseaseInput);
        if ($disease === null) {
            throw new HttpException(422, 'Penyakit tidak dikenali pada master data.');
        }

        $confidence = $this->parseConfidence($input['confidence_score'] ?? $input['confidence'] ?? null);
        $scannedAt = $this->parseDateTime(
            $input['tanggal_pemeriksaan'] ?? $input['scanned_at'] ?? null,
            $this->utcNowSql()
        );
        $catatan = $this->optionalString($input, ['catatan', 'notes']);
        $fotoDaun = $this->optionalString($input, ['foto_daun', 'local_image_path']);
        $cloudUrl = $this->optionalString($input, ['cloud_image_url']);

        $requestedId = $this->optionalString($input, ['id_riwayat', 'id']);
        $idRiwayat = $requestedId !== null
            ? $this->validateClientId($requestedId)
            : TokenGenerator::generateId('scn');

        if ($this->scans->findAnyById($idRiwayat) !== null) {
            throw new HttpException(409, 'ID riwayat pemindaian sudah digunakan.');
        }

        $nowSql = $this->utcNowSql();
        $record = [
            'id_riwayat' => $idRiwayat,
            'id_pengguna' => $userId,
            'id_tanaman' => $idTanaman,
            'id_penyakit' => $disease['id_penyakit'],
            'disease_label' => $diseaseInput,
            'foto_daun' => $fotoDaun,
            'cloud_image_url' => $cloudUrl,
            'confidence_score' => number_format($confidence, 4, '.', ''),
            'tanggal_pemeriksaan' => $scannedAt,
            'catatan' => $catatan,
            'status_sinkronisasi' => 'synced',
            'synced_at' => $nowSql,
            'created_at' => $nowSql,
            'updated_at' => $nowSql,
        ];

        $this->pdo->beginTransaction();
        try {
            $this->scans->create($record);
            if ($idTanaman !== null) {
                $this->plants->touchLastInspectionForUser($idTanaman, $userId, $scannedAt, $nowSql);
            }
            $this->pdo->commit();
        } catch (\Throwable $e) {
            if ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }
            throw $e;
        }

        $created = $this->requireOwnedScan($idRiwayat, $userId);
        return $this->formatScan($created);
    }

    public function updateForUser(string $idRiwayat, string $userId, array $input): array
    {
        $this->rejectClientOwnerOverride($input);
        $existing = $this->requireOwnedScan($idRiwayat, $userId);

        $idTanaman = array_key_exists('id_tanaman', $input) || array_key_exists('plant_id', $input)
            ? $this->optionalString($input, ['id_tanaman', 'plant_id'])
            : $existing['id_tanaman'];
        if ($idTanaman !== null) {
            $this->requireOwnedPlantForScan($idTanaman, $userId);
        }

        $idPenyakit = $existing['id_penyakit'];
        $diseaseLabel = $existing['disease_label'];
        if (
            array_key_exists('id_penyakit', $input) ||
            array_key_exists('label_code', $input) ||
            array_key_exists('nama_penyakit', $input) ||
            array_key_exists('disease_label', $input)
        ) {
            $diseaseInput = $this->requireDiseaseIdentifier($input);
            $disease = $this->scans->resolveDisease($diseaseInput);
            if ($disease === null) {
                throw new HttpException(422, 'Penyakit tidak dikenali pada master data.');
            }
            $idPenyakit = $disease['id_penyakit'];
            $diseaseLabel = $diseaseInput;
        }

        $confidence = array_key_exists('confidence_score', $input) || array_key_exists('confidence', $input)
            ? $this->parseConfidence($input['confidence_score'] ?? $input['confidence'] ?? null)
            : (float) $existing['confidence_score'];

        $scannedAt = array_key_exists('tanggal_pemeriksaan', $input) || array_key_exists('scanned_at', $input)
            ? $this->parseDateTime($input['tanggal_pemeriksaan'] ?? $input['scanned_at'] ?? null, $existing['tanggal_pemeriksaan'])
            : $existing['tanggal_pemeriksaan'];

        $catatan = array_key_exists('catatan', $input) || array_key_exists('notes', $input)
            ? $this->optionalString($input, ['catatan', 'notes'])
            : $existing['catatan'];

        $this->scans->updateForUser($idRiwayat, $userId, [
            'id_tanaman' => $idTanaman,
            'id_penyakit' => $idPenyakit,
            'disease_label' => $diseaseLabel,
            'confidence_score' => number_format($confidence, 4, '.', ''),
            'tanggal_pemeriksaan' => $scannedAt,
            'catatan' => $catatan,
            'updated_at' => $this->utcNowSql(),
        ]);

        $updated = $this->requireOwnedScan($idRiwayat, $userId);
        return $this->formatScan($updated);
    }

    public function deleteForUser(string $idRiwayat, string $userId): void
    {
        $this->requireOwnedScan($idRiwayat, $userId);
        $deleted = $this->scans->softDeleteForUser($idRiwayat, $userId, $this->utcNowSql());
        if (!$deleted) {
            throw new HttpException(404, 'Riwayat pemindaian tidak ditemukan.');
        }
    }

    public function requireOwnedScan(string $idRiwayat, string $userId): array
    {
        $owned = $this->scans->findActiveByIdForUser($idRiwayat, $userId);
        if ($owned !== null) {
            return $owned;
        }

        $any = $this->scans->findAnyById($idRiwayat);
        if ($any !== null && ($any['deleted_at'] ?? null) === null && $any['owner_id'] !== $userId) {
            throw new HttpException(403, 'Anda tidak memiliki akses ke riwayat pemindaian ini.');
        }

        throw new HttpException(404, 'Riwayat pemindaian tidak ditemukan.');
    }

    public function attachPhotoForUser(
        string $idRiwayat,
        string $userId,
        string $storedPath,
        string $cloudImageUrl
    ): array {
        $this->requireOwnedScan($idRiwayat, $userId);
        $this->scans->updatePhotoForUser($idRiwayat, $userId, $storedPath, $cloudImageUrl, $this->utcNowSql());
        return $this->formatScan($this->requireOwnedScan($idRiwayat, $userId));
    }

    public function savePendingCloudinaryPublicId(
        string $idRiwayat,
        string $userId,
        string $pendingPublicId,
        string $expiresAtSql
    ): void {
        $this->requireOwnedScan($idRiwayat, $userId);
        $this->scans->setPendingCloudinaryUpload(
            $idRiwayat,
            $userId,
            $pendingPublicId,
            $expiresAtSql,
            $this->utcNowSql()
        );
    }

    public function confirmCloudinaryPhotoForUser(
        string $idRiwayat,
        string $userId,
        string $publicId,
        string $secureUrl
    ): array {
        $this->requireOwnedScan($idRiwayat, $userId);
        $this->scans->confirmCloudinaryUpload(
            $idRiwayat,
            $userId,
            $publicId,
            $secureUrl,
            $this->utcNowSql()
        );
        return $this->formatScan($this->requireOwnedScan($idRiwayat, $userId));
    }

    private function requireOwnedPlantForScan(string $idTanaman, string $userId): void
    {
        $owned = $this->plants->findActiveByIdForUser($idTanaman, $userId);
        if ($owned !== null) {
            return;
        }

        $any = $this->plants->findAnyById($idTanaman);
        if ($any !== null && ($any['deleted_at'] ?? null) === null && $any['id_pengguna'] !== $userId) {
            throw new HttpException(403, 'Tanaman tujuan bukan milik akun Anda.');
        }

        throw new HttpException(422, 'Tanaman tujuan tidak ditemukan.');
    }

    private function rejectClientOwnerOverride(array $input): void
    {
        if (array_key_exists('id_pengguna', $input) || array_key_exists('user_id', $input)) {
            $provided = (string) ($input['id_pengguna'] ?? $input['user_id'] ?? '');
            if ($provided !== '') {
                throw new HttpException(422, 'Field kepemilikan pengguna tidak boleh ditentukan oleh client.');
            }
        }
    }

    private function validateClientId(string $id): string
    {
        if (preg_match('/^[A-Za-z0-9_-]{3,64}$/', $id) !== 1) {
            throw new HttpException(422, 'Format ID riwayat tidak valid.');
        }
        return $id;
    }

    private function requireDiseaseIdentifier(array $input): string
    {
        foreach (['id_penyakit', 'label_code', 'disease_label', 'nama_penyakit'] as $key) {
            if (isset($input[$key]) && is_string($input[$key]) && trim($input[$key]) !== '') {
                return trim($input[$key]);
            }
        }
        throw new HttpException(422, 'Identitas penyakit (id_penyakit atau nama_penyakit) wajib diisi.');
    }

    private function parseConfidence(mixed $value): float
    {
        if (!is_numeric($value)) {
            throw new HttpException(422, 'confidence_score harus berupa angka antara 0 dan 1.');
        }
        $score = (float) $value;
        if ($score < 0.0 || $score > 1.0) {
            throw new HttpException(422, 'confidence_score harus berada pada rentang 0.0 sampai 1.0.');
        }
        return $score;
    }

    private function optionalString(array $input, array $keys): ?string
    {
        foreach ($keys as $key) {
            if (array_key_exists($key, $input)) {
                if ($input[$key] === null) {
                    return null;
                }
                if (!is_string($input[$key])) {
                    throw new HttpException(422, "Field $key harus berupa string.");
                }
                $trimmed = trim($input[$key]);
                return $trimmed === '' ? null : $trimmed;
            }
        }
        return null;
    }

    private function parseDateTime(mixed $value, string $default): string
    {
        if ($value === null || (is_string($value) && trim($value) === '')) {
            return $default;
        }
        if (!is_string($value)) {
            throw new HttpException(422, 'Format tanggal_pemeriksaan tidak valid.');
        }
        try {
            $dt = new DateTimeImmutable(trim($value));
            return $dt->setTimezone(new DateTimeZone('UTC'))->format('Y-m-d H:i:s');
        } catch (\Throwable) {
            throw new HttpException(422, 'Format tanggal_pemeriksaan tidak valid.');
        }
    }

    private function utcNowSql(): string
    {
        return (new DateTimeImmutable('now', new DateTimeZone('UTC')))->format('Y-m-d H:i:s');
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
            'cloudinary_public_id' => $row['cloudinary_public_id'] ?? null,
            'confidence_score' => (float) $row['confidence_score'],
            'tanggal_pemeriksaan' => $row['tanggal_pemeriksaan'],
            'catatan' => $row['catatan'] ?? null,
            'status_sinkronisasi' => $row['status_sinkronisasi'] ?? 'synced',
            'created_at' => $row['created_at'],
            'updated_at' => $row['updated_at'],
        ];
    }
}
