import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../../data/repositories/user_repository.dart';

import '../../features/auth/presentation/pages/forgot_password_page.dart';
import '../../features/auth/presentation/pages/login_page.dart';
import '../../features/auth/presentation/pages/register_page.dart';
import '../../features/dashboard/presentation/pages/dashboard_page.dart';
import '../../features/detection/presentation/pages/data_inspection_page.dart';
import '../../features/detection/presentation/pages/detection_result_page.dart';
import '../../features/detection/presentation/pages/photo_preview_page.dart';
import '../../features/detection/presentation/pages/photo_source_page.dart';
import '../../features/guide/data/guide_data.dart';
import '../../features/guide/presentation/pages/daily_care_detail_page.dart';
import '../../features/guide/presentation/pages/disease_detail_page.dart';
import '../../features/guide/presentation/pages/guide_detail_page.dart';
import '../../features/guide/presentation/pages/guide_list_page.dart';
import '../../features/guide/presentation/pages/planting_stage_detail_page.dart';
import '../../features/guide/presentation/pages/tool_detail_page.dart';
import '../../features/onboarding/presentation/pages/onboarding_page.dart';
import '../../features/plants/views/add_plant_page.dart';
import '../../features/plants/views/edit_plant_page.dart';
import '../../features/plants/views/plant_detail_page.dart';
import '../../features/plants/views/plant_list_page.dart';
import '../../features/profile/presentation/pages/about_page.dart';
import '../../features/profile/presentation/pages/account_security_page.dart';
import '../../features/profile/presentation/pages/app_preferences_page.dart';
import '../../features/profile/presentation/pages/change_password_page.dart';
import '../../features/profile/presentation/pages/help_and_about_page.dart';
import '../../features/profile/presentation/pages/help_faq_page.dart';
import '../../features/profile/presentation/pages/personal_information_page.dart';
import '../../features/profile/presentation/pages/profile_page.dart';
import '../../features/reminders/models/plant_reminder.dart';
import '../../features/reminders/views/notification_settings_page.dart';
import '../../features/reminders/views/notifications_and_reminders_page.dart';
import '../../features/reminders/views/reminder_form_page.dart';
import '../../features/reminders/views/reminders_page.dart';
import '../../features/splash/presentation/pages/splash_page.dart';
import '../../features/history/data/history_data.dart' as history_data;
import '../../features/history/views/treatment_recommendation_page.dart';
import '../../features/history/views/history_page.dart';
import '../../features/plants/views/history_detail_page.dart';
import '../../features/sync/views/sync_status_page.dart';

class _AuthRouterRefreshNotifier extends ChangeNotifier {
  _AuthRouterRefreshNotifier(UserRepository userRepository) {
    if (userRepository.usesPhpAuth || Firebase.apps.isNotEmpty) {
      _subscription = userRepository.authStateChanges.listen((_) {
        notifyListeners();
      });
    }
  }

  StreamSubscription<dynamic>? _subscription;

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}

abstract final class AppRouter {
  static const Set<String> _publicRoutes = {
    '/onboarding',
    '/splash',
    '/login',
    '/register',
    '/forgot-password',
  };

  static GoRouter? _activeRouter;

  static GoRouter get activeRouter => _activeRouter ?? router;

  static set activeRouter(GoRouter value) {
    _activeRouter = value;
  }

  static String? evaluateRedirect({
    required String location,
    required Uri uri,
    required UserRepository userRepository,
    bool Function()? isLoggedInOverride,
  }) {
    if (isLoggedInOverride == null &&
        !userRepository.usesPhpAuth &&
        Firebase.apps.isEmpty) {
      return _publicRoutes.contains(location) ? null : '/splash';
    }

    final isLoggedIn = isLoggedInOverride != null
        ? isLoggedInOverride()
        : userRepository.isAuthenticated;

    if (!isLoggedIn && !_publicRoutes.contains(location)) {
      debugPrint(
        '[AppRouter] redirect $location -> /onboarding (unauthenticated)',
      );
      return '/onboarding';
    }
    if (isLoggedIn &&
        (location == '/login' ||
            location == '/register' ||
            (location == '/onboarding' &&
                uri.queryParameters['replay'] != 'true'))) {
      debugPrint('[AppRouter] redirect $location -> /home (authenticated)');
      return '/home';
    }
    return null;
  }

  static GoRouter createRouter({
    required UserRepository userRepository,
    bool Function()? isLoggedInOverride,
    String initialLocation = '/splash',
  }) {
    final refreshNotifier = _AuthRouterRefreshNotifier(userRepository);
    return GoRouter(
      initialLocation: initialLocation,
      refreshListenable: refreshNotifier,
      redirect: (context, state) => evaluateRedirect(
        location: state.matchedLocation,
        uri: state.uri,
        userRepository: userRepository,
        isLoggedInOverride: isLoggedInOverride,
      ),
      routes: _routes,
    );
  }

