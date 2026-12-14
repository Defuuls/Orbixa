import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String onboardingCompletedKey = 'orbixa_onboarding_completed';
const String onboardingCompletedVersionKey =
    'orbixa_onboarding_completed_version';
const String kDefaultAppVersion = '14.0.0+1400';

/// Provides the [SharedPreferences] instance when initialized by `main.dart`,
/// or `null` when running in-memory (such as in tests without an override).
final sharedPreferencesProvider = Provider<SharedPreferences?>((ref) => null);

/// Provides the currently installed app version (`versionName+buildNumber`).
/// Overridden in `main.dart` from native platform metadata so every app update
/// triggers onboarding again.
final appVersionProvider = Provider<String>((ref) => kDefaultAppVersion);

/// Manages whether the user has completed onboarding for the current app version.
class OnboardingController extends Notifier<bool> {
  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final currentVersion = ref.watch(appVersionProvider);
    final completedVersion = prefs?.getString(onboardingCompletedVersionKey);
    if (completedVersion == null || completedVersion != currentVersion) {
      return false;
    }
    return prefs?.getBool(onboardingCompletedKey) ?? false;
  }

  /// Marks onboarding as completed for the current app version and persists
  /// the state if [SharedPreferences] is available.
  Future<void> completeOnboarding() async {
    state = true;
    final prefs = ref.read(sharedPreferencesProvider);
    final currentVersion = ref.read(appVersionProvider);
    await prefs?.setBool(onboardingCompletedKey, true);
    await prefs?.setString(onboardingCompletedVersionKey, currentVersion);
  }

  /// Resets onboarding status to incomplete and persists the state if
  /// [SharedPreferences] is available.
  Future<void> resetOnboarding() async {
    state = false;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs?.setBool(onboardingCompletedKey, false);
    await prefs?.remove(onboardingCompletedVersionKey);
  }
}

final onboardingCompletedProvider =
    NotifierProvider<OnboardingController, bool>(OnboardingController.new);
