import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starpoint_discard_riderapp/app/router.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';
import 'package:starpoint_discard_riderapp/features/auth/presentation/sign_in_page.dart';
import 'package:starpoint_discard_riderapp/features/auth/presentation/sign_up_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The two auth screens, pumped for real on the smallest phone this service
/// sells to, at the largest text scale the app allows.
///
/// These screens had no widget tests of their own: `auth_layout_test.dart`
/// pumps the scaffold with a synthetic child, so nothing covered the forms that
/// actually sit in it. Everything asserted here is a thing that was broken or
/// nearly broken by the redesign: a heading in `SpdText.display` wrapped at
/// this size, the primary button shrinks to its label without an explicit
/// width, and the consent deep links are easy to lose when a form is restructured.
const _screen = Size(320, 560);
const _textScale = 1.3;

/// Stands in for a destination, and reports the query it was pushed with so a
/// deep link can be asserted rather than assumed.
class _StubPage extends StatelessWidget {
  const _StubPage(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final slug = GoRouterState.of(context).uri.queryParameters['slug'];
    return Scaffold(
      body: Center(child: Text(slug == null ? name : '$name:$slug')),
    );
  }
}

/// Loads the real type ramp into the test binding.
///
/// Without this every glyph is a synthetic box from the test font, which is far
/// wider than Inter: 'Or continue with' alone then measures 333dp against the
/// 272dp this screen has, and SpdOrDivider's unflexed label overflows in the
/// test while fitting comfortably on device. Measuring a 320dp layout against a
/// font the app does not ship would be measuring nothing.
Future<void> _loadRealFonts() async {
  const families = {
    'Inter': 'assets/fonts/Inter-Variable.ttf',
    'Poppins': 'assets/fonts/Poppins-Bold.ttf',
  };
  for (final family in families.entries) {
    final bytes = File(family.value).readAsBytesSync();
    final loader = FontLoader(family.key)
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

Future<void> _pump(WidgetTester tester, {required String location}) async {
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1;
  // Set on the dispatcher, not in a MediaQuery above MaterialApp: MaterialApp
  // builds its own MediaQuery from the view and would overwrite that.
  tester.platformDispatcher.textScaleFactorTestValue = _textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();

  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(path: Routes.signIn, builder: (_, _) => const SignInPage()),
      GoRoute(path: Routes.signUp, builder: (_, _) => const SignUpPage()),
      GoRoute(path: Routes.legal, builder: (_, _) => const _StubPage('legal')),
      GoRoute(
        path: Routes.forgotPassword,
        builder: (_, _) => const _StubPage('forgot'),
      ),
      GoRoute(
        path: Routes.confirmCode,
        builder: (_, _) => const _StubPage('code'),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localCacheProvider.overrideWithValue(LocalCache(preferences)),
        // Never called: these tests exercise layout and local state, and every
        // path that would reach the network is either not tapped or gated off.
        // Auto refresh is off because it arms a periodic timer the moment the
        // client is built, and the test binding fails any test that leaves one
        // pending.
        supabaseClientProvider.overrideWithValue(
          SupabaseClient(
            'https://stub.invalid',
            'stub-publishable-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
        ),
      ],
      child: MaterialApp.router(theme: SpdTheme.dark, routerConfig: router),
    ),
  );
  // SpdFadeIn translates its child for 260ms, so a tap straight after the first
  // frame can land beside the target rather than on it.
  await tester.pumpAndSettle();
}

TextField _passwordField(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField).last);

