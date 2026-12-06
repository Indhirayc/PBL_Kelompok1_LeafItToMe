<?php

declare(strict_types=1);

namespace LeafItToMe\Services;

use DateTimeImmutable;
use DateTimeZone;
use LeafItToMe\Repositories\PlantRepositoryInterface;
use LeafItToMe\Utils\HttpException;
use LeafItToMe\Utils\TokenGenerator;

final class PlantService
{
    public function __construct(private readonly PlantRepositoryInterface $plants)
    {
    }

    public function listForUser(string $userId): array
    {
        $rows = $this->plants->findAllByUser($userId);
        return array_map(fn (array $row) => $this->formatPlant($row), $rows);
    }

    public function getForUser(string $idTanaman, string $userId): array
    {
        $row = $this->requireOwnedPlant($idTanaman, $userId);
        return $this->formatPlant($row);
    }

    public function createForUser(string $userId, array $input): array
    {
        $this->rejectClientOwnerOverride($input);

        $nama = $this->requireString($input, ['nama_tanaman', 'name'], 'Nama tanaman wajib diisi.');
        if (mb_strlen($nama) > 120) {
            throw new HttpException(422, 'Nama tanaman maksimal 120 karakter.');
        }

        $lokasi = $this->optionalString($input, ['lokasi', 'location']);
        if ($lokasi !== null && mb_strlen($lokasi) > 120) {
            throw new HttpException(422, 'Lokasi maksimal 120 karakter.');
        }

        $tanggalTanam = $this->parseDate($input['tanggal_tanam'] ?? $input['planted_at'] ?? $input['planted_date'] ?? null);
        $lastInspection = $this->parseDateTime($input['last_inspection_at'] ?? $input['last_inspection_date'] ?? null);
        $status = $this->optionalString($input, ['status']) ?? 'Sehat';
        $catatan = $this->optionalString($input, ['catatan', 'note']);
        $imagePath = $this->optionalString($input, ['image_path']);

        $requestedId = $this->optionalString($input, ['id_tanaman', 'id']);
        $idTanaman = $requestedId !== null
            ? $this->validateClientId($requestedId)
            : TokenGenerator::generateId('plt');

        if ($this->plants->findAnyById($idTanaman) !== null) {
            throw new HttpException(409, 'ID tanaman sudah digunakan.');
        }

        $nowSql = $this->utcNowSql();
        $record = [
            'id_tanaman' => $idTanaman,
            'id_pengguna' => $userId,
            'nama_tanaman' => $nama,
            'lokasi' => $lokasi,
            'tanggal_tanam' => $tanggalTanam,
            'status' => $status,
            'last_inspection_at' => $lastInspection,
            'catatan' => $catatan,
            'image_path' => $imagePath,
            'status_sinkronisasi' => 'synced',
            'created_at' => $nowSql,
            'updated_at' => $nowSql,
        ];

        $this->plants->create($record);
        $created = $this->plants->findActiveByIdForUser($idTanaman, $userId);
        return $this->formatPlant($created ?? $record);
    }

