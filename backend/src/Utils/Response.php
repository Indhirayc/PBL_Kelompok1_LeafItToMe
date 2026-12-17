<?php

declare(strict_types=1);

namespace LeafItToMe\Utils;

final class HttpException extends \RuntimeException
{
    public function __construct(
        public readonly int $statusCode,
        string $message,
        public readonly array $details = []
    ) {
        parent::__construct($message);
    }
}

final class Response
{
    public static function json(int $status, mixed $payload): never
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

    public static function error(
        int $status,
        string $message,
        array $details = []
    ): never {
        $body = ['error' => $message];
        if ($details !== []) {
            $body['details'] = $details;
        }
        self::json($status, $body);
    }

    public static function logError(string $message, \Throwable $error): void
    {
        $logDir = __DIR__ . '/../../storage/logs';
        if (!is_dir($logDir)) {
            @mkdir($logDir, 0775, true);
        }
        $line = sprintf(
            "[%s] %s: %s\n",
            gmdate('Y-m-d\TH:i:s\Z'),
            $message,
            $error->getMessage()
        );
        @file_put_contents($logDir . '/app.log', $line, FILE_APPEND);
    }
}
