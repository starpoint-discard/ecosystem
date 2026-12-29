import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/core.dart';
import '../features/auth/presentation/confirm_code_page.dart';
import '../features/auth/presentation/forgot_password_page.dart';
import '../features/auth/presentation/sign_in_page.dart';
import '../features/auth/presentation/sign_up_page.dart';
import '../features/auth/presentation/splash_page.dart';
import '../features/content/presentation/content_page_view.dart';
import '../features/pickups/presentation/available_jobs_page.dart';
import '../features/profile/presentation/settings_page.dart';
import '../features/support/presentation/support_pages.dart';
import '../features/navigation/presentation/navigate_job_page.dart';
import '../features/onboarding/data/onboarding_store.dart';
import '../features/onboarding/presentation/onboarding_page.dart';
import '../features/design_system/presentation/design_system_page.dart';
import '../features/earnings/presentation/earnings_page.dart';
import '../features/home/presentation/dashboard_page.dart';
import '../features/riders/presentation/rider_application_page.dart';
import '../features/shell/presentation/app_shell.dart';

/// Route paths, referenced by constant so a rename is a compile error rather
/// than a link that quietly stops working.
abstract final class Routes {
  static const splash = '/';
  static const onboarding = '/onboarding';
  static const signIn = '/sign-in';
  static const signUp = '/sign-up';
  static const confirmCode = '/confirm-code';
  static const forgotPassword = '/forgot-password';
  static const legal = '/legal';
  static const home = '/home';

  /// The Jobs tab. Kept alongside the old path so existing links resolve.
  static const jobs = '/jobs';
  static const availableJobs = '/available-jobs';
  static const earnings = '/earnings';
  static const notifications = '/notifications';
  static const reportIssue = '/report-issue';
  static const wasteTypes = '/waste-types';
  static const settings = '/settings';
  static const navigateJob = '/navigate';

  /// Applying to ride, and the documents the decision rests on.
  static const apply = '/apply';
  static const designSystem = '/design-system';
}

/// Application router with the auth gate.
///
/// Redirection lives in one place rather than in each screen. A page never
/// navigates itself after signing in or out: it changes auth state, and this
/// decides where that lands. That is what keeps the back stack sane and stops
/// two screens racing to push the same destination.
/// The navigator the whole app lives on.
///
/// Routes given this as their `parentNavigatorKey` are pushed over the
/// navigation bar rather than inside a tab, which is what a full screen map
/// needs: navigating to a pickup should not leave a tab bar across the bottom.
final _rootNavigatorKey = GlobalKey<NavigatorState>();

