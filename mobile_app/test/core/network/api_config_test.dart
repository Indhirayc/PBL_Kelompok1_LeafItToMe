import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/network/api_config.dart';

void main() {
  group('ApiConfig', () {
    test('treats an empty or whitespace-only base URL as unconfigured', () {
      expect(const ApiConfig().isConfigured, isFalse);
      expect(const ApiConfig(baseUrl: '  ').isConfigured, isFalse);
    });

    test('treats a non-empty base URL as configured', () {
      expect(
        const ApiConfig(baseUrl: 'https://api.leafittome.test').isConfigured,
        isTrue,
      );
    });

    test('rejects non-HTTPS base URL in production mode while allowing local HTTP in dev', () {
      expect(
        const ApiConfig(
          baseUrl: 'http://api.example.invalid/api',
          requireHttpsOverride: true,
        ).isAllowedForCurrentBuild,
        isFalse,
      );
      expect(
        const ApiConfig(
          baseUrl: 'https://api.example.invalid/api',
          requireHttpsOverride: true,
        ).isAllowedForCurrentBuild,
        isTrue,
      );
      expect(
        const ApiConfig(
          baseUrl: 'http://127.0.0.1:8080/api',
          requireHttpsOverride: false,
        ).isAllowedForCurrentBuild,
        isTrue,
      );
    });
  });
}
