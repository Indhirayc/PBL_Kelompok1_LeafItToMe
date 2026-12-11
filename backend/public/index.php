<?php

declare(strict_types=1);

/**
 * LeafItToMe API — satu entry point untuk seluruh backend.
 *
 * Menggabungkan backend "clean" (PDO, router /api/scans) dengan backend
 * "legacy" (register.php, login.php, save_scan.php, get_history.php) ke dalam
 * satu file. Semua request masuk lewat public/index.php.
 *
 * Jalankan lokal:
 *   php -S 0.0.0.0:8000 -t public public/router.php
 *
 * Atau lewat Docker Compose (lihat docker-compose.yml).
 */

require __DIR__ . '/../config/database.php';
require __DIR__ . '/../config/cloudinary.php';

header('Content-Type: application/json; charset=utf-8');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: GET, POST, PUT, PATCH, DELETE, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, Authorization');

// ---------------------------------------------------------------------------
// Helper umum
// ---------------------------------------------------------------------------

function respond(int $status, mixed $payload): void
{
    http_response_code($status);
    if ($payload !== null) {
        echo json_encode(
            $payload,
            JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES
        );
    }
    exit;
}

function fail(int $status, string $message, mixed $details = null): void
{
    $body = [
        'status' => 'error',
        'error' => $message,
        // Alias untuk kompatibilitas klien lama yang membaca field "message".
        'message' => $message,
    ];
    if ($details !== null) {
        $body['details'] = $details;
    }
    respond($status, $body);
}

function request_body(): array
{
    $raw = file_get_contents('php://input') ?: '';
    if (trim($raw) === '') {
        return [];
    }

    $data = json_decode($raw, true);
    if (!is_array($data)) {
        fail(422, 'Body JSON tidak valid.');
    }

    return $data;
}

function require_string(array $data, string $key): string
{
    $value = $data[$key] ?? null;
    if (!is_string($value) || trim($value) === '') {
        fail(422, "Field '$key' wajib diisi.");
    }

    return trim($value);
}

function optional_string(array $data, string $key): ?string
{
    $value = $data[$key] ?? null;
    if ($value === null) {
        return null;
    }
    if (!is_string($value)) {
        fail(422, "Field '$key' harus berupa teks.");
    }

    $value = trim($value);

    return $value === '' ? null : $value;
}

function to_mysql_datetime(string $value): string
{
    try {
        $date = new DateTimeImmutable($value);
    } catch (Throwable) {
        fail(422, 'Format tanggal tidak valid.');
    }

    return $date->format('Y-m-d H:i:s');
}

function optional_date(?string $value): ?string
{
    if ($value === null) {
        return null;
    }

    try {
        return (new DateTimeImmutable($value))->format('Y-m-d');
    } catch (Throwable) {
        return null;
    }
}

function safe_id(string $value): string
{
    $safe = preg_replace('/[^A-Za-z0-9_-]/', '_', $value);

    return $safe === null || $safe === '' ? 'scan' : $safe;
}

function slugify(string $value): string
{
    $slug = strtolower(trim($value));
    $slug = preg_replace('/[^a-z0-9]+/', '_', $slug) ?? '';
    $slug = trim($slug, '_');

    return $slug === '' ? 'penyakit_tidak_diketahui' : $slug;
}

// ---------------------------------------------------------------------------
// Pengguna & autentikasi
// ---------------------------------------------------------------------------

function ensure_user(
    PDO $pdo,
    string $id,
    ?string $fullName,
    ?string $email
): void {
    $fullName = $fullName ?? $id;
    $email = $email ?? ($id . '@local.invalid');

    $stmt = $pdo->prepare(
        'INSERT INTO pengguna (id_pengguna, nama_lengkap, email, created_at)
         VALUES (:id, :nama, :email, NOW())
         ON DUPLICATE KEY UPDATE nama_lengkap = VALUES(nama_lengkap)'
    );
    $stmt->execute([
        ':id' => $id,
        ':nama' => $fullName,
        ':email' => $email,
    ]);
}

