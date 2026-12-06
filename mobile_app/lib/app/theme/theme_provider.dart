import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/database_providers.dart';
import '../../data/datasources/local/app_database.dart';

const String kThemeModeMetaKey = 'theme_mode';
const MethodChannel _themeSyncChannel = MethodChannel('leafittome/theme');

ThemeMode parseThemeMode(String? raw) {
  return switch (raw) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    'system' => ThemeMode.system,
    _ => ThemeMode.light,
  };
}

String serializeThemeMode(ThemeMode mode) {
  return switch (mode) {
    ThemeMode.light => 'light',
    ThemeMode.dark => 'dark',
    ThemeMode.system => 'system',
  };
}

String themeModeLabel(ThemeMode mode) {
  return switch (mode) {
    ThemeMode.light => 'Terang',
    ThemeMode.dark => 'Gelap',
    ThemeMode.system => 'Ikuti Sistem',
  };
}

class ThemeModeNotifier extends Notifier<ThemeMode> {
  static ThemeMode initialMode = ThemeMode.light;
  static bool _preloaded = false;

  /// Membaca preferensi tema tersimpan sebelum `runApp()` agar tema aktif
  /// langsung tersedia pada frame pertama (tanpa kilatan Light Mode).
  static Future<ThemeMode> preloadTheme({
    Future<String?> Function()? reader,
  }) async {
    try {
      final raw = await (reader ??
              () => AppDatabase.instance.getMetaValue(kThemeModeMetaKey))()
          .timeout(const Duration(seconds: 2));
      final parsed = parseThemeMode(raw);
      initialMode = parsed;
      _preloaded = true;
      unawaited(_syncToNative(parsed));
      return parsed;
    } catch (_) {
      _preloaded = true;
      return initialMode;
    }
  }

  static Future<void> _syncToNative(ThemeMode mode) async {
    try {
      await _themeSyncChannel.invokeMethod<void>(
        'setThemeMode',
        serializeThemeMode(mode),
      );
    } catch (_) {
      // Abaikan bila platform channel belum tersedia (mis. saat unit/widget test).
    }
  }

  @override
  ThemeMode build() {
    ref.listen<String>(currentUserIdProvider, (previous, next) {
      if (previous != null &&
          previous != 'user-local' &&
          next == 'user-local') {
        unawaited(resetToDefault());
      }
    });
    if (!_preloaded) {
      unawaited(_loadSavedTheme());
    }
    return initialMode;
  }

  Future<void> _loadSavedTheme() async {
    try {
      final saved = await ref
          .read(databaseProvider)
          .getMetaValue(kThemeModeMetaKey);
      if (saved != null) {
        final parsed = parseThemeMode(saved);
        initialMode = parsed;
        if (state != parsed) {
          state = parsed;
        }
        await _syncToNative(parsed);
      }
    } catch (_) {
      // Abaikan bila database belum siap (mis. pada widget test).
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    initialMode = mode;
    _preloaded = true;
    state = mode;
    unawaited(_syncToNative(mode));
    try {
      await ref
          .read(databaseProvider)
          .setMetaValue(kThemeModeMetaKey, serializeThemeMode(mode));
    } catch (_) {
      // Tetap pertahankan state di memori bila DB tidak tersedia di test.
    }
  }

  /// Mengembalikan tema ke Light Mode default dan menghapus preferensi tersimpan.
  Future<void> resetToDefault() async {
    initialMode = ThemeMode.light;
    _preloaded = true;
    state = ThemeMode.light;
    unawaited(_syncToNative(ThemeMode.light));
    try {
      await ref.read(databaseProvider).deleteMetaValue(kThemeModeMetaKey);
    } catch (_) {
      // Tetap pertahankan state di memori bila DB tidak tersedia di test.
    }
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);
