import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_userapp/core/core.dart';
import 'package:starpoint_discard_userapp/features/payments/data/payment_repository.dart';
import 'package:starpoint_discard_userapp/features/payments/domain/payment_models.dart';
import 'package:starpoint_discard_userapp/features/payments/presentation/subscription_page.dart';

/// Choosing a subscription plan must stay reversible until it is paid for.
///
/// Tapping a plan calls `subscribe`, which deliberately creates the row as
/// `past_due`: entitlement starts when the money lands, not when the button is
/// tapped. The page then treated any live row as a commitment and disabled
/// every plan card, while rendering the cancel action only when the status was
/// *not* past due. So a user who picked the wrong plan and did not pay was
/// stuck: no way to change, no way to cancel, and it survived a restart.
///
/// The database always allowed the way out. `cancel_subscription` has no status
/// guard, and `subscribe` refuses only over an `active` subscription. This was
/// a UI dead end on top of a backend that was fine.
SubscriptionPlan _plan(String id, String name, {double price = 160}) =>
    SubscriptionPlan(
      id: id,
      slug: name.toLowerCase().replaceAll(' ', '-'),
      name: name,
      description: 'Collection cover for a month.',
      price: price,
      billingInterval: 'month',
      pickupsIncluded: 8,
    );

Subscription _subscription(String planId, SubscriptionStatus status) =>
    Subscription(
      id: 'sub-1',
      planId: planId,
      status: status,
      price: 160,
      pickupsIncluded: 8,
      pickupsUsed: 0,
      currentPeriodEnd: DateTime.now().add(const Duration(days: 30)),
      planName: 'SPD Standard',
    );

final _plans = [
  _plan('plan-basic', 'SPD Basic', price: 90),
  _plan('plan-standard', 'SPD Standard'),
  _plan('plan-premium', 'SPD Premium', price: 240),
];

/// A tall surface so every plan card is built.
///
/// A ListView only builds what is near the viewport, so at the default 800px
/// test height the third plan is absent from the tree and an assertion about
/// "every plan" would silently only cover two.
Future<void> _pump(WidgetTester tester, Subscription? current) async {
  tester.view.physicalSize = const Size(1080, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        plansProvider.overrideWith((ref) async => _plans),
        mySubscriptionProvider.overrideWith((ref) async => current),
      ],
      child: MaterialApp(theme: SpdTheme.dark, home: const SubscriptionPage()),
    ),
  );
  // Two frames: one for the provider futures, one for the list.
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('every plan is choosable when there is no subscription', (
    tester,
  ) async {
    await _pump(tester, null);

    for (final id in ['plan-basic', 'plan-standard', 'plan-premium']) {
      final button = tester.widget<SpdPrimaryButton>(
        find.byKey(ValueKey('choose-$id')),
      );
      expect(button.onPressed, isNotNull, reason: '$id should be choosable');
    }
  });

  testWidgets('an unpaid plan leaves the other plans choosable', (
    tester,
  ) async {
    // The regression. Before the fix every card here was disabled, which is
    // what made the wrong choice permanent.
    await _pump(
      tester,
      _subscription('plan-standard', SubscriptionStatus.pastDue),
    );

    // Basic and Premium stay live; only the one already selected is inert.
    for (final id in ['plan-basic', 'plan-premium']) {
      expect(
        tester
            .widget<SpdPrimaryButton>(find.byKey(ValueKey('choose-$id')))
            .onPressed,
        isNotNull,
        reason: '$id must stay choosable while nothing is paid for',
      );
    }
    expect(
      tester
          .widget<SpdPrimaryButton>(
            find.byKey(const ValueKey('choose-plan-standard')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('the unpaid plan says so rather than claiming to be current', (
    tester,
  ) async {
    await _pump(
      tester,
      _subscription('plan-standard', SubscriptionStatus.pastDue),
    );

    expect(find.text('Selected, not paid'), findsOneWidget);
    expect(find.text('Your current plan'), findsNothing);
  });

  testWidgets('an unpaid plan can be discarded from the card', (tester) async {
    await _pump(
      tester,
      _subscription('plan-standard', SubscriptionStatus.pastDue),
    );

    // This was rendered only when the status was NOT past due, so it was
    // missing from the one state that needed it.
    expect(find.text('Discard'), findsOneWidget);
    expect(find.textContaining('Pick another below'), findsOneWidget);
  });

  testWidgets('a paid plan does lock the others, which is correct', (
    tester,
  ) async {
    await _pump(
      tester,
      _subscription('plan-standard', SubscriptionStatus.active),
    );

    // The database refuses to subscribe over an active plan, so offering it
    // would only produce an error.
    for (final id in ['plan-basic', 'plan-standard', 'plan-premium']) {
      expect(
        tester
            .widget<SpdPrimaryButton>(find.byKey(ValueKey('choose-$id')))
            .onPressed,
        isNull,
        reason: '$id must be locked while a plan is paid for',
      );
    }
    expect(find.text('Your current plan'), findsOneWidget);
  });

  testWidgets('a paid plan offers cancel, not discard', (tester) async {
    await _pump(
      tester,
      _subscription('plan-standard', SubscriptionStatus.active),
    );

    expect(find.text('Cancel subscription'), findsOneWidget);
    expect(find.text('Discard'), findsNothing);
  });

  testWidgets('switching plans asks first, since it drops the pending one', (
    tester,
  ) async {
    await _pump(
      tester,
      _subscription('plan-standard', SubscriptionStatus.pastDue),
    );

    // Tap Basic, which is a different plan from the pending Standard.
    await tester.tap(find.byKey(const ValueKey('choose-plan-basic')));
    await tester.pumpAndSettle();

    expect(find.text('Switch to SPD Basic?'), findsOneWidget);
    expect(find.textContaining('nothing has been charged'), findsOneWidget);
  });
}