FilledButton _primary(WidgetTester tester) => tester.widget<FilledButton>(
  find.descendant(
    of: find.byType(SpdPrimaryButton),
    matching: find.byType(FilledButton),
  ),
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadRealFonts();
  });

  group('SignInPage at 320dp and a 1.3 text scale', () {
    testWidgets('renders without an overflow or any other exception', (
      tester,
    ) async {
      await _pump(tester, location: Routes.signIn);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps the strings the rest of the suite looks for', (
      tester,
    ) async {
      // Both are rendered as real text rather than through SpdFittedLabel's
      // FittedBox on the heading, so find.text still matches them at size.
      await _pump(tester, location: Routes.signIn);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Sign In'), findsOneWidget);
    });

    testWidgets('the greeting is headlineLarge, not display', (tester) async {
      // Asserted as a style rather than as a line count, because the widget
      // test font is not Inter: every glyph is a synthetic box, so a line count
      // measured here would say nothing about how the shipped heading fits.
      // The fit was measured against Inter: display is 40px and needs about
      // 310dp at this scale, against the 272dp a 320dp screen has.
      await _pump(tester, location: Routes.signIn);
      final style = tester.widget<Text>(find.text('Welcome back')).style!;
      expect(style.fontSize, SpdText.headlineLarge.fontSize);
      expect(style.fontWeight, SpdText.headlineLarge.fontWeight);
    });

    testWidgets('the show/hide toggle flips obscurity', (tester) async {
      await _pump(tester, location: Routes.signIn);
      expect(_passwordField(tester).obscureText, isTrue);

      await tester.tap(find.byTooltip('Show password'));
      await tester.pumpAndSettle();
      expect(_passwordField(tester).obscureText, isFalse);

      await tester.tap(find.byTooltip('Hide password'));
      await tester.pumpAndSettle();
      expect(_passwordField(tester).obscureText, isTrue);
    });

    testWidgets('the primary action is reachable, full width and unclipped', (
      tester,
    ) async {
      await _pump(tester, location: Routes.signIn);
      await tester.ensureVisible(find.byType(SpdPrimaryButton));
      await tester.pumpAndSettle();

      final button = tester.getRect(find.byType(SpdPrimaryButton));
      final page = tester.getRect(find.byType(SpdAuthScaffold));
      expect(button.top, greaterThanOrEqualTo(page.top));
      expect(button.bottom, lessThanOrEqualTo(page.bottom));
      expect(button.height, 62);
      // The card's inner width at this size, give or take the hairline. A
      // start-aligned Column hands loose constraints down, so a button without
      // an explicit width collapses to about the width of the word "Sign In".
      expect(button.width, greaterThan(200));
    });

    testWidgets('forgot password still pushes its route', (tester) async {
      await _pump(tester, location: Routes.signIn);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      expect(find.text('forgot'), findsOneWidget);
    });

    testWidgets('the footer still pushes sign up', (tester) async {
      await _pump(tester, location: Routes.signIn);
      await tester.ensureVisible(find.text('Sign Up'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign Up'));
      await tester.pumpAndSettle();
      expect(find.text('Create your account'), findsOneWidget);
    });

    testWidgets('says plainly that Google is not available', (tester) async {
      // A Tooltip is invisible to a touch user, so the dimmed button alone told
      // nobody anything.
      await _pump(tester, location: Routes.signIn);
      expect(
        find.text('Not available yet. Use your email and password.'),
        findsOneWidget,
      );
    });
  });

  group('SignUpPage at 320dp and a 1.3 text scale', () {
    testWidgets('renders without an overflow or any other exception', (
      tester,
    ) async {
      await _pump(tester, location: Routes.signUp);
      expect(tester.takeException(), isNull);
      expect(find.text('Create your account'), findsOneWidget);
    });

    testWidgets('the heading is headlineLarge, not display', (tester) async {
      // This one is long enough to wrap at a large scale even at 30px, and it
      // is allowed to: it is prose in a plain Text with no maxLines. What must
      // not come back is display, which wrapped at every scale here.
      await _pump(tester, location: Routes.signUp);
      final style = tester
          .widget<Text>(find.text('Create your account'))
          .style!;
      expect(style.fontSize, SpdText.headlineLarge.fontSize);
      expect(style.fontWeight, SpdText.headlineLarge.fontWeight);
    });

    testWidgets('the show/hide toggle flips obscurity', (tester) async {
      await _pump(tester, location: Routes.signUp);
      await tester.ensureVisible(find.byTooltip('Show password'));
      await tester.pumpAndSettle();
      expect(_passwordField(tester).obscureText, isTrue);

      await tester.tap(find.byTooltip('Show password'));
      await tester.pumpAndSettle();
      expect(_passwordField(tester).obscureText, isFalse);
    });

    testWidgets('both consent toggles are present and gate the action', (
      tester,
    ) async {
      await _pump(tester, location: Routes.signUp);
      expect(find.byType(SpdToggleRow), findsNWidgets(2));
      expect(find.byType(Switch), findsNWidgets(2));

      // The toggles must genuinely gate rather than warn, which is what the
      // line above the button says out loud.
      expect(find.text('Accept both to continue.'), findsOneWidget);
      expect(_primary(tester).onPressed, isNull);

      await tester.ensureVisible(find.byType(Switch).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(
        _primary(tester).onPressed,
        isNull,
        reason: 'one acceptance is not both',
      );

      await tester.tap(find.byType(Switch).last);
      await tester.pumpAndSettle();
      expect(_primary(tester).onPressed, isNotNull);
      expect(find.text('Accept both to continue.'), findsNothing);
    });

    testWidgets('each consent label deep links to its own page', (
      tester,
    ) async {
      await _pump(tester, location: Routes.signUp);
      await tester.ensureVisible(find.text('Accept Legal and Terms'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accept Legal and Terms'));
      await tester.pumpAndSettle();
      expect(find.text('legal:terms'), findsOneWidget);

      await _pump(tester, location: Routes.signUp);
      await tester.ensureVisible(find.text('Security and Privacy Policy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Security and Privacy Policy'));
      await tester.pumpAndSettle();
      expect(find.text('legal:privacy'), findsOneWidget);
    });

    testWidgets('the requirement strip names every rule the validator has', (
      tester,
    ) async {
      await _pump(tester, location: Routes.signUp);
      for (final label in [
        '8 characters',
        'lower case',
        'UPPER CASE',
        'a number',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }

      // Typing a password that satisfies all four must not leave a rule
      // unticked, which is the only way the strip could mislead.
      await tester.ensureVisible(find.byType(TextField).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Password1');
      await tester.pumpAndSettle();
      expect(
        find.byIcon(Icons.check_rounded),
        findsNWidgets(4),
        reason: 'all four rules are met by "Password1"',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the primary action is reachable, full width and unclipped', (
      tester,
    ) async {
      await _pump(tester, location: Routes.signUp);
      await tester.ensureVisible(find.byType(SpdPrimaryButton));
      await tester.pumpAndSettle();

      final button = tester.getRect(find.byType(SpdPrimaryButton));
      final page = tester.getRect(find.byType(SpdAuthScaffold));
      expect(button.top, greaterThanOrEqualTo(page.top));
      expect(button.bottom, lessThanOrEqualTo(page.bottom));
      expect(button.height, 62);
      expect(button.width, greaterThan(200));
    });

    testWidgets('the phone field takes digits only and keeps its prefix', (
      tester,
    ) async {
      await _pump(tester, location: Routes.signUp);
      final phone = find.byType(TextField).at(2);
      await tester.ensureVisible(phone);
      await tester.pumpAndSettle();

      // The prefix draws the country code, so the field itself must not be
      // given one: GhanaPhone.normalise reads a bare national number.
      expect(find.text('+233'), findsOneWidget);

      await tester.enterText(phone, '054-749-9601xyz');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(phone).controller!.text, '0547499601');
    });
  });

  group('the two apps stay a pair', () {
    // Nothing in CI protects this, and the whole point of the shared design is
    // that a change made to one screen is made to both. One line of copy per
    // file is the only difference either page is allowed.
    const paths = [
      'lib/features/auth/presentation/sign_in_page.dart',
      'lib/features/auth/presentation/sign_up_page.dart',
    ];
    const sibling = '../starpoint_discard_userapp/';

    for (final path in paths) {
      test('$path differs from the user app by exactly one line', () {
        final mine = File(path);
        final theirs = File('$sibling$path');
        expect(mine.existsSync(), isTrue, reason: path);
        expect(theirs.existsSync(), isTrue, reason: '$sibling$path');

        final a = mine.readAsLinesSync();
        final b = theirs.readAsLinesSync();
        expect(a.length, b.length, reason: 'the files have drifted in length');

        final differing = <int>[];
        for (var i = 0; i < a.length; i++) {
          if (a[i] != b[i]) differing.add(i + 1);
        }
        expect(differing.length, 1, reason: 'lines differing: $differing');
      });
    }
  });
}
