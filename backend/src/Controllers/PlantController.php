<?php

declare(strict_types=1);

namespace LeafItToMe\Controllers;

use LeafItToMe\Services\CloudinaryService;
use LeafItToMe\Services\PhotoStorageService;
use LeafItToMe\Services\PlantService;
use LeafItToMe\Utils\HttpException;

final class PlantController
{
    public function __construct(
        private readonly PlantService $plants,
        private readonly ?CloudinaryService $cloudinary = null,
        private readonly ?PhotoStorageService $photos = null
    ) {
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

    public function uploadPhoto(array $authenticatedUser, string $idTanaman, array $files): array
    {
        if ($this->cloudinary === null || $this->photos === null) {
            throw new HttpException(503, 'Layanan upload foto tanaman belum tersedia pada server.');
        }

        $userId = (string) $authenticatedUser['id_pengguna'];
        $this->plants->getForUser($idTanaman, $userId);

        $uploaded = $files['photo'] ?? $files['image'] ?? $files['file'] ?? null;
        if (!is_array($uploaded)) {
            throw new HttpException(422, 'Field file foto tanaman (photo) wajib dikirim.');
        }

        $validated = $this->photos->validateUploadedImage($uploaded);
        $asset = $this->cloudinary->uploadPlantPhoto(
            $userId,
            $validated['tmp_name'],
            $validated['mime']
        );

        $updated = $this->plants->updateForUser($idTanaman, $userId, [
            'image_path' => $asset['secure_url'],
        ]);

        return [200, [
            'plant' => $updated,
            'image_path' => $asset['secure_url'],
        ]];
    }
}
