<?php

declare(strict_types=1);

namespace LeafItToMe\Services;

use DateTimeImmutable;
use DateTimeZone;
use LeafItToMe\Repositories\SessionRepositoryInterface;
use LeafItToMe\Repositories\UserRepositoryInterface;
use LeafItToMe\Utils\HttpException;
use LeafItToMe\Utils\TokenGenerator;
use LeafItToMe\Utils\Validator;

final class AuthService
{
    public const int MAX_FAILED_ATTEMPTS = 5;
    public const int LOCKOUT_WINDOW_SECONDS = 900; // 15 minutes

    public function __construct(
        private readonly UserRepositoryInterface $users,
        private readonly SessionRepositoryInterface $sessions,
        private readonly int $tokenTtlSeconds = 604800,
        private readonly string $tokenPepper = ''
    ) {
    }

    public function register(array $input): array
    {
        $nama = Validator::validateName(
            Validator::requireNonEmptyString($input, 'nama')
        );
        $email = Validator::validateEmail(
            Validator::requireNonEmptyString($input, 'email')
        );
        $password = Validator::validatePassword(
            Validator::requireNonEmptyString($input, 'password')
        );

        if ($this->users->findActiveByEmail($email) !== null) {
            throw new HttpException(409, 'Email sudah terdaftar.');
        }

        $now = $this->utcNow();
        $nowSql = $now->format('Y-m-d H:i:s');
        $algo = defined('PASSWORD_ARGON2ID') ? PASSWORD_ARGON2ID : PASSWORD_BCRYPT;
        $passwordHash = password_hash($password, $algo);

        $userRecord = [
            'id_pengguna' => TokenGenerator::generateId('usr'),
            'nama' => $nama,
            'email' => $email,
            'no_telepon' => Validator::optionalString($input, 'no_telepon'),
            'foto_profil' => Validator::optionalString($input, 'foto_profil'),
            'password_hash' => $passwordHash,
            'role' => 'user',
            'created_at' => $nowSql,
            'updated_at' => $nowSql,
        ];

        $this->users->create($userRecord);
        $sessionPayload = $this->issueSession($userRecord['id_pengguna'], $now);
        $publicUser = $this->sanitizeUser($userRecord);

        return [
            'user' => $publicUser,
            'access_token' => $sessionPayload['access_token'],
            'token_type' => 'Bearer',
            'expires_at' => $sessionPayload['expires_at_iso'],
        ];
    }

    public function login(array $input, string $ipAddress = '0.0.0.0'): array
    {
        $email = Validator::validateEmail(
            Validator::requireNonEmptyString($input, 'email')
        );
        $password = Validator::requireNonEmptyString($input, 'password');

        $now = $this->utcNow();
        $sinceSql = $now
            ->modify('-' . self::LOCKOUT_WINDOW_SECONDS . ' seconds')
            ->format('Y-m-d H:i:s');

        $recentFailures = $this->sessions->countRecentFailedLogins(
            $email,
            $ipAddress,
            $sinceSql
        );
        if ($recentFailures >= self::MAX_FAILED_ATTEMPTS) {
            throw new HttpException(
                429,
                'Terlalu banyak percobaan login gagal. Coba lagi dalam beberapa menit.'
            );
        }

        $user = $this->users->findActiveByEmail($email);
        if ($user === null) {
            $this->sessions->recordFailedLogin(
                $email,
                $ipAddress,
                $now->format('Y-m-d H:i:s')
            );
            throw new HttpException(
                401,
                'Email belum terdaftar. Silakan buat akun terlebih dahulu.'
            );
        }

        if (!password_verify($password, (string) ($user['password_hash'] ?? ''))) {
            $this->sessions->recordFailedLogin(
                $email,
                $ipAddress,
                $now->format('Y-m-d H:i:s')
            );
            throw new HttpException(401, 'Email atau kata sandi salah.');
        }

        $this->sessions->clearFailedLogins($email, $ipAddress);
        $sessionPayload = $this->issueSession((string) $user['id_pengguna'], $now);

        return [
            'user' => $this->sanitizeUser($user),
            'access_token' => $sessionPayload['access_token'],
            'token_type' => 'Bearer',
            'expires_at' => $sessionPayload['expires_at_iso'],
        ];
    }

