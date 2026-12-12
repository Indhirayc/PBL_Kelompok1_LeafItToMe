<?php

declare(strict_types=1);

use LeafItToMe\Controllers\AuthController;
use LeafItToMe\Controllers\PlantController;
use LeafItToMe\Controllers\ProfileController;
use LeafItToMe\Controllers\ScanController;
use LeafItToMe\Controllers\SyncController;
use LeafItToMe\Middleware\AuthMiddleware;
use LeafItToMe\Repositories\PdoPlantRepository;
use LeafItToMe\Repositories\PdoScanRepository;
use LeafItToMe\Repositories\PdoSessionRepository;
use LeafItToMe\Repositories\PdoUserRepository;
use LeafItToMe\Services\AuthService;
use LeafItToMe\Services\CloudinaryService;
use LeafItToMe\Services\PhotoStorageService;
use LeafItToMe\Services\PlantService;
use LeafItToMe\Services\ScanService;
use LeafItToMe\Services\SyncService;
use LeafItToMe\Utils\HttpException;
use LeafItToMe\Utils\Response;

function read_json_body(): array
{
    $raw = file_get_contents('php://input') ?: '';
    if (trim($raw) === '') {
        return [];
    }

    $data = json_decode($raw, true);
    if (!is_array($data)) {
        throw new HttpException(422, 'Body JSON tidak valid.');
    }

    return $data;
}

function authorization_header(): ?string
{
    if (isset($_SERVER['HTTP_AUTHORIZATION'])) {
        return (string) $_SERVER['HTTP_AUTHORIZATION'];
    }
    if (isset($_SERVER['REDIRECT_HTTP_AUTHORIZATION'])) {
        return (string) $_SERVER['REDIRECT_HTTP_AUTHORIZATION'];
    }
    if (function_exists('apache_request_headers')) {
        $headers = apache_request_headers();
        foreach ($headers as $key => $value) {
            if (strtolower((string) $key) === 'authorization') {
                return (string) $value;
            }
        }
    }
    return null;
}

