import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String onboardingCompletedKey = 'orbixa_onboarding_completed';
const String onboardingCompletedVersionKey =
    'orbixa_onboarding_completed_version';
const String onboardingSchemaVersionKey = 'orbixa_onboarding_schema_version';
const String lastSeenAppVersionKey = 'orbixa_last_seen_app_version';

/// Build-time app version constant (`--dart-define=ORBIXA_APP_VERSION=...`)
/// used consistently on every platform (including Linux/desktop where no native
/// platform channel returns a bundle version).
const String kDefaultAppVersion = String.fromEnvironment(
  'ORBIXA_APP_VERSION',
  defaultValue: '20.4.0+2004',
);

/// Bump only when onboarding introduces a new mandatory setup step.
/// Routine point or major releases do not force users back through onboarding.
const int kOnboardingSchemaVersion = 1;

/// Provides the [SharedPreferences] instance when initialized by `main.dart`,
/// or `null` when running in-memory (such as in tests without an override).
final sharedPreferencesProvider = Provider<SharedPreferences?>((ref) => null);

/// Provides the currently installed app version (`versionName+buildNumber`).
final appVersionProvider = Provider<String>((ref) => kDefaultAppVersion);

/// Manages whether the user has completed onboarding for the current
/// [kOnboardingSchemaVersion].
class OnboardingController extends Notifier<bool> {
  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final completed = prefs?.getBool(onboardingCompletedKey) ?? false;
    if (!completed) return false;

    final savedSchema = prefs?.getInt(onboardingSchemaVersionKey);
    if (savedSchema != null) {
      return savedSchema >= kOnboardingSchemaVersion;
    }

    // Backwards compatibility: users who completed onboarding on an earlier
    // version (which recorded `onboardingCompletedVersionKey`) do not need to
    // redo onboarding on routine updates.
    final completedVersion = prefs?.getString(onboardingCompletedVersionKey);
    return completedVersion != null && completedVersion.isNotEmpty;
  }

  /// Marks onboarding as completed for the current onboarding schema and app
  /// version and persists the state if [SharedPreferences] is available.
  Future<void> completeOnboarding() async {
    state = true;
    final prefs = ref.read(sharedPreferencesProvider);
    final currentVersion = ref.read(appVersionProvider);
    await prefs?.setBool(onboardingCompletedKey, true);
    await prefs?.setInt(onboardingSchemaVersionKey, kOnboardingSchemaVersion);
    await prefs?.setString(onboardingCompletedVersionKey, currentVersion);
    await prefs?.setString(lastSeenAppVersionKey, currentVersion);
  }

  /// Resets onboarding status to incomplete and persists the state if
  /// [SharedPreferences] is available.
  Future<void> resetOnboarding() async {
    state = false;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs?.setBool(onboardingCompletedKey, false);
    await prefs?.remove(onboardingSchemaVersionKey);
    await prefs?.remove(onboardingCompletedVersionKey);
  }
}

final onboardingCompletedProvider =
    NotifierProvider<OnboardingController, bool>(OnboardingController.new);

/// Tracks whether a non-blocking "What's New" update banner should be shown
/// after an existing user updates to a newer app version.
class WhatsNewController extends Notifier<bool> {
  @override
  bool build() {
    final onboardingDone = ref.watch(onboardingCompletedProvider);
    if (!onboardingDone) return false;
    final prefs = ref.watch(sharedPreferencesProvider);
    if (prefs == null) return false;
    final currentVersion = ref.watch(appVersionProvider);
    final lastSeen =
        prefs.getString(lastSeenAppVersionKey) ??
        prefs.getString(onboardingCompletedVersionKey);
    if (lastSeen == null || lastSeen.isEmpty) return false;
    return lastSeen != currentVersion;
  }

  Future<void> dismiss() async {
    state = false;
    final prefs = ref.read(sharedPreferencesProvider);
    final currentVersion = ref.read(appVersionProvider);
    await prefs?.setString(lastSeenAppVersionKey, currentVersion);
  }
}

final whatsNewPendingProvider = NotifierProvider<WhatsNewController, bool>(
  WhatsNewController.new,
);
