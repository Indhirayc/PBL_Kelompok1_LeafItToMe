import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/auth/auth_session_storage.dart';
import '../../../core/errors/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_config.dart';
import '../../models/scan_record_model.dart';
import 'cloudinary_source.dart';

class CloudinaryConfirmResult {
  const CloudinaryConfirmResult({
    required this.scan,
    required this.cloudImageUrl,
    required this.cloudinaryPublicId,
  });

  final ScanRecordModel scan;
  final String cloudImageUrl;
  final String cloudinaryPublicId;
}

class ScanImageUrlResult {
  const ScanImageUrlResult({
    required this.imageUrl,
    required this.expiresAt,
    required this.deliveryType,
  });

  final String imageUrl;
  final DateTime? expiresAt;
  final String deliveryType;

  factory ScanImageUrlResult.fromJson(Map<String, dynamic> json) {
    final expiresRaw = json['expires_at'] as String?;
    return ScanImageUrlResult(
      imageUrl: ((json['image_url'] ?? '') as String).trim(),
      expiresAt: expiresRaw != null
          ? DateTime.tryParse(expiresRaw)?.toUtc()
          : null,
      deliveryType: ((json['delivery_type'] ?? '') as String).trim(),
    );
  }
}

abstract interface class ScanApiSource {
  Future<List<ScanRecordModel>> getScans({
    int limit = 50,
    int offset = 0,
    String? plantId,
  });
  Future<ScanRecordModel> getScanById(String scanId);
  Future<void> saveScan(ScanRecordModel scan);
  Future<ScanRecordModel> updateScan(ScanRecordModel scan);
  Future<CloudinaryUploadSignature> requestImageUploadSignature(String scanId);
  Future<CloudinaryConfirmResult> confirmImageUpload(
    String scanId,
    CloudinaryUploadResult uploadResult,
  );
  Future<String?> uploadScanImage(String scanId, String localPath);
  Future<ScanImageUrlResult> getScanImageUrl(String scanId);
  Future<Uint8List> fetchScanImageBytes(String scanId);
  Future<void> deleteScan(String scanId);
}

class ScanApiSourceImpl implements ScanApiSource {
  ScanApiSourceImpl(
    this._dio, {
    this.apiConfig = ApiConfig.defaultConfig,
    this.sessionStorage,
  });

  final Dio _dio;
  final ApiConfig apiConfig;
  final AuthSessionStorage? sessionStorage;

  static const String _notConfiguredMessage =
      'Backend LeafItToMe belum dikonfigurasi.';

  Future<Options> _authOptions({ResponseType? responseType}) async {
    final headers = <String, dynamic>{};
    final session = await sessionStorage?.readSession();
    final token = session?.accessToken;
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return Options(headers: headers, responseType: responseType);
  }

  Future<T> _request<T>(Future<T> Function() request) async {
    if (!apiConfig.isConfigured) {
      throw const ConfigurationException(_notConfiguredMessage);
    }

    try {
      return await request();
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
  Future<List<ScanRecordModel>> getScans({
    int limit = 50,
    int offset = 0,
    String? plantId,
  }) {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.get<dynamic>(
        '/scans',
        queryParameters: {
          'limit': limit,
          'offset': offset,
          if (plantId != null && plantId.isNotEmpty) 'plant_id': plantId,
        },
        options: options,
      );
      final data = response.data;
      if (data is! Map<String, dynamic> || data['scans'] is! List) {
        throw const ServerException('Format daftar riwayat scan tidak valid.');
      }
      return (data['scans'] as List)
          .whereType<Map<String, dynamic>>()
          .map(ScanRecordModel.fromApiJson)
          .toList();
    });
  }

