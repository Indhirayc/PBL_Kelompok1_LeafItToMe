import 'package:flutter/foundation.dart';

final class ApiConfig {
  const ApiConfig({
    this.baseUrl = const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: '',
    ),
    this.requireHttpsOverride,
  });

  static const defaultConfig = ApiConfig();

  final String baseUrl;
  final bool? requireHttpsOverride;

  bool get isConfigured => baseUrl.trim().isNotEmpty;

  bool get requiresHttps => requireHttpsOverride ?? kReleaseMode;

  bool get isAllowedForCurrentBuild {
    if (!isConfigured) return false;
    final trimmed = baseUrl.trim().toLowerCase();
    if (requiresHttps) {
      return trimmed.startsWith('https://');
    }
    return trimmed.startsWith('https://') || trimmed.startsWith('http://');
  }
}
