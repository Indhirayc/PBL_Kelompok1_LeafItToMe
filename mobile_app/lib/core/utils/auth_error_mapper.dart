import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../errors/exceptions.dart';
import 'error_message.dart';

enum AuthAction {
  login,
  register,
  resetPassword,
  changePassword,
  generic,
}

abstract final class AuthErrorMapper {
  static String message(
    Object error, {
    AuthAction action = AuthAction.generic,
  }) {
    if (error is FirebaseAuthException) {
      return fromFirebaseCode(error.code, action: action);
    }

    if (error is FirebaseException) {
      if (error.code == 'network-request-failed' ||
          error.code == 'unavailable') {
        return 'Koneksi internet bermasalah. Periksa jaringan Anda.';
      }
      return 'Terjadi kesalahan pada layanan autentikasi. Silakan coba lagi.';
    }

    if (error is DioException) {
      final response = error.response;
      if (response != null) {
        final msg = _extractDioResponseMessage(response.data);
        return _fromServerException(
          ServerException(
            msg ?? 'Server returned an error response.',
            statusCode: response.statusCode,
          ),
          action: action,
        );
      }
      final cause = error.error;
      if (cause is ServerException) {
        return _fromServerException(cause, action: action);
      }
      return friendlyErrorMessage(error);
    }

    if (error is ServerException) {
      return _fromServerException(error, action: action);
    }

    return friendlyErrorMessage(error);
  }

  static String? _extractDioResponseMessage(dynamic data) {
    dynamic payload = data;
    if (payload is String && payload.trim().startsWith('{')) {
      try {
        payload = jsonDecode(payload);
      } catch (_) {}
    }
    if (payload is Map) {
      final msg = payload['error'] ?? payload['message'];
      if (msg is String && msg.trim().isNotEmpty) {
        return msg.trim();
      }
    }
    return null;
  }

  static String _fromServerException(
    ServerException error, {
    required AuthAction action,
  }) {
    final statusCode = error.statusCode;
    final trimmedMessage = error.message.trim();
    final hasSpecificMessage =
        trimmedMessage.isNotEmpty &&
        trimmedMessage != 'Server returned an error response.';

    if (statusCode == 401) {
      if (action == AuthAction.login) {
        final lower = trimmedMessage.toLowerCase();
        if (lower.contains('belum terdaftar') ||
            lower.contains('tidak terdaftar')) {
          return 'Email tidak terdaftar.';
        }
        return 'Kata sandi salah.';
      }
      if (action == AuthAction.changePassword) {
        return hasSpecificMessage
            ? trimmedMessage
            : 'Kata sandi saat ini tidak sesuai.';
      }
      return 'Sesi telah berakhir. Silakan login kembali.';
    }

    if (statusCode == 404 && action == AuthAction.login) {
      return 'Email tidak terdaftar.';
    }

    if (statusCode == 400 ||
        statusCode == 409 ||
        statusCode == 422 ||
        statusCode == 429) {
      if (hasSpecificMessage) {
        return trimmedMessage;
      }
    }

    if (statusCode != null && statusCode >= 500) {
      return kServerErrorMessage;
    }

    return friendlyErrorMessage(error);
  }

  static String fromFirebaseCode(
    String code, {
    AuthAction action = AuthAction.generic,
  }) {
    switch (code) {
      case 'user-not-found':
        return 'Akun belum terdaftar. Silakan daftar terlebih dahulu.';
      case 'wrong-password':
        return action == AuthAction.changePassword
            ? 'Kata sandi saat ini tidak sesuai.'
            : 'Email atau kata sandi tidak sesuai. Silakan periksa kembali.';
      case 'invalid-credential':
      case 'INVALID_LOGIN_CREDENTIALS':
        return switch (action) {
          AuthAction.changePassword => 'Kata sandi saat ini tidak sesuai.',
          AuthAction.login =>
            'Akun belum terdaftar atau kata sandi tidak sesuai. Periksa kembali atau daftar akun baru.',
          _ => 'Kredensial tidak valid. Silakan periksa kembali.',
        };
      case 'invalid-email':
        return 'Format email tidak valid.';
      case 'email-already-in-use':
        return 'Email ini sudah terdaftar. Silakan masuk.';
      case 'weak-password':
        return 'Password terlalu pendek atau lemah. Gunakan minimal 8 karakter.';
      case 'user-disabled':
        return 'Akun ini telah dinonaktifkan.';
      case 'too-many-requests':
        return 'Terlalu banyak percobaan gagal. Silakan coba lagi nanti.';
      case 'network-request-failed':
        return 'Koneksi internet bermasalah. Periksa jaringan Anda.';
      case 'requires-recent-login':
        return 'Demi keamanan, silakan masukkan kata sandi saat ini untuk melanjutkan.';
      case 'operation-not-allowed':
        return 'Layanan autentikasi email/password belum diaktifkan.';
      default:
        return 'Terjadi kesalahan pada layanan autentikasi. Silakan coba lagi.';
    }
  }
}
