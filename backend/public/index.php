<?php

declare(strict_types=1);

require __DIR__ . '/../config/database.php';
require __DIR__ . '/../src/Utils/Response.php';
require __DIR__ . '/../src/Utils/Validator.php';
require __DIR__ . '/../src/Utils/TokenGenerator.php';
require __DIR__ . '/../src/Repositories/UserRepository.php';
require __DIR__ . '/../src/Repositories/SessionRepository.php';
require __DIR__ . '/../src/Repositories/PlantRepository.php';
require __DIR__ . '/../src/Repositories/ScanRepository.php';
require __DIR__ . '/../src/Services/AuthService.php';
require __DIR__ . '/../src/Services/PlantService.php';
require __DIR__ . '/../src/Services/ScanService.php';
require __DIR__ . '/../src/Services/PhotoStorageService.php';
require __DIR__ . '/../src/Services/CloudinaryService.php';
require __DIR__ . '/../src/Services/SyncService.php';
require __DIR__ . '/../src/Middleware/AuthMiddleware.php';
require __DIR__ . '/../src/Controllers/AuthController.php';
require __DIR__ . '/../src/Controllers/ProfileController.php';
require __DIR__ . '/../src/Controllers/PlantController.php';
require __DIR__ . '/../src/Controllers/ScanController.php';
require __DIR__ . '/../src/Controllers/SyncController.php';
require __DIR__ . '/../src/Routes/api.php';

use LeafItToMe\Utils\HttpException;
use LeafItToMe\Utils\Response;

load_env_file(__DIR__ . '/../.env');

$appEnv = strtolower(env_value('APP_ENV', 'local'));
$appDebug = strtolower(env_value('APP_DEBUG', $appEnv === 'local' ? 'true' : 'false')) === 'true';
if ($appEnv === 'production' || !$appDebug) {
    ini_set('display_errors', '0');
    ini_set('display_startup_errors', '0');
    error_reporting(E_ALL & ~E_DEPRECATED & ~E_STRICT);
}

$allowedOrigin = env_value('CORS_ALLOWED_ORIGIN', $appEnv === 'production' ? '' : 'http://localhost');
$requestOrigin = $_SERVER['HTTP_ORIGIN'] ?? '';
if ($allowedOrigin === '*' && $appEnv !== 'production') {
    header('Access-Control-Allow-Origin: *');
} elseif ($allowedOrigin !== '' && $allowedOrigin !== '*') {
    if ($requestOrigin !== '' && $requestOrigin === $allowedOrigin) {
        header('Access-Control-Allow-Origin: ' . $allowedOrigin);
        header('Vary: Origin');
    } else {
        header('Access-Control-Allow-Origin: ' . $allowedOrigin);
    }
}

header('Content-Type: application/json; charset=utf-8');
header('Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, Authorization');

if ($appEnv === 'production') {
    $isHttps = (!empty($_SERVER['HTTPS']) && strtolower((string) $_SERVER['HTTPS']) !== 'off')
        || strtolower((string) ($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '')) === 'https';
    if (!$isHttps) {
        Response::error(403, 'HTTPS wajib digunakan pada environment production.');
        exit;
    }
}

$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
$path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?: '/';
$path = rtrim($path, '/');
if ($path === '') {
    $path = '/';
}

if ($method === 'OPTIONS') {
    http_response_code(204);
    exit;
}

try {
    dispatch_api($method, $path);
} catch (HttpException $error) {
    Response::error($error->statusCode, $error->getMessage(), $error->details);
} catch (PDOException $error) {
    Response::logError('Database error', $error);
    $details = ($appEnv !== 'production' && $appDebug)
        ? ['reason' => $error->getMessage()]
        : [];
    Response::error(500, 'Terjadi kesalahan pada database.', $details);
} catch (Throwable $error) {
    Response::logError('Unhandled error', $error);
    Response::error(500, 'Terjadi kesalahan internal server.');
}