function dispatch_api(string $method, string $path): never
{
    if ($method === 'GET' && $path === '/api/health') {
        $pdo = db();
        $pdo->query('SELECT 1');
        Response::json(200, ['status' => 'ok', 'database' => 'connected']);
    }

    $pdo = db();
    $userRepo = new PdoUserRepository($pdo);
    $sessionRepo = new PdoSessionRepository($pdo);
    $ttl = (int) env_value('APP_TOKEN_TTL_SECONDS', '604800');
    $pepper = env_value('APP_TOKEN_PEPPER', '');
    $authService = new AuthService($userRepo, $sessionRepo, $ttl > 0 ? $ttl : 604800, $pepper);
    $middleware = new AuthMiddleware($authService);
    $authController = new AuthController($authService);
    $plantRepo = new PdoPlantRepository($pdo);
    $scanRepo = new PdoScanRepository($pdo);
    $plantService = new PlantService($plantRepo);
    $scanService = new ScanService($pdo, $scanRepo, $plantRepo);
    $photoDir = env_value('APP_SCAN_UPLOAD_DIR', __DIR__ . '/../../storage/uploads/scans');
    $photoService = new PhotoStorageService($photoDir);
    $cloudinaryService = CloudinaryService::fromEnv();
    $profileController = new ProfileController($userRepo, $authService, $cloudinaryService, $photoService);
    $plantController = new PlantController($plantService, $cloudinaryService, $photoService);
    $scanController = new ScanController($scanService, $photoService, $cloudinaryService);
    $syncService = new SyncService($pdo, $plantRepo, $scanRepo);
    $syncController = new SyncController($syncService);

    if ($method === 'POST' && $path === '/api/auth/register') {
        [$status, $payload] = $authController->register(read_json_body());
        Response::json($status, $payload);
    }

    if ($method === 'POST' && $path === '/api/auth/login') {
        $ip = (string) ($_SERVER['REMOTE_ADDR'] ?? '0.0.0.0');
        [$status, $payload] = $authController->login(read_json_body(), $ip);
        Response::json($status, $payload);
    }

    if ($method === 'POST' && $path === '/api/auth/logout') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $authController->logout($auth['token']);
        Response::json($status, $payload);
    }

    if ($method === 'GET' && $path === '/api/auth/me') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $authController->me($auth['user']);
        Response::json($status, $payload);
    }

    if ($method === 'POST' && $path === '/api/auth/change-password') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $authController->changePassword($auth['user'], read_json_body());
        Response::json($status, $payload);
    }

    if ($method === 'GET' && $path === '/api/profile') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $profileController->show($auth['user']);
        Response::json($status, $payload);
    }

    if ($method === 'PUT' && $path === '/api/profile') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $profileController->update($auth['user'], read_json_body());
        Response::json($status, $payload);
    }

    if ($method === 'POST' && $path === '/api/profile/photo') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $profileController->uploadPhoto($auth['user'], $_FILES);
        Response::json($status, $payload);
    }

    if ($method === 'DELETE' && $path === '/api/profile/photo') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $profileController->deletePhoto($auth['user']);
        Response::json($status, $payload);
    }

    // Plant endpoints
    if ($method === 'GET' && $path === '/api/plants') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $plantController->index($auth['user']);
        Response::json($status, $payload);
    }

    if ($method === 'POST' && $path === '/api/plants') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $plantController->store($auth['user'], read_json_body());
        Response::json($status, $payload);
    }

    if (preg_match('#^/api/plants/([^/]+)/photo$#', $path, $matches) === 1) {
        $plantId = rawurldecode($matches[1]);
        $auth = $middleware->authenticate(authorization_header());
        if ($method === 'POST') {
            [$status, $payload] = $plantController->uploadPhoto($auth['user'], $plantId, $_FILES);
            Response::json($status, $payload);
        }
    }

    if (preg_match('#^/api/plants/([^/]+)$#', $path, $matches) === 1) {
        $plantId = rawurldecode($matches[1]);
        $auth = $middleware->authenticate(authorization_header());

        if ($method === 'GET') {
            [$status, $payload] = $plantController->show($auth['user'], $plantId);
            Response::json($status, $payload);
        }
        if ($method === 'PUT') {
            [$status, $payload] = $plantController->update($auth['user'], $plantId, read_json_body());
            Response::json($status, $payload);
        }
        if ($method === 'DELETE') {
            [$status, $payload] = $plantController->destroy($auth['user'], $plantId);
            Response::json($status, $payload);
        }
    }

    // Scan endpoints
    if ($method === 'GET' && $path === '/api/scans') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $scanController->index($auth['user'], $_GET);
        Response::json($status, $payload);
    }

    if ($method === 'POST' && $path === '/api/scans') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $scanController->store($auth['user'], read_json_body());
        Response::json($status, $payload);
    }

    if (preg_match('#^/api/scans/([^/]+)/image/signature$#', $path, $matches) === 1) {
        $scanId = rawurldecode($matches[1]);
        $auth = $middleware->authenticate(authorization_header());
        if ($method === 'POST') {
            [$status, $payload] = $scanController->requestImageSignature($auth['user'], $scanId);
            Response::json($status, $payload);
        }
    }

    if (preg_match('#^/api/scans/([^/]+)/image/confirm$#', $path, $matches) === 1) {
        $scanId = rawurldecode($matches[1]);
        $auth = $middleware->authenticate(authorization_header());
        if ($method === 'POST') {
            [$status, $payload] = $scanController->confirmImageUpload($auth['user'], $scanId, read_json_body());
            Response::json($status, $payload);
        }
    }

    if (preg_match('#^/api/scans/([^/]+)/image-url$#', $path, $matches) === 1) {
        $scanId = rawurldecode($matches[1]);
        $auth = $middleware->authenticate(authorization_header());
        if ($method === 'GET') {
            [$status, $payload] = $scanController->getImageUrl($auth['user'], $scanId);
            Response::json($status, $payload);
        }
    }

    if (preg_match('#^/api/scans/([^/]+)/image$#', $path, $matches) === 1) {
        $scanId = rawurldecode($matches[1]);
        $auth = $middleware->authenticate(authorization_header());

        if ($method === 'POST') {
            [$status, $payload] = $scanController->uploadImage($auth['user'], $scanId, $_FILES);
            Response::json($status, $payload);
        }
        if ($method === 'GET') {
            [$status, $file] = $scanController->getImage($auth['user'], $scanId);
            http_response_code($status);
            header('Content-Type: ' . $file['mime']);
            header('Content-Length: ' . (string) filesize($file['path']));
            header('Cache-Control: private, no-store');
            readfile($file['path']);
            exit;
        }
    }

    if (preg_match('#^/api/scans/([^/]+)$#', $path, $matches) === 1) {
        $scanId = rawurldecode($matches[1]);
        $auth = $middleware->authenticate(authorization_header());

        if ($method === 'GET') {
            [$status, $payload] = $scanController->show($auth['user'], $scanId);
            Response::json($status, $payload);
        }
        if ($method === 'PUT') {
            [$status, $payload] = $scanController->update($auth['user'], $scanId, read_json_body());
            Response::json($status, $payload);
        }
        if ($method === 'DELETE') {
            [$status, $payload] = $scanController->destroy($auth['user'], $scanId);
            Response::json($status, $payload);
        }
    }

    // Sync endpoints (Stage 3C)
    if ($method === 'POST' && $path === '/api/sync/push') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $syncController->push($auth['user'], read_json_body());
        Response::json($status, $payload);
    }

    if ($method === 'GET' && $path === '/api/sync/pull') {
        $auth = $middleware->authenticate(authorization_header());
        [$status, $payload] = $syncController->pull($auth['user'], $_GET);
        Response::json($status, $payload);
    }

    Response::error(404, 'Endpoint tidak ditemukan.');
}
