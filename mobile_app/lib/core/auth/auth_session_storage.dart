import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../data/models/user_model.dart';

enum AuthSessionStatus {
  authenticated,
  offlineAuthenticated,
  unauthenticated,
}

class AuthSession {
  const AuthSession({
    required this.user,
    required this.accessToken,
    required this.expiresAt,
    required this.lastValidatedAt,
    required this.status,
  });

  final UserModel user;
  final String accessToken;
  final DateTime expiresAt;
  final DateTime lastValidatedAt;
  final AuthSessionStatus status;

  bool isTokenExpired({DateTime? now}) {
    final current = (now ?? DateTime.now()).toUtc();
    return !expiresAt.toUtc().isAfter(current);
  }

  bool isOfflineAllowed({
    DateTime? now,
    Duration maxOfflineAge = const Duration(days: 7),
  }) {
    final current = (now ?? DateTime.now()).toUtc();
    if (isTokenExpired(now: current)) {
      return false;
    }
    return current.difference(lastValidatedAt.toUtc()) <= maxOfflineAge;
  }

  AuthSession copyWith({
    UserModel? user,
    DateTime? lastValidatedAt,
    AuthSessionStatus? status,
  }) {
    return AuthSession(
      user: user ?? this.user,
      accessToken: accessToken,
      expiresAt: expiresAt,
      lastValidatedAt: lastValidatedAt ?? this.lastValidatedAt,
      status: status ?? this.status,
    );
  }
}

abstract interface class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  FlutterSecureKeyValueStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class AuthSessionStorage {
  AuthSessionStorage({SecureKeyValueStore? store})
    : _store = store ?? FlutterSecureKeyValueStore();

  final SecureKeyValueStore _store;

  static const String _tokenKey = 'leafittome_access_token';
  static const String _expiresAtKey = 'leafittome_token_expires_at';
  static const String _lastValidatedKey = 'leafittome_last_validated_at';
  static const String _userKey = 'leafittome_cached_user';

  Future<void> saveSession({
    required UserModel user,
    required String accessToken,
    required DateTime expiresAt,
    DateTime? validatedAt,
  }) async {
    final now = (validatedAt ?? DateTime.now()).toUtc();
    await _store.write(_tokenKey, accessToken);
    await _store.write(_expiresAtKey, expiresAt.toUtc().toIso8601String());
    await _store.write(_lastValidatedKey, now.toIso8601String());
    await _store.write(_userKey, jsonEncode(user.toJson()));
  }

  Future<void> updateCachedUser(UserModel user) async {
    await _store.write(_userKey, jsonEncode(user.toJson()));
  }

  Future<AuthSession?> readSession() async {
    final token = await _store.read(_tokenKey);
    final expiresRaw = await _store.read(_expiresAtKey);
    final userRaw = await _store.read(_userKey);
    if (token == null ||
        token.isEmpty ||
        expiresRaw == null ||
        userRaw == null) {
      return null;
    }

    final expiresAt = DateTime.tryParse(expiresRaw);
    if (expiresAt == null) return null;

    final lastValidatedRaw = await _store.read(_lastValidatedKey);
    final lastValidatedAt = lastValidatedRaw != null
        ? DateTime.tryParse(lastValidatedRaw) ?? expiresAt
        : expiresAt;

    try {
      final decoded = jsonDecode(userRaw);
      if (decoded is! Map<String, dynamic>) return null;
      final user = UserModel.fromJson(decoded);
      if (user.uid.isEmpty) return null;
      return AuthSession(
        user: user,
        accessToken: token,
        expiresAt: expiresAt.toUtc(),
        lastValidatedAt: lastValidatedAt.toUtc(),
        status: AuthSessionStatus.offlineAuthenticated,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clearSession() async {
    await _store.delete(_tokenKey);
    await _store.delete(_expiresAtKey);
    await _store.delete(_lastValidatedKey);
    await _store.delete(_userKey);
  }
}
