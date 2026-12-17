<?php

declare(strict_types=1);

namespace LeafItToMe\Repositories;

use PDO;

interface UserRepositoryInterface
{
    public function findActiveByEmail(string $email): ?array;

    public function findActiveById(string $idPengguna): ?array;

    public function emailExistsForOtherActiveUser(
        string $email,
        string $excludeUserId
    ): bool;

    public function create(array $user): void;

    public function updateProfile(
        string $idPengguna,
        string $nama,
        string $email,
        ?string $noTelepon,
        ?string $fotoProfil,
        string $updatedAt
    ): ?array;

    public function updateProfilePhoto(
        string $idPengguna,
        ?string $fotoProfil,
        ?string $fotoProfilPublicId,
        string $updatedAt
    ): ?array;

    public function updateTutorialCompleted(
        string $idPengguna,
        string $completedAt,
        string $updatedAt
    ): ?array;

    public function updatePasswordHash(
        string $idPengguna,
        string $passwordHash,
        string $updatedAt
    ): bool;
}

final class PdoUserRepository implements UserRepositoryInterface
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function findActiveByEmail(string $email): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT id_pengguna, nama, email, no_telepon, foto_profil,
                    foto_profil_public_id, tutorial_completed_at, password_hash, role, created_at, updated_at, deleted_at
             FROM pengguna
             WHERE LOWER(email) = LOWER(:email) AND deleted_at IS NULL
             LIMIT 1'
        );
        $stmt->execute([':email' => $email]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    public function findActiveById(string $idPengguna): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT id_pengguna, nama, email, no_telepon, foto_profil,
                    foto_profil_public_id, tutorial_completed_at, role, created_at, updated_at, deleted_at
             FROM pengguna
             WHERE id_pengguna = :id AND deleted_at IS NULL
             LIMIT 1'
        );
        $stmt->execute([':id' => $idPengguna]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    public function emailExistsForOtherActiveUser(
        string $email,
        string $excludeUserId
    ): bool {
        $stmt = $this->pdo->prepare(
            'SELECT 1 FROM pengguna
             WHERE LOWER(email) = LOWER(:email)
               AND id_pengguna != :exclude_id
               AND deleted_at IS NULL
             LIMIT 1'
        );
        $stmt->execute([
            ':email' => $email,
            ':exclude_id' => $excludeUserId,
        ]);
        return $stmt->fetch() !== false;
    }

    public function create(array $user): void
    {
        $stmt = $this->pdo->prepare(
            'INSERT INTO pengguna
                (id_pengguna, nama, email, no_telepon, foto_profil,
                 password_hash, role, created_at, updated_at, deleted_at)
             VALUES
                (:id, :nama, :email, :telepon, :foto,
                 :password_hash, :role, :created_at, :updated_at, NULL)'
        );
        $stmt->execute([
            ':id' => $user['id_pengguna'],
            ':nama' => $user['nama'],
            ':email' => $user['email'],
            ':telepon' => $user['no_telepon'] ?? null,
            ':foto' => $user['foto_profil'] ?? null,
            ':password_hash' => $user['password_hash'],
            ':role' => $user['role'] ?? 'user',
            ':created_at' => $user['created_at'],
            ':updated_at' => $user['updated_at'],
        ]);
    }

    public function updateProfile(
        string $idPengguna,
        string $nama,
        string $email,
        ?string $noTelepon,
        ?string $fotoProfil,
        string $updatedAt
    ): ?array {
        $stmt = $this->pdo->prepare(
            'UPDATE pengguna
             SET nama = :nama,
                 email = :email,
                 no_telepon = :telepon,
                 foto_profil = :foto,
                 foto_profil_public_id = CASE
                     WHEN :foto_check IS NULL THEN NULL
                     ELSE foto_profil_public_id
                 END,
                 updated_at = :updated_at
             WHERE id_pengguna = :id AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':nama' => $nama,
            ':email' => $email,
            ':telepon' => $noTelepon,
            ':foto' => $fotoProfil,
            ':foto_check' => $fotoProfil,
            ':updated_at' => $updatedAt,
            ':id' => $idPengguna,
        ]);

        return $this->findActiveById($idPengguna);
    }

    public function updateProfilePhoto(
        string $idPengguna,
        ?string $fotoProfil,
        ?string $fotoProfilPublicId,
        string $updatedAt
    ): ?array {
        $stmt = $this->pdo->prepare(
            'UPDATE pengguna
             SET foto_profil = :foto,
                 foto_profil_public_id = :public_id,
                 updated_at = :updated_at
             WHERE id_pengguna = :id AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':foto' => $fotoProfil,
            ':public_id' => $fotoProfilPublicId,
            ':updated_at' => $updatedAt,
            ':id' => $idPengguna,
        ]);

        return $this->findActiveById($idPengguna);
    }

    public function updateTutorialCompleted(
        string $idPengguna,
        string $completedAt,
        string $updatedAt
    ): ?array {
        $stmt = $this->pdo->prepare(
            'UPDATE pengguna
             SET tutorial_completed_at = COALESCE(tutorial_completed_at, :completed_at),
                 updated_at = :updated_at
             WHERE id_pengguna = :id AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':completed_at' => $completedAt,
            ':updated_at' => $updatedAt,
            ':id' => $idPengguna,
        ]);

        return $this->findActiveById($idPengguna);
    }

    public function updatePasswordHash(
        string $idPengguna,
        string $passwordHash,
        string $updatedAt
    ): bool {
        $stmt = $this->pdo->prepare(
            'UPDATE pengguna
             SET password_hash = :password_hash,
                 updated_at = :updated_at
             WHERE id_pengguna = :id AND deleted_at IS NULL'
        );
        $stmt->execute([
            ':password_hash' => $passwordHash,
            ':updated_at' => $updatedAt,
            ':id' => $idPengguna,
        ]);
        return $stmt->rowCount() > 0;
    }
}
