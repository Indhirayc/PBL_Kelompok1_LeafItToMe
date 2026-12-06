<?php

declare(strict_types=1);

namespace LeafItToMe\Services;

use LeafItToMe\Utils\HttpException;

final class CloudinaryService
{
    public const int DEFAULT_SIGNATURE_TTL_SECONDS = 900; // 15 minutes
    public const int DEFAULT_DELIVERY_TTL_SECONDS = 300; // 5 minutes
    public const string DELIVERY_TYPE_PRIVATE = 'private';

    private const array ALLOWED_FORMATS = ['jpg', 'jpeg', 'png', 'webp'];

    public function __construct(
        private readonly string $cloudName,
        private readonly string $apiKey,
        private readonly string $apiSecret,
        private readonly string $uploadFolder = 'leafittome/scans',
        private readonly int $signatureTtlSeconds = self::DEFAULT_SIGNATURE_TTL_SECONDS
    ) {
    }

    public static function fromEnv(): self
    {
        $cloudName = trim(env_value('CLOUDINARY_CLOUD_NAME', 'amoce42r'));
        $apiKey = trim(env_value('CLOUDINARY_API_KEY', ''));
        $apiSecret = trim(env_value('CLOUDINARY_API_SECRET', ''));
        $folder = trim(env_value('CLOUDINARY_UPLOAD_FOLDER', 'leafittome/scans'));

        return new self(
            cloudName: $cloudName,
            apiKey: $apiKey,
            apiSecret: $apiSecret,
            uploadFolder: $folder !== '' ? $folder : 'leafittome/scans'
        );
    }

    /**
     * Menghasilkan parameter signed upload resmi Cloudinary (SHA-1).
     * API Secret tidak pernah dikembalikan ke client.
     */
    public function createSignedUploadParams(
        string $userId,
        string $scanId,
        ?int $nowUnix = null
    ): array {
        $this->assertConfigured();

        $safeUser = preg_replace('/[^A-Za-z0-9_-]/', '_', $userId) ?: 'user';
        $safeScan = preg_replace('/[^A-Za-z0-9_-]/', '_', $scanId) ?: 'scan';

        $folder = trim($this->uploadFolder, '/') . '/' . $safeUser;
        $shortPublicId = $safeScan . '_' . bin2hex(random_bytes(8));
        $expectedFullPublicId = $folder . '/' . $shortPublicId;
        $timestamp = $nowUnix ?? time();
        $allowedFormats = implode(',', self::ALLOWED_FORMATS);

        // Parameter yang ditandatangani (urut alfabetis, tanpa api_key/file/resource_type/cloud_name)
        $paramsToSign = [
            'allowed_formats' => $allowedFormats,
            'folder' => $folder,
            'public_id' => $shortPublicId,
            'timestamp' => (string) $timestamp,
            'type' => self::DELIVERY_TYPE_PRIVATE,
        ];
        ksort($paramsToSign);

        $signature = $this->signParameters($paramsToSign);

        return [
            'cloud_name' => $this->cloudName,
            'api_key' => $this->apiKey,
            'timestamp' => $timestamp,
            'signature' => $signature,
            'public_id' => $shortPublicId,
            'expected_public_id' => $expectedFullPublicId,
            'folder' => $folder,
            'allowed_formats' => $allowedFormats,
            'type' => self::DELIVERY_TYPE_PRIVATE,
            'resource_type' => 'image',
            'upload_url' => 'https://api.cloudinary.com/v1_1/' . rawurlencode($this->cloudName) . '/image/upload',
            'expires_at_sql' => gmdate('Y-m-d H:i:s', $timestamp + $this->signatureTtlSeconds),
        ];
    }

