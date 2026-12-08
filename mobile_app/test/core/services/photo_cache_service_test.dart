import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/services/photo_cache_service.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final List<String> requestedUrls = [];
  bool shouldFail = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestedUrls.add(options.uri.toString());
    if (shouldFail) {
      throw DioException(
        requestOptions: options,
        error: 'offline',
        type: DioExceptionType.connectionError,
      );
    }
    return ResponseBody.fromString(
      'fake-image-bytes',
      200,
      headers: {
        Headers.contentTypeHeader: ['image/jpeg'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory cacheDir;
  late _RecordingAdapter adapter;
  late Dio dio;

  PhotoCacheService buildService() => PhotoCacheService(
    dio: dio,
    cacheDirectory: () async => cacheDir.path,
  );

  setUp(() {
    cacheDir = Directory.systemTemp.createTempSync('leaf_photo_cache_test');
    adapter = _RecordingAdapter();
    dio = Dio(BaseOptions())
      ..httpClientAdapter = adapter
      ..interceptors.clear();
  });

  tearDown(() {
    if (cacheDir.existsSync()) {
      cacheDir.deleteSync(recursive: true);
    }
  });

  test('mengembalikan path aset bundel tanpa I/O berkas', () async {
    final resolved = await buildService().resolve(
      localPath: 'assets/images/tomato_plant.png',
      cloudImageUrl: 'https://res.cloudinary.com/demo/image/upload/sample.jpg',
    );

    expect(resolved, 'assets/images/tomato_plant.png');
    expect(adapter.requestedUrls, isEmpty);
  });

  test('memakai berkas lokal yang masih ada apa adanya', () async {
    final localFile = File('${cacheDir.path}/scan_local.jpg')
      ..writeAsStringSync('local-bytes');

    final resolved = await buildService().resolve(
      localPath: localFile.path,
      cloudImageUrl: 'https://res.cloudinary.com/demo/image/upload/sample.jpg',
    );

    expect(resolved, localFile.path);
    expect(adapter.requestedUrls, isEmpty);
  });

  test('mengembalikan null saat lokal hilang dan tanpa URL cloud', () async {
    final resolved = await buildService().resolve(
      localPath: '${cacheDir.path}/tidak_ada.jpg',
    );

    expect(resolved, isNull);
    expect(adapter.requestedUrls, isEmpty);
  });

  test('mengunduh foto Cloudinary memakai transformasi terkompresi', () async {
    final resolved = await buildService().resolve(
      cloudImageUrl: 'https://res.cloudinary.com/demo/image/upload/sample.jpg',
    );

    expect(
      adapter.requestedUrls,
      ['https://res.cloudinary.com/demo/image/upload/f_auto,q_auto,w_800/sample.jpg'],
    );
    expect(resolved, isNotNull);
    expect(File(resolved!).existsSync(), isTrue);
    expect(resolved, startsWith(cacheDir.path));
  });

  test('URL non-Cloudinary diunduh tanpa transformasi', () async {
    const url = 'https://storage.googleapis.com/leafittome/scan_123.jpg';

    final resolved = await buildService().resolve(cloudImageUrl: url);

    expect(adapter.requestedUrls, [url]);
    expect(File(resolved!).existsSync(), isTrue);
  });

  test('unduhan kedua memakai cache tanpa request baru', () async {
    const url = 'https://res.cloudinary.com/demo/image/upload/sample.jpg';
    final service = buildService();

    final first = await service.resolve(cloudImageUrl: url);
    final second = await service.resolve(cloudImageUrl: url);

    expect(adapter.requestedUrls, hasLength(1));
    expect(second, first);
  });

  test('gagal unduh mengembalikan null dan tidak membuat berkas cache',
      () async {
    adapter.shouldFail = true;

    final resolved = await buildService().resolve(
      cloudImageUrl: 'https://res.cloudinary.com/demo/image/upload/sample.jpg',
    );

    expect(resolved, isNull);
    expect(cacheDir.listSync().whereType<File>(), isEmpty);
  });
}
