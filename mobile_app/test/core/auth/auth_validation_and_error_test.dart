import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/errors/exceptions.dart';
import 'package:mobile_app/core/network/api_client.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/providers/auth_providers.dart';
import 'package:mobile_app/core/utils/auth_error_mapper.dart';
import 'package:mobile_app/core/utils/password_validator.dart';
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';
import 'package:mobile_app/features/auth/presentation/pages/login_page.dart';
import 'package:mobile_app/features/auth/presentation/pages/register_page.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class _StubHttpClientAdapter implements HttpClientAdapter {
  _StubHttpClientAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  int callCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    callCount++;
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('Password validation consistency (Login & Register)', () {
    test('rejects password shorter than 8 characters', () {
      expect(validateAuthPassword('Abc1234'), kPasswordValidationMessage);
    });

    test('rejects password without letters', () {
      expect(validateAuthPassword('12345678'), kPasswordValidationMessage);
    });

    test('rejects password without digits', () {
      expect(validateAuthPassword('abcdefgh'), kPasswordValidationMessage);
    });

    test('accepts password with >= 8 chars containing letters and digits', () {
      expect(validateAuthPassword('Rahasia1'), isNull);
    });

    testWidgets('LoginPage and RegisterPage enforce identical password rules before API call',
        (tester) async {
      final adapter = _StubHttpClientAdapter((options) async {
        throw StateError('API should not be called on invalid form input');
      });
      final dio = createApiClient(
        config: const ApiConfig(baseUrl: 'https://api.example.test/api'),
      );
      dio.httpClientAdapter = adapter;
      final repo = UserRepository(
        authApiSource: AuthApiSourceImpl(
          dio,
          apiConfig: const ApiConfig(baseUrl: 'https://api.example.test/api'),
        ),
        sessionStorage: AuthSessionStorage(store: _InMemorySecureStore()),
        apiConfig: const ApiConfig(baseUrl: 'https://api.example.test/api'),
      );

      // 1. LoginPage rejects < 8 chars, no-letter, no-digit without calling API
      await tester.pumpWidget(
        ProviderScope(
          overrides: [userRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: LoginPage()),
        ),
      );
      await tester.enterText(find.byKey(const Key('emailField')), 'petani@example.com');

      for (final invalid in ['Abc1234', '12345678', 'abcdefgh']) {
        await tester.enterText(find.byKey(const Key('passwordField')), invalid);
        await tester.pump();
        await tester.tap(find.byKey(const Key('loginButton')));
        await tester.pump();
        expect(find.text(kPasswordValidationMessage), findsOneWidget);
        expect(adapter.callCount, 0);
      }

      // 2. RegisterPage produces the exact same validation error for the same inputs
      await tester.pumpWidget(
        ProviderScope(
          overrides: [userRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: RegisterPage()),
        ),
      );
      await tester.enterText(find.byKey(const Key('nameField')), 'Petani Uji');
      await tester.enterText(find.byKey(const Key('registerEmailField')), 'petani@example.com');

      for (final invalid in ['Abc1234', '12345678', 'abcdefgh']) {
        await tester.enterText(find.byKey(const Key('registerPasswordField')), invalid);
        await tester.pump();
        expect(find.text(kPasswordValidationMessage), findsOneWidget);
      }
    });
  });

  group('Login error mapping end-to-end (ApiClient -> AuthApiSource -> AuthErrorMapper)', () {
    UserRepository buildRepoWithAdapter(_StubHttpClientAdapter adapter) {
      const config = ApiConfig(baseUrl: 'https://api.example.test/api');
      final dio = createApiClient(config: config);
      dio.httpClientAdapter = adapter;
      return UserRepository(
        authApiSource: AuthApiSourceImpl(dio, apiConfig: config),
        sessionStorage: AuthSessionStorage(store: _InMemorySecureStore()),
        apiConfig: config,
      );
    }

    test('HTTP 401 wrong password maps to "Kata sandi salah." (never network error)', () async {
      final repo = buildRepoWithAdapter(_StubHttpClientAdapter((options) async {
        return ResponseBody.fromString(
          jsonEncode({'error': 'Email atau kata sandi salah.'}),
          401,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }));

      Object? caught;
      try {
        await repo.login('petani@example.com', 'SalahPass1');
      } catch (e) {
        caught = e;
      }

      expect(caught, isA<ServerException>());
      expect(
        AuthErrorMapper.message(caught!, action: AuthAction.login),
        'Kata sandi salah.',
      );
    });

    test('HTTP 401 unregistered email maps to "Email tidak terdaftar."', () async {
      final repo = buildRepoWithAdapter(_StubHttpClientAdapter((options) async {
        return ResponseBody.fromString(
          jsonEncode({'error': 'Email belum terdaftar. Silakan buat akun terlebih dahulu.'}),
          401,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }));

      Object? caught;
      try {
        await repo.login('tidakada@example.com', 'Rahasia123');
      } catch (e) {
        caught = e;
      }

      expect(caught, isA<ServerException>());
      expect(
        AuthErrorMapper.message(caught!, action: AuthAction.login),
        'Email tidak terdaftar.',
      );
    });

    test('no internet connection (SocketException / connectionError) maps to network message',
        () async {
      final repo = buildRepoWithAdapter(_StubHttpClientAdapter((options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          error: const SocketException('Failed host lookup'),
        );
      }));

      Object? caught;
      try {
        await repo.login('petani@example.com', 'Rahasia123');
      } catch (e) {
        caught = e;
      }

      expect(caught, isA<NetworkException>());
      expect(
        AuthErrorMapper.message(caught!, action: AuthAction.login),
        'Tidak dapat terhubung ke server. Periksa kembali koneksi internet Anda.',
      );
    });

    test('request timeout maps to timeout message', () async {
      final repo = buildRepoWithAdapter(_StubHttpClientAdapter((options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.receiveTimeout,
        );
      }));

      Object? caught;
      try {
        await repo.login('petani@example.com', 'Rahasia123');
      } catch (e) {
        caught = e;
      }

      expect(caught, isA<NetworkException>());
      expect(
        AuthErrorMapper.message(caught!, action: AuthAction.login),
        'Koneksi ke server timeout. Silakan coba kembali.',
      );
    });

    test('HTTP 500 maps to server disruption message', () async {
      final repo = buildRepoWithAdapter(_StubHttpClientAdapter((options) async {
        return ResponseBody.fromString(
          jsonEncode({'error': 'Terjadi kesalahan internal server.'}),
          500,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }));

      Object? caught;
      try {
        await repo.login('petani@example.com', 'Rahasia123');
      } catch (e) {
        caught = e;
      }

      expect(caught, isA<ServerException>());
      expect(
        AuthErrorMapper.message(caught!, action: AuthAction.login),
        'Server sedang mengalami gangguan. Silakan coba kembali nanti.',
      );
    });

    test('session expired HTTP 401 does not map to wrong password message', () {
      const expired = ServerException(
        'Sesi telah berakhir. Silakan login kembali.',
        statusCode: 401,
      );
      expect(
        AuthErrorMapper.message(expired, action: AuthAction.generic),
        'Sesi telah berakhir. Silakan login kembali.',
      );
    });
  });
}
