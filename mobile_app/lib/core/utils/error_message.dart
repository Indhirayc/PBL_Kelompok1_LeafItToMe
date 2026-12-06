import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import '../errors/exceptions.dart';
import '../errors/failures.dart';

const String kNetworkErrorMessage =
    'Tidak dapat terhubung ke server. Periksa kembali koneksi internet Anda.';
const String kTimeoutErrorMessage =
    'Koneksi ke server timeout. Silakan coba kembali.';
const String kServerErrorMessage =
    'Server sedang mengalami gangguan. Silakan coba kembali nanti.';

String friendlyErrorMessage(Object error) {
  if (error is DioException) {
    if (error.response != null) {
      return _serverStatusMessage(error.response?.statusCode);
    }
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return kTimeoutErrorMessage;
      case DioExceptionType.connectionError:
        return kNetworkErrorMessage;
      case DioExceptionType.badResponse:
        return _serverStatusMessage(error.response?.statusCode);
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        final cause = error.error;
        if (cause is Exception) {
          return friendlyErrorMessage(cause);
        }
        return 'Terjadi kesalahan. Silakan coba lagi.';
    }
  }

  if (error is ConfigurationException || error is ConfigurationFailure) {
    return 'Backend LeafItToMe belum dikonfigurasi.';
  }

  if (error is TimeoutException) {
    return kTimeoutErrorMessage;
  }

  if (error is SocketException) {
    return kNetworkErrorMessage;
  }

  if (error is ServerException) {
    final statusCode = error.statusCode;
    final trimmed = error.message.trim();
    if ((statusCode == 400 ||
            statusCode == 409 ||
            statusCode == 422 ||
            statusCode == 429) &&
        trimmed.isNotEmpty &&
        trimmed != 'Server returned an error response.') {
      return trimmed;
    }
    return _serverStatusMessage(statusCode);
  }

  if (error is NetworkException) {
    return error.isTimeout ? kTimeoutErrorMessage : kNetworkErrorMessage;
  }

  if (error is NetworkFailure) {
    return kNetworkErrorMessage;
  }

  if (error is ServerFailure) {
    return kServerErrorMessage;
  }

  return 'Terjadi kesalahan. Silakan coba lagi.';
}

String _serverStatusMessage(int? statusCode) {
  if (statusCode != null && statusCode >= 500) {
    return kServerErrorMessage;
  }
  return switch (statusCode) {
    400 || 422 => 'Data yang dikirim tidak valid.',
    401 => 'Sesi telah berakhir. Silakan login kembali.',
    403 => 'Kamu tidak memiliki izin untuk mengakses data ini.',
    404 => 'Data tidak ditemukan.',
    409 => 'Data sudah tersedia atau mengalami konflik.',
    429 => 'Terlalu banyak percobaan. Silakan coba lagi nanti.',
    _ => 'Terjadi kesalahan. Silakan coba lagi.',
  };
}