    public function updateForUser(string $idTanaman, string $userId, array $input): array
    {
        $this->rejectClientOwnerOverride($input);
        $existing = $this->requireOwnedPlant($idTanaman, $userId);

        $nama = array_key_exists('nama_tanaman', $input) || array_key_exists('name', $input)
            ? $this->requireString($input, ['nama_tanaman', 'name'], 'Nama tanaman wajib diisi.')
            : $existing['nama_tanaman'];
        if (mb_strlen($nama) > 120) {
            throw new HttpException(422, 'Nama tanaman maksimal 120 karakter.');
        }

        $lokasi = array_key_exists('lokasi', $input) || array_key_exists('location', $input)
            ? $this->optionalString($input, ['lokasi', 'location'])
            : $existing['lokasi'];
        $tanggalTanam = array_key_exists('tanggal_tanam', $input) || array_key_exists('planted_at', $input) || array_key_exists('planted_date', $input)
            ? $this->parseDate($input['tanggal_tanam'] ?? $input['planted_at'] ?? $input['planted_date'] ?? null)
            : $existing['tanggal_tanam'];
        $status = array_key_exists('status', $input)
            ? ($this->optionalString($input, ['status']) ?? 'Sehat')
            : $existing['status'];
        $lastInspection = array_key_exists('last_inspection_at', $input) || array_key_exists('last_inspection_date', $input)
            ? $this->parseDateTime($input['last_inspection_at'] ?? $input['last_inspection_date'] ?? null)
            : $existing['last_inspection_at'];
        $catatan = array_key_exists('catatan', $input) || array_key_exists('note', $input)
            ? $this->optionalString($input, ['catatan', 'note'])
            : $existing['catatan'];
        $imagePath = array_key_exists('image_path', $input)
            ? $this->optionalString($input, ['image_path'])
            : $existing['image_path'];

        $this->plants->updateForUser($idTanaman, $userId, [
            'nama_tanaman' => $nama,
            'lokasi' => $lokasi,
            'tanggal_tanam' => $tanggalTanam,
            'status' => $status,
            'last_inspection_at' => $lastInspection,
            'catatan' => $catatan,
            'image_path' => $imagePath,
            'updated_at' => $this->utcNowSql(),
        ]);

        $updated = $this->requireOwnedPlant($idTanaman, $userId);
        return $this->formatPlant($updated);
    }

    public function deleteForUser(string $idTanaman, string $userId): void
    {
        $this->requireOwnedPlant($idTanaman, $userId);
        $deleted = $this->plants->softDeleteForUser($idTanaman, $userId, $this->utcNowSql());
        if (!$deleted) {
            throw new HttpException(404, 'Tanaman tidak ditemukan.');
        }
    }

    private function requireOwnedPlant(string $idTanaman, string $userId): array
    {
        $owned = $this->plants->findActiveByIdForUser($idTanaman, $userId);
        if ($owned !== null) {
            return $owned;
        }

        $any = $this->plants->findAnyById($idTanaman);
        if ($any !== null && ($any['deleted_at'] ?? null) === null && $any['id_pengguna'] !== $userId) {
            throw new HttpException(403, 'Anda tidak memiliki akses ke tanaman ini.');
        }

        throw new HttpException(404, 'Tanaman tidak ditemukan.');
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
            throw new HttpException(422, 'Format ID tanaman tidak valid.');
        }
        return $id;
    }

    private function requireString(array $input, array $keys, string $errorMessage): string
    {
        foreach ($keys as $key) {
            if (isset($input[$key]) && is_string($input[$key]) && trim($input[$key]) !== '') {
                return trim($input[$key]);
            }
        }
        throw new HttpException(422, $errorMessage);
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

    private function parseDate(mixed $value): ?string
    {
        if ($value === null || (is_string($value) && trim($value) === '')) {
            return null;
        }
        if (!is_string($value)) {
            throw new HttpException(422, 'Format tanggal_tanam tidak valid.');
        }
        try {
            $dt = new DateTimeImmutable(trim($value));
            return $dt->setTimezone(new DateTimeZone('UTC'))->format('Y-m-d');
        } catch (\Throwable) {
            throw new HttpException(422, 'Format tanggal_tanam tidak valid.');
        }
    }

    private function parseDateTime(mixed $value): ?string
    {
        if ($value === null || (is_string($value) && trim($value) === '')) {
            return null;
        }
        if (!is_string($value)) {
            throw new HttpException(422, 'Format waktu pemeriksaan tidak valid.');
        }
        try {
            $dt = new DateTimeImmutable(trim($value));
            return $dt->setTimezone(new DateTimeZone('UTC'))->format('Y-m-d H:i:s');
        } catch (\Throwable) {
            throw new HttpException(422, 'Format waktu pemeriksaan tidak valid.');
        }
    }

    private function utcNowSql(): string
    {
        return (new DateTimeImmutable('now', new DateTimeZone('UTC')))->format('Y-m-d H:i:s');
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
        ];
    }
}
