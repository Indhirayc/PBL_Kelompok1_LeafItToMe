import 'package:dio/dio.dart';

import '../../../core/auth/auth_session_storage.dart';
import '../../../core/errors/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_config.dart';

class SyncPushItemResult {
  const SyncPushItemResult({
    required this.id,
    required this.status,
    this.record,
    this.code,
    this.message,
  });

  final String id;
  final String status;
  final Map<String, dynamic>? record;
  final int? code;
  final String? message;

  bool get isSuccess =>
      status == 'synced' ||
      status == 'conflict_server_wins' ||
      status == 'conflict_server_deleted';

  factory SyncPushItemResult.fromJson(Map<String, dynamic> json) {
    return SyncPushItemResult(
      id: (json['id'] ?? '') as String,
      status: (json['status'] ?? 'error') as String,
      record: json['record'] is Map<String, dynamic>
          ? json['record'] as Map<String, dynamic>
          : null,
      code: json['code'] is num ? (json['code'] as num).toInt() : null,
      message: json['message'] as String?,
    );
  }
}

class SyncPushResult {
  const SyncPushResult({
    required this.plants,
    required this.scans,
    required this.serverTime,
  });

  final List<SyncPushItemResult> plants;
  final List<SyncPushItemResult> scans;
  final String serverTime;

  factory SyncPushResult.fromJson(Map<String, dynamic> json) {
    return SyncPushResult(
      plants: (json['plants'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(SyncPushItemResult.fromJson)
          .toList(),
      scans: (json['scans'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(SyncPushItemResult.fromJson)
          .toList(),
      serverTime: (json['server_time'] ?? '') as String,
    );
  }
}

class SyncPullResult {
  const SyncPullResult({
    required this.plants,
    required this.scans,
    required this.nextPlantCursor,
    required this.nextScanCursor,
    required this.hasMore,
    required this.serverTime,
  });

  final List<Map<String, dynamic>> plants;
  final List<Map<String, dynamic>> scans;
  final String? nextPlantCursor;
  final String? nextScanCursor;
  final bool hasMore;
  final String serverTime;

  factory SyncPullResult.fromJson(Map<String, dynamic> json) {
    return SyncPullResult(
      plants: (json['plants'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList(),
      scans: (json['scans'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList(),
      nextPlantCursor: json['next_plant_cursor'] as String?,
      nextScanCursor: json['next_scan_cursor'] as String?,
      hasMore: json['has_more'] == true,
      serverTime: (json['server_time'] ?? '') as String,
    );
  }
}

abstract interface class SyncApiSource {
  Future<SyncPushResult> pushBatch({
    required List<Map<String, dynamic>> plants,
    required List<Map<String, dynamic>> scans,
  });

  Future<SyncPullResult> pullChanges({
    String? plantCursor,
    String? scanCursor,
    int limit = 50,
  });
}

class SyncApiSourceImpl implements SyncApiSource {
  SyncApiSourceImpl(
    this._dio, {
    this.apiConfig = ApiConfig.defaultConfig,
    this.sessionStorage,
  });

  final Dio _dio;
  final ApiConfig apiConfig;
  final AuthSessionStorage? sessionStorage;

  static const String _notConfiguredMessage =
      'Backend LeafItToMe belum dikonfigurasi.';

  Future<Options> _authOptions() async {
    final session = await sessionStorage?.readSession();
    final token = session?.accessToken;
    if (token == null || token.isEmpty) {
      throw const ServerException(
        'Sesi autentikasi tidak ditemukan.',
        statusCode: 401,
      );
    }
    return Options(headers: {'Authorization': 'Bearer $token'});
  }

  Future<T> _request<T>(Future<T> Function() action) async {
    if (!apiConfig.isConfigured) {
      throw const ConfigurationException(_notConfiguredMessage);
    }

    try {
      return await action();
    } on DioException catch (error) {
      final responseData = error.response?.data;
      final statusCode = error.response?.statusCode;
      if (responseData is Map<String, dynamic>) {
        final serverMsg = responseData['error'] ?? responseData['message'];
        if (serverMsg is String && serverMsg.trim().isNotEmpty) {
          throw ServerException(serverMsg.trim(), statusCode: statusCode);
        }
      }
      throw mapDioException(error);
    }
  }

  @override
  Future<SyncPushResult> pushBatch({
    required List<Map<String, dynamic>> plants,
    required List<Map<String, dynamic>> scans,
  }) {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.post<dynamic>(
        '/sync/push',
        data: {'plants': plants, 'scans': scans},
        options: options,
      );
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const ServerException('Format respons sync push tidak valid.');
      }
      return SyncPushResult.fromJson(data);
    });
  }

  @override
  Future<SyncPullResult> pullChanges({
    String? plantCursor,
    String? scanCursor,
    int limit = 50,
  }) {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.get<dynamic>(
        '/sync/pull',
        queryParameters: {
          'limit': limit,
          if (plantCursor != null && plantCursor.isNotEmpty)
            'plant_cursor': plantCursor,
          if (scanCursor != null && scanCursor.isNotEmpty)
            'scan_cursor': scanCursor,
        },
        options: options,
      );
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const ServerException('Format respons sync pull tidak valid.');
      }
      return SyncPullResult.fromJson(data);
    });
  }
}