  static final UserRepository _defaultUserRepository = UserRepository();

  static final GoRouter router = createRouter(
    userRepository: _defaultUserRepository,
  );

  static final List<RouteBase> _routes = [
      GoRoute(
        path: '/onboarding',
        name: 'onboarding',
        builder: (context, state) => OnboardingPage(
          replay: state.uri.queryParameters['replay'] == 'true',
          forceOnboarding:
              state.uri.queryParameters['force'] == 'true' || kForceOnboarding,
        ),
      ),
      GoRoute(
        path: '/splash',
        name: 'splash',
        builder: (context, state) => const SplashPage(),
      ),

      // Authentication
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: '/register',
        name: 'register',
        builder: (context, state) => const RegisterPage(),
      ),
      GoRoute(
        path: '/forgot-password',
        name: 'forgot-password',
        builder: (context, state) => const ForgotPasswordPage(),
      ),

      // Main navigation
      GoRoute(
        path: '/home',
        name: 'home',
        builder: (context, state) => const DashboardPage(),
      ),
      GoRoute(
        path: '/guides',
        name: 'guides',
        builder: (context, state) => const GuideListPage(),
      ),
      GoRoute(
        path: '/plants',
        name: 'plants',
        builder: (context, state) => const PlantListPage(),
      ),
      GoRoute(
        path: '/profile',
        name: 'profile',
        builder: (context, state) => const ProfilePage(),
      ),

      // Guide
      GoRoute(
        path: '/guide-detail',
        name: 'guide-detail',
        builder: (context, state) {
          final extra = state.extra;
          final initialTabIndex = extra is int ? extra : 0;

          return GuideDetailPage(initialTabIndex: initialTabIndex);
        },
      ),
      GoRoute(
        path: '/tool-detail',
        name: 'tool-detail',
        builder: (context, state) {
          final tool = state.extra;

          if (tool is! ToolModel) {
            return const GuideListPage();
          }

          return ToolDetailPage(tool: tool);
        },
      ),
      GoRoute(
        path: '/disease-detail',
        name: 'disease-detail',
        builder: (context, state) {
          final disease = state.extra;

          if (disease is! DiseaseModel) {
            return const GuideListPage();
          }

          return DiseaseDetailPage(disease: disease);
        },
      ),
      GoRoute(
        path: '/guides/planting-stage-detail',
        name: 'planting-stage-detail',
        builder: (context, state) {
          final stage = state.extra;
          if (stage is! PlantingStageModel) {
            return const GuideDetailPage(initialTabIndex: 1);
          }
          return PlantingStageDetailPage(stage: stage);
        },
      ),
      GoRoute(
        path: '/guides/daily-care-detail',
        name: 'daily-care-detail',
        builder: (context, state) {
          final care = state.extra;
          if (care is! DailyCareModel) {
            return const GuideDetailPage(initialTabIndex: 2);
          }
          return DailyCareDetailPage(care: care);
        },
      ),

      // Plants
      GoRoute(
        path: '/plants/add',
        name: 'add-plant',
        builder: (context, state) {
          final nextId = state.extra;

          return AddPlantPage(nextId: nextId is String ? nextId : null);
        },
      ),
      GoRoute(
        path: '/plants/:plantId',
        name: 'plant-detail',
        builder: (context, state) {
          final plantId = state.pathParameters['plantId'];

          if (plantId == null || plantId.isEmpty) {
            return const PlantListPage();
          }

          return PlantDetailPage(plantId: plantId);
        },
      ),
      GoRoute(
        path: '/plants/:plantId/edit',
        name: 'edit-plant',
        builder: (context, state) {
          final plantId = state.pathParameters['plantId'];

          if (plantId == null || plantId.isEmpty) {
            return const PlantListPage();
          }

          return EditPlantPage(plantId: plantId);
        },
      ),

      GoRoute(
        path: '/history',
        name: 'history',
        builder: (context, state) {
          final selectedPlant = state.extra;

          return selectedPlant is history_data.HistoryPlant
              ? HistoryPage(plant: selectedPlant)
              : const HistoryPage();
        },
      ),

