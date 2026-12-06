<?php

declare(strict_types=1);

namespace LeafItToMe\Services;

use finfo;
use LeafItToMe\Utils\HttpException;

final class PhotoStorageService
{
    public const int MAX_FILE_SIZE_BYTES = 5 * 1024 * 1024; // 5 MB

    private const array ALLOWED_MIME_EXTENSIONS = [
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        'image/webp' => 'webp',
    ];

    public function __construct(private readonly string $baseDirectory)
    {
    }

    /**
     * Memvalidasi isi file gambar (MIME & ukuran) dan menyimpannya ke direktori
     * private server dengan nama acak. Mengembalikan path relatif terhadap baseDirectory.
     */
    public function storeUploadedFile(string $userId, array $uploadedFile): string
    {
        $validated = $this->validateUploadedImage($uploadedFile);

        return $this->storeFromLocalPath($userId, $validated['tmp_name'], false);
    }

    /**
     * Memvalidasi payload upload file gambar (status upload, ukuran <= 5 MB, MIME).
     *
     * @return array{tmp_name: string, mime: string, size: int}
     */
    public function validateUploadedImage(array $uploadedFile): array
    {
        $errorCode = (int) ($uploadedFile['error'] ?? UPLOAD_ERR_NO_FILE);
        if ($errorCode === UPLOAD_ERR_INI_SIZE || $errorCode === UPLOAD_ERR_FORM_SIZE) {
            throw new HttpException(413, 'Ukuran file foto melebihi batas maksimal 5 MB.');
        }
        if ($errorCode !== UPLOAD_ERR_OK) {
            throw new HttpException(422, 'Upload file foto gagal atau tidak lengkap.');
        }

        $tmpPath = (string) ($uploadedFile['tmp_name'] ?? '');
        if ($tmpPath === '' || !is_file($tmpPath)) {
            throw new HttpException(422, 'File foto tidak ditemukan pada payload upload.');
        }

        return $this->validateImageFile($tmpPath);
    }

    /**
     * Memvalidasi isi file gambar lokal berdasarkan ukuran dan MIME aktual.
     *
     * @return array{tmp_name: string, mime: string, size: int}
     */
    public function validateImageFile(string $sourcePath): array
    {
        if (!is_file($sourcePath)) {
            throw new HttpException(422, 'File foto tidak ditemukan.');
        }

        $size = filesize($sourcePath);
        if ($size === false || $size <= 0) {
            throw new HttpException(422, 'File foto kosong atau tidak valid.');
        }
        if ($size > self::MAX_FILE_SIZE_BYTES) {
            throw new HttpException(413, 'Ukuran file foto melebihi batas maksimal 5 MB.');
        }

        $finfo = new finfo(FILEINFO_MIME_TYPE);
        $mime = $finfo->file($sourcePath);
        if (!is_string($mime) || !isset(self::ALLOWED_MIME_EXTENSIONS[$mime])) {
            throw new HttpException(422, 'Tipe file tidak diizinkan. Gunakan gambar JPEG, PNG, atau WebP.');
        }

        return [
            'tmp_name' => $sourcePath,
            'mime' => $mime,
            'size' => $size,
        ];
    }

    /**
     * Helper yang dapat digunakan juga oleh pengujian CLI dengan file sementara.
     */
    public function storeFromLocalPath(string $userId, string $sourcePath, bool $copyOnly = true): string
    {
        $validated = $this->validateImageFile($sourcePath);
        $mime = $validated['mime'];

        $ext = self::ALLOWED_MIME_EXTENSIONS[$mime];
        $safeUserDir = preg_replace('/[^A-Za-z0-9_-]/', '_', $userId) ?: 'user';
        $targetDir = rtrim($this->baseDirectory, '/\\') . DIRECTORY_SEPARATOR . $safeUserDir;
        if (!is_dir($targetDir) && !mkdir($targetDir, 0750, true) && !is_dir($targetDir)) {
            throw new HttpException(500, 'Gagal menyiapkan direktori penyimpanan foto.');
        }

        $randomName = bin2hex(random_bytes(16)) . '.' . $ext;
        $targetPath = $targetDir . DIRECTORY_SEPARATOR . $randomName;

        if (!$copyOnly && is_uploaded_file($sourcePath)) {
            if (!move_uploaded_file($sourcePath, $targetPath)) {
                throw new HttpException(500, 'Gagal memindahkan file foto.');
            }
        } else {
            if (!copy($sourcePath, $targetPath)) {
                throw new HttpException(500, 'Gagal menyimpan file foto.');
            }
        }

        return $safeUserDir . '/' . $randomName;
    }

    /**
     * Menyelesaikan path absolut secara aman dan menolak path traversal.
     *
     * @return array{path: string, mime: string}
     */
    public function resolveSafeFile(string $relativePath): array
    {
        $normalized = str_replace('\\', '/', trim($relativePath));
        if ($normalized === '' || str_contains($normalized, '..') || str_starts_with($normalized, '/')) {
            throw new HttpException(403, 'Akses path foto tidak diizinkan.');
        }

        $baseReal = realpath($this->baseDirectory);
        if ($baseReal === false) {
            throw new HttpException(404, 'Direktori penyimpanan foto tidak ditemukan.');
        }

        $candidate = $baseReal . DIRECTORY_SEPARATOR . str_replace('/', DIRECTORY_SEPARATOR, $normalized);
        $realFile = realpath($candidate);
        if ($realFile === false || !is_file($realFile)) {
            throw new HttpException(404, 'File foto tidak ditemukan.');
        }

        $basePrefix = rtrim($baseReal, '/\\') . DIRECTORY_SEPARATOR;
        if (!str_starts_with($realFile, $basePrefix)) {
            throw new HttpException(403, 'Akses path foto di luar direktori yang diizinkan.');
        }

        $finfo = new finfo(FILEINFO_MIME_TYPE);
        $mime = $finfo->file($realFile);
        if (!is_string($mime) || !isset(self::ALLOWED_MIME_EXTENSIONS[$mime])) {
            throw new HttpException(422, 'Format file foto tidak valid.');
        }

        return [
            'path' => $realFile,
            'mime' => $mime,
        ];
    }
}
