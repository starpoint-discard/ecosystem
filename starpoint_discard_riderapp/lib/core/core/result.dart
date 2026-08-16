/// Outcome of an operation that can fail in a way the UI must handle.
///
/// Dart 3 sealed classes plus exhaustive switches give the same guarantees as an
/// Either type without pulling in a functional programming dependency, and the
/// call sites read as plain Dart.
sealed class Result<T> {
  const Result();

  const factory Result.ok(T value) = Ok<T>;
  const factory Result.failure(Failure failure) = Err<T>;

  bool get isOk => this is Ok<T>;

  /// The value, or null when this is a failure.
  T? get valueOrNull => switch (this) {
        Ok(:final value) => value,
        Err() => null,
      };

  Failure? get failureOrNull => switch (this) {
        Ok() => null,
        Err(:final failure) => failure,
      };

  Result<R> map<R>(R Function(T value) transform) => switch (this) {
        Ok(:final value) => Ok(transform(value)),
        Err(:final failure) => Err(failure),
      };

  R fold<R>(R Function(T value) onOk, R Function(Failure failure) onError) => switch (this) {
        Ok(:final value) => onOk(value),
        Err(:final failure) => onError(failure),
      };
}

final class Ok<T> extends Result<T> {
  const Ok(this.value);
  final T value;
}

final class Err<T> extends Result<T> {
  const Err(this.failure);
  final Failure failure;
}

/// Why an operation failed, in terms the UI can act on.
///
/// The kind drives behaviour (retry, re-authenticate, show a field error) while
/// [message] is what the user reads, so presentation never parses error strings.
enum FailureKind {
  network,
  timeout,
  unauthorised,
  forbidden,
  notFound,
  conflict,
  validation,
  rateLimited,
  server,
  unknown,
}

class Failure implements Exception {
  const Failure(
    this.kind,
    this.message, {
    this.code,
    this.fieldErrors = const {},
    this.cause,
  });

  final FailureKind kind;

  /// Safe to show to a user as written.
  final String message;

  /// Backend error code, kept for logging and for mapping specific cases.
  final String? code;

  /// Field name to error message, for form level display.
  final Map<String, String> fieldErrors;

  final Object? cause;

  /// Whether retrying the same call could plausibly succeed.
  bool get isRetryable => switch (kind) {
        FailureKind.network || FailureKind.timeout || FailureKind.server => true,
        FailureKind.rateLimited => true,
        _ => false,
      };

  const Failure.network([this.message = 'No connection. Check your network and try again.'])
      : kind = FailureKind.network,
        code = null,
        fieldErrors = const {},
        cause = null;

  const Failure.unknown([this.message = 'Something went wrong. Please try again.'])
      : kind = FailureKind.unknown,
        code = null,
        fieldErrors = const {},
        cause = null;

  @override
  String toString() => 'Failure(${kind.name}${code == null ? '' : ', $code'}): $message';
}
