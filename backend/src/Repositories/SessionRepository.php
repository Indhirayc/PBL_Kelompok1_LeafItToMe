<?php

declare(strict_types=1);

namespace LeafItToMe\Repositories;

use PDO;

interface SessionRepositoryInterface
{
    public function createSession(array $session): void;

    public function findByTokenHash(string $tokenHash): ?array;

    public function touchLastUsed(string $idSession, string $timestamp): void;

    public function revokeByTokenHash(string $tokenHash, string $revokedAt): bool;

    public function countRecentFailedLogins(
        string $identifier,
        string $ipAddress,
        string $since
    ): int;

    public function recordFailedLogin(
        string $identifier,
        string $ipAddress,
        string $attemptedAt
    ): void;

    public function clearFailedLogins(string $identifier, string $ipAddress): void;
}

final class PdoSessionRepository implements SessionRepositoryInterface
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function createSession(array $session): void
    {
        $stmt = $this->pdo->prepare(
            'INSERT INTO user_sessions
                (id_session, id_pengguna, token_hash, expires_at,
                 revoked_at, created_at, last_used_at)
             VALUES
                (:id_session, :id_pengguna, :token_hash, :expires_at,
                 NULL, :created_at, :last_used_at)'
        );
        $stmt->execute([
            ':id_session' => $session['id_session'],
            ':id_pengguna' => $session['id_pengguna'],
            ':token_hash' => $session['token_hash'],
            ':expires_at' => $session['expires_at'],
            ':created_at' => $session['created_at'],
            ':last_used_at' => $session['last_used_at'],
        ]);
    }

    public function findByTokenHash(string $tokenHash): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT id_session, id_pengguna, token_hash, expires_at,
                    revoked_at, created_at, last_used_at
             FROM user_sessions
             WHERE token_hash = :token_hash
             LIMIT 1'
        );
        $stmt->execute([':token_hash' => $tokenHash]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    public function touchLastUsed(string $idSession, string $timestamp): void
    {
        $stmt = $this->pdo->prepare(
            'UPDATE user_sessions
             SET last_used_at = :ts
             WHERE id_session = :id'
        );
        $stmt->execute([':ts' => $timestamp, ':id' => $idSession]);
    }

    public function revokeByTokenHash(string $tokenHash, string $revokedAt): bool
    {
        $stmt = $this->pdo->prepare(
            'UPDATE user_sessions
             SET revoked_at = :revoked_at
             WHERE token_hash = :token_hash AND revoked_at IS NULL'
        );
        $stmt->execute([
            ':revoked_at' => $revokedAt,
            ':token_hash' => $tokenHash,
        ]);
        return $stmt->rowCount() > 0;
    }

    public function countRecentFailedLogins(
        string $identifier,
        string $ipAddress,
        string $since
    ): int {
        $stmt = $this->pdo->prepare(
            'SELECT COUNT(*) AS total
             FROM login_attempts
             WHERE identifier = :identifier
               AND ip_address = :ip
               AND attempted_at >= :since'
        );
        $stmt->execute([
            ':identifier' => $identifier,
            ':ip' => $ipAddress,
            ':since' => $since,
        ]);
        $row = $stmt->fetch();
        return (int) ($row['total'] ?? 0);
    }

    public function recordFailedLogin(
        string $identifier,
        string $ipAddress,
        string $attemptedAt
    ): void {
        $stmt = $this->pdo->prepare(
            'INSERT INTO login_attempts (identifier, ip_address, attempted_at)
             VALUES (:identifier, :ip, :attempted_at)'
        );
        $stmt->execute([
            ':identifier' => $identifier,
            ':ip' => $ipAddress,
            ':attempted_at' => $attemptedAt,
        ]);
    }

    public function clearFailedLogins(string $identifier, string $ipAddress): void
    {
        $stmt = $this->pdo->prepare(
            'DELETE FROM login_attempts
             WHERE identifier = :identifier AND ip_address = :ip'
        );
        $stmt->execute([
            ':identifier' => $identifier,
            ':ip' => $ipAddress,
        ]);
    }
}
