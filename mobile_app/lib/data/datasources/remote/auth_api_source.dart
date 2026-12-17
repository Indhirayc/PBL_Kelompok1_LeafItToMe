import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../core/errors/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_config.dart';
import '../../models/user_model.dart';

class AuthApiResult {
  const AuthApiResult({
    required this.user,
    required this.accessToken,
    required this.expiresAt,
  });

  final UserModel user;
  final String accessToken;
  final DateTime expiresAt;
}

abstract interface class ProfilePhotoApiSource {
  Future<UserModel> uploadProfilePhoto(String accessToken, File photoFile);

  Future<UserModel> deleteProfilePhoto(String accessToken);
}

abstract interface class TutorialApiSource {
  Future<UserModel> markTutorialCompleted(
    String accessToken, {
    required String nama,
    required String email,
  });
}

abstract interface class AuthApiSource {
  Future<AuthApiResult> register({
    required String nama,
    required String email,
    required String password,
  });

  Future<AuthApiResult> login({
    required String email,
    required String password,
  });

  Future<void> logout(String accessToken);

  Future<UserModel> me(String accessToken);

  Future<UserModel> getProfile(String accessToken);

  Future<UserModel> updateProfile(
    String accessToken, {
    required String nama,
    required String email,
    String? noTelepon,
    String? fotoProfil,
  });

  Future<void> changePassword(
    String accessToken, {
    required String currentPassword,
    required String newPassword,
  });
}

