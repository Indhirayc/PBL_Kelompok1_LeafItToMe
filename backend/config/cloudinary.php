<?php

declare(strict_types=1);

/**
 * Helper Cloudinary untuk backend LeafItToMe.
 *
 * Mendukung dua mode:
 * 1. Signed upload  -> isi CLOUDINARY_API_KEY + CLOUDINARY_API_SECRET.
 * 2. Unsigned upload -> cukup isi CLOUDINARY_UPLOAD_PRESET.
 *
 * Bila CLOUDINARY_CLOUD_NAME kosong, backend otomatis memakai penyimpanan
 * lokal (public/uploads/scans) sebagai fallback.
 */

function cloudinary_settings(): ?array
{
    $cloudName = trim(env_value('CLOUDINARY_CLOUD_NAME', ''));
    if ($cloudName === '') {
        return null;
    }

    return [
        'cloud_name' => $cloudName,
        'upload_preset' => trim(env_value('CLOUDINARY_UPLOAD_PRESET', '')),
        'api_key' => trim(env_value('CLOUDINARY_API_KEY', '')),
        'api_secret' => trim(env_value('CLOUDINARY_API_SECRET', '')),
        'folder' => trim(env_value('CLOUDINARY_FOLDER', 'leafittome/scans')),
    ];
}

function cloudinary_is_configured(): bool
{
    return cloudinary_settings() !== null;
}

function cloudinary_can_destroy(): bool
{
    $settings = cloudinary_settings();

    return $settings !== null
        && $settings['api_key'] !== ''
        && $settings['api_secret'] !== '';
}

/**
 * Tanda tangan parameter Cloudinary (sha1 dari pasangan key=value terurut + secret).
 */
function cloudinary_sign(array $params, string $secret): string
{
    ksort($params);

    $pairs = [];
    foreach ($params as $key => $value) {
        if (is_array($value) || $value === null) {
            continue;
        }
        $pairs[] = $key . '=' . (string) $value;
    }

    return sha1(implode('&', $pairs) . $secret);
}

/**
 * Kirim multipart request ke Cloudinary dan kembalikan JSON hasil decode.
 */
function cloudinary_request(string $path, array $fields): array
{
    $settings = cloudinary_settings();
    if ($settings === null) {
        throw new RuntimeException('Cloudinary belum dikonfigurasi.');
    }

    $url = 'https://api.cloudinary.com/v1_1/'
        . rawurlencode($settings['cloud_name'])
        . $path;

    $curl = curl_init($url);
    if ($curl === false) {
        throw new RuntimeException('cURL tidak tersedia di server.');
    }

    curl_setopt_array($curl, [
        CURLOPT_POST => true,
        CURLOPT_POSTFIELDS => $fields,
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT => 60,
        CURLOPT_CONNECTTIMEOUT => 10,
    ]);

    $raw = curl_exec($curl);
    $error = curl_error($curl);
    $status = (int) curl_getinfo($curl, CURLINFO_HTTP_CODE);

    if ($raw === false) {
        throw new RuntimeException('Tidak dapat menghubungi Cloudinary: ' . $error);
    }

    $data = json_decode($raw, true);
    if (!is_array($data)) {
        throw new RuntimeException('Respon Cloudinary tidak valid.');
    }

    if ($status < 200 || $status >= 300 || isset($data['error'])) {
        $message = 'Upload ditolak Cloudinary.';
        if (is_array($data['error'] ?? null) && isset($data['error']['message'])) {
            $message = (string) $data['error']['message'];
        }
        throw new RuntimeException($message);
    }

    return $data;
}

/**
 * Upload satu file gambar ke Cloudinary.
 *
 * @return array{secure_url: string, public_id: string}
 */
function cloudinary_upload_file(
    string $tmpPath,
    string $publicId,
    string $subfolder = ''
): array {
    $settings = cloudinary_settings();
    if ($settings === null) {
        throw new RuntimeException('Cloudinary belum dikonfigurasi.');
    }

    $folder = trim($settings['folder'], '/');
    if ($subfolder !== '') {
        $folder .= '/' . trim($subfolder, '/');
    }

    $fields = [
        'folder' => $folder,
        'file' => new CURLFile($tmpPath),
    ];

    if (cloudinary_can_destroy()) {
        // Mode signed: aman untuk produksi.
        $timestamp = time();
        $fields['public_id'] = $publicId;
        $fields['timestamp'] = $timestamp;
        $fields['api_key'] = $settings['api_key'];
        $fields['signature'] = cloudinary_sign(
            [
                'folder' => $folder,
                'public_id' => $publicId,
                'timestamp' => $timestamp,
            ],
            $settings['api_secret']
        );
    } else {
        // Mode unsigned: butuh upload preset.
        if ($settings['upload_preset'] === '') {
            throw new RuntimeException(
                'Isi CLOUDINARY_UPLOAD_PRESET atau API key/secret Cloudinary.'
            );
        }
        $fields['upload_preset'] = $settings['upload_preset'];
    }

    $data = cloudinary_request('/image/upload', $fields);

    if (!isset($data['secure_url'])) {
        throw new RuntimeException('Cloudinary tidak mengembalikan secure_url.');
    }

    return [
        'secure_url' => (string) $data['secure_url'],
        'public_id' => isset($data['public_id'])
            ? (string) $data['public_id']
            : $publicId,
    ];
}

/**
 * Hapus gambar Cloudinary berdasarkan public_id (butuh mode signed).
 */
function cloudinary_delete_file(string $publicId): void
{
    $settings = cloudinary_settings();
    if ($settings === null || !cloudinary_can_destroy()) {
        throw new RuntimeException(
            'Penghapusan gambar Cloudinary membutuhkan API key & secret.'
        );
    }

    $timestamp = time();

    cloudinary_request('/image/destroy', [
        'public_id' => $publicId,
        'timestamp' => $timestamp,
        'api_key' => $settings['api_key'],
        'signature' => cloudinary_sign(
            ['public_id' => $publicId, 'timestamp' => $timestamp],
            $settings['api_secret']
        ),
    ]);
}
