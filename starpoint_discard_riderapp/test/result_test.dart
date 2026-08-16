import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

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
}
