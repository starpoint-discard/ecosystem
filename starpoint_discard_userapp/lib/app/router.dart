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
import '../features/pickups/presentation/request_pickup_page.dart';
import '../features/profile/presentation/settings_page.dart';
import '../features/support/presentation/support_pages.dart';
import '../features/payments/presentation/event_plan_page.dart';
import '../features/payments/presentation/subscription_page.dart';
import '../features/pickups/presentation/manage_pickups_page.dart';
import '../features/tracking/presentation/track_pickup_page.dart';
import '../features/design_system/presentation/design_system_page.dart';
import '../features/home/presentation/home_page.dart';

/// Route paths, referenced by constant so a rename is a compile error rather
/// than a link that quietly stops working.
abstract final class Routes {
  static const splash = '/';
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
final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: Routes.splash,
    refreshListenable: _AuthRefresh(ref),
    redirect: (context, state) {
      final profile = ref.read(currentProfileProvider);
      final location = state.matchedLocation;

      // Anything reachable before signing in.
      const publicRoutes = {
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

      final user = profile.valueOrNull;
      if (user == null) {
        return isPublic ? null : Routes.signIn;
      }

      // A rider who installed the customer app is not blocked; both apps share
      // one identity, and the rider app is where their jobs live.
      if (location == Routes.splash || location == Routes.signIn || location == Routes.signUp) {
        return Routes.home;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: Routes.splash,
        name: 'splash',
        builder: (context, state) => const SplashPage(),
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
        builder: (context, state) => ConfirmCodePage(
          email: state.uri.queryParameters['email'] ?? '',
        ),
      ),
      GoRoute(
        path: Routes.forgotPassword,
        name: 'forgotPassword',
        builder: (context, state) => const ForgotPasswordPage(),
      ),
      GoRoute(
        path: Routes.legal,
        name: 'legal',
        builder: (context, state) => ContentPageView(
          slug: state.uri.queryParameters['slug'] ?? 'terms',
        ),
      ),
      GoRoute(
        path: Routes.home,
        name: 'home',
        builder: (context, state) => const HomePage(),
      ),
      GoRoute(
        path: Routes.requestPickup,
        name: 'requestPickup',
        builder: (context, state) => const RequestPickupPage(),
      ),
      GoRoute(
        path: Routes.notifications,
        name: 'notifications',
        builder: (context, state) => const NotificationsPage(),
      ),
      GoRoute(
        path: Routes.reportIssue,
        name: 'reportIssue',
        builder: (context, state) => ReportIssuePage(
          pickupId: state.uri.queryParameters['pickup'],
        ),
      ),
      GoRoute(
        path: Routes.wasteTypes,
        name: 'wasteTypes',
        builder: (context, state) => const WasteTypesPage(),
      ),
      GoRoute(
        path: Routes.settings,
        name: 'settings',
        builder: (context, state) => const SettingsPage(),
      ),
      GoRoute(
        path: Routes.subscription,
        name: 'subscription',
        builder: (context, state) => const SubscriptionPage(),
      ),
      GoRoute(
        path: Routes.eventPlan,
        name: 'eventPlan',
        builder: (context, state) => const EventPlanPage(),
      ),
      GoRoute(
        path: Routes.managePickups,
        name: 'managePickups',
        builder: (context, state) => const ManagePickupsPage(),
      ),
      GoRoute(
        path: Routes.requestHistory,
        name: 'requestHistory',
        builder: (context, state) => const ManagePickupsPage(historyMode: true),
      ),
      GoRoute(
        path: '${Routes.trackPickup}/:id',
        name: 'trackPickup',
        builder: (context, state) =>
            TrackPickupPage(pickupId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.designSystem,
        name: 'designSystem',
        builder: (context, state) => const DesignSystemPage(app: 'User app'),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      backgroundColor: SpdColors.background,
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
