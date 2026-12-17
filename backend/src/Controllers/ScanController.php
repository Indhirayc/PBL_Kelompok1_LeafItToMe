<?php

declare(strict_types=1);

namespace LeafItToMe\Controllers;

use DateTimeImmutable;
use DateTimeZone;
use LeafItToMe\Services\CloudinaryService;
use LeafItToMe\Services\PhotoStorageService;
use LeafItToMe\Services\ScanService;
use LeafItToMe\Utils\HttpException;

final class ScanController
{
    public function __construct(
        private readonly ScanService $scans,
        private readonly PhotoStorageService $photos,
        private readonly ?CloudinaryService $cloudinary = null
    ) {
    }

    public function index(array $authenticatedUser, array $query = []): array
    {
        $limit = isset($query['limit']) && is_numeric($query['limit']) ? (int) $query['limit'] : 50;
        $offset = isset($query['offset']) && is_numeric($query['offset']) ? (int) $query['offset'] : 0;
        $plantId = isset($query['plant_id']) && is_string($query['plant_id'])
            ? trim($query['plant_id'])
            : (isset($query['id_tanaman']) && is_string($query['id_tanaman']) ? trim($query['id_tanaman']) : null);

        $result = $this->scans->listForUser(
            (string) $authenticatedUser['id_pengguna'],
            $limit,
            $offset,
            $plantId === '' ? null : $plantId
        );
        return [200, $result];
    }

    public function show(array $authenticatedUser, string $idRiwayat): array
    {
        $scan = $this->scans->getForUser($idRiwayat, (string) $authenticatedUser['id_pengguna']);
        return [200, ['scan' => $scan]];
    }

    public function store(array $authenticatedUser, array $body): array
    {
        $scan = $this->scans->createForUser((string) $authenticatedUser['id_pengguna'], $body);
        return [201, ['scan' => $scan]];
    }

    public function update(array $authenticatedUser, string $idRiwayat, array $body): array
    {
        $scan = $this->scans->updateForUser($idRiwayat, (string) $authenticatedUser['id_pengguna'], $body);
        return [200, ['scan' => $scan]];
    }

    public function destroy(array $authenticatedUser, string $idRiwayat): array
    {
        $this->scans->deleteForUser($idRiwayat, (string) $authenticatedUser['id_pengguna']);
        return [200, ['message' => 'Riwayat pemindaian berhasil dihapus.']];
    }

    public function uploadImage(
        array $authenticatedUser,
        string $idRiwayat,
        array $files,
        string $baseApiPath = '/api'
    ): array {
        $userId = (string) $authenticatedUser['id_pengguna'];
        $this->scans->requireOwnedScan($idRiwayat, $userId);

        $uploaded = $files['image'] ?? $files['file'] ?? null;
        if (!is_array($uploaded)) {
            throw new HttpException(422, 'Field file gambar (image) wajib dikirim.');
        }

        $relativePath = $this->photos->storeUploadedFile($userId, $uploaded);
        $cloudImageUrl = rtrim($baseApiPath, '/') . '/scans/' . rawurlencode($idRiwayat) . '/image';
        $updated = $this->scans->attachPhotoForUser($idRiwayat, $userId, $relativePath, $cloudImageUrl);

        return [200, [
            'scan' => $updated,
            'cloud_image_url' => $cloudImageUrl,
        ]];
    }

    public function getImage(array $authenticatedUser, string $idRiwayat): array
    {
        $userId = (string) $authenticatedUser['id_pengguna'];
        $scan = $this->scans->requireOwnedScan($idRiwayat, $userId);
        $storedPath = (string) ($scan['foto_daun'] ?? '');
        if ($storedPath === '') {
            throw new HttpException(404, 'Foto pemindaian belum tersedia.');
        }

        $resolved = $this->photos->resolveSafeFile($storedPath);
        return [200, $resolved];
    }

