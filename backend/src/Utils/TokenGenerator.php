<?php

declare(strict_types=1);

namespace LeafItToMe\Utils;

final class TokenGenerator
{
    public static function generateToken(): string
    {
        return bin2hex(random_bytes(32));
    }

    public static function generateId(string $prefix = ''): string
    {
        $hex = bin2hex(random_bytes(16));
        return $prefix !== '' ? $prefix . '_' . $hex : $hex;
    }

    public static function hashToken(string $rawToken, string $pepper = ''): string
    {
        $secret = $pepper !== '' ? $pepper : (getenv('APP_TOKEN_PEPPER') ?: '');
        if ($secret !== '') {
            return hash_hmac('sha256', $rawToken, $secret);
        }
        return hash('sha256', $rawToken);
    }

    public static function isValidTokenFormat(string $rawToken): bool
    {
        return preg_match('/^[a-f0-9]{64}$/', $rawToken) === 1;
    }
}
