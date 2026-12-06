<?php

declare(strict_types=1);

namespace LeafItToMe\Repositories;

use PDO;

interface ScanRepositoryInterface
{
    public function findAllByUser(string $userId, int $limit = 50, int $offset = 0, ?string $plantId = null): array;

    public function countAllByUser(string $userId, ?string $plantId = null): int;

    public function findActiveByIdForUser(string $idRiwayat, string $userId): ?array;

    public function findRawByIdForUser(string $idRiwayat, string $userId): ?array;

    public function findChangesSince(string $userId, ?string $cursorUpdatedAt, ?string $cursorId, int $limit): array;

    public function findAnyById(string $idRiwayat): ?array;

    public function resolveDisease(string $identifier): ?array;

    public function create(array $scan): void;

    public function updateForUser(string $idRiwayat, string $userId, array $fields): bool;

    public function updatePhotoForUser(
        string $idRiwayat,
        string $userId,
        string $storedPath,
        string $cloudImageUrl,
        string $updatedAt
    ): bool;

    public function setPendingCloudinaryUpload(
        string $idRiwayat,
        string $userId,
        string $pendingPublicId,
        string $expiresAtSql,
        string $updatedAt
    ): bool;

    public function confirmCloudinaryUpload(
        string $idRiwayat,
        string $userId,
        string $publicId,
        string $secureUrl,
        string $updatedAt
    ): bool;

    public function softDeleteForUser(string $idRiwayat, string $userId, string $deletedAt): bool;
}

