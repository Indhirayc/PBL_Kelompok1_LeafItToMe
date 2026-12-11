import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../errors/exceptions.dart';
import 'api_config.dart';

const String _notConfiguredMessage = 'Backend LeafItToMe belum dikonfigurasi.';

Dio createApiClient({ApiConfig config = ApiConfig.defaultConfig}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: config.baseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 10),
      headers: const {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
    ),
  );

  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        if (!config.isConfigured) {
          handler.reject(
            DioException(
              requestOptions: options,
              error: const ConfigurationException(_notConfiguredMessage),
            ),
          );
          return;
        }
        if (!config.isAllowedForCurrentBuild) {
          handler.reject(
            DioException(
              requestOptions: options,
              error: const ConfigurationException(
                'Endpoint produksi wajib menggunakan HTTPS.',
              ),
            ),
          );
          return;
        }

        if (kDebugMode) {
          debugPrint(
            '[ApiClient] -> ${options.method} '
            'baseUrl=${options.baseUrl} path=${options.uri.path}',
          );
        }
        handler.next(options);
      },
      onResponse: (response, handler) {
        if (kDebugMode) {
          debugPrint(
            '[ApiClient] <- ${response.statusCode} '
            '${response.requestOptions.method} '
            '${response.requestOptions.uri.path}',
          );
        }
        handler.next(response);
      },
      onError: (error, handler) {
        final cause = error.error;
        if (cause is Exception) {
          if (kDebugMode) {
            debugPrint(
              '[ApiClient] !! ${error.requestOptions.method} '
              'baseUrl=${error.requestOptions.baseUrl} '
              'path=${error.requestOptions.uri.path} '
              'type=${error.type} '
              'status=${error.response?.statusCode} '
              'hasResponse=${error.response != null} '
              'exception=${cause.runtimeType}',
            );
          }
          handler.next(error);
          return;
        }

        final mappedError = mapDioException(error);
        if (kDebugMode) {
          debugPrint(
            '[ApiClient] !! ${error.requestOptions.method} '
            'baseUrl=${error.requestOptions.baseUrl} '
            'path=${error.requestOptions.uri.path} '
            'type=${error.type} '
            'status=${error.response?.statusCode} '
            'hasResponse=${error.response != null} '
            'rawError=${error.error?.runtimeType} '
            'mapped=${mappedError.runtimeType}',
          );
          if (error.type == DioExceptionType.unknown) {
            debugPrint('[ApiClient] stackTrace=${error.stackTrace}');
          }
        }
        handler.reject(
          DioException(
            requestOptions: error.requestOptions,
            response: error.response,
            type: error.type,
            error: mappedError,
            message: error.message,
          ),
        );
      },
    ),
  );

  return dio;
}

Exception mapDioException(DioException error) {
  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return const NetworkException('Request timed out.', isTimeout: true);
    case DioExceptionType.connectionError:
      return const NetworkException('Connection error.');
    case DioExceptionType.badResponse:
      return ServerException(
        'Server returned an error response.',
        statusCode: error.response?.statusCode,
      );
    case DioExceptionType.cancel:
    case DioExceptionType.badCertificate:
    case DioExceptionType.unknown:
      if (error.response != null) {
        return ServerException(
          'Server returned an error response.',
          statusCode: error.response?.statusCode,
        );
      }
      if (error.error is FormatException) {
        return const ServerException('Respons server tidak dapat dibaca.');
      }
      if (error.error is SocketException) {
        return const NetworkException('Connection error.');
      }
      return const NetworkException('Network request failed.');
  }
}
