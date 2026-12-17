<?php

declare(strict_types=1);

namespace LeafItToMe\Middleware;

use LeafItToMe\Services\AuthService;
use LeafItToMe\Utils\HttpException;

final class AuthMiddleware
{
    public function __construct(private readonly AuthService $authService)
    {
    }

    /**
     * Memvalidasi header Authorization: Bearer <token> dan mengembalikan
     * array ['user' => array, 'token' => string].
     */
    public function authenticate(?string $authorizationHeader): array
    {
        $rawToken = $this->extractBearerToken($authorizationHeader);
        $user = $this->authService->authenticate($rawToken);

        return [
            'user' => $user,
            'token' => $rawToken,
        ];
    }

    public function extractBearerToken(?string $authorizationHeader): string
    {
        if ($authorizationHeader === null || trim($authorizationHeader) === '') {
            throw new HttpException(401, 'Header Authorization Bearer wajib dikirim.');
        }

        if (preg_match('/^\s*Bearer\s+([^\s]+)\s*$/i', $authorizationHeader, $matches) !== 1) {
            throw new HttpException(401, 'Format Authorization Bearer tidak valid.');
        }

        return $matches[1];
    }
}
