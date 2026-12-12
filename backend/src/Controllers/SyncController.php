<?php

declare(strict_types=1);

namespace LeafItToMe\Controllers;

use LeafItToMe\Services\SyncService;

final class SyncController
{
    public function __construct(private readonly SyncService $sync)
    {
    }

    public function push(array $authenticatedUser, array $body): array
    {
        $result = $this->sync->pushBatch((string) $authenticatedUser['id_pengguna'], $body);
        return [200, $result];
    }

    public function pull(array $authenticatedUser, array $query = []): array
    {
        $result = $this->sync->pullChanges((string) $authenticatedUser['id_pengguna'], $query);
        return [200, $result];
    }
}
