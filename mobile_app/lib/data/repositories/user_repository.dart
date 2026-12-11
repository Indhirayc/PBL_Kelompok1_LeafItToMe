import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/auth_session_storage.dart';
import '../../core/errors/exceptions.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_config.dart';
import '../datasources/remote/auth_api_source.dart';
import '../datasources/remote/firebase_auth_source.dart';
import '../models/user_model.dart';

class UserRepository {
  UserRepository({
    FirebaseAuthSource? authSource,
    AuthApiSource? authApiSource,
    AuthSessionStorage? sessionStorage,
    ApiConfig apiConfig = ApiConfig.defaultConfig,
  }) : this._(
         authSource,
         authApiSource,
         sessionStorage ?? AuthSessionStorage(),
         apiConfig,
       );

  UserRepository._(
    this._firebaseAuth,
    this._authApiSource,
    this._sessionStorage,
    this._apiConfig,
  );

  final FirebaseAuthSource? _firebaseAuth;
  final AuthApiSource? _authApiSource;
  final AuthSessionStorage _sessionStorage;
  final ApiConfig _apiConfig;

  final StreamController<UserModel?> _phpAuthController =
      StreamController<UserModel?>.broadcast();
  AuthSession? _cachedSession;

  static final List<VoidCallback> _sessionClearedListeners = <VoidCallback>[];

  static void addSessionClearedListener(VoidCallback listener) {
    if (!_sessionClearedListeners.contains(listener)) {
      _sessionClearedListeners.add(listener);
    }
  }

  static void removeSessionClearedListener(VoidCallback listener) {
    _sessionClearedListeners.remove(listener);
  }

  static void _notifySessionCleared() {
    for (final listener in List<VoidCallback>.of(_sessionClearedListeners)) {
      listener();
    }
  }

  bool get usesPhpAuth => _authApiSource != null || _apiConfig.isConfigured;

  FirebaseAuthSource get _remoteFirebase =>
      _firebaseAuth ?? FirebaseAuthSource();

  AuthApiSource get _remotePhp =>
      _authApiSource ??
      AuthApiSourceImpl(createApiClient(config: _apiConfig), apiConfig: _apiConfig);

  Stream<dynamic> get authStateChanges => usesPhpAuth
      ? _phpAuthController.stream
      : _remoteFirebase.authStateChanges;

  String? get currentUserId => usesPhpAuth
      ? _cachedSession?.user.uid
      : _remoteFirebase.currentUser?.uid;

  AuthSession? get currentSession => _cachedSession;

  bool get isAuthenticated => usesPhpAuth
      ? _cachedSession != null && !_cachedSession!.isTokenExpired()
      : _remoteFirebase.currentUser != null;

  Future<void> login(String email, String password) async {
    if (!usesPhpAuth) {
      await _remoteFirebase.login(email: email, password: password);
      return;
    }

    final result = await _remotePhp.login(email: email, password: password);
    final now = DateTime.now().toUtc();
    await _sessionStorage.saveSession(
      user: result.user,
      accessToken: result.accessToken,
      expiresAt: result.expiresAt,
      validatedAt: now,
    );
    _cachedSession = AuthSession(
      user: result.user,
      accessToken: result.accessToken,
      expiresAt: result.expiresAt,
      lastValidatedAt: now,
      status: AuthSessionStatus.authenticated,
    );
    _phpAuthController.add(result.user);
  }

  Future<UserModel> register(
    String email,
    String password,
    String namaLengkap, {
    bool persistSession = true,
  }) async {
    if (!usesPhpAuth) {
      final user = await _remoteFirebase.register(
        email: email,
        password: password,
        namaLengkap: namaLengkap,
      );
      if (!persistSession) {
        await _remoteFirebase.logout();
      }
      return user;
    }

    final result = await _remotePhp.register(
      nama: namaLengkap,
      email: email,
      password: password,
    );
    if (persistSession) {
      final now = DateTime.now().toUtc();
      await _sessionStorage.saveSession(
        user: result.user,
        accessToken: result.accessToken,
        expiresAt: result.expiresAt,
        validatedAt: now,
      );
      _cachedSession = AuthSession(
        user: result.user,
        accessToken: result.accessToken,
        expiresAt: result.expiresAt,
        lastValidatedAt: now,
        status: AuthSessionStatus.authenticated,
      );
      _phpAuthController.add(result.user);
    }
    return result.user;
  }

