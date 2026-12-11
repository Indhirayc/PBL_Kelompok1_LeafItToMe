import 'dart:io';

import 'package:dio/dio.dart';

import '../../../core/auth/auth_session_storage.dart';
import '../../../core/errors/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_config.dart';
import '../../../features/plants/models/plant.dart';

abstract interface class PlantPhotoApiSource {
  Future<String?> uploadPlantPhoto(String plantId, String filePath);
}

abstract interface class PlantApiSource {
  Future<List<Plant>> getPlants();
  Future<Plant> getPlantById(String plantId);
  Future<Plant> createPlant(Plant plant);
  Future<Plant> updatePlant(Plant plant);
  Future<void> deletePlant(String plantId);
}

class PlantApiSourceImpl implements PlantApiSource, PlantPhotoApiSource {
  PlantApiSourceImpl(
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
  Future<List<Plant>> getPlants() {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.get<dynamic>('/plants', options: options);
      final data = response.data;
      if (data is! Map<String, dynamic> || data['plants'] is! List) {
        throw const ServerException('Format daftar tanaman tidak valid.');
      }
      return (data['plants'] as List)
          .whereType<Map<String, dynamic>>()
          .map(plantFromApiJson)
          .toList();
    });
  }

  @override
  Future<Plant> getPlantById(String plantId) {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.get<dynamic>(
        '/plants/${Uri.encodeComponent(plantId)}',
        options: options,
      );
      return _parseSinglePlant(response.data);
    });
  }

  @override
  Future<Plant> createPlant(Plant plant) {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.post<dynamic>(
        '/plants',
        data: plantToApiJson(plant),
        options: options,
      );
      return _parseSinglePlant(response.data);
    });
  }

  @override
  Future<Plant> updatePlant(Plant plant) {
    return _request(() async {
      final options = await _authOptions();
      final response = await _dio.put<dynamic>(
        '/plants/${Uri.encodeComponent(plant.id)}',
        data: plantToApiJson(plant),
        options: options,
      );
      return _parseSinglePlant(response.data);
    });
  }

  @override
  Future<void> deletePlant(String plantId) {
    return _request(() async {
      final options = await _authOptions();
      await _dio.delete<void>(
        '/plants/${Uri.encodeComponent(plantId)}',
        options: options,
      );
    });
  }

  @override
  Future<String?> uploadPlantPhoto(String plantId, String filePath) {
    return _request(() async {
      final options = await _authOptions();
      final fileName = filePath.split(Platform.pathSeparator).last;
      final formData = FormData.fromMap({
        'photo': await MultipartFile.fromFile(
          filePath,
          filename: fileName.isEmpty ? 'plant.jpg' : fileName,
        ),
      });
      final response = await _dio.post<dynamic>(
        '/plants/${Uri.encodeComponent(plantId)}/photo',
        data: formData,
        options: Options(
          headers: options.headers,
          contentType: 'multipart/form-data',
        ),
      );
      final data = response.data;
      if (data is Map<String, dynamic>) {
        final url = data['image_path'] ??
            (data['plant'] is Map<String, dynamic>
                ? (data['plant'] as Map<String, dynamic>)['image_path']
                : null);
        if (url is String && url.trim().isNotEmpty) {
          return url.trim();
        }
      }
      return null;
    });
  }

  Plant _parseSinglePlant(dynamic data) {
    if (data is! Map<String, dynamic> || data['plant'] is! Map<String, dynamic>) {
      throw const ServerException('Format data tanaman dari server tidak valid.');
    }
    return plantFromApiJson(data['plant'] as Map<String, dynamic>);
  }
}

Map<String, dynamic> plantToApiJson(Plant plant) {
  return {
    'id_tanaman': plant.id,
    'nama_tanaman': plant.name,
    'lokasi': plant.location,
    'tanggal_tanam': plant.plantedDate,
    'status': plant.status,
    if (plant.lastInspectionDate.trim().isNotEmpty &&
        !plant.lastInspectionDate.toLowerCase().contains('belum ada pemeriksaan'))
      'last_inspection_at': plant.lastInspectionDate,
    'catatan': plant.note,
    'image_path': plant.imagePath,
  };
}

Plant plantFromApiJson(Map<String, dynamic> json) {
  return Plant(
    id: (json['id_tanaman'] ?? json['id'] ?? '') as String,
    userId: (json['id_pengguna'] ?? json['user_id'] ?? 'user-local') as String,
    name: (json['nama_tanaman'] ?? json['name'] ?? '') as String,
    location: (json['lokasi'] ?? json['location'] ?? '') as String,
    plantedDate: (json['tanggal_tanam'] ?? json['planted_date'] ?? '') as String,
    lastInspectionDate:
        (json['last_inspection_at'] ?? json['last_inspection_date'] ?? 'Belum ada pemeriksaan')
            as String,
    status: (json['status'] ?? 'Sehat') as String,
    note: json['catatan'] as String?,
    imagePath: json['image_path'] as String?,
  );
}