    /**
     * Memverifikasi signature respons upload Cloudinary secara kriptografis:
     * signature = sha1("public_id=<public_id>&version=<version><api_secret>")
     */
    public function verifyUploadResponse(
        array $payload,
        string $expectedFullPublicId,
        bool $allowLegacyUpload = false
    ): array {
        $this->assertConfigured();

        $publicId = $this->requireNonEmptyString($payload, 'public_id', 'public_id wajib diisi.');
        $signature = $this->requireNonEmptyString($payload, 'signature', 'signature respons Cloudinary wajib diisi.');
        $secureUrl = $this->requireNonEmptyString($payload, 'secure_url', 'secure_url wajib diisi.');
        $resourceType = strtolower($this->requireNonEmptyString($payload, 'resource_type', 'resource_type wajib diisi.'));
        $format = strtolower($this->requireNonEmptyString($payload, 'format', 'format gambar wajib diisi.'));
        $deliveryType = isset($payload['type']) && is_string($payload['type'])
            ? strtolower(trim($payload['type']))
            : null;

        if (!$allowLegacyUpload && $deliveryType !== null && $deliveryType !== self::DELIVERY_TYPE_PRIVATE) {
            throw new HttpException(422, 'Delivery type harus berupa private.');
        }

        $versionRaw = $payload['version'] ?? null;
        $version = is_int($versionRaw) || is_string($versionRaw) ? trim((string) $versionRaw) : '';
        if ($version === '' || preg_match('/^\d+$/', $version) !== 1) {
            throw new HttpException(422, 'version respons Cloudinary tidak valid.');
        }

        if ($resourceType !== 'image') {
            throw new HttpException(422, 'resource_type harus berupa image.');
        }

        if (!in_array($format, self::ALLOWED_FORMATS, true)) {
            throw new HttpException(422, 'Format gambar tidak diizinkan. Gunakan JPEG, PNG, atau WEBP.');
        }

        if (!hash_equals($expectedFullPublicId, $publicId)) {
            throw new HttpException(422, 'public_id tidak sesuai dengan otorisasi server.');
        }

        $expectedSignature = sha1("public_id={$publicId}&version={$version}{$this->apiSecret}");
        if (!hash_equals($expectedSignature, strtolower($signature))) {
            throw new HttpException(422, 'Signature respons Cloudinary tidak valid.');
        }

        $this->validateSecureUrl($secureUrl, $allowLegacyUpload);

        if (str_contains($secureUrl, '/image/private/')) {
            $secureUrl = $this->normalizePrivateSecureUrl($secureUrl);
        }

        return [
            'public_id' => $publicId,
            'secure_url' => $secureUrl,
            'format' => $format,
            'version' => (int) $version,
            'type' => $deliveryType ?? ($allowLegacyUpload ? 'upload' : self::DELIVERY_TYPE_PRIVATE),
        ];
    }

    /**
     * Menghasilkan signed private download URL resmi Cloudinary yang berbatas waktu (TTL 5-10 menit).
     * API Secret hanya digunakan di server dan tidak pernah disertakan pada URL.
     */
    public function createSignedPrivateDownloadUrl(
        string $publicId,
        string $format = 'jpg',
        int $ttlSeconds = self::DEFAULT_DELIVERY_TTL_SECONDS,
        ?int $nowUnix = null
    ): array {
        $this->assertConfigured();

        $cleanPublicId = trim($publicId);
        if ($cleanPublicId === '') {
            throw new HttpException(422, 'public_id Cloudinary tidak valid.');
        }

        $cleanFormat = strtolower(trim($format));
        if (!in_array($cleanFormat, self::ALLOWED_FORMATS, true)) {
            $cleanFormat = 'jpg';
        }

        $safeTtl = max(60, min(600, $ttlSeconds));
        $timestamp = $nowUnix ?? time();
        $expiresAt = $timestamp + $safeTtl;

        $paramsToSign = [
            'expires_at' => (string) $expiresAt,
            'format' => $cleanFormat,
            'public_id' => $cleanPublicId,
            'timestamp' => (string) $timestamp,
            'type' => self::DELIVERY_TYPE_PRIVATE,
        ];
        ksort($paramsToSign);

        $signature = $this->signParameters($paramsToSign);

        $query = http_build_query([
            'api_key' => $this->apiKey,
            'expires_at' => $expiresAt,
            'format' => $cleanFormat,
            'public_id' => $cleanPublicId,
            'signature' => $signature,
            'timestamp' => $timestamp,
            'type' => self::DELIVERY_TYPE_PRIVATE,
        ], '', '&', PHP_QUERY_RFC3986);

        $url = 'https://api.cloudinary.com/v1_1/' . rawurlencode($this->cloudName) . '/image/download?' . $query;

        return [
            'image_url' => $url,
            'expires_at' => gmdate('Y-m-d\TH:i:s\Z', $expiresAt),
            'ttl_seconds' => $safeTtl,
            'delivery_type' => self::DELIVERY_TYPE_PRIVATE,
        ];
    }

    /**
     * Menghapus segmen token `/s--...--/` dari secure_url private Cloudinary yang tervalidasi.
     * Menolak hostname asing, non-HTTPS, atau path non-private.
     */
    public function normalizePrivateSecureUrl(string $secureUrl): string
    {
        $this->assertConfigured();
        $trimmed = trim($secureUrl);
        $this->validateSecureUrl($trimmed, false);

        $pattern = '#^(https://res\.cloudinary\.com/' . preg_quote($this->cloudName, '#') . '/image/private)/s--[^/]+--/#i';
        $normalized = preg_replace($pattern, '$1/', $trimmed);
        return is_string($normalized) && $normalized !== '' ? $normalized : $trimmed;
    }