  /// Memulihkan sesi yang tersimpan aman di `flutter_secure_storage`.
  /// - Jika online & valid -> `AuthSessionStatus.authenticated`.
  /// - Jika token expired/dicabut (401) -> hapus sesi & `unauthenticated`.
  /// - Jika offline & masih dalam kebijakan masa berlaku -> `offlineAuthenticated`.
  Future<AuthSessionStatus> restoreSession({DateTime? now}) async {
    if (!usesPhpAuth) {
      return _remoteFirebase.currentUser != null
          ? AuthSessionStatus.authenticated
          : AuthSessionStatus.unauthenticated;
    }

    final stored = await _sessionStorage.readSession();
    if (stored == null || stored.isTokenExpired(now: now)) {
      debugPrint(
        'AuthSession: restoreSession unauthenticated '
        '(hasStored=${stored != null}, expired=${stored?.isTokenExpired(now: now) ?? false})',
      );
      await _clearPhpSession();
      return AuthSessionStatus.unauthenticated;
    }

    try {
      final freshUser = await _remotePhp.me(stored.accessToken);
      final validatedAt = (now ?? DateTime.now()).toUtc();
      await _sessionStorage.saveSession(
        user: freshUser,
        accessToken: stored.accessToken,
        expiresAt: stored.expiresAt,
        validatedAt: validatedAt,
      );
      _cachedSession = AuthSession(
        user: freshUser,
        accessToken: stored.accessToken,
        expiresAt: stored.expiresAt,
        lastValidatedAt: validatedAt,
        status: AuthSessionStatus.authenticated,
      );
      _phpAuthController.add(freshUser);
      debugPrint('AuthSession: restoreSession authenticated (uid=${freshUser.uid})');
      return AuthSessionStatus.authenticated;
    } on ServerException catch (e) {
      debugPrint('AuthSession: restoreSession server error status=${e.statusCode}');
      if (e.statusCode == 401) {
        await _clearPhpSession();
        return AuthSessionStatus.unauthenticated;
      }
      return _fallbackOfflineIfAllowed(stored, now: now);
    } on NetworkException {
      debugPrint('AuthSession: restoreSession offline fallback');
      return _fallbackOfflineIfAllowed(stored, now: now);
    } on SocketException {
      debugPrint('AuthSession: restoreSession socket offline fallback');
      return _fallbackOfflineIfAllowed(stored, now: now);
    } on TimeoutException {
      debugPrint('AuthSession: restoreSession timeout offline fallback');
      return _fallbackOfflineIfAllowed(stored, now: now);
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        await _clearPhpSession();
        return AuthSessionStatus.unauthenticated;
      }
      debugPrint('AuthSession: restoreSession dio offline fallback');
      return _fallbackOfflineIfAllowed(stored, now: now);
    }
  }

  Future<AuthSessionStatus> _fallbackOfflineIfAllowed(
    AuthSession stored, {
    DateTime? now,
  }) async {
    if (!stored.isOfflineAllowed(now: now)) {
      await _clearPhpSession();
      return AuthSessionStatus.unauthenticated;
    }
    _cachedSession = stored.copyWith(
      status: AuthSessionStatus.offlineAuthenticated,
    );
    _phpAuthController.add(stored.user);
    return AuthSessionStatus.offlineAuthenticated;
  }

  Future<void> logout() async {
    _notifySessionCleared();
    if (!usesPhpAuth) {
      await _remoteFirebase.logout();
      return;
    }

    final token =
        _cachedSession?.accessToken ??
        (await _sessionStorage.readSession())?.accessToken;
    if (token != null && token.isNotEmpty) {
      try {
        await _remotePhp.logout(token);
      } catch (_) {
        // Jika offline saat logout, sesi lokal tetap dibersihkan.
      }
    }
    await _clearPhpSession();
    await _signOutFirebaseIfActive();
  }

  Future<void> _signOutFirebaseIfActive() async {
    try {
      if (Firebase.apps.isNotEmpty &&
          FirebaseAuth.instance.currentUser != null) {
        await _remoteFirebase.logout();
      }
    } catch (_) {
      // Abaikan kegagalan signOut Firebase sekunder saat mode PHP.
    }
  }

  Future<void> _clearPhpSession() async {
    _notifySessionCleared();
    await _sessionStorage.clearSession();
    _cachedSession = null;
    _phpAuthController.add(null);
  }

  Future<UserModel?> getCurrentUserProfile() async {
    if (!usesPhpAuth) {
      final uid = currentUserId;
      if (uid == null) return null;
      return await _remoteFirebase.getUserProfile(uid);
    }

    final session = _cachedSession ?? await _sessionStorage.readSession();
    if (session == null || session.isTokenExpired()) {
      await _clearPhpSession();
      return null;
    }

    try {
      final fresh = await _remotePhp.getProfile(session.accessToken);
      await _sessionStorage.updateCachedUser(fresh);
      _cachedSession = session.copyWith(
        user: fresh,
        lastValidatedAt: DateTime.now().toUtc(),
        status: AuthSessionStatus.authenticated,
      );
      return fresh;
    } on ServerException catch (e) {
      if (e.statusCode == 401) {
        await _clearPhpSession();
        return null;
      }
      return session.isOfflineAllowed() ? session.user : null;
    } on NetworkException {
      return session.isOfflineAllowed() ? session.user : null;
    } on SocketException {
      return session.isOfflineAllowed() ? session.user : null;
    } on TimeoutException {
      return session.isOfflineAllowed() ? session.user : null;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        await _clearPhpSession();
        return null;
      }
      return session.isOfflineAllowed() ? session.user : null;
    }
  }

  Future<void> updateUserProfile({
    String? namaLengkap,
    String? noTelepon,
    String? fotoProfil,
    String? email,
  }) async {
    if (!usesPhpAuth) {
      final uid = currentUserId;
      if (uid == null) {
        throw StateError('Tidak dapat memperbarui profil: user belum login.');
      }
      await _remoteFirebase.updateUserProfile(
        uid: uid,
        namaLengkap: namaLengkap,
        noTelepon: noTelepon,
        fotoProfil: fotoProfil,
      );
      return;
    }

    final session = _cachedSession ?? await _sessionStorage.readSession();
    if (session == null || session.isTokenExpired()) {
      throw StateError('Tidak dapat memperbarui profil: sesi tidak aktif.');
    }

    final updated = await _remotePhp.updateProfile(
      session.accessToken,
      nama: namaLengkap ?? session.user.namaLengkap,
      email: email ?? session.user.email,
      noTelepon: noTelepon,
      fotoProfil: fotoProfil,
    );
    await _sessionStorage.updateCachedUser(updated);
    _cachedSession = session.copyWith(
      user: updated,
      status: AuthSessionStatus.authenticated,
    );
    _phpAuthController.add(updated);
  }

  Future<UserModel> uploadProfilePhoto(File photoFile) async {
    if (!usesPhpAuth) {
      await updateUserProfile(fotoProfil: photoFile.path);
      final now = DateTime.now().toUtc();
      return (await getCurrentUserProfile()) ??
          UserModel(
            uid: currentUserId ?? '',
            namaLengkap: '',
            email: '',
            fotoProfil: photoFile.path,
            createdAt: now,
            updatedAt: now,
          );
    }

    final session = _cachedSession ?? await _sessionStorage.readSession();
    if (session == null || session.isTokenExpired()) {
      throw StateError('Tidak dapat mengunggah foto profil: sesi tidak aktif.');
    }

    final remote = _remotePhp;
    if (remote is! ProfilePhotoApiSource) {
      throw UnsupportedError('AuthApiSource tidak mendukung upload foto profil.');
    }
    final updated = await (remote as ProfilePhotoApiSource).uploadProfilePhoto(
      session.accessToken,
      photoFile,
    );
    await _sessionStorage.updateCachedUser(updated);
    _cachedSession = session.copyWith(
      user: updated,
      status: AuthSessionStatus.authenticated,
    );
    _phpAuthController.add(updated);
    return updated;
  }

  Future<UserModel> deleteProfilePhoto() async {
    if (!usesPhpAuth) {
      await updateUserProfile(fotoProfil: '');
      final now = DateTime.now().toUtc();
      return (await getCurrentUserProfile()) ??
          UserModel(
            uid: currentUserId ?? '',
            namaLengkap: '',
            email: '',
            fotoProfil: '',
            createdAt: now,
            updatedAt: now,
          );
    }

    final session = _cachedSession ?? await _sessionStorage.readSession();
    if (session == null || session.isTokenExpired()) {
      throw StateError('Tidak dapat menghapus foto profil: sesi tidak aktif.');
    }

    final remote = _remotePhp;
    if (remote is! ProfilePhotoApiSource) {
      throw UnsupportedError('AuthApiSource tidak mendukung penghapusan foto profil.');
    }
    final updated = await (remote as ProfilePhotoApiSource).deleteProfilePhoto(
      session.accessToken,
    );
    await _sessionStorage.updateCachedUser(updated);
    _cachedSession = session.copyWith(
      user: updated,
      status: AuthSessionStatus.authenticated,
    );
    _phpAuthController.add(updated);
    return updated;
  }

  Future<void> markTutorialCompleted() async {
    if (!usesPhpAuth) return;
    final session = _cachedSession ?? await _sessionStorage.readSession();
    if (session == null || session.isTokenExpired()) return;

    final locallyUpdated = session.user.copyWith(tutorialCompleted: true);
    await _sessionStorage.updateCachedUser(locallyUpdated);
    _cachedSession = session.copyWith(
      user: locallyUpdated,
      status: AuthSessionStatus.authenticated,
    );
    _phpAuthController.add(locallyUpdated);

    final remote = _remotePhp;
    if (remote is! TutorialApiSource) return;
    try {
      final updated = await (remote as TutorialApiSource).markTutorialCompleted(
        session.accessToken,
        nama: session.user.namaLengkap,
        email: session.user.email,
      );
      await _sessionStorage.updateCachedUser(updated);
      _cachedSession = session.copyWith(
        user: updated,
        status: AuthSessionStatus.authenticated,
      );
      _phpAuthController.add(updated);
    } catch (e) {
      debugPrint('Gagal menyinkronkan status tutorial ke server: $e');
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    await _remoteFirebase.sendPasswordResetEmail(email);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (usesPhpAuth) {
      final session = _cachedSession ?? await _sessionStorage.readSession();
      if (session == null || session.isTokenExpired()) {
        throw StateError('Tidak dapat mengubah password: sesi tidak aktif.');
      }
      await _remotePhp.changePassword(
        session.accessToken,
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      return;
    }

    await _remoteFirebase.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
  }
}