function register_user(PDO $pdo, array $payload): array
{
    $name = require_string($payload, 'nama_lengkap');
    $email = strtolower(require_string($payload, 'email'));
    $password = require_string($payload, 'password');

    if (filter_var($email, FILTER_VALIDATE_EMAIL) === false) {
        fail(422, 'Format email tidak valid.');
    }
    if (strlen($password) < 8) {
        fail(422, 'Password minimal 8 karakter.');
    }

    $stmt = $pdo->prepare(
        'SELECT id_pengguna FROM pengguna WHERE LOWER(email) = :email LIMIT 1'
    );
    $stmt->execute([':email' => $email]);
    if ($stmt->fetch() !== false) {
        fail(409, 'Email sudah terdaftar.');
    }

    $id = 'USR-' . strtoupper(bin2hex(random_bytes(6)));

    $stmt = $pdo->prepare(
        'INSERT INTO pengguna
            (id_pengguna, nama_lengkap, email, password, created_at)
         VALUES (:id, :nama, :email, :password, NOW())'
    );
    $stmt->execute([
        ':id' => $id,
        ':nama' => $name,
        ':email' => $email,
        ':password' => password_hash($password, PASSWORD_DEFAULT),
    ]);

    return [
        'id_pengguna' => $id,
        'nama_lengkap' => $name,
        'email' => $email,
    ];
}

function login_user(PDO $pdo, array $payload): array
{
    $email = strtolower(require_string($payload, 'email'));
    $password = require_string($payload, 'password');

    $stmt = $pdo->prepare(
        'SELECT id_pengguna, nama_lengkap, email, password
         FROM pengguna WHERE LOWER(email) = :email LIMIT 1'
    );
    $stmt->execute([':email' => $email]);
    $user = $stmt->fetch();

    if ($user === false) {
        fail(404, 'Email belum terdaftar. Silakan daftar terlebih dahulu.');
    }

    $hash = (string) ($user['password'] ?? '');
    if ($hash === '' || !password_verify($password, $hash)) {
        fail(401, 'Password yang Anda masukkan salah.');
    }

    return [
        'id_pengguna' => $user['id_pengguna'],
        'nama_lengkap' => $user['nama_lengkap'],
        'email' => $user['email'],
    ];
}

// ---------------------------------------------------------------------------
// Tanaman & penyakit
// ---------------------------------------------------------------------------

