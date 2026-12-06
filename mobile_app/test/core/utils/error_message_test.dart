import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/errors/exceptions.dart';
import 'package:mobile_app/core/errors/failures.dart';
import 'package:mobile_app/core/utils/auth_error_mapper.dart';
import 'package:mobile_app/core/utils/error_message.dart';

void main() {
  group('friendlyErrorMessage', () {
    test('returns the configuration message for an unconfigured backend', () {
      expect(
        friendlyErrorMessage(
          const ConfigurationFailure('internal configuration detail'),
        ),
        'Backend LeafItToMe belum dikonfigurasi.',
      );
    });

    test('maps a network failure to a helpful message', () {
      expect(
        friendlyErrorMessage(const NetworkFailure('connection refused')),
        'Tidak dapat terhubung ke server. Periksa koneksi internet.',
      );
    });

    test('maps a Dio exception cause without unsafe casts', () {
      final error = DioException(
        requestOptions: RequestOptions(path: '/plants'),
        error: const NetworkException('connection failed'),
      );

      expect(
        friendlyErrorMessage(error),
        'Tidak dapat terhubung ke server. Periksa koneksi internet.',
      );
    });
  });

  group('AuthErrorMapper PHP ServerException mapping', () {
    test('login HTTP 401 with wrong password returns credential error, not session expired', () {
      const serverError = ServerException(
        'Email atau kata sandi salah.',
        statusCode: 401,
      );
      expect(
        AuthErrorMapper.message(serverError, action: AuthAction.login),
        'Email atau kata sandi salah.',
      );
    });

    test('login HTTP 401 with unregistered email returns unregistered email message', () {
      const serverError = ServerException(
        'Email belum terdaftar. Silakan buat akun terlebih dahulu.',
        statusCode: 401,
      );
      expect(
        AuthErrorMapper.message(serverError, action: AuthAction.login),
        'Email belum terdaftar. Silakan buat akun terlebih dahulu.',
      );
    });

    test('non-login HTTP 401 returns session expired message', () {
      const serverError = ServerException(
        'Sesi tidak ditemukan atau tidak valid.',
        statusCode: 401,
      );
      expect(
        AuthErrorMapper.message(serverError, action: AuthAction.generic),
        'Sesi telah berakhir. Silakan login kembali.',
      );
      expect(
        friendlyErrorMessage(serverError),
        'Sesi telah berakhir. Silakan login kembali.',
      );
    });

    test('HTTP 500 on login returns server error and not credential error', () {
      const serverError = ServerException(
        'Terjadi kesalahan pada database.',
        statusCode: 500,
      );
      expect(
        AuthErrorMapper.message(serverError, action: AuthAction.login),
        'Server sedang mengalami gangguan. Silakan coba lagi.',
      );
    });

    test('HTTP 422 preserves specific backend validation message', () {
      const validationError = ServerException(
        'Kata sandi harus minimal 8 karakter dan mengandung kombinasi huruf dan angka.',
        statusCode: 422,
      );
      expect(
        AuthErrorMapper.message(validationError, action: AuthAction.register),
        'Kata sandi harus minimal 8 karakter dan mengandung kombinasi huruf dan angka.',
      );
    });
  });
}
