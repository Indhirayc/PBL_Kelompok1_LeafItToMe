<?php

declare(strict_types=1);

// Router untuk PHP built-in server:
//   php -S 0.0.0.0:8000 -t public public/router.php
//
// File statis (mis. /uploads/scans/xxx.jpg) disajikan langsung,
// selain itu semua request diarahkan ke index.php.

$path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?: '/';
$file = __DIR__ . $path;

if ($path !== '/' && is_file($file)) {
    return false;
}

require __DIR__ . '/index.php';
