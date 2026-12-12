<?php

declare(strict_types=1);

namespace LeafItToMe\Repositories;

use PDO;

interface PlantRepositoryInterface
{
    public function findAllByUser(string $userId): array;

    public function findActiveByIdForUser(string $idTanaman, string $userId): ?array;

    public function findRawByIdForUser(string $idTanaman, string $userId): ?array;

    public function findChangesSince(string $userId, ?string $cursorUpdatedAt, ?string $cursorId, int $limit): array;

    public function findAnyById(string $idTanaman): ?array;

    public function create(array $plant): void;

    public function updateForUser(string $idTanaman, string $userId, array $fields): bool;

    public function softDeleteForUser(string $idTanaman, string $userId, string $deletedAt): bool;

    public function touchLastInspectionForUser(string $idTanaman, string $userId, string $inspectionAt, string $updatedAt): void;
}

final class PdoPlantRepository implements PlantRepositoryInterface
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function findAllByUser(string $userId): array
    {
        $stmt = $this->pdo->prepare(
            'SELECT id_tanaman, id_pengguna, nama_tanaman, lokasi, tanggal_tanam,
                    status, last_inspection_at, catatan, image_path,
                    status_sinkronisasi, created_at, updated_at, deleted_at
             FROM tanaman
             WHERE id_pengguna = :id_pengguna AND deleted_at IS NULL
             ORDER BY created_at DESC, id_tanaman ASC'
        );
        $stmt->execute([':id_pengguna' => $userId]);
        return $stmt->fetchAll() ?: [];
    }

    public function findActiveByIdForUser(string $idTanaman, string $userId): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT id_tanaman, id_pengguna, nama_tanaman, lokasi, tanggal_tanam,
                    status, last_inspection_at, catatan, image_path,
                    status_sinkronisasi, created_at, updated_at, deleted_at
             FROM tanaman
             WHERE id_tanaman = :id_tanaman AND id_pengguna = :id_pengguna AND deleted_at IS NULL
             LIMIT 1'
        );
        $stmt->execute([
            ':id_tanaman' => $idTanaman,
            ':id_pengguna' => $userId,
        ]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    public function findAnyById(string $idTanaman): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT id_tanaman, id_pengguna, deleted_at
             FROM tanaman
             WHERE id_tanaman = :id_tanaman
             LIMIT 1'
        );
        $stmt->execute([':id_tanaman' => $idTanaman]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    public function create(array $plant): void
    {
        $stmt = $this->pdo->prepare(
            'INSERT INTO tanaman
                (id_tanaman, id_pengguna, nama_tanaman, lokasi, tanggal_tanam,
                 status, last_inspection_at, catatan, image_path,
                 status_sinkronisasi, created_at, updated_at, deleted_at)
             VALUES
                (:id_tanaman, :id_pengguna, :nama_tanaman, :lokasi, :tanggal_tanam,
                 :status, :last_inspection_at, :catatan, :image_path,
                 :status_sinkronisasi, :created_at, :updated_at, NULL)'
        );
        $stmt->execute([
            ':id_tanaman' => $plant['id_tanaman'],
            ':id_pengguna' => $plant['id_pengguna'],
            ':nama_tanaman' => $plant['nama_tanaman'],
            ':lokasi' => $plant['lokasi'],
            ':tanggal_tanam' => $plant['tanggal_tanam'],
            ':status' => $plant['status'],
            ':last_inspection_at' => $plant['last_inspection_at'],
            ':catatan' => $plant['catatan'],
            ':image_path' => $plant['image_path'],
            ':status_sinkronisasi' => $plant['status_sinkronisasi'] ?? 'synced',
            ':created_at' => $plant['created_at'],
            ':updated_at' => $plant['updated_at'],
        ]);
    }

    public function updateForUser(string $idTanaman, string $userId, array $fields): bool
    {
        $stmt = $this->pdo->prepare(
            'UPDATE tanaman
             SET nama_tanaman = :nama_tanaman,
                 lokasi = :lokasi,
                 tanggal_tanam = :tanggal_tanam,
                 status = :status,
                 last_inspection_at = :last_inspection_at,
                 catatan = :catatan,
                 image_path = :image_path,
                 updated_at = :updated_at
             WHERE id_tanaman = :id_tanaman
               AND id_pengguna = :id_pengguna
               AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':nama_tanaman' => $fields['nama_tanaman'],
            ':lokasi' => $fields['lokasi'],
            ':tanggal_tanam' => $fields['tanggal_tanam'],
            ':status' => $fields['status'],
            ':last_inspection_at' => $fields['last_inspection_at'],
            ':catatan' => $fields['catatan'],
            ':image_path' => $fields['image_path'],
            ':updated_at' => $fields['updated_at'],
            ':id_tanaman' => $idTanaman,
            ':id_pengguna' => $userId,
        ]);
        return $stmt->rowCount() > 0;
    }

    public function softDeleteForUser(string $idTanaman, string $userId, string $deletedAt): bool
    {
        $stmt = $this->pdo->prepare(
            'UPDATE tanaman
             SET deleted_at = :deleted_at,
                 updated_at = :updated_at
             WHERE id_tanaman = :id_tanaman
               AND id_pengguna = :id_pengguna
               AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':deleted_at' => $deletedAt,
            ':updated_at' => $deletedAt,
            ':id_tanaman' => $idTanaman,
            ':id_pengguna' => $userId,
        ]);
        return $stmt->rowCount() > 0;
    }

    public function touchLastInspectionForUser(
        string $idTanaman,
        string $userId,
        string $inspectionAt,
        string $updatedAt
    ): void {
        $stmt = $this->pdo->prepare(
            'UPDATE tanaman
             SET last_inspection_at = :inspection_at,
                 updated_at = :updated_at
             WHERE id_tanaman = :id_tanaman
               AND id_pengguna = :id_pengguna
               AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':inspection_at' => $inspectionAt,
            ':updated_at' => $updatedAt,
            ':id_tanaman' => $idTanaman,
            ':id_pengguna' => $userId,
        ]);
    }

    public function findRawByIdForUser(string $idTanaman, string $userId): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT id_tanaman, id_pengguna, nama_tanaman, lokasi, tanggal_tanam,
                    status, last_inspection_at, catatan, image_path,
                    status_sinkronisasi, created_at, updated_at, deleted_at
             FROM tanaman
             WHERE id_tanaman = :id_tanaman AND id_pengguna = :id_pengguna
             LIMIT 1'
        );
        $stmt->execute([
            ':id_tanaman' => $idTanaman,
            ':id_pengguna' => $userId,
        ]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    public function findChangesSince(
        string $userId,
        ?string $cursorUpdatedAt,
        ?string $cursorId,
        int $limit
    ): array {
        $sql = 'SELECT id_tanaman, id_pengguna, nama_tanaman, lokasi, tanggal_tanam,
                       status, last_inspection_at, catatan, image_path,
                       status_sinkronisasi, created_at,
                       COALESCE(updated_at, created_at) AS sync_ts,
                       updated_at, deleted_at
                FROM tanaman
                WHERE id_pengguna = :id_pengguna';
        $params = [':id_pengguna' => $userId];

        if ($cursorUpdatedAt !== null) {
            if ($cursorId !== null && $cursorId !== '') {
                $sql .= ' AND (COALESCE(updated_at, created_at) > :ts1
                           OR (COALESCE(updated_at, created_at) = :ts2 AND id_tanaman > :last_id))';
                $params[':ts1'] = $cursorUpdatedAt;
                $params[':ts2'] = $cursorUpdatedAt;
                $params[':last_id'] = $cursorId;
            } else {
                $sql .= ' AND COALESCE(updated_at, created_at) > :ts1';
                $params[':ts1'] = $cursorUpdatedAt;
            }
        }

        $sql .= ' ORDER BY COALESCE(updated_at, created_at) ASC, id_tanaman ASC LIMIT :limit';
        $stmt = $this->pdo->prepare($sql);
        foreach ($params as $key => $val) {
            $stmt->bindValue($key, $val);
        }
        $stmt->bindValue(':limit', $limit, PDO::PARAM_INT);
        $stmt->execute();

        return $stmt->fetchAll() ?: [];
    }
}
