// What the two auth screens have to keep doing, as opposed to how they look.
//
// `auth_redesign_test.dart` covers the layout the redesign introduced. This
// covers the behaviour the redesign had to carry through it: the controller
// call and its loading and disabled states, validation surfacing under the
// right field, autofill hints, the keyboard's next and done actions, the
// show/hide tooltip, and the phone field still handing the validator a number
// it accepts when the value arrives in international form, which is what
// autofill supplies.

import 'dart:async';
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

const _screen = Size(320, 560);
const _textScale = 1.3;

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

/// Never completes, so isSubmitting stays true and the disabled state shows.
class _HangingRepo extends AuthRepository {
  _HangingRepo(super.client);
  @override
  Future<Result<void>> signIn({
    required String email,
    required String password,
  }) => Completer<Result<void>>().future;
  @override
  Future<Result<void>> signUp({
    required String email,
    required String password,
    required String fullName,
    String? phone,
  }) => Completer<Result<void>>().future;
}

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

Future<void> _pump(
  WidgetTester tester, {
  required String location,
  bool hangingRepo = false,
}) async {
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1;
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

  final client = SupabaseClient(
    'https://stub.invalid',
    'stub-publishable-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localCacheProvider.overrideWithValue(LocalCache(preferences)),
        supabaseClientProvider.overrideWithValue(client),
        if (hangingRepo)
          authRepositoryProvider.overrideWithValue(_HangingRepo(client)),
      ],
      child: MaterialApp.router(theme: SpdTheme.dark, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _byLabel(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
  matching: find.byType(TextField),
);

TextField _field(WidgetTester tester, String label) =>
    tester.widget<TextField>(_byLabel(label));

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadRealFonts();
  });

  group('sign in behaviour', () {
    testWidgets('autofill hints and input actions survive', (tester) async {
      await _pump(tester, location: Routes.signIn);
      final email = _field(tester, 'Email');
      final password = _field(tester, 'Password');
      expect(email.autofillHints, contains(AutofillHints.email));
      expect(email.textInputAction, TextInputAction.next);
      expect(password.autofillHints, contains(AutofillHints.password));
      expect(password.textInputAction, TextInputAction.done);
      expect(password.obscureText, isTrue);
      expect(find.byType(AutofillGroup), findsOneWidget);
    });

    testWidgets('tooltip changes with the toggle', (tester) async {
      await _pump(tester, location: Routes.signIn);
      expect(find.byTooltip('Show password'), findsOneWidget);
      await tester.tap(find.byTooltip('Show password'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Hide password'), findsOneWidget);
    });

    testWidgets('empty submit surfaces per field errors', (tester) async {
      await _pump(tester, location: Routes.signIn);
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pumpAndSettle();
      expect(find.text('Enter your email'), findsOneWidget);
      expect(find.text('Enter your password'), findsOneWidget);
    });

    testWidgets('submitting disables the form and spins', (tester) async {
      await _pump(tester, location: Routes.signIn, hangingRepo: true);
      await tester.enterText(_byLabel('Email'), 'a@b.com');
      await tester.enterText(_byLabel('Password'), 'Passw0rdX');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(_field(tester, 'Email').enabled, isFalse);
      final forgot = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Forgot password?'),
      );
      expect(forgot.onPressed, isNull);
    });

    testWidgets('submits from the keyboard done action', (tester) async {
      await _pump(tester, location: Routes.signIn);
      await tester.enterText(_byLabel('Email'), 'nope');
      await tester.enterText(_byLabel('Password'), 'x');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('That email does not look right'), findsOneWidget);
    });

    testWidgets('next moves focus from email to password', (tester) async {
      await _pump(tester, location: Routes.signIn);
      await tester.tap(_byLabel('Email'));
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      final password = tester.element(_byLabel('Password').last);
      expect(
        (password.widget as TextField).focusNode?.hasFocus ??
            FocusScope.of(password).hasFocus,
        isTrue,
      );
      await tester.enterText(_byLabel('Password').last, 'typed');
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(_byLabel('Password').last).controller!.text,
        'typed',
      );
      expect(
        tester.widget<TextField>(_byLabel('Email').first).controller!.text,
        isEmpty,
      );
    });

    testWidgets('keyboard up: the form still scrolls to the button', (
      tester,
    ) async {
      await _pump(tester, location: Routes.signIn);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.dragUntilVisible(
        find.widgetWithText(FilledButton, 'Sign In'),
        find.byType(SingleChildScrollView),
        const Offset(0, -60),
      );
      expect(find.widgetWithText(FilledButton, 'Sign In'), findsOneWidget);
    });
  });

  group('sign up behaviour', () {
    testWidgets('phone keeps an international number usable', (tester) async {
      await _pump(tester, location: Routes.signUp);
      for (final typed in [
        '+233547499601',
        '00233547499601',
        '+233 54 749 9601',
        '0547499601',
        '054 749 9601',
        '547499601',
      ]) {
        await tester.enterText(_byLabel('Phone Number'), typed);
        await tester.pumpAndSettle();
        final text = _field(tester, 'Phone Number').controller!.text;
        expect(
          GhanaPhone.normalise(text),
          '+233547499601',
          reason: 'typed "$typed", field left "$text" in the controller',
        );
      }
      // 0233XXXXXX is a real local number that starts with 233 and must not
      // lose those digits to country code stripping.
      await tester.enterText(_byLabel('Phone Number'), '0233456789');
      await tester.pumpAndSettle();
      expect(
        GhanaPhone.normalise(_field(tester, 'Phone Number').controller!.text),
        '+233233456789',
      );
      // Still refuses letters, and still will not grow past a national number.
      await tester.enterText(_byLabel('Phone Number'), 'abc054749960199');
      await tester.pumpAndSettle();
      expect(_field(tester, 'Phone Number').controller!.text, '0547499601');
    });

    testWidgets('invalid phone error lands under the phone field', (
      tester,
    ) async {
      await _pump(tester, location: Routes.signUp);
      await tester.enterText(_byLabel('Username'), 'Mike');
      await tester.enterText(_byLabel('Email'), 'a@b.com');
      await tester.enterText(_byLabel('Phone Number'), '12');
      await tester.enterText(_byLabel('Password'), 'Passw0rdX');
      await tester.pumpAndSettle();
      for (var i = 0; i < find.byType(Switch).evaluate().length; i++) {
        await tester.ensureVisible(find.byType(Switch).at(i));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(Switch).at(i));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign Up'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign Up'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a Ghana number, for example 054 749 9601'),
        findsOneWidget,
      );
    });

    testWidgets('autofill hints and actions survive', (tester) async {
      await _pump(tester, location: Routes.signUp);
      expect(
        _field(tester, 'Email').autofillHints,
        contains(AutofillHints.email),
      );
      expect(
        _field(tester, 'Password').autofillHints,
        contains(AutofillHints.newPassword),
      );
      expect(
        _field(tester, 'Phone Number').autofillHints,
        contains(AutofillHints.telephoneNumber),
      );
      expect(find.byType(AutofillGroup), findsOneWidget);
    });

    testWidgets('keyboard up: no overflow and the button is reachable', (
      tester,
    ) async {
      await _pump(tester, location: Routes.signUp);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign Up'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the route back to sign in is the back button, and it pops', (
      tester,
    ) async {
      // Sign up has no footer link of its own and never had one, so the back
      // button carries the return leg. Sign up is only ever pushed from sign
      // in, so there is always something to pop.
      await _pump(tester, location: Routes.signIn);
      await tester.ensureVisible(find.text('Sign Up'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign Up'));
      await tester.pumpAndSettle();
      expect(find.text('Create your account'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('the Google button still says so when tapped', (tester) async {
      await _pump(tester, location: Routes.signUp);
      await tester.ensureVisible(find.byType(SpdSocialButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SpdSocialButton));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Google sign up is not enabled yet. Use your email and password.',
        ),
        findsOneWidget,
      );
    });
  });
}