      GoRoute(
        path: '/history-detail',
        name: 'history-detail',
        builder: (context, state) {
          final record = state.extra;

          if (record is history_data.HistoryRecord) {
            final selectedPlant = history_data.HistoryData.plantById(
              record.plantId,
              userId: record.userId,
            );

            return HistoryDetailPage(
              record: HistoryRecord(
                scanId: record.id,
                plantId: record.plantId,
                plantName:
                    selectedPlant?.name ?? record.plantName ?? 'Tanaman Tomat',
                disease: record.diseaseName,
                date: history_data.formatHistoryDateTime(record.date),
                accuracy: '${record.accuracy}%',
                note: record.note,
                userId: record.userId,
                photoAssetPath: record.photoAssetPath,
                cloudImageUrl: record.cloudImageUrl,
              ),
            );
          }

          if (record is HistoryRecord) {
            return HistoryDetailPage(record: record);
          }

          return const HistoryPage();
        },
      ),
      GoRoute(
        path: '/treatment-recommendation',
        name: 'treatment-recommendation',
        builder: (context, state) {
          final record = state.extra;

          if (record is history_data.HistoryRecord) {
            return TreatmentRecommendationPage(record: record);
          }

          if (record is HistoryRecord) {
            final matchingRecord = history_data.HistoryData.records.where(
              (historyRecord) =>
                  historyRecord.plantId == record.plantId &&
                  historyRecord.diseaseName == record.disease &&
                  historyRecord.userId == record.userId,
            );
            final DateTime inspectionDate = matchingRecord.isNotEmpty
                ? matchingRecord.first.date
                : DateTime.now();
            final accuracy = int.tryParse(record.accuracy.replaceAll('%', ''));

            return TreatmentRecommendationPage(
              record: history_data.HistoryRecord(
                id: 'LEGACY-${record.plantId}-${inspectionDate.microsecondsSinceEpoch}',
                plantId: record.plantId,
                diseaseName: record.disease,
                latinName: record.diseaseScientificName,
                date: inspectionDate,
                accuracy: accuracy ?? 0,
                isHealthy:
                    record.disease.toLowerCase() == 'healthy' ||
                    record.disease.toLowerCase() == 'sehat',
                note: record.note,
                plantName: record.plantName,
                userId: record.userId,
              ),
            );
          }

          return const HistoryPage();
        },
      ),

      // Detection
      GoRoute(
        path: '/data-inspection',
        name: 'data-inspection',
        builder: (context, state) {
          final plant = state.extra;

          if (plant is! InspectionPlant) {
            return const PlantListPage();
          }

          return DataInspectionPage(plant: plant);
        },
      ),
      GoRoute(
        path: '/photo-source',
        name: 'photo-source',
        builder: (context, state) {
          final draft = state.extra;

          if (draft is! InspectionDraft) {
            return const PlantListPage();
          }

          return PhotoSourcePage(draft: draft);
        },
      ),
      GoRoute(
        path: '/photo-preview',
        name: 'photo-preview',
        builder: (context, state) {
          final selection = state.extra;

          if (selection is! InspectionPhotoSelection) {
            return const PlantListPage();
          }

          return PhotoPreviewPage(selection: selection);
        },
      ),
      GoRoute(
        path: '/detection-result',
        name: 'detection-result',
        builder: (context, state) {
          final selection = state.extra;

          if (selection is! InspectionPhotoSelection) {
            return const PlantListPage();
          }

          return DetectionResultPage(selection: selection);
        },
      ),

      // Profile
      GoRoute(
        path: '/account-security',
        name: 'account-security',
        builder: (context, state) => const AccountSecurityPage(),
      ),
      GoRoute(
        path: '/app-preferences',
        name: 'app-preferences',
        builder: (context, state) => const AppPreferencesPage(),
      ),
      GoRoute(
        path: '/notifications-reminders',
        name: 'notifications-reminders',
        builder: (context, state) => const NotificationsAndRemindersPage(),
      ),
      GoRoute(
        path: '/help-about',
        name: 'help-about',
        builder: (context, state) => const HelpAndAboutPage(),
      ),
      GoRoute(
        path: '/personal-information',
        name: 'personal-information',
        builder: (context, state) {
          return const PersonalInformationPage();
        },
      ),
      GoRoute(
        path: '/change-password',
        name: 'change-password',
        builder: (context, state) => const ChangePasswordPage(),
      ),
      GoRoute(
        path: '/notification-settings',
        name: 'notification-settings',
        builder: (context, state) => const NotificationSettingsPage(),
      ),
      GoRoute(
        path: '/help-faq',
        name: 'help-faq',
        builder: (context, state) => const HelpFaqPage(),
      ),
      GoRoute(
        path: '/about',
        name: 'about',
        builder: (context, state) => const AboutPage(),
      ),

      GoRoute(
        path: '/sync-status',
        name: 'sync-status',
        builder: (context, state) {
          final selectedPlant = state.extra;

          return SyncStatusPage(
            plant: selectedPlant is history_data.HistoryPlant
                ? selectedPlant
                : null,
          );
        },
      ),

      // Reminders
      GoRoute(
        path: '/reminders',
        name: 'reminders',
        builder: (context, state) => const RemindersPage(),
      ),
      GoRoute(
        path: '/reminders/add',
        name: 'add-reminder',
        builder: (context, state) => const ReminderFormPage(),
      ),
      GoRoute(
        path: '/reminders/edit',
        name: 'edit-reminder',
        builder: (context, state) {
          final reminder = state.extra;
          return ReminderFormPage(
            reminder: reminder is PlantReminder ? reminder : null,
          );
        },
      ),
    ];
}
