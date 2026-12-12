<?php

declare(strict_types=1);

namespace LeafItToMe\Controllers;

use DateTimeImmutable;
use DateTimeZone;
use LeafItToMe\Repositories\UserRepositoryInterface;
use LeafItToMe\Services\AuthService;
use LeafItToMe\Services\CloudinaryService;
use LeafItToMe\Services\PhotoStorageService;
use LeafItToMe\Utils\HttpException;
use LeafItToMe\Utils\Validator;
use Throwable;

final class ProfileController
{
    public function __construct(
        private readonly UserRepositoryInterface $users,
        private readonly AuthService $authService,
        private readonly ?CloudinaryService $cloudinary = null,
        private readonly ?PhotoStorageService $photos = null
    ) {
    }

    public function show(array $authenticatedUser): array
    {
        $fresh = $this->users->findActiveById((string) $authenticatedUser['id_pengguna']);
        if ($fresh === null) {
            throw new HttpException(404, 'Profil pengguna tidak ditemukan.');
        }

        return [200, ['user' => $this->authService->sanitizeUser($fresh)]];
    }

    public function update(array $authenticatedUser, array $body): array
    {
        if (array_key_exists('id_pengguna', $body)) {
            throw new HttpException(
                422,
                "Field 'id_pengguna' tidak diperbolehkan diubah."
            );
        }

        $userId = (string) $authenticatedUser['id_pengguna'];
        $current = $this->users->findActiveById($userId);
        if ($current === null) {
            throw new HttpException(404, 'Profil pengguna tidak ditemukan.');
        }

        $nama = array_key_exists('nama', $body)
            ? Validator::validateName(Validator::requireNonEmptyString($body, 'nama'))
            : (string) $current['nama'];

        $email = array_key_exists('email', $body)
            ? Validator::validateEmail(Validator::requireNonEmptyString($body, 'email'))
            : (string) $current['email'];

        if ($this->users->emailExistsForOtherActiveUser($email, $userId)) {
            throw new HttpException(409, 'Email sudah digunakan oleh akun lain.');
        }

        $noTelepon = array_key_exists('no_telepon', $body)
            ? Validator::optionalString($body, 'no_telepon')
            : ($current['no_telepon'] !== '' ? $current['no_telepon'] : null);

        $fotoProfil = array_key_exists('foto_profil', $body)
            ? Validator::optionalString($body, 'foto_profil')
            : ($current['foto_profil'] !== '' ? $current['foto_profil'] : null);

        $oldPublicId = isset($current['foto_profil_public_id']) && is_string($current['foto_profil_public_id'])
            ? trim($current['foto_profil_public_id'])
            : '';
        $isClearingPhoto = array_key_exists('foto_profil', $body) && $fotoProfil === null;

        $nowSql = (new DateTimeImmutable('now', new DateTimeZone('UTC')))
            ->format('Y-m-d H:i:s');

        $updated = $this->users->updateProfile(
            $userId,
            $nama,
            $email,
            $noTelepon,
            $fotoProfil,
            $nowSql
        );
        if ($updated === null) {
            throw new HttpException(404, 'Profil pengguna tidak ditemukan.');
        }

        if (isset($body['tutorial_completed']) && $body['tutorial_completed'] === true) {
            $updated = $this->users->updateTutorialCompleted($userId, $nowSql, $nowSql) ?? $updated;
        }

        if ($isClearingPhoto && $oldPublicId !== '' && $this->cloudinary !== null) {
            try {
                $this->cloudinary->destroyProfilePhotoIfOwned($userId, $oldPublicId);
            } catch (Throwable) {
                // Best-effort cleanup; database state already cleared.
            }
        }

        return [200, ['user' => $this->authService->sanitizeUser($updated)]];
    }

    public function uploadPhoto(array $authenticatedUser, array $files): array
    {
        if ($this->cloudinary === null || $this->photos === null) {
            throw new HttpException(503, 'Layanan upload foto profil belum tersedia pada server.');
        }

        $userId = (string) $authenticatedUser['id_pengguna'];
        $current = $this->users->findActiveById($userId);
        if ($current === null) {
            throw new HttpException(404, 'Profil pengguna tidak ditemukan.');
        }

        $uploaded = $files['photo'] ?? $files['image'] ?? $files['file'] ?? null;
        if (!is_array($uploaded)) {
            throw new HttpException(422, 'Field file foto profil (photo) wajib dikirim.');
        }

        $validated = $this->photos->validateUploadedImage($uploaded);
        $uploadedAsset = $this->cloudinary->uploadProfilePhoto(
            $userId,
            $validated['tmp_name'],
            $validated['mime']
        );

        $oldPublicId = isset($current['foto_profil_public_id']) && is_string($current['foto_profil_public_id'])
            ? trim($current['foto_profil_public_id'])
            : '';

        $nowSql = (new DateTimeImmutable('now', new DateTimeZone('UTC')))
            ->format('Y-m-d H:i:s');

        $updated = $this->users->updateProfilePhoto(
            $userId,
            $uploadedAsset['secure_url'],
            $uploadedAsset['public_id'],
            $nowSql
        );
        if ($updated === null) {
            throw new HttpException(404, 'Profil pengguna tidak ditemukan.');
        }

        if ($oldPublicId !== '' && $oldPublicId !== $uploadedAsset['public_id']) {
            try {
                $this->cloudinary->destroyProfilePhotoIfOwned($userId, $oldPublicId);
            } catch (Throwable) {
                // Best-effort cleanup after DB update succeeded.
            }
        }

        return [200, [
            'user' => $this->authService->sanitizeUser($updated),
            'foto_profil' => $uploadedAsset['secure_url'],
            'foto_profil_public_id' => $uploadedAsset['public_id'],
        ]];
    }

    public function deletePhoto(array $authenticatedUser): array
    {
        $userId = (string) $authenticatedUser['id_pengguna'];
        $current = $this->users->findActiveById($userId);
        if ($current === null) {
            throw new HttpException(404, 'Profil pengguna tidak ditemukan.');
        }

        $oldPublicId = isset($current['foto_profil_public_id']) && is_string($current['foto_profil_public_id'])
            ? trim($current['foto_profil_public_id'])
            : '';

        $nowSql = (new DateTimeImmutable('now', new DateTimeZone('UTC')))
            ->format('Y-m-d H:i:s');

        $updated = $this->users->updateProfilePhoto($userId, null, null, $nowSql);
        if ($updated === null) {
            throw new HttpException(404, 'Profil pengguna tidak ditemukan.');
        }

        if ($oldPublicId !== '' && $this->cloudinary !== null) {
            try {
                $this->cloudinary->destroyProfilePhotoIfOwned($userId, $oldPublicId);
            } catch (Throwable) {
                // Best-effort cleanup; database state already cleared.
            }
        }

        return [200, ['user' => $this->authService->sanitizeUser($updated)]];
    }
}