  @override
  Future<ScanRecordModel> getScanById(String scanId) {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.get<dynamic>(
        '/scans/${Uri.encodeComponent(scanId)}',
        options: options,
      );
      final data = response.data;
      if (data is! Map<String, dynamic> || data['scan'] is! Map<String, dynamic>) {
        throw const ServerException('Format data riwayat scan tidak valid.');
      }
      return ScanRecordModel.fromApiJson(data['scan'] as Map<String, dynamic>);
    });
  }

  @override
  Future<void> saveScan(ScanRecordModel scan) {
    return _request(() async {
      final options = await _authOptions();
      await _dio.post<dynamic>(
        '/scans',
        data: scan.toApiJson(),
        options: options,
      );
    });
  }

  @override
  Future<ScanRecordModel> updateScan(ScanRecordModel scan) {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.put<dynamic>(
        '/scans/${Uri.encodeComponent(scan.id)}',
        data: scan.toApiJson(),
        options: options,
      );
      final data = response.data;
      if (data is! Map<String, dynamic> || data['scan'] is! Map<String, dynamic>) {
        throw const ServerException('Format respons update scan tidak valid.');
      }
      return ScanRecordModel.fromApiJson(
        data['scan'] as Map<String, dynamic>,
        localImagePath: scan.localImagePath,
      );
    });
  }

  @override
  Future<CloudinaryUploadSignature> requestImageUploadSignature(String scanId) {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.post<dynamic>(
        '/scans/${Uri.encodeComponent(scanId)}/image/signature',
        options: options,
      );
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const ServerException('Format signature upload tidak valid.');
      }
      return CloudinaryUploadSignature.fromJson(data);
    });
  }

  @override
  Future<CloudinaryConfirmResult> confirmImageUpload(
    String scanId,
    CloudinaryUploadResult uploadResult,
  ) {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.post<dynamic>(
        '/scans/${Uri.encodeComponent(scanId)}/image/confirm',
        data: uploadResult.toConfirmJson(),
        options: options,
      );
      final data = response.data;
      if (data is! Map<String, dynamic> ||
          data['scan'] is! Map<String, dynamic>) {
        throw const ServerException('Format respons konfirmasi foto tidak valid.');
      }
      final scan = ScanRecordModel.fromApiJson(
        data['scan'] as Map<String, dynamic>,
      );
      return CloudinaryConfirmResult(
        scan: scan,
        cloudImageUrl:
            (data['cloud_image_url'] ?? scan.cloudImageUrl ?? '') as String,
        cloudinaryPublicId:
            (data['cloudinary_public_id'] ?? uploadResult.publicId) as String,
      );
    });
  }

  @override
  Future<String?> uploadScanImage(String scanId, String localPath) {
    return _request(() async {
      final file = File(localPath);
      if (!await file.exists()) {
        return null;
      }

      final options = await _authOptions();
      final form = FormData();
      form.files.add(
        MapEntry(
          'image',
          await MultipartFile.fromFile(localPath, filename: '$scanId.jpg'),
        ),
      );

      final response = await _dio.post<dynamic>(
        '/scans/${Uri.encodeComponent(scanId)}/image',
        data: form,
        options: options,
      );

      final data = response.data;
      if (data is Map<String, dynamic>) {
        final url = data['cloud_image_url'];
        if (url is String) {
          return url;
        }
      }

      return null;
    });
  }

  @override
  Future<ScanImageUrlResult> getScanImageUrl(String scanId) {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.get<dynamic>(
        '/scans/${Uri.encodeComponent(scanId)}/image-url',
        options: options,
      );

      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const ServerException(
          'Respons URL foto pemindaian tidak valid.',
        );
      }

      final result = ScanImageUrlResult.fromJson(data);
      if (result.imageUrl.isEmpty) {
        throw const ServerException(
          'URL foto pemindaian kosong.',
          statusCode: 404,
        );
      }
      return result;
    });
  }

  @override
  Future<Uint8List> fetchScanImageBytes(String scanId) {
    return _request(() async {
      final options = await _authOptions(responseType: ResponseType.bytes);
      final response = await _dio.get<List<int>>(
        '/scans/${Uri.encodeComponent(scanId)}/image',
        options: options,
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        throw const ServerException('Foto pemindaian kosong.', statusCode: 404);
      }
      return Uint8List.fromList(bytes);
    });
  }

  @override
  Future<void> deleteScan(String scanId) {
    return _request(() async {
      final options = await _authOptions();
      await _dio.delete<void>(
        '/scans/${Uri.encodeComponent(scanId)}',
        options: options,
      );
    });
  }
}
