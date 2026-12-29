import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_userapp/core/core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('Result', () {
    test('ok carries its value and reports success', () {
      const result = Result<int>.ok(42);
      expect(result.isOk, isTrue);
      expect(result.valueOrNull, 42);
      expect(result.failureOrNull, isNull);
    });

    test('failure carries the failure and no value', () {
      const failure = Failure(FailureKind.notFound, 'Nothing here.');
      const result = Result<int>.failure(failure);
      expect(result.isOk, isFalse);
      expect(result.valueOrNull, isNull);
      expect(result.failureOrNull, same(failure));
    });

    test('map transforms an ok value', () {
      const result = Result<int>.ok(3);
      expect(result.map((v) => v * 2).valueOrNull, 6);
    });

    test('map leaves a failure untouched and does not run the transform', () {
      var ran = false;
      const result = Result<int>.failure(
        Failure(FailureKind.network, 'offline'),
      );
      final mapped = result.map((v) {
        ran = true;
        return v * 2;
      });
      expect(ran, isFalse);
      expect(mapped.failureOrNull?.kind, FailureKind.network);
    });

    test('fold picks the branch matching the case', () {
      const ok = Result<int>.ok(1);
      const err = Result<int>.failure(Failure(FailureKind.server, 'boom'));
      expect(ok.fold((v) => 'ok', (f) => 'err'), 'ok');
      expect(err.fold((v) => 'ok', (f) => 'err'), 'err');
    });

    test('exhaustive switch covers both variants without a default', () {
      String describe(Result<int> r) => switch (r) {
        Ok(:final value) => 'ok $value',
        Err(:final failure) => 'err ${failure.kind.name}',
      };
      expect(describe(const Result.ok(7)), 'ok 7');
      expect(
        describe(const Result.failure(Failure(FailureKind.timeout, 'slow'))),
        'err timeout',
      );
    });
  });

  group('Failure.isRetryable', () {
    test('transient kinds are retryable', () {
      for (final kind in [
        FailureKind.network,
        FailureKind.timeout,
        FailureKind.server,
        FailureKind.rateLimited,
      ]) {
        expect(Failure(kind, 'x').isRetryable, isTrue, reason: kind.name);
      }
    });

    test('caller errors are not retryable', () {
      for (final kind in [
        FailureKind.unauthorised,
        FailureKind.forbidden,
        FailureKind.notFound,
        FailureKind.conflict,
        FailureKind.validation,
        FailureKind.unknown,
      ]) {
        expect(Failure(kind, 'x').isRetryable, isFalse, reason: kind.name);
      }
    });
  });

  group('Edge Function errors', () {
    test('the function\'s own sentence is what the customer reads', () {
      // The payment function answers 503 with this while provider keys are
      // absent. A customer seeing a spinner instead is how somebody comes away
      // believing they paid.
      final failure = mapSupabaseError(
        const FunctionsHttpException(
          status: 503,
          details: {
            'error':
                'Payments are not switched on yet. Nothing has been charged.',
            'detail': 'Set PAYMENT_PROVIDER=paystack and PAYSTACK_SECRET_KEY.',
          },
        ),
      );

      expect(
        failure.message,
        'Payments are not switched on yet. Nothing has been charged.',
      );
      expect(failure.kind, FailureKind.server);
      expect(failure.code, 'function_503');
    });

    test('statuses map to kinds the UI already knows how to act on', () {
      for (final (status, kind) in [
        (401, FailureKind.unauthorised),
        (403, FailureKind.unauthorised),
        (404, FailureKind.notFound),
        (409, FailureKind.conflict),
        (400, FailureKind.validation),
        (429, FailureKind.rateLimited),
        (500, FailureKind.server),
      ]) {
        expect(
          mapSupabaseError(FunctionsHttpException(status: status)).kind,
          kind,
          reason: 'status $status',
        );
      }
    });

    test('a body that is not our shape never reaches the user', () {
      for (final details in <Object?>[
        'Internal Server Error',
        {'message': 'boom'},
        {'error': 42},
        null,
      ]) {
        expect(
          mapSupabaseError(
            FunctionsHttpException(status: 500, details: details),
          ).message,
          'Something went wrong. Please try again.',
          reason: '$details',
        );
      }
    });

    test('a function that could not be reached is a network failure', () {
      final failure = mapSupabaseError(const FunctionsFetchException());
      expect(failure.kind, FailureKind.network);
      expect(failure.isRetryable, isTrue);
    });
  });
}