/// Where a given location should actually land.
///
/// A pure function, separated from the router so the gate can be tested
/// without building one. Every rule here is a decision about somebody who is
/// part way through signing in or part way through first run, which are exactly
/// the states that are awkward to reach by driving the UI.
String? spdRouteGuard({
  required String location,
  required AsyncValue<SpdUser?> profile,
  required bool onboardingComplete,
}) {
  // Anything reachable before signing in.
  const publicRoutes = {
    Routes.onboarding,
    Routes.signIn,
    Routes.signUp,
    Routes.confirmCode,
    Routes.forgotPassword,
    Routes.legal,
    Routes.designSystem,
  };
  final isPublic = publicRoutes.contains(location);

  // Session restore is still in flight: hold on the splash rather than
  // flashing sign in at someone who is already signed in.
  if (profile.isLoading && !profile.hasValue) {
    return location == Routes.splash ? null : Routes.splash;
  }

  if (profile.valueOrNull == null) {
    // First run goes through the walkthrough before the sign in form. This app
    // had no walkthrough at all, so a rider was asked to sign up to work with
    // nothing having said what the work pays or how jobs reach them. Only while
    // nobody is signed in: a restored session has plainly seen it, and so has
    // anyone who finished it once.
    if (!onboardingComplete && location != Routes.onboarding) {
      return Routes.onboarding;
    }
    return isPublic ? null : Routes.signIn;
  }

  // Someone signed in has no business on the walkthrough or the sign in form.
  // A rider who installed the customer app is not blocked, though: both apps
  // share one identity, and the rider app is where their jobs live.
  if (location == Routes.splash ||
      location == Routes.onboarding ||
      location == Routes.signIn ||
      location == Routes.signUp) {
    return Routes.home;
  }
  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: Routes.splash,
    refreshListenable: _AuthRefresh(ref),
    redirect: (context, state) {
      // Watched rather than read, so completing the walkthrough re-runs this
      // gate and the app moves on by itself.
      final onboardingComplete = ref.watch(onboardingCompleteProvider);
      return spdRouteGuard(
        location: state.matchedLocation,
        profile: ref.read(currentProfileProvider),
        onboardingComplete: onboardingComplete,
      );
    },
    routes: [
      GoRoute(
        path: Routes.splash,
        name: 'splash',
        builder: (context, state) => const SplashPage(),
      ),
      GoRoute(
        path: Routes.onboarding,
        name: 'onboarding',
        // Over the navigation bar rather than inside a tab: first run is not a
        // place in the app, it is the way into it.
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const OnboardingPage(),
      ),
      GoRoute(
        path: Routes.signIn,
        name: 'signIn',
        builder: (context, state) => const SignInPage(),
      ),
      GoRoute(
        path: Routes.signUp,
        name: 'signUp',
        builder: (context, state) => const SignUpPage(),
      ),
      GoRoute(
        path: Routes.confirmCode,
        name: 'confirmCode',
        builder: (context, state) =>
            ConfirmCodePage(email: state.uri.queryParameters['email'] ?? ''),
      ),
      GoRoute(
        path: Routes.forgotPassword,
        name: 'forgotPassword',
        builder: (context, state) => const ForgotPasswordPage(),
      ),
      GoRoute(
        path: Routes.legal,
        name: 'legal',
        builder: (context, state) =>
            ContentPageView(slug: state.uri.queryParameters['slug'] ?? 'terms'),
      ),

      // The four places a rider comes back to.
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.home,
                name: 'home',
                builder: (context, state) => const DashboardPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.jobs,
                name: 'jobs',
                builder: (context, state) => const AvailableJobsPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.earnings,
                name: 'earnings',
                builder: (context, state) => const EarningsPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.settings,
                name: 'settings',
                builder: (context, state) => const SettingsPage(),
              ),
            ],
          ),
        ],
      ),

      // Pushed over the bar. Navigation in particular is a full screen map and
      // must not share the bottom of the screen with anything.
      GoRoute(
        path: '${Routes.navigateJob}/:id',
        name: 'navigateJob',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            NavigateJobPage(pickupId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.apply,
        name: 'apply',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const RiderApplicationPage(),
      ),
      GoRoute(
        path: Routes.notifications,
        name: 'notifications',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const NotificationsPage(),
      ),
      GoRoute(
        path: Routes.reportIssue,
        name: 'reportIssue',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            ReportIssuePage(pickupId: state.uri.queryParameters['pickup']),
      ),
      GoRoute(
        path: Routes.wasteTypes,
        name: 'wasteTypes',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const WasteTypesPage(),
      ),

      // The old jobs path now points at the tab that replaced it.
      GoRoute(
        path: Routes.availableJobs,
        redirect: (context, state) => Routes.jobs,
      ),

      GoRoute(
        path: Routes.designSystem,
        name: 'designSystem',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const DesignSystemPage(app: 'Rider app'),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      backgroundColor: context.spd.background,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(SpdSpacing.s32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('That page does not exist', style: SpdText.headlineSmall),
              const SizedBox(height: SpdSpacing.s16),
              FilledButton(
                onPressed: () => context.go(Routes.home),
                child: const Text('Go home'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
});

/// Bridges Riverpod's profile state to go_router's refresh mechanism.
///
/// go_router re-evaluates `redirect` when this notifies, so signing in or out
/// moves the user without any screen calling go() itself.
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh(this._ref) {
    _subscription = _ref.listen<AsyncValue<SpdUser?>>(
      currentProfileProvider,
      (_, __) => notifyListeners(),
      fireImmediately: true,
    );
  }

  final Ref _ref;
  late final ProviderSubscription<AsyncValue<SpdUser?>> _subscription;

  @override
  void dispose() {
    _subscription.close();
    super.dispose();
  }
}
