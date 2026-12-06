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

    if (error is ServerException) {
      return _fromServerException(error, action: action);
    }

    return friendlyErrorMessage(error);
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
      return switch (action) {
        AuthAction.login =>
          hasSpecificMessage ? trimmedMessage : 'Email atau kata sandi salah.',
        AuthAction.changePassword =>
          hasSpecificMessage ? trimmedMessage : 'Kata sandi saat ini tidak sesuai.',
        _ => 'Sesi telah berakhir. Silakan login kembali.',
      };
    }

    if (statusCode == 404 && action == AuthAction.login) {
      return hasSpecificMessage
          ? trimmedMessage
          : 'Email belum terdaftar. Silakan buat akun terlebih dahulu.';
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
      return 'Server sedang mengalami gangguan. Silakan coba lagi.';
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
