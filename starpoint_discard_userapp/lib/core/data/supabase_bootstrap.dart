import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/env.dart';
import '../core/result.dart';

/// Initialises Supabase once per process.
///
/// Sessions persist to secure storage by the client itself, so a returning user
/// is signed in before the first frame and the app never flashes the sign in
/// screen for an already authenticated user.
Future<void> initSupabase() async {
  SpdEnv.assertConfigured();
  await Supabase.initialize(
    url: SpdEnv.supabaseUrl,
    publishableKey: SpdEnv.supabasePublishableKey,
    authOptions: const FlutterAuthClientOptions(
      authFlowType: AuthFlowType.pkce,
    ),
  );
}

/// The initialised Supabase client. Overridden in tests with a fake.
final supabaseClientProvider = Provider<SupabaseClient>(
  (ref) => Supabase.instance.client,
);

/// Emits on every sign in, token refresh and sign out.
final authStateProvider = StreamProvider<AuthState>(
  (ref) => ref.watch(supabaseClientProvider).auth.onAuthStateChange,
);

/// Current user, or null when signed out.
final currentUserProvider = Provider<User?>((ref) {
  ref.watch(authStateProvider);
  return ref.watch(supabaseClientProvider).auth.currentUser;
});

/// Translates transport and Postgres errors into a [Failure] the UI can act on.
///
/// Centralising this is what lets every repository return `Result` without each
/// one re-deriving what a Postgres error code means.
Failure mapSupabaseError(Object error, [StackTrace? stack]) {
  if (error is Failure) return error;

  if (error is AuthApiException) {
    return Failure(
      switch (error.statusCode) {
        '400' || '422' => FailureKind.validation,
        '401' || '403' => FailureKind.unauthorised,
        '429' => FailureKind.rateLimited,
        _ => FailureKind.server,
      },
      _authMessage(error),
      code: error.code,
      cause: error,
    );
  }

  if (error is PostgrestException) {
    // Postgres SQLSTATE codes carry the real meaning; the HTTP status does not
    // distinguish a unique violation from a policy denial.
    final kind = switch (error.code) {
      '23505' => FailureKind.conflict,
      '23503' || '23514' => FailureKind.validation,
      '42501' || 'PGRST301' => FailureKind.forbidden,
      'PGRST116' => FailureKind.notFound,
      _ => FailureKind.server,
    };
    return Failure(
      kind,
      switch (kind) {
        FailureKind.conflict => 'That already exists.',
        FailureKind.forbidden => 'You do not have permission to do that.',
        FailureKind.notFound => 'Not found.',
        FailureKind.validation => error.message,
        _ => 'Something went wrong. Please try again.',
      },
      code: error.code,
      cause: error,
    );
  }

  if (error is FunctionException) {
    // A function that could not be reached at all has status 0, which is a
    // network problem wearing a different exception.
    if (error.status == 0) return const Failure.network();

    // The payment function answers with `{"error": "<a sentence>"}`, written
    // for the customer to read. Anything else gets the generic line: a raw
    // body is not something to put in front of a user.
    final details = error.details;
    final message = details is Map && details['error'] is String
        ? details['error'] as String
        : null;

    return Failure(
      switch (error.status) {
        401 || 403 => FailureKind.unauthorised,
        404 => FailureKind.notFound,
        409 => FailureKind.conflict,
        400 || 422 => FailureKind.validation,
        429 => FailureKind.rateLimited,
        _ => FailureKind.server,
      },
      message ?? 'Something went wrong. Please try again.',
      code: 'function_${error.status}',
      cause: error,
    );
  }

  if (error is StorageException) {
    return Failure(
      FailureKind.server,
      'Upload failed. Please try again.',
      code: error.statusCode,
      cause: error,
    );
  }

  if (error is SocketException || error is HttpException) {
    return const Failure.network();
  }
  if (error is TimeoutException) {
    return const Failure(
      FailureKind.timeout,
      'That took too long. Please try again.',
    );
  }

  // A cast or a missing method is our bug, not the server's. The user still
  // sees the same sentence, because there is nothing useful they can do either
  // way, but shipping it silently is how a parse error in every pickup read
  // came back looking like a backend outage and cost a device session to find.
  if (error is TypeError || error is NoSuchMethodError) {
    assert(() {
      debugPrint(
        'SPD client fault while parsing a response. This is a bug in the app, '
        'not the server: $error\n$stack',
      );
      return true;
    }());
    return Failure(
      FailureKind.unknown,
      'Something went wrong. Please try again.',
      code: 'client_parse',
      cause: error,
    );
  }

  return Failure(
    FailureKind.unknown,
    'Something went wrong. Please try again.',
    cause: error,
  );
}

String _authMessage(AuthApiException error) => switch (error.code) {
  'invalid_credentials' => 'Those details do not match an account.',
  'email_not_confirmed' => 'Confirm your email address to continue.',
  'user_already_exists' => 'An account with those details already exists.',
  'weak_password' => 'Choose a stronger password.',
  'over_request_rate_limit' =>
    'Too many attempts. Wait a moment and try again.',
  'otp_expired' => 'That code has expired. Request a new one.',
  _ => error.message,
};

/// Runs a Supabase call and converts any throw into a [Failure].
///
/// Repositories wrap their calls in this so no raw Supabase exception ever
/// reaches a controller or a widget.
Future<Result<T>> guard<T>(Future<T> Function() operation) async {
  try {
    return Ok(await operation());
  } catch (error, stack) {
    return Err(mapSupabaseError(error, stack));
  }
}