class AuthApiSourceImpl
    implements AuthApiSource, ProfilePhotoApiSource, TutorialApiSource {
  AuthApiSourceImpl(this._dio, {this.apiConfig = ApiConfig.defaultConfig});

  final Dio _dio;
  final ApiConfig apiConfig;

  static const String _notConfiguredMessage =
      'Backend LeafItToMe belum dikonfigurasi.';

  Future<T> _request<T>(Future<T> Function() action) async {
    if (!apiConfig.isConfigured) {
      throw const ConfigurationException(_notConfiguredMessage);
    }

    try {
      return await action();
    } on DioException catch (error, stackTrace) {
      final response = error.response;
      final Exception mapped;
      if (response != null) {
        final serverMsg = _extractServerMessage(response.data);
        mapped = ServerException(
          serverMsg ?? 'Server returned an error response.',
          statusCode: response.statusCode,
        );
      } else if (error.error is ServerException) {
        mapped = error.error as ServerException;
      } else if (error.error is FormatException) {
        mapped = const ServerException('Respons server tidak dapat dibaca.');
      } else if (error.error is NetworkException) {
        mapped = error.error as NetworkException;
      } else if (error.error is SocketException) {
        mapped = const NetworkException('Connection error.');
      } else {
        mapped = mapDioException(error);
      }

      if (kDebugMode) {
        debugPrint(
          '[AuthApiSource] ${error.requestOptions.method} '
          '${error.requestOptions.uri.path} '
          'dioType=${error.type} '
          'status=${response?.statusCode} '
          'hasResponse=${response != null} '
          '-> ${mapped.runtimeType}',
        );
      }
      Error.throwWithStackTrace(mapped, stackTrace);
    }
  }

  String? _extractServerMessage(dynamic responseData) {
    dynamic payload = responseData;
    if (payload is String && payload.trim().startsWith('{')) {
      try {
        payload = jsonDecode(payload);
      } catch (_) {}
    }
    if (payload is Map) {
      final serverMsg = payload['error'] ?? payload['message'];
      if (serverMsg is String && serverMsg.trim().isNotEmpty) {
        return serverMsg.trim();
      }
    }
    return null;
  }

  Options _bearer(String token) =>
      Options(headers: {'Authorization': 'Bearer $token'});

  AuthApiResult _parseAuthResult(dynamic data) {
    if (data is! Map<String, dynamic>) {
      throw const ServerException('Format respons autentikasi tidak valid.');
    }
    final userMap = data['user'];
    final token = data['access_token'];
    final expiresRaw = data['expires_at'];
    if (userMap is! Map<String, dynamic> ||
        token is! String ||
        token.isEmpty ||
        expiresRaw is! String) {
      throw const ServerException('Data sesi server tidak lengkap.');
    }
    final expiresAt = DateTime.tryParse(expiresRaw);
    if (expiresAt == null) {
      throw const ServerException('Format waktu kedaluwarsa token tidak valid.');
    }
    return AuthApiResult(
      user: UserModel.fromApiJson(userMap),
      accessToken: token,
      expiresAt: expiresAt.toUtc(),
    );
  }

  UserModel _parseUserResponse(dynamic data) {
    if (data is Map<String, dynamic> && data['user'] is Map<String, dynamic>) {
      return UserModel.fromApiJson(data['user'] as Map<String, dynamic>);
    }
    throw const ServerException('Format respons profil tidak valid.');
  }

  @override
  Future<AuthApiResult> register({
    required String nama,
    required String email,
    required String password,
  }) {
    return _request(() async {
      final response = await _dio.post<dynamic>(
        '/auth/register',
        data: {'nama': nama, 'email': email, 'password': password},
      );
      return _parseAuthResult(response.data);
    });
  }

  @override
  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) {
    return _request(() async {
      final response = await _dio.post<dynamic>(
        '/auth/login',
        data: {'email': email, 'password': password},
      );
      return _parseAuthResult(response.data);
    });
  }

  @override
  Future<void> logout(String accessToken) {
    return _request(() async {
      await _dio.post<dynamic>('/auth/logout', options: _bearer(accessToken));
    });
  }

  @override
  Future<UserModel> me(String accessToken) {
    return _request(() async {
      final response = await _dio.get<dynamic>(
        '/auth/me',
        options: _bearer(accessToken),
      );
      return _parseUserResponse(response.data);
    });
  }

  @override
  Future<UserModel> getProfile(String accessToken) {
    return _request(() async {
      final response = await _dio.get<dynamic>(
        '/profile',
        options: _bearer(accessToken),
      );
      return _parseUserResponse(response.data);
    });
  }

  @override
  Future<UserModel> updateProfile(
    String accessToken, {
    required String nama,
    required String email,
    String? noTelepon,
    String? fotoProfil,
  }) {
    return _request(() async {
      final response = await _dio.put<dynamic>(
        '/profile',
        data: {
          'nama': nama,
          'email': email,
          'no_telepon': ?noTelepon,
          'foto_profil': ?fotoProfil,
        },
        options: _bearer(accessToken),
      );
      return _parseUserResponse(response.data);
    });
  }

  @override
  Future<UserModel> markTutorialCompleted(
    String accessToken, {
    required String nama,
    required String email,
  }) {
    return _request(() async {
      final response = await _dio.put<dynamic>(
        '/profile',
        data: {
          'nama': nama,
          'email': email,
          'tutorial_completed': true,
        },
        options: _bearer(accessToken),
      );
      return _parseUserResponse(response.data);
    });
  }

  @override
  Future<UserModel> uploadProfilePhoto(String accessToken, File photoFile) {
    return _request(() async {
      final fileName = photoFile.path.split(Platform.pathSeparator).last;
      final formData = FormData.fromMap({
        'photo': await MultipartFile.fromFile(
          photoFile.path,
          filename: fileName.isEmpty ? 'profile.jpg' : fileName,
        ),
      });
      final response = await _dio.post<dynamic>(
        '/profile/photo',
        data: formData,
        options: Options(
          headers: {'Authorization': 'Bearer $accessToken'},
          contentType: 'multipart/form-data',
        ),
      );
      return _parseUserResponse(response.data);
    });
  }

  @override
  Future<UserModel> deleteProfilePhoto(String accessToken) {
    return _request(() async {
      final response = await _dio.delete<dynamic>(
        '/profile/photo',
        options: _bearer(accessToken),
      );
      return _parseUserResponse(response.data);
    });
  }

  @override
  Future<void> changePassword(
    String accessToken, {
    required String currentPassword,
    required String newPassword,
  }) {
    return _request(() async {
      await _dio.post<void>(
        '/auth/change-password',
        data: {
          'current_password': currentPassword,
          'new_password': newPassword,
        },
        options: _bearer(accessToken),
      );
    });
  }
}
