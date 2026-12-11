<?php

declare(strict_types=1);

namespace LeafItToMe\Utils;

final class Validator
{
    public static function requireNonEmptyString(
        array $data,
        string $key,
        string $label = ''
    ): string {
        $fieldLabel = $label !== '' ? $label : $key;
        $value = $data[$key] ?? null;
        if (!is_string($value) || trim($value) === '') {
            throw new HttpException(422, "Field '$fieldLabel' wajib diisi.");
        }
        return trim($value);
    }

    public static function optionalString(array $data, string $key): ?string
    {
        if (!array_key_exists($key, $data) || $data[$key] === null) {
            return null;
        }
        if (!is_string($data[$key])) {
            throw new HttpException(422, "Field '$key' harus berupa teks.");
        }
        $trimmed = trim($data[$key]);
        return $trimmed === '' ? null : $trimmed;
    }

    public static function validateEmail(string $email): string
    {
        $normalized = strtolower(trim($email));
        if ($normalized === '' || filter_var($normalized, FILTER_VALIDATE_EMAIL) === false) {
            throw new HttpException(422, 'Format email tidak valid.');
        }
        if (strlen($normalized) > 191) {
            throw new HttpException(422, 'Email maksimal 191 karakter.');
        }
        return $normalized;
    }

    public static function validateName(string $nama): string
    {
        $trimmed = trim($nama);
        if (mb_strlen($trimmed) < 3) {
            throw new HttpException(422, 'Nama lengkap minimal 3 karakter.');
        }
        if (mb_strlen($trimmed) > 120) {
            throw new HttpException(422, 'Nama lengkap maksimal 120 karakter.');
        }
        return $trimmed;
    }

    public static function validatePassword(string $password): string
    {
        if (strlen($password) < 8) {
            throw new HttpException(
                422,
                'Kata sandi harus minimal 8 karakter dan mengandung kombinasi huruf dan angka.'
            );
        }
        if (
            preg_match('/[A-Za-z]/', $password) !== 1
            || preg_match('/[0-9]/', $password) !== 1
        ) {
            throw new HttpException(
                422,
                'Kata sandi harus minimal 8 karakter dan mengandung kombinasi huruf dan angka.'
            );
        }
        return $password;
    }
}