function ensure_plant(
    PDO $pdo,
    string $id,
    string $userId,
    ?string $name,
    ?string $location,
    ?string $plantingDate
): void {
    $name = $name ?? 'Tanaman Saya';

    $stmt = $pdo->prepare(
        'INSERT INTO tanaman
            (id_tanaman, id_pengguna, nama_tanaman, lokasi, tanggal_tanam,
             status_sinkronisasi, created_at)
         VALUES (:id, :pengguna, :nama, :lokasi, :tanggal, \'synced\', NOW())
         ON DUPLICATE KEY UPDATE
            nama_tanaman = VALUES(nama_tanaman),
            lokasi = VALUES(lokasi)'
    );
    $stmt->execute([
        ':id' => $id,
        ':pengguna' => $userId,
        ':nama' => $name,
        ':lokasi' => $location,
        ':tanggal' => optional_date($plantingDate),
    ]);
}

function resolve_disease(
    PDO $pdo,
    ?string $labelCode,
    ?string $diseaseName
): string {
    if ($labelCode === null && $diseaseName === null) {
        fail(422, "Field 'nama_penyakit' atau 'label_code' wajib diisi.");
    }

    $inputSlug = slugify($labelCode ?? (string) $diseaseName);
    $aliases = [
        'bacterial_spot' => 'Bacterial_Spot',
        'late_blight' => 'Late_Blight',
        'leaf_mold' => 'Leaf_Mold',
        'tylcv' => 'TYLCV',
        'tomato_yellow_leaf_curl_virus' => 'TYLCV',
        'tomato_yellow_leaf_curl_virus_tylcv' => 'TYLCV',
        'healthy' => 'Healthy',
    ];
    $label = $aliases[$inputSlug] ?? ($labelCode ?? $inputSlug);
    $name = $diseaseName ?? $label;

    $stmt = $pdo->prepare(
        'SELECT id_penyakit FROM penyakit
         WHERE LOWER(label_code) = LOWER(:label)
            OR LOWER(nama_penyakit) = LOWER(:nama)
            OR LOWER(label_code) = LOWER(:slug)
         LIMIT 1'
    );
    $stmt->execute([
        ':label' => $label,
        ':nama' => $name,
        ':slug' => slugify($label),
    ]);

    $row = $stmt->fetch();
    if ($row !== false) {
        return (string) $row['id_penyakit'];
    }

    $id = 'CUSTOM-' . strtoupper(slugify($label));

    $stmt = $pdo->prepare(
        'INSERT INTO penyakit
            (id_penyakit, label_code, nama_penyakit, nama_latin, deskripsi,
             kategori, tingkat_risiko)
         VALUES (:id, :label, :nama, NULL, NULL, NULL, \'sedang\')
         ON DUPLICATE KEY UPDATE nama_penyakit = VALUES(nama_penyakit)'
    );
    $stmt->execute([
        ':id' => $id,
        ':label' => $label,
        ':nama' => $name,
    ]);

    $stmt = $pdo->prepare(
        'SELECT id_penyakit FROM penyakit
         WHERE id_penyakit = :id OR LOWER(label_code) = LOWER(:label)
         LIMIT 1'
    );
    $stmt->execute([':id' => $id, ':label' => $label]);
    $row = $stmt->fetch();

    return $row === false ? $id : (string) $row['id_penyakit'];
}

// ---------------------------------------------------------------------------
// Riwayat pemindaian
// ---------------------------------------------------------------------------

function fetch_scan(PDO $pdo, string $id): array
{
    $stmt = $pdo->prepare(
        'SELECT r.id_riwayat, r.id_tanaman, r.id_penyakit, t.id_pengguna,
                t.nama_tanaman, t.lokasi,
                p.label_code, p.nama_penyakit,
                r.foto_daun, r.cloud_image_url, r.confidence_score,
                r.tanggal_pemeriksaan, r.catatan,
                r.status_sinkronisasi, r.synced_at, r.created_at
         FROM riwayat_pemindaian r
         JOIN tanaman t ON t.id_tanaman = r.id_tanaman
         JOIN penyakit p ON p.id_penyakit = r.id_penyakit
         WHERE r.id_riwayat = :id
         LIMIT 1'
    );
    $stmt->execute([':id' => $id]);
    $row = $stmt->fetch();

    if ($row === false) {
        fail(404, 'Riwayat tidak ditemukan.');
    }

    $row['confidence_score'] = (float) $row['confidence_score'];

    return $row;
}

/**
 * Terima payload baru maupun payload legacy (dari Leafittome-backend lama).
 */
function normalize_scan_payload(array $payload): array
{
    $map = [
        'id' => 'id_riwayat',
        'user_id' => 'id_pengguna',
        'disease_label' => 'nama_penyakit',
        'confidence' => 'confidence_score',
        'scanned_at' => 'tanggal_pemeriksaan',
    ];

    foreach ($map as $legacy => $modern) {
        if (!isset($payload[$modern]) && isset($payload[$legacy])) {
            $payload[$modern] = $payload[$legacy];
        }
    }

    return $payload;
}

function upsert_scan(PDO $pdo, array $payload): array
{
    $payload = normalize_scan_payload($payload);

    $scanId = require_string($payload, 'id_riwayat');
    $userId = require_string($payload, 'id_pengguna');
    $diseaseName = optional_string($payload, 'nama_penyakit');
    $labelCode = optional_string($payload, 'label_code');

    $confidence = $payload['confidence_score'] ?? null;
    if (!is_numeric($confidence) || $confidence < 0 || $confidence > 1) {
        fail(422, "Field 'confidence_score' harus angka 0 sampai 1.");
    }

    $examinedAt = to_mysql_datetime(
        require_string($payload, 'tanggal_pemeriksaan')
    );

    $plantId = optional_string($payload, 'id_tanaman')
        ?? ('TMT-DEFAULT-' . safe_id($userId));
    $plantName = optional_string($payload, 'nama_tanaman');
    $location = optional_string($payload, 'lokasi');
    $plantingDate = optional_string($payload, 'tanggal_tanam');
    $notes = optional_string($payload, 'catatan');
    $leafPhoto = optional_string($payload, 'foto_daun');
    $cloudImageUrl = optional_string($payload, 'cloud_image_url');

    $pdo->beginTransaction();

    try {
        ensure_user(
            $pdo,
            $userId,
            optional_string($payload, 'nama_lengkap'),
            optional_string($payload, 'email')
        );
        ensure_plant(
            $pdo,
            $plantId,
            $userId,
            $plantName,
            $location,
            $plantingDate
        );
        $diseaseId = resolve_disease($pdo, $labelCode, $diseaseName);

        $stmt = $pdo->prepare(
            'INSERT INTO riwayat_pemindaian
                (id_riwayat, id_tanaman, id_penyakit, foto_daun,
                 cloud_image_url, confidence_score, tanggal_pemeriksaan,
                 catatan, status_sinkronisasi, synced_at, created_at)
             VALUES (:id, :tanaman, :penyakit, :foto,
                     :cloud_url, :confidence, :tanggal,
                     :catatan, \'synced\', NOW(), NOW())
             ON DUPLICATE KEY UPDATE
                id_tanaman = VALUES(id_tanaman),
                id_penyakit = VALUES(id_penyakit),
                foto_daun = VALUES(foto_daun),
                cloud_image_url = COALESCE(VALUES(cloud_image_url), cloud_image_url),
                confidence_score = VALUES(confidence_score),
                tanggal_pemeriksaan = VALUES(tanggal_pemeriksaan),
                catatan = VALUES(catatan),
                status_sinkronisasi = \'synced\',
                synced_at = COALESCE(synced_at, NOW())'
        );
        $stmt->execute([
            ':id' => $scanId,
            ':tanaman' => $plantId,
            ':penyakit' => $diseaseId,
            ':foto' => $leafPhoto,
            ':cloud_url' => $cloudImageUrl,
            ':confidence' => (float) $confidence,
            ':tanggal' => $examinedAt,
            ':catatan' => $notes,
        ]);

        $pdo->commit();
    } catch (Throwable $error) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $error;
    }

    return fetch_scan($pdo, $scanId);
}

function list_scans(PDO $pdo, string $userId): array
{
    $limit = (int) ($_GET['limit'] ?? 100);
    $limit = max(1, min($limit, 500));

    $stmt = $pdo->prepare(
        'SELECT r.id_riwayat, r.id_tanaman, r.id_penyakit, t.id_pengguna,
                t.nama_tanaman, t.lokasi,
                p.label_code, p.nama_penyakit,
                r.foto_daun, r.cloud_image_url, r.confidence_score,
                r.tanggal_pemeriksaan, r.catatan,
                r.status_sinkronisasi, r.synced_at, r.created_at
         FROM riwayat_pemindaian r
         JOIN tanaman t ON t.id_tanaman = r.id_tanaman
         JOIN penyakit p ON p.id_penyakit = r.id_penyakit
         WHERE t.id_pengguna = :pengguna
         ORDER BY r.tanggal_pemeriksaan DESC
         LIMIT :limit'
    );
    $stmt->bindValue(':pengguna', $userId);
    $stmt->bindValue(':limit', $limit, PDO::PARAM_INT);
    $stmt->execute();

    $rows = $stmt->fetchAll();
    foreach ($rows as &$row) {
        $row['confidence_score'] = (float) $row['confidence_score'];
    }
    unset($row);

    return $rows;
}

// ---------------------------------------------------------------------------
// Penyimpanan gambar (Cloudinary / lokal)
// ---------------------------------------------------------------------------

/**
 * Ambil cloud_public_id bila kolomnya tersedia.
 * Database lama yang belum menjalankan schema terbaru tetap kompatibel.
 */
function scan_public_id(PDO $pdo, string $scanId): ?string
{
    try {
        $stmt = $pdo->prepare(
            'SELECT cloud_public_id FROM riwayat_pemindaian
             WHERE id_riwayat = :id LIMIT 1'
        );
        $stmt->execute([':id' => $scanId]);
        $row = $stmt->fetch();

        return $row === false ? null : ($row['cloud_public_id'] ?? null);
    } catch (PDOException) {
        return null;
    }
}

function save_scan_image_url(
    PDO $pdo,
    string $scanId,
    string $url,
    ?string $publicId
): void {
    try {
        $stmt = $pdo->prepare(
            'UPDATE riwayat_pemindaian
             SET cloud_image_url = :url,
                 cloud_public_id = :public_id,
                 status_sinkronisasi = \'synced\',
                 synced_at = COALESCE(synced_at, NOW())
             WHERE id_riwayat = :id'
        );
        $stmt->execute([
            ':url' => $url,
            ':public_id' => $publicId,
            ':id' => $scanId,
        ]);
    } catch (PDOException) {
        // Kolom cloud_public_id belum ada (DB lama) -> simpan URL saja.
        $stmt = $pdo->prepare(
            'UPDATE riwayat_pemindaian
             SET cloud_image_url = :url,
                 status_sinkronisasi = \'synced\',
                 synced_at = COALESCE(synced_at, NOW())
             WHERE id_riwayat = :id'
        );
        $stmt->execute([':url' => $url, ':id' => $scanId]);
    }
}

function public_base_url(): string
{
    $scheme = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')
        ? 'https'
        : 'http';
    $host = $_SERVER['HTTP_HOST'] ?? 'localhost:8000';

    return $scheme . '://' . $host;
}

/**
 * Simpan gambar scan ke Cloudinary (utama) atau disk lokal (fallback).
 *
 * @return array<string, mixed>
 */
function store_scan_image(PDO $pdo, string $scanId): array
{
    $stmt = $pdo->prepare(
        'SELECT id_riwayat FROM riwayat_pemindaian WHERE id_riwayat = :id'
    );
    $stmt->execute([':id' => $scanId]);
    if ($stmt->fetch() === false) {
        fail(404, 'Riwayat tidak ditemukan.');
    }

    if (!isset($_FILES['image']) || !is_array($_FILES['image'])) {
        fail(422, "File 'image' wajib dikirim.");
    }

    $file = $_FILES['image'];
    if (($file['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_OK) {
        fail(422, 'Upload gambar gagal.');
    }
    if (($file['size'] ?? 0) > 5 * 1024 * 1024) {
        fail(422, 'Ukuran gambar maksimal 5 MB.');
    }

    $finfo = new finfo(FILEINFO_MIME_TYPE);
    $mime = $finfo->file((string) $file['tmp_name']);
    $extensions = [
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        'image/webp' => 'webp',
    ];
    if (!is_string($mime) || !isset($extensions[$mime])) {
        fail(422, 'Format gambar harus JPG, PNG, atau WEBP.');
    }

    $safeScanId = safe_id($scanId);
    $storage = 'cloudinary';

    if (cloudinary_is_configured()) {
        try {
            $upload = cloudinary_upload_file(
                (string) $file['tmp_name'],
                $safeScanId,
                ''
            );
        } catch (Throwable $error) {
            // Gagal di Cloudinary -> jangan simpan URL palsu.
            fail(502, 'Upload gambar ke Cloudinary gagal.', $error->getMessage());
        }

        $url = $upload['secure_url'];
        $publicId = $upload['public_id'];
    } else {
        // Fallback lokal bila Cloudinary belum dikonfigurasi.
        $storage = 'local';
        $filename = $safeScanId . '.' . $extensions[$mime];
        $directory = __DIR__ . '/uploads/scans';
        if (!is_dir($directory) && !mkdir($directory, 0775, true)) {
            fail(500, 'Folder upload tidak dapat dibuat.');
        }

        $destination = $directory . '/' . $filename;
        if (!move_uploaded_file((string) $file['tmp_name'], $destination)) {
            fail(500, 'Gambar gagal disimpan.');
        }

        $url = public_base_url() . '/uploads/scans/' . rawurlencode($filename);
        $publicId = null;
    }

    save_scan_image_url($pdo, $scanId, $url, $publicId);

    return [
        'id_riwayat' => $scanId,
        'cloud_image_url' => $url,
        'cloud_public_id' => $publicId,
        'storage' => $storage,
    ];
}

function delete_scan(PDO $pdo, string $scanId): void
{
    $publicId = scan_public_id($pdo, $scanId);

    $stmt = $pdo->prepare(
        'DELETE FROM riwayat_pemindaian WHERE id_riwayat = :id'
    );
    $stmt->execute([':id' => $scanId]);

    if ($stmt->rowCount() === 0) {
        fail(404, 'Riwayat tidak ditemukan.');
    }

    // Hapus aset Cloudinary (best effort; tidak membatalkan delete DB).
    if ($publicId !== null && cloudinary_can_destroy()) {
        try {
            cloudinary_delete_file($publicId);
        } catch (Throwable) {
            // Abaikan: data utama sudah terhapus dari MySQL.
        }
    }

    // Hapus file lokal bila ada.
    $local = __DIR__ . '/uploads/scans/' . safe_id($scanId);
    foreach (['jpg', 'png', 'webp'] as $ext) {
        $candidate = $local . '.' . $ext;
        if (is_file($candidate)) {
            @unlink($candidate);
        }
    }
}

// ---------------------------------------------------------------------------
// Routing
// ---------------------------------------------------------------------------

$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
$path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?: '/';
$path = '/' . trim($path, '/');
if ($path === '//') {
    $path = '/';
}

if ($method === 'OPTIONS') {
    http_response_code(204);
    exit;
}

$registerPaths = ['/api/auth/register', '/api/register', '/register', '/register.php'];
$loginPaths = ['/api/auth/login', '/api/login', '/login', '/login.php'];
$scanPostPaths = ['/api/scans', '/scans', '/save_scan.php'];
$scanGetPaths = ['/api/scans', '/scans', '/get_history.php'];

try {
    if ($method === 'GET' && in_array($path, ['/', '/index.php', '/api'], true)) {
        respond(200, [
            'status' => 'online',
            'message' => 'LeafItToMe API is running!',
            'storage' => cloudinary_is_configured() ? 'cloudinary' : 'local',
        ]);
    }

    if ($method === 'GET' && $path === '/api/health') {
        $pdo = db();
        $pdo->query('SELECT 1');
        respond(200, [
            'status' => 'ok',
            'database' => 'connected',
            'image_storage' => cloudinary_is_configured()
                ? 'cloudinary'
                : 'local',
        ]);
    }

    // --- Autentikasi -------------------------------------------------------
    if ($method === 'POST' && in_array($path, $registerPaths, true)) {
        $user = register_user(db(), request_body());

        if ($path === '/register.php') {
            respond(200, [
                'status' => 'success',
                'message' => 'Registrasi berhasil',
                'user' => $user,
            ]);
        }

        respond(201, [
            'status' => 'success',
            'message' => 'Registrasi berhasil',
            'user' => $user,
        ]);
    }

    if ($method === 'POST' && in_array($path, $loginPaths, true)) {
        $user = login_user(db(), request_body());

        respond(200, [
            'status' => 'success',
            'message' => 'Login berhasil',
            'user' => $user,
        ]);
    }

    // --- Riwayat pemindaian ------------------------------------------------
    if ($method === 'GET' && in_array($path, $scanGetPaths, true)) {
        $userId = trim((string) ($_GET['id_pengguna'] ?? $_GET['user_id'] ?? ''));
        if ($userId === '') {
            fail(422, "Query parameter 'id_pengguna' (atau 'user_id') wajib diisi.");
        }

        $rows = list_scans(db(), $userId);

        if ($path === '/get_history.php') {
            respond(200, ['status' => 'success', 'data' => $rows]);
        }

        respond(200, $rows);
    }

    if ($method === 'POST' && in_array($path, $scanPostPaths, true)) {
        $record = upsert_scan(db(), request_body());

        if ($path === '/save_scan.php') {
            respond(200, [
                'status' => 'success',
                'message' => 'Disimpan ke MySQL',
                'data' => $record,
            ]);
        }

        respond(201, $record);
    }

    if (
        $method === 'POST'
        && preg_match('#^/(?:api/)?scans/([^/]+)/image$#', $path, $matches) === 1
    ) {
        respond(200, store_scan_image(db(), urldecode($matches[1])));
    }

    if (
        $method === 'DELETE'
        && preg_match('#^/(?:api/)?scans/([^/]+)$#', $path, $matches) === 1
    ) {
        delete_scan(db(), urldecode($matches[1]));
        respond(204, null);
    }

    fail(404, 'Endpoint tidak ditemukan.');
} catch (PDOException $error) {
    respond(500, [
        'status' => 'error',
        'error' => 'Database error.',
        'details' => $error->getMessage(),
    ]);
} catch (Throwable $error) {
    respond(500, [
        'status' => 'error',
        'error' => 'Server error.',
        'details' => $error->getMessage(),
    ]);
}
