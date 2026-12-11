<?php

declare(strict_types=1);

/**
 * Koneksi MySQL tunggal untuk seluruh API LeafItToMe.
 *
 * Nilai default cocok untuk XAMPP lokal. Saat dijalankan lewat Docker Compose,
 * environment variable di docker-compose.yml akan menimpa nilai default
 * (DB_HOST=db, DB_PASS=rootpassword).
 */
function env_value(string $key, string $default): string
{
    $value = getenv($key);

    return $value === false ? $default : $value;
}

function db(): PDO
{
    static $pdo = null;

    if ($pdo instanceof PDO) {
        return $pdo;
    }

    $host = env_value('DB_HOST', '127.0.0.1');
    $port = env_value('DB_PORT', '3306');
    $name = env_value('DB_NAME', 'leafittome');
    $user = env_value('DB_USER', 'root');
    $pass = env_value('DB_PASS', '');

    $dsn = sprintf(
        'mysql:host=%s;port=%s;dbname=%s;charset=utf8mb4',
        $host,
        $port,
        $name
    );

    $pdo = new PDO($dsn, $user, $pass, [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_EMULATE_PREPARES => false,
    ]);

    return $pdo;
}
