import 'package:dio/dio.dart';

/// Klien HTTP untuk autentikasi & sinkronisasi legacy.
///
/// Base URL diambil dari `--dart-define=API_BASE_URL=...` bila ada.
/// Contoh build untuk HP fisik (satu Wi-Fi dengan laptop):
///
///   flutter build apk --dart-define=API_BASE_URL=http://192.168.18.43:8081/api
///
/// Tanpa dart-define, dipakai [_devFallbackBaseUrl] di bawah. Ganti nilainya
/// bila IP laptop berubah (cek dengan `ipconfig`).
class ApiService {
  ApiService({String? baseUrl})
      : _dio = Dio(
          BaseOptions(
            baseUrl: _resolveBaseUrl(baseUrl),
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 10),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            // Biarkan 4xx masuk sebagai respons normal agar pesan validasi
            // dari server (mis. "Password salah") bisa ditampilkan.
            validateStatus: (status) => status != null && status < 500,
          ),
        );

  /// Isi lewat `--dart-define=API_BASE_URL=...`.
  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');

  /// Fallback untuk build tanpa dart-define (IP LAN laptop saat ini).
  static const String _devFallbackBaseUrl = 'http://192.168.18.43:8081/api';

  final Dio _dio;

  String get baseUrl => _dio.options.baseUrl;

  static String _resolveBaseUrl(String? override) {
    final raw = (override != null && override.trim().isNotEmpty)
        ? override.trim()
        : (_envBaseUrl.trim().isNotEmpty
            ? _envBaseUrl.trim()
            : _devFallbackBaseUrl);

    // Dio menggabungkan baseUrl + path relatif secara langsung.
    // Base URL wajib berakhiran '/' agar '/api' tidak menempel ke path
    // (contoh salah: /apiauth/login).
    return raw.endsWith('/') ? raw : '$raw/';
  }

  // 1. Endpoint Login
  Future<Map<String, dynamic>> login(String email, String password) {
    return _post('auth/login', {'email': email, 'password': password});
  }

  // 2. Endpoint Register
  Future<Map<String, dynamic>> register(
    String nama,
    String email,
    String password,
  ) {
    return _post('auth/register', {
      'nama_lengkap': nama,
      'email': email,
      'password': password,
    });
  }

  // 3. Endpoint Simpan/Sinkronisasi Scan
  Future<bool> saveScan(Map<String, dynamic> scanData) async {
    try {
      final response = await _dio.post<dynamic>('scans', data: scanData);
      final data = response.data;
      if (data is Map) {
        return data['status'] == 'success' || data['id_riwayat'] != null;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  // 4. Endpoint Ambil Riwayat (Restore dari Cloud)
  Future<List<dynamic>> getHistory(String userId) async {
    try {
      final response = await _dio.get<dynamic>(
        'scans',
        queryParameters: {'id_pengguna': userId},
      );

      final data = response.data;
      if (data is List) {
        return data;
      }
      if (data is Map && data['data'] is List) {
        return data['data'] as List<dynamic>;
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _dio.post<dynamic>(path, data: body);
      final data = response.data;

      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }

      return {
        'status': 'error',
        'message':
            'Respons server tidak valid (bukan JSON). Periksa API_BASE_URL.',
      };
    } on DioException catch (error) {
      return {'status': 'error', 'message': _describeError(error)};
    } catch (error) {
      return {
        'status': 'error',
        'message': 'Terjadi kesalahan tidak terduga: $error',
      };
    }
  }

  String _describeError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return 'Koneksi ke server timeout ($baseUrl).';
      case DioExceptionType.badCertificate:
        return 'Sertifikat server tidak valid ($baseUrl).';
      case DioExceptionType.badResponse:
        final status = error.response?.statusCode;
        return 'Server membalas status $status ($baseUrl).';
      case DioExceptionType.cancel:
        return 'Permintaan dibatalkan.';
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        return 'Gagal terhubung ke server ($baseUrl). '
            'Pastikan HP dan laptop satu Wi-Fi, container Docker berjalan, '
            'serta port API terbuka.';
    }
  }
}