final class PdoScanRepository implements ScanRepositoryInterface
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function findAllByUser(
        string $userId,
        int $limit = 50,
        int $offset = 0,
        ?string $plantId = null
    ): array {
        $sql = 'SELECT r.id_riwayat, r.id_pengguna, r.id_tanaman, r.id_penyakit,
                       r.disease_label, r.foto_daun, r.cloud_image_url,
                       r.cloudinary_public_id, r.pending_cloudinary_public_id,
                       r.cloudinary_signature_expires_at,
                       r.confidence_score, r.tanggal_pemeriksaan, r.catatan,
                       r.status_sinkronisasi, r.synced_at, r.created_at, r.updated_at,
                       t.nama_tanaman, t.lokasi AS lokasi_tanaman,
                       p.label_code, p.nama_penyakit
                FROM riwayat_pemindaian r
                LEFT JOIN tanaman t ON t.id_tanaman = r.id_tanaman AND t.deleted_at IS NULL
                INNER JOIN penyakit p ON p.id_penyakit = r.id_penyakit
                WHERE COALESCE(r.id_pengguna, t.id_pengguna) = :id_pengguna
                  AND r.deleted_at IS NULL';

        $params = [':id_pengguna' => $userId];
        if ($plantId !== null && $plantId !== '') {
            $sql .= ' AND r.id_tanaman = :id_tanaman';
            $params[':id_tanaman'] = $plantId;
        }

        $sql .= ' ORDER BY r.tanggal_pemeriksaan DESC, r.created_at DESC LIMIT :limit OFFSET :offset';

        $stmt = $this->pdo->prepare($sql);
        foreach ($params as $key => $val) {
            $stmt->bindValue($key, $val);
        }
        $stmt->bindValue(':limit', $limit, PDO::PARAM_INT);
        $stmt->bindValue(':offset', $offset, PDO::PARAM_INT);
        $stmt->execute();

        return $stmt->fetchAll() ?: [];
    }

    public function countAllByUser(string $userId, ?string $plantId = null): int
    {
        $sql = 'SELECT COUNT(*)
                FROM riwayat_pemindaian r
                LEFT JOIN tanaman t ON t.id_tanaman = r.id_tanaman AND t.deleted_at IS NULL
                WHERE COALESCE(r.id_pengguna, t.id_pengguna) = :id_pengguna
                  AND r.deleted_at IS NULL';

        $params = [':id_pengguna' => $userId];
        if ($plantId !== null && $plantId !== '') {
            $sql .= ' AND r.id_tanaman = :id_tanaman';
            $params[':id_tanaman'] = $plantId;
        }

        $stmt = $this->pdo->prepare($sql);
        $stmt->execute($params);
        return (int) $stmt->fetchColumn();
    }

    public function findActiveByIdForUser(string $idRiwayat, string $userId): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT r.id_riwayat, r.id_pengguna, r.id_tanaman, r.id_penyakit,
                    r.disease_label, r.foto_daun, r.cloud_image_url,
                    r.cloudinary_public_id, r.pending_cloudinary_public_id,
                    r.cloudinary_signature_expires_at,
                    r.confidence_score, r.tanggal_pemeriksaan, r.catatan,
                    r.status_sinkronisasi, r.synced_at, r.created_at, r.updated_at,
                    t.nama_tanaman, t.lokasi AS lokasi_tanaman,
                    p.label_code, p.nama_penyakit
             FROM riwayat_pemindaian r
             LEFT JOIN tanaman t ON t.id_tanaman = r.id_tanaman AND t.deleted_at IS NULL
             INNER JOIN penyakit p ON p.id_penyakit = r.id_penyakit
             WHERE r.id_riwayat = :id_riwayat
               AND COALESCE(r.id_pengguna, t.id_pengguna) = :id_pengguna
               AND r.deleted_at IS NULL
             LIMIT 1'
        );
        $stmt->execute([
            ':id_riwayat' => $idRiwayat,
            ':id_pengguna' => $userId,
        ]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    public function findAnyById(string $idRiwayat): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT r.id_riwayat, COALESCE(r.id_pengguna, t.id_pengguna) AS owner_id, r.deleted_at
             FROM riwayat_pemindaian r
             LEFT JOIN tanaman t ON t.id_tanaman = r.id_tanaman
             WHERE r.id_riwayat = :id_riwayat
             LIMIT 1'
        );
        $stmt->execute([':id_riwayat' => $idRiwayat]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    public function resolveDisease(string $identifier): ?array
    {
        $normalized = strtolower(trim($identifier));
        if ($normalized === '') {
            return null;
        }

        // Map common Flutter/model aliases to official penyakit codes
        $aliasMap = [
            'bacterial_spot' => 'P001',
            'bacterial spot' => 'P001',
            'bacterial-spot' => 'P001',
            'bacterial spot (bercak bakteri)' => 'P001',
            'late_blight' => 'P002',
            'late blight' => 'P002',
            'late-blight' => 'P002',
            'late blight (busuk daun)' => 'P002',
            'leaf_mold' => 'P003',
            'leaf mold' => 'P003',
            'leaf-mold' => 'P003',
            'leaf mold (kapang daun)' => 'P003',
            'tylcv' => 'P004',
            'tomato_yellow_leaf_curl_virus' => 'P004',
            'tomato yellow leaf curl virus' => 'P004',
            'tomato yellow leaf curl virus (tylcv)' => 'P004',
            'tomato-yellow-leaf-curl-virus' => 'P004',
            'healthy' => 'P005',
            'sehat' => 'P005',
            'daun tomat sehat' => 'P005',
        ];
        $mappedId = $aliasMap[$normalized] ?? null;

        $stmt = $this->pdo->prepare(
            'SELECT id_penyakit, label_code, nama_penyakit
             FROM penyakit
             WHERE id_penyakit = :id_match
                OR LOWER(id_penyakit) = :norm1
                OR LOWER(label_code) = :norm2
                OR LOWER(nama_penyakit) = :norm3
             LIMIT 1'
        );
        $stmt->execute([
            ':id_match' => $mappedId ?? $identifier,
            ':norm1' => $normalized,
            ':norm2' => $normalized,
            ':norm3' => $normalized,
        ]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    public function create(array $scan): void
    {
        $stmt = $this->pdo->prepare(
            'INSERT INTO riwayat_pemindaian
                (id_riwayat, id_pengguna, id_tanaman, id_penyakit, disease_label,
                 foto_daun, cloud_image_url, confidence_score, tanggal_pemeriksaan,
                 catatan, status_sinkronisasi, synced_at, created_at, updated_at, deleted_at)
             VALUES
                (:id_riwayat, :id_pengguna, :id_tanaman, :id_penyakit, :disease_label,
                 :foto_daun, :cloud_image_url, :confidence_score, :tanggal_pemeriksaan,
                 :catatan, :status_sinkronisasi, :synced_at, :created_at, :updated_at, NULL)'
        );
        $stmt->execute([
            ':id_riwayat' => $scan['id_riwayat'],
            ':id_pengguna' => $scan['id_pengguna'],
            ':id_tanaman' => $scan['id_tanaman'],
            ':id_penyakit' => $scan['id_penyakit'],
            ':disease_label' => $scan['disease_label'],
            ':foto_daun' => $scan['foto_daun'],
            ':cloud_image_url' => $scan['cloud_image_url'],
            ':confidence_score' => $scan['confidence_score'],
            ':tanggal_pemeriksaan' => $scan['tanggal_pemeriksaan'],
            ':catatan' => $scan['catatan'],
            ':status_sinkronisasi' => $scan['status_sinkronisasi'] ?? 'synced',
            ':synced_at' => $scan['synced_at'] ?? $scan['created_at'],
            ':created_at' => $scan['created_at'],
            ':updated_at' => $scan['updated_at'],
        ]);
    }

    public function updateForUser(string $idRiwayat, string $userId, array $fields): bool
    {
        $stmt = $this->pdo->prepare(
            'UPDATE riwayat_pemindaian
             SET id_tanaman = :id_tanaman,
                 id_penyakit = :id_penyakit,
                 disease_label = :disease_label,
                 confidence_score = :confidence_score,
                 tanggal_pemeriksaan = :tanggal_pemeriksaan,
                 catatan = :catatan,
                 updated_at = :updated_at
             WHERE id_riwayat = :id_riwayat
               AND id_pengguna = :id_pengguna
               AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':id_tanaman' => $fields['id_tanaman'],
            ':id_penyakit' => $fields['id_penyakit'],
            ':disease_label' => $fields['disease_label'],
            ':confidence_score' => $fields['confidence_score'],
            ':tanggal_pemeriksaan' => $fields['tanggal_pemeriksaan'],
            ':catatan' => $fields['catatan'],
            ':updated_at' => $fields['updated_at'],
            ':id_riwayat' => $idRiwayat,
            ':id_pengguna' => $userId,
        ]);
        return $stmt->rowCount() > 0;
    }

    public function updatePhotoForUser(
        string $idRiwayat,
        string $userId,
        string $storedPath,
        string $cloudImageUrl,
        string $updatedAt
    ): bool {
        $stmt = $this->pdo->prepare(
            'UPDATE riwayat_pemindaian
             SET foto_daun = :foto_daun,
                 cloud_image_url = :cloud_image_url,
                 updated_at = :updated_at
             WHERE id_riwayat = :id_riwayat
               AND id_pengguna = :id_pengguna
               AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':foto_daun' => $storedPath,
            ':cloud_image_url' => $cloudImageUrl,
            ':updated_at' => $updatedAt,
            ':id_riwayat' => $idRiwayat,
            ':id_pengguna' => $userId,
        ]);
        return $stmt->rowCount() > 0;
    }

    public function setPendingCloudinaryUpload(
        string $idRiwayat,
        string $userId,
        string $pendingPublicId,
        string $expiresAtSql,
        string $updatedAt
    ): bool {
        $stmt = $this->pdo->prepare(
            'UPDATE riwayat_pemindaian
             SET pending_cloudinary_public_id = :pending_public_id,
                 cloudinary_signature_expires_at = :expires_at,
                 updated_at = :updated_at
             WHERE id_riwayat = :id_riwayat
               AND id_pengguna = :id_pengguna
               AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':pending_public_id' => $pendingPublicId,
            ':expires_at' => $expiresAtSql,
            ':updated_at' => $updatedAt,
            ':id_riwayat' => $idRiwayat,
            ':id_pengguna' => $userId,
        ]);
        return $stmt->rowCount() > 0;
    }

    public function confirmCloudinaryUpload(
        string $idRiwayat,
        string $userId,
        string $publicId,
        string $secureUrl,
        string $updatedAt
    ): bool {
        $stmt = $this->pdo->prepare(
            'UPDATE riwayat_pemindaian
             SET cloudinary_public_id = :public_id,
                 cloud_image_url = :secure_url,
                 pending_cloudinary_public_id = NULL,
                 cloudinary_signature_expires_at = NULL,
                 updated_at = :updated_at
             WHERE id_riwayat = :id_riwayat
               AND id_pengguna = :id_pengguna
               AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':public_id' => $publicId,
            ':secure_url' => $secureUrl,
            ':updated_at' => $updatedAt,
            ':id_riwayat' => $idRiwayat,
            ':id_pengguna' => $userId,
        ]);
        return $stmt->rowCount() > 0;
    }

    public function softDeleteForUser(string $idRiwayat, string $userId, string $deletedAt): bool
    {
        $stmt = $this->pdo->prepare(
            'UPDATE riwayat_pemindaian
             SET deleted_at = :deleted_at,
                 updated_at = :updated_at
             WHERE id_riwayat = :id_riwayat
               AND id_pengguna = :id_pengguna
               AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':deleted_at' => $deletedAt,
            ':updated_at' => $deletedAt,
            ':id_riwayat' => $idRiwayat,
            ':id_pengguna' => $userId,
        ]);
        return $stmt->rowCount() > 0;
    }

    public function findRawByIdForUser(string $idRiwayat, string $userId): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT r.id_riwayat, r.id_pengguna, r.id_tanaman, r.id_penyakit,
                    r.disease_label, r.foto_daun, r.cloud_image_url,
                    r.cloudinary_public_id, r.pending_cloudinary_public_id,
                    r.cloudinary_signature_expires_at,
                    r.confidence_score, r.tanggal_pemeriksaan, r.catatan,
                    r.status_sinkronisasi, r.synced_at, r.created_at,
                    r.updated_at, r.deleted_at,
                    t.nama_tanaman, t.lokasi AS lokasi_tanaman,
                    p.label_code, p.nama_penyakit
             FROM riwayat_pemindaian r
             LEFT JOIN tanaman t ON t.id_tanaman = r.id_tanaman
             INNER JOIN penyakit p ON p.id_penyakit = r.id_penyakit
             WHERE r.id_riwayat = :id_riwayat
               AND COALESCE(r.id_pengguna, t.id_pengguna) = :id_pengguna
             LIMIT 1'
        );
        $stmt->execute([
            ':id_riwayat' => $idRiwayat,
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
        $sql = 'SELECT r.id_riwayat, r.id_pengguna, r.id_tanaman, r.id_penyakit,
                       r.disease_label, r.foto_daun, r.cloud_image_url,
                       r.cloudinary_public_id, r.pending_cloudinary_public_id,
                       r.cloudinary_signature_expires_at,
                       r.confidence_score, r.tanggal_pemeriksaan, r.catatan,
                       r.status_sinkronisasi, r.synced_at, r.created_at,
                       COALESCE(r.updated_at, r.created_at) AS sync_ts,
                       r.updated_at, r.deleted_at,
                       t.nama_tanaman, t.lokasi AS lokasi_tanaman,
                       p.label_code, p.nama_penyakit
                FROM riwayat_pemindaian r
                LEFT JOIN tanaman t ON t.id_tanaman = r.id_tanaman
                INNER JOIN penyakit p ON p.id_penyakit = r.id_penyakit
                WHERE COALESCE(r.id_pengguna, t.id_pengguna) = :id_pengguna';
        $params = [':id_pengguna' => $userId];

        if ($cursorUpdatedAt !== null) {
            if ($cursorId !== null && $cursorId !== '') {
                $sql .= ' AND (COALESCE(r.updated_at, r.created_at) > :ts1
                           OR (COALESCE(r.updated_at, r.created_at) = :ts2 AND r.id_riwayat > :last_id))';
                $params[':ts1'] = $cursorUpdatedAt;
                $params[':ts2'] = $cursorUpdatedAt;
                $params[':last_id'] = $cursorId;
            } else {
                $sql .= ' AND COALESCE(r.updated_at, r.created_at) > :ts1';
                $params[':ts1'] = $cursorUpdatedAt;
            }
        }

        $sql .= ' ORDER BY COALESCE(r.updated_at, r.created_at) ASC, r.id_riwayat ASC LIMIT :limit';
        $stmt = $this->pdo->prepare($sql);
        foreach ($params as $key => $val) {
            $stmt->bindValue($key, $val);
        }
        $stmt->bindValue(':limit', $limit, PDO::PARAM_INT);
        $stmt->execute();

        return $stmt->fetchAll() ?: [];
    }
}
