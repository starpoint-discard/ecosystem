import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/core.dart';

/// Whether the first run walkthrough has been completed on this device.
///
/// Stored outside [LocalCache] on purpose. Everything in that cache is wiped on
/// sign out so one person's data cannot wait on a shared handset for the next,
/// and "this device has seen the walkthrough" is a fact about the device rather
/// than about anyone signed in. Put it in the cache and the walkthrough would
/// reappear every time somebody signed out.
class OnboardingStore {
  const OnboardingStore(this._preferences);

  final SharedPreferences _preferences;

  static const _key = 'spd.onboarding.completed';

  bool get isComplete => _preferences.getBool(_key) ?? false;

  Future<void> complete() => _preferences.setBool(_key, true);

  /// Only used by tests and by a developer wanting to see the flow again.
  Future<void> reset() => _preferences.remove(_key);
}

final onboardingStoreProvider = Provider<OnboardingStore>(
  (ref) => OnboardingStore(ref.watch(sharedPreferencesProvider)),
);

/// Drives the router gate, so completing the walkthrough moves the app on
/// without the screen having to navigate itself.
///
/// The same rule the auth gate follows: a screen changes state, and the gate
/// decides where that lands. Two screens racing to push the same destination is
/// what makes a back stack unexplainable.
class OnboardingController extends StateNotifier<bool> {
  OnboardingController(this._store) : super(_store.isComplete);

  final OnboardingStore _store;

  Future<void> complete() async {
    await _store.complete();
    state = true;
  }
}

final onboardingCompleteProvider =
    StateNotifierProvider<OnboardingController, bool>(
      (ref) => OnboardingController(ref.watch(onboardingStoreProvider)),
    );
