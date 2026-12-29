import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/core.dart';
import '../features/auth/presentation/confirm_code_page.dart';
import '../features/onboarding/data/onboarding_store.dart';
import '../features/onboarding/presentation/onboarding_page.dart';
import '../features/auth/presentation/forgot_password_page.dart';
import '../features/auth/presentation/sign_in_page.dart';
import '../features/auth/presentation/sign_up_page.dart';
import '../features/auth/presentation/splash_page.dart';
import '../features/content/presentation/content_page_view.dart';
import '../features/pickups/presentation/request_pickup_page.dart';
import '../features/profile/presentation/settings_page.dart';
import '../features/support/presentation/support_pages.dart';
import '../features/payments/presentation/event_plan_page.dart';
import '../features/payments/presentation/subscription_page.dart';
import '../features/tracking/presentation/track_pickup_page.dart';
import '../features/design_system/presentation/design_system_page.dart';
import '../features/home/presentation/dashboard_page.dart';
import '../features/pickups/presentation/pickups_page.dart';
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
  static const requestPickup = '/request-pickup';
  static const notifications = '/notifications';
  static const reportIssue = '/report-issue';
  static const wasteTypes = '/waste-types';
  static const settings = '/settings';
  static const subscription = '/subscription';
  static const eventPlan = '/event-plan';

  /// The Pickups tab. Active and history are two views of one screen rather
  /// than two routes, which is what they always were underneath.
  static const pickups = '/pickups';

  /// Kept so existing links and any notification already sent still resolve.
  static const managePickups = '/manage-pickups';
  static const requestHistory = '/request-history';
  static const trackPickup = '/track';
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
/// Named so routes can opt out of the tab shell: anything given this key as its
/// `parentNavigatorKey` is pushed over the navigation bar instead of inside a
/// tab. That is the difference between a detail screen that covers the app and
/// one that appears trapped in a tab with a bar drawn across it.
final _rootNavigatorKey = GlobalKey<NavigatorState>();

/// Where the app should be, given auth state and whether onboarding is done.
///
/// Extracted from the router as a pure function for two reasons. It is the only
/// place in either app that decides what a signed out person may see, so it is
/// worth testing exhaustively rather than through a widget tree; and rendering
/// the real sign in page in a test would need Supabase initialised, which
/// proves nothing about routing.
///
/// Returning null means "the requested location is fine".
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
    // First run goes through the walkthrough before the sign in form, which
    // otherwise asks someone to create an account before anything has said what
    // for. Only while nobody is signed in: a restored session has plainly seen
    // it, and so has anyone who finished it once.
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

      // The four places a customer comes back to. Each branch keeps its own
      // navigation stack, so switching tabs does not lose where you were.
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
                path: Routes.pickups,
                name: 'pickups',
                builder: (context, state) => PickupsPage(
                  // Deep links can open straight onto history, which is what
                  // the old separate route effectively did.
                  showHistory: state.uri.queryParameters['view'] == 'history',
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.notifications,
                name: 'notifications',
                builder: (context, state) => const NotificationsPage(),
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

      // Everything below covers the navigation bar. These are flows and detail
      // screens: places you finish and leave, rather than return to.
      GoRoute(
        path: Routes.requestPickup,
        name: 'requestPickup',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const RequestPickupPage(),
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
      GoRoute(
        path: Routes.subscription,
        name: 'subscription',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const SubscriptionPage(),
      ),
      GoRoute(
        path: Routes.eventPlan,
        name: 'eventPlan',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const EventPlanPage(),
      ),
      GoRoute(
        path: '${Routes.trackPickup}/:id',
        name: 'trackPickup',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            TrackPickupPage(pickupId: state.pathParameters['id']!),
      ),

      // The two old pickup paths now point at the one tab that replaced them.
      // Redirecting rather than deleting means a link already sent to someone
      // still lands somewhere sensible.
      GoRoute(
        path: Routes.managePickups,
        redirect: (context, state) => Routes.pickups,
      ),
      GoRoute(
        path: Routes.requestHistory,
        redirect: (context, state) => '${Routes.pickups}?view=history',
      ),

      GoRoute(
        path: Routes.designSystem,
        name: 'designSystem',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const DesignSystemPage(app: 'User app'),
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