    public function authenticate(string $rawToken): array
    {
        if (!TokenGenerator::isValidTokenFormat($rawToken)) {
            throw new HttpException(401, 'Token autentikasi tidak valid.');
        }

        $tokenHash = TokenGenerator::hashToken($rawToken, $this->tokenPepper);
        $session = $this->sessions->findByTokenHash($tokenHash);

        if ($session === null) {
            throw new HttpException(401, 'Sesi tidak ditemukan atau tidak valid.');
        }

        if ($session['revoked_at'] !== null) {
            throw new HttpException(401, 'Sesi telah dicabut. Silakan login kembali.');
        }

        $now = $this->utcNow();
        $expiresAt = DateTimeImmutable::createFromFormat(
            'Y-m-d H:i:s',
            (string) $session['expires_at'],
            new DateTimeZone('UTC')
        );
        if ($expiresAt === false || $expiresAt <= $now) {
            throw new HttpException(401, 'Token telah kedaluwarsa. Silakan login kembali.');
        }

        $user = $this->users->findActiveById((string) $session['id_pengguna']);
        if ($user === null) {
            throw new HttpException(401, 'Akun pengguna tidak aktif atau tidak ditemukan.');
        }

        $this->sessions->touchLastUsed(
            (string) $session['id_session'],
            $now->format('Y-m-d H:i:s')
        );

        return $this->sanitizeUser($user);
    }

    public function logout(string $rawToken): void
    {
        if (!TokenGenerator::isValidTokenFormat($rawToken)) {
            throw new HttpException(401, 'Token autentikasi tidak valid.');
        }

        $tokenHash = TokenGenerator::hashToken($rawToken, $this->tokenPepper);
        $revoked = $this->sessions->revokeByTokenHash(
            $tokenHash,
            $this->utcNow()->format('Y-m-d H:i:s')
        );

        if (!$revoked) {
            throw new HttpException(401, 'Sesi tidak valid atau sudah logout.');
        }
    }

    public function changePassword(string $userId, array $input): void
    {
        $currentPassword = Validator::requireNonEmptyString($input, 'current_password');
        $newPassword = Validator::validatePassword(
            Validator::requireNonEmptyString($input, 'new_password')
        );

        $user = $this->users->findActiveById($userId);
        if ($user === null || !password_verify($currentPassword, (string) $user['password_hash'])) {
            throw new HttpException(401, 'Password saat ini tidak sesuai.');
        }

        $algo = defined('PASSWORD_ARGON2ID') ? PASSWORD_ARGON2ID : PASSWORD_BCRYPT;
        $newHash = password_hash($newPassword, $algo);
        $this->users->updatePasswordHash(
            $userId,
            $newHash,
            $this->utcNow()->format('Y-m-d H:i:s')
        );
    }

    public function sanitizeUser(array $user): array
    {
        return [
            'id_pengguna' => $user['id_pengguna'],
            'nama' => $user['nama'],
            'email' => $user['email'],
            'no_telepon' => $user['no_telepon'] ?? '',
            'foto_profil' => $user['foto_profil'] ?? '',
            'tutorial_completed' => !empty($user['tutorial_completed_at']),
            'role' => $user['role'] ?? 'user',
            'created_at' => $this->toIso8601((string) $user['created_at']),
            'updated_at' => $this->toIso8601((string) $user['updated_at']),
        ];
    }

    private function issueSession(string $userId, DateTimeImmutable $now): array
    {
        $rawToken = TokenGenerator::generateToken();
        $tokenHash = TokenGenerator::hashToken($rawToken, $this->tokenPepper);
        $expiresAt = $now->modify('+' . $this->tokenTtlSeconds . ' seconds');

        $this->sessions->createSession([
            'id_session' => TokenGenerator::generateId('ses'),
            'id_pengguna' => $userId,
            'token_hash' => $tokenHash,
            'expires_at' => $expiresAt->format('Y-m-d H:i:s'),
            'created_at' => $now->format('Y-m-d H:i:s'),
            'last_used_at' => $now->format('Y-m-d H:i:s'),
        ]);

        return [
            'access_token' => $rawToken,
            'expires_at_iso' => $expiresAt->format('Y-m-d\TH:i:s\Z'),
        ];
    }

    private function utcNow(): DateTimeImmutable
    {
        return new DateTimeImmutable('now', new DateTimeZone('UTC'));
    }

    private function toIso8601(string $mysqlDatetime): string
    {
        $dt = DateTimeImmutable::createFromFormat(
            'Y-m-d H:i:s',
            $mysqlDatetime,
            new DateTimeZone('UTC')
        );
        if ($dt === false) {
            return $mysqlDatetime;
        }
        return $dt->format('Y-m-d\TH:i:s\Z');
    }
}
