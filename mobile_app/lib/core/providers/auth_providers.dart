import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/datasources/remote/auth_api_source.dart';
import '../../data/repositories/user_repository.dart';
import '../../features/tutorial/presentation/controllers/tutorial_controller.dart';
import '../auth/auth_session_storage.dart';
import 'network_providers.dart';

final authSessionStorageProvider = Provider<AuthSessionStorage>((ref) {
  return AuthSessionStorage();
});

final authApiSourceProvider = Provider<AuthApiSource>((ref) {
  return AuthApiSourceImpl(
    ref.watch(dioProvider),
    apiConfig: ref.watch(apiConfigProvider),
  );
});

final userRepositoryProvider = Provider<UserRepository>((ref) {
  return UserRepository(
    authApiSource: ref.watch(apiConfigProvider).isConfigured
        ? ref.watch(authApiSourceProvider)
        : null,
    sessionStorage: ref.watch(authSessionStorageProvider),
    apiConfig: ref.watch(apiConfigProvider),
  );
});

final currentUserIdProvider = NotifierProvider<CurrentUserIdNotifier, String>(
  CurrentUserIdNotifier.new,
);

class CurrentUserIdNotifier extends Notifier<String> {
  StreamSubscription<dynamic>? _authSubscription;

  @override
  String build() {
    final userRepo = ref.watch(userRepositoryProvider);
    if (userRepo.usesPhpAuth) {
      _authSubscription = userRepo.authStateChanges.listen((user) {
        final nextId = (user?.uid as String?) ?? 'user-local';
        if (nextId == 'user-local') {
          TutorialController.instance.clearSession();
        }
        state = nextId;
      });
      ref.onDispose(() => _authSubscription?.cancel());
      return userRepo.currentUserId ?? 'user-local';
    }

    FirebaseApp? defaultApp;
    for (final app in Firebase.apps) {
      if (app.name == '[DEFAULT]') {
        defaultApp = app;
        break;
      }
    }

    if (defaultApp == null) return 'user-local';

    final auth = FirebaseAuth.instanceFor(app: defaultApp);
    _authSubscription = auth.authStateChanges().listen((user) {
      final nextId = user?.uid ?? 'user-local';
      if (nextId == 'user-local') {
        TutorialController.instance.clearSession();
      }
      state = nextId;
    });
    ref.onDispose(() => _authSubscription?.cancel());
    return auth.currentUser?.uid ?? 'user-local';
  }
}
