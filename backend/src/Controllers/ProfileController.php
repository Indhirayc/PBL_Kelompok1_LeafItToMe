<?php

declare(strict_types=1);

namespace LeafItToMe\Controllers;

use DateTimeImmutable;
use DateTimeZone;
use LeafItToMe\Repositories\UserRepositoryInterface;
use LeafItToMe\Services\AuthService;
use LeafItToMe\Utils\HttpException;
use LeafItToMe\Utils\Validator;

final class ProfileController
{
    public function __construct(
        private readonly UserRepositoryInterface $users,
        private readonly AuthService $authService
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

        return [200, ['user' => $this->authService->sanitizeUser($updated)]];
    }
}
