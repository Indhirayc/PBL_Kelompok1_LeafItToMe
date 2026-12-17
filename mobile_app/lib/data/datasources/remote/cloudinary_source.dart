import 'dart:io';

import 'package:dio/dio.dart';

import '../../../core/errors/exceptions.dart';
import '../../../core/network/api_client.dart';

/// Kontrak lama (legacy fallback). Unsigned upload tidak lagi diizinkan.
abstract interface class ScanImageUploader {
  Future<Map<String, String>> uploadScanImage({
    required String userId,
    required String localPath,
  });
}

class CloudinaryUploadSignature {
  const CloudinaryUploadSignature({
    required this.cloudName,
    required this.apiKey,
    required this.timestamp,
    required this.signature,
    required this.publicId,
    required this.folder,
    required this.allowedFormats,
    required this.resourceType,
    required this.uploadUrl,
    required this.expiresAt,
    this.type = 'private',
  });

  final String cloudName;
  final String apiKey;
  final int timestamp;
  final String signature;
  final String publicId;
  final String folder;
  final String allowedFormats;
  final String resourceType;
  final String uploadUrl;
  final DateTime expiresAt;
  final String type;

  bool isExpired({DateTime? now}) {
    final current = (now ?? DateTime.now()).toUtc();
    return !expiresAt.toUtc().isAfter(current);
  }

  factory CloudinaryUploadSignature.fromJson(Map<String, dynamic> json) {
    final expiresRaw = json['expires_at'] as String?;
    final parsedExpires = expiresRaw != null
        ? DateTime.tryParse(expiresRaw)?.toUtc()
        : null;
    final timestamp = (json['timestamp'] as num).toInt();

    final rawType = (json['type'] as String?)?.trim() ?? '';

    return CloudinaryUploadSignature(
      cloudName: (json['cloud_name'] ?? '') as String,
      apiKey: (json['api_key'] ?? '') as String,
      timestamp: timestamp,
      signature: (json['signature'] ?? '') as String,
      publicId: (json['public_id'] ?? '') as String,
      folder: (json['folder'] ?? '') as String,
      allowedFormats: (json['allowed_formats'] ?? 'jpg,jpeg,png,webp') as String,
      resourceType: (json['resource_type'] ?? 'image') as String,
      uploadUrl: (json['upload_url'] ?? '') as String,
      type: rawType.isEmpty ? 'private' : rawType,
      expiresAt:
          parsedExpires ??
          DateTime.fromMillisecondsSinceEpoch(
            timestamp * 1000,
            isUtc: true,
          ).add(const Duration(minutes: 15)),
    );
  }
}

class CloudinaryUploadResult {
  const CloudinaryUploadResult({
    required this.secureUrl,
    required this.publicId,
    required this.format,
    required this.version,
    required this.signature,
    this.resourceType = 'image',
  });

  final String secureUrl;
  final String publicId;
  final String format;
  final int version;
  final String signature;
  final String resourceType;

  Map<String, dynamic> toConfirmJson() => {
    'public_id': publicId,
    'version': version,
    'signature': signature,
    'secure_url': secureUrl,
    'resource_type': resourceType,
    'format': format,
  };

  factory CloudinaryUploadResult.fromJson(Map<String, dynamic> json) {
    final secureUrl = json['secure_url'];
    final publicId = json['public_id'];
    final format = json['format'];
    final versionRaw = json['version'];
    final signature = json['signature'];
    final resourceType = json['resource_type'] ?? 'image';

    if (secureUrl is! String ||
        secureUrl.isEmpty ||
        publicId is! String ||
        publicId.isEmpty ||
        format is! String ||
        format.isEmpty ||
        versionRaw == null ||
        signature is! String ||
        signature.isEmpty) {
      throw const ServerException('Respons upload Cloudinary tidak lengkap.');
    }

    final version = versionRaw is num
        ? versionRaw.toInt()
        : int.tryParse(versionRaw.toString());
    if (version == null || version <= 0) {
      throw const ServerException('Versi respons Cloudinary tidak valid.');
    }

    return CloudinaryUploadResult(
      secureUrl: secureUrl,
      publicId: publicId,
      format: format,
      version: version,
      signature: signature,
      resourceType: resourceType is String && resourceType.isNotEmpty
          ? resourceType
          : 'image',
    );
  }
}

abstract interface class SignedCloudinaryUploader {
  Future<CloudinaryUploadResult> uploadSignedScanImage({
    required String localPath,
    required CloudinaryUploadSignature signature,
  });
}

class CloudinarySource
    implements ScanImageUploader, SignedCloudinaryUploader {
  CloudinarySource({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              sendTimeout: const Duration(seconds: 30),
              receiveTimeout: const Duration(seconds: 15),
            ),
          );

  final Dio _dio;

  @override
  Future<CloudinaryUploadResult> uploadSignedScanImage({
    required String localPath,
    required CloudinaryUploadSignature signature,
  }) async {
    final file = File(localPath);
    if (!await file.exists()) {
      throw StateError('File foto lokal tidak ditemukan: $localPath');
    }
    if (signature.uploadUrl.trim().isEmpty) {
      throw const ConfigurationException('URL upload Cloudinary tidak valid.');
    }

    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(localPath),
      'api_key': signature.apiKey,
      'timestamp': signature.timestamp,
      'signature': signature.signature,
      'public_id': signature.publicId,
      'folder': signature.folder,
      'allowed_formats': signature.allowedFormats,
      if (signature.type.trim().isNotEmpty) 'type': signature.type.trim(),
    });

    try {
      final response = await _dio.post<dynamic>(
        signature.uploadUrl,
        data: formData,
      );

      final data = response.data;
      if (response.statusCode == 200 && data is Map<String, dynamic>) {
        return CloudinaryUploadResult.fromJson(data);
      }

      throw ServerException(
        'Upload ke Cloudinary gagal dengan status ${response.statusCode}.',
        statusCode: response.statusCode,
      );
    } on DioException catch (error) {
      final data = error.response?.data;
      final statusCode = error.response?.statusCode;
      if (data is Map<String, dynamic>) {
        final errObj = data['error'];
        if (errObj is Map<String, dynamic> && errObj['message'] is String) {
          throw ServerException(
            (errObj['message'] as String).trim(),
            statusCode: statusCode,
          );
        }
      }
      throw mapDioException(error);
    }
  }

  @override
  Future<Map<String, String>> uploadScanImage({
    required String userId,
    required String localPath,
  }) {
    throw UnsupportedError(
      'Unsigned Cloudinary upload dinonaktifkan. '
      'Gunakan uploadSignedScanImage dengan signature dari backend PHP.',
    );
  }
}