    /**
     * Sanitasi defensif untuk respons API: hanya menghapus segmen `/s--...--/`
     * pada URL private Cloudinary tanpa menyentuh URL `upload` maupun `/api/scans/`.
     */
    public static function stripPrivateDeliveryTokenIfPresent(
        ?string $cloudImageUrl,
        ?string $expectedCloudName = null
    ): ?string {
        if ($cloudImageUrl === null) {
            return null;
        }
        $trimmed = trim($cloudImageUrl);
        if ($trimmed === '') {
            return $cloudImageUrl;
        }
        if (str_contains($trimmed, '/image/upload/') || str_starts_with($trimmed, '/api/scans/')) {
            return $cloudImageUrl;
        }
        $cloudSegment = ($expectedCloudName !== null && trim($expectedCloudName) !== '')
            ? preg_quote(trim($expectedCloudName), '#')
            : '[^/]+';
        $pattern = '#^(https://res\.cloudinary\.com/' . $cloudSegment . '/image/private)/s--[^/]+--/#i';
        $normalized = preg_replace($pattern, '$1/', $trimmed);
        return is_string($normalized) && $normalized !== '' ? $normalized : $cloudImageUrl;
    }

    /**
     * Normalisasi idempotent data lama di MySQL: hanya memproses URL private tervalidasi
     * yang memiliki cloudinary_public_id, tanpa menyentuh legacy upload atau PHP local.
     *
     * @return array{scanned:int, updated:int, already_clean:int, skipped_missing_public_id:int, skipped_invalid:int}
     */
    public function remediateStoredPrivateUrls(\PDO $pdo): array
    {
        $this->assertConfigured();
        $rows = $pdo->query(
            "SELECT id_riwayat, cloud_image_url, cloudinary_public_id
             FROM riwayat_pemindaian
             WHERE cloud_image_url LIKE '%/image/private/%'"
        )->fetchAll(\PDO::FETCH_ASSOC);

        $stats = [
            'scanned' => count($rows),
            'updated' => 0,
            'already_clean' => 0,
            'skipped_missing_public_id' => 0,
            'skipped_invalid' => 0,
        ];

        $updateStmt = $pdo->prepare(
            'UPDATE riwayat_pemindaian
             SET cloud_image_url = :cloud_image_url
             WHERE id_riwayat = :id_riwayat'
        );

        foreach ($rows as $row) {
            $url = trim((string) ($row['cloud_image_url'] ?? ''));
            $publicId = trim((string) ($row['cloudinary_public_id'] ?? ''));
            if ($publicId === '') {
                $stats['skipped_missing_public_id']++;
                continue;
            }
            try {
                $normalized = $this->normalizePrivateSecureUrl($url);
            } catch (HttpException) {
                $stats['skipped_invalid']++;
                continue;
            }
            if ($normalized === $url) {
                $stats['already_clean']++;
                continue;
            }
            $updateStmt->execute([
                ':cloud_image_url' => $normalized,
                ':id_riwayat' => $row['id_riwayat'],
            ]);
            $stats['updated']++;
        }

        return $stats;
    }

    private function signParameters(array $params): string
    {
        $pairs = [];
        foreach ($params as $key => $value) {
            $pairs[] = $key . '=' . $value;
        }
        return sha1(implode('&', $pairs) . $this->apiSecret);
    }

    private function validateSecureUrl(string $secureUrl, bool $allowLegacyUpload = false): void
    {
        $parts = parse_url($secureUrl);
        if (!is_array($parts)) {
            throw new HttpException(422, 'Format secure_url tidak valid.');
        }

        $scheme = strtolower((string) ($parts['scheme'] ?? ''));
        $host = strtolower((string) ($parts['host'] ?? ''));
        $path = (string) ($parts['path'] ?? '');

        if ($scheme !== 'https' || $host !== 'res.cloudinary.com') {
            throw new HttpException(422, 'Host secure_url harus berasal dari https://res.cloudinary.com.');
        }

        $privatePrefix = '/' . $this->cloudName . '/image/private/';
        $legacyUploadPrefix = '/' . $this->cloudName . '/image/upload/';
        $isPrivate = str_starts_with($path, $privatePrefix);
        $isLegacyAllowed = $allowLegacyUpload && str_starts_with($path, $legacyUploadPrefix);

        if (!$isPrivate && !$isLegacyAllowed) {
            throw new HttpException(422, 'Path secure_url harus menggunakan private delivery pada cloud name aplikasi.');
        }
    }

    private function requireNonEmptyString(array $input, string $key, string $message): string
    {
        $value = $input[$key] ?? null;
        if (!is_string($value) || trim($value) === '') {
            throw new HttpException(422, $message);
        }
        return trim($value);
    }

    private function assertConfigured(): void
    {
        if ($this->cloudName === '' || $this->apiKey === '' || $this->apiSecret === '') {
            throw new HttpException(
                503,
                'Konfigurasi Cloudinary pada server belum lengkap.'
            );
        }
    }
}
