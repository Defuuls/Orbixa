import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String onboardingCompletedKey = 'orbixa_onboarding_completed';

/// Provides the [SharedPreferences] instance when initialized by `main.dart`,
/// or `null` when running in-memory (such as in tests without an override).
final sharedPreferencesProvider = Provider<SharedPreferences?>((ref) => null);

/// Manages whether the user has completed the initial onboarding flow.
class OnboardingController extends Notifier<bool> {
  @override
  bool build() {
    return ref
            .watch(sharedPreferencesProvider)
            ?.getBool(onboardingCompletedKey) ??
        false;
  }

  /// Marks onboarding as completed and persists the state if [SharedPreferences]
  /// is available.
  Future<void> completeOnboarding() async {
    state = true;
    await ref
        .read(sharedPreferencesProvider)
        ?.setBool(onboardingCompletedKey, true);
  }

  /// Resets onboarding status to incomplete and persists the state if
  /// [SharedPreferences] is available.
  Future<void> resetOnboarding() async {
    state = false;
    await ref
        .read(sharedPreferencesProvider)
        ?.setBool(onboardingCompletedKey, false);
  }
}

final onboardingCompletedProvider =
    NotifierProvider<OnboardingController, bool>(OnboardingController.new);