    public function getImageUrl(array $authenticatedUser, string $idRiwayat): array
    {
        $userId = (string) $authenticatedUser['id_pengguna'];
        $scan = $this->scans->requireOwnedScan($idRiwayat, $userId);

        $publicId = trim((string) ($scan['cloudinary_public_id'] ?? ''));
        $cloudUrl = trim((string) ($scan['cloud_image_url'] ?? ''));
        $localServerPath = trim((string) ($scan['foto_daun'] ?? ''));

        // 1. Asset Cloudinary baru dengan delivery type private
        if (str_contains($cloudUrl, '/image/private/')) {
            if ($publicId === '') {
                throw new HttpException(
                    422,
                    'Metadata cloudinary_public_id tidak tersedia untuk foto private.'
                );
            }
            if ($this->cloudinary === null) {
                throw new HttpException(503, 'Layanan Cloudinary belum tersedia pada server.');
            }
            $ext = pathinfo((string) parse_url($cloudUrl, PHP_URL_PATH), PATHINFO_EXTENSION);
            $signed = $this->cloudinary->createSignedPrivateDownloadUrl(
                $publicId,
                $ext !== '' ? $ext : 'jpg'
            );
            return [200, [
                'image_url' => $signed['image_url'],
                'expires_at' => $signed['expires_at'],
                'delivery_type' => $signed['delivery_type'],
            ]];
        }

        // 2. Asset Cloudinary lama dengan delivery type upload (transisi kompatibel)
        if (
            $cloudUrl !== ''
            && str_starts_with($cloudUrl, 'https://res.cloudinary.com/')
            && str_contains($cloudUrl, '/image/upload/')
        ) {
            return [200, [
                'image_url' => $cloudUrl,
                'expires_at' => null,
                'delivery_type' => 'upload',
            ]];
        }

        // 3. Foto private PHP lama di storage/uploads/scans/
        if ($localServerPath !== '' || str_starts_with($cloudUrl, '/api/scans/')) {
            return [200, [
                'image_url' => '/api/scans/' . rawurlencode($idRiwayat) . '/image',
                'expires_at' => null,
                'delivery_type' => 'php_private',
            ]];
        }

        throw new HttpException(404, 'Foto pemindaian belum tersedia.');
    }

    public function requestImageSignature(array $authenticatedUser, string $idRiwayat): array
    {
        if ($this->cloudinary === null) {
            throw new HttpException(503, 'Layanan Cloudinary belum tersedia pada server.');
        }

        $userId = (string) $authenticatedUser['id_pengguna'];
        $this->scans->requireOwnedScan($idRiwayat, $userId);

        $signed = $this->cloudinary->createSignedUploadParams($userId, $idRiwayat);
        $this->scans->savePendingCloudinaryPublicId(
            $idRiwayat,
            $userId,
            $signed['expected_public_id'],
            $signed['expires_at_sql']
        );

        return [200, [
            'cloud_name' => $signed['cloud_name'],
            'api_key' => $signed['api_key'],
            'timestamp' => $signed['timestamp'],
            'signature' => $signed['signature'],
            'public_id' => $signed['public_id'],
            'folder' => $signed['folder'],
            'allowed_formats' => $signed['allowed_formats'],
            'type' => $signed['type'],
            'resource_type' => $signed['resource_type'],
            'upload_url' => $signed['upload_url'],
            'expires_at' => gmdate('Y-m-d\TH:i:s\Z', $signed['timestamp'] + CloudinaryService::DEFAULT_SIGNATURE_TTL_SECONDS),
        ]];
    }

    public function confirmImageUpload(array $authenticatedUser, string $idRiwayat, array $body): array
    {
        if ($this->cloudinary === null) {
            throw new HttpException(503, 'Layanan Cloudinary belum tersedia pada server.');
        }

        $userId = (string) $authenticatedUser['id_pengguna'];
        $rawScan = $this->scans->requireOwnedScan($idRiwayat, $userId);

        // Idempotent retry if already confirmed with the exact same public_id & secure_url
        $alreadyPublicId = (string) ($rawScan['cloudinary_public_id'] ?? '');
        $alreadyUrl = (string) ($rawScan['cloud_image_url'] ?? '');
        if ($alreadyPublicId !== '' && $alreadyPublicId === ($body['public_id'] ?? '')) {
            $isLegacyUpload = str_contains($alreadyUrl, '/image/upload/');
            $verified = $this->cloudinary->verifyUploadResponse($body, $alreadyPublicId, $isLegacyUpload);
            if ($alreadyUrl === $verified['secure_url']) {
                return [200, [
                    'scan' => $this->scans->getForUser($idRiwayat, $userId),
                    'cloud_image_url' => $alreadyUrl,
                    'cloudinary_public_id' => $alreadyPublicId,
                ]];
            }
        }

        $pendingPublicId = (string) ($rawScan['pending_cloudinary_public_id'] ?? '');
        if ($pendingPublicId === '') {
            throw new HttpException(422, 'Belum ada otorisasi signed upload aktif untuk pemindaian ini.');
        }

        $expiresRaw = (string) ($rawScan['cloudinary_signature_expires_at'] ?? '');
        if ($expiresRaw !== '') {
            $expiresAt = new DateTimeImmutable($expiresRaw, new DateTimeZone('UTC'));
            $nowUtc = new DateTimeImmutable('now', new DateTimeZone('UTC'));
            if ($nowUtc > $expiresAt) {
                throw new HttpException(422, 'Otorisasi upload Cloudinary telah kedaluwarsa. Minta signature baru.');
            }
        }

        $verified = $this->cloudinary->verifyUploadResponse($body, $pendingPublicId);
        $updated = $this->scans->confirmCloudinaryPhotoForUser(
            $idRiwayat,
            $userId,
            $verified['public_id'],
            $verified['secure_url']
        );

        return [200, [
            'scan' => $updated,
            'cloud_image_url' => $verified['secure_url'],
            'cloudinary_public_id' => $verified['public_id'],
        ]];
    }
}
