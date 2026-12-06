<?php

declare(strict_types=1);

namespace LeafItToMe\Controllers;

use LeafItToMe\Services\PlantService;

final class PlantController
{
    public function __construct(private readonly PlantService $plants)
    {
    }

    public function index(array $authenticatedUser): array
    {
        $items = $this->plants->listForUser((string) $authenticatedUser['id_pengguna']);
        return [200, ['plants' => $items]];
    }

    public function show(array $authenticatedUser, string $idTanaman): array
    {
        $plant = $this->plants->getForUser($idTanaman, (string) $authenticatedUser['id_pengguna']);
        return [200, ['plant' => $plant]];
    }

    public function store(array $authenticatedUser, array $body): array
    {
        $plant = $this->plants->createForUser((string) $authenticatedUser['id_pengguna'], $body);
        return [201, ['plant' => $plant]];
    }

    public function update(array $authenticatedUser, string $idTanaman, array $body): array
    {
        $plant = $this->plants->updateForUser($idTanaman, (string) $authenticatedUser['id_pengguna'], $body);
        return [200, ['plant' => $plant]];
    }

    public function destroy(array $authenticatedUser, string $idTanaman): array
    {
        $this->plants->deleteForUser($idTanaman, (string) $authenticatedUser['id_pengguna']);
        return [200, ['message' => 'Tanaman berhasil dihapus.']];
    }
}
