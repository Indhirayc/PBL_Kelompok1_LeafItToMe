<?php

declare(strict_types=1);

namespace LeafItToMe\Controllers;

use LeafItToMe\Services\AuthService;

final class AuthController
{
    public function __construct(private readonly AuthService $authService)
    {
    }

    public function register(array $body): array
    {
        $result = $this->authService->register($body);
        return [201, $result];
    }

    public function login(array $body, string $ipAddress): array
    {
        $result = $this->authService->login($body, $ipAddress);
        return [200, $result];
    }

    public function logout(string $rawToken): array
    {
        $this->authService->logout($rawToken);
        return [200, ['message' => 'Logout berhasil.']];
    }

    public function me(array $authenticatedUser): array
    {
        return [200, ['user' => $authenticatedUser]];
    }

    public function changePassword(array $authenticatedUser, array $body): array
    {
        $this->authService->changePassword((string) $authenticatedUser['id_pengguna'], $body);
        return [200, ['message' => 'Password berhasil diperbarui.']];
    }
}
