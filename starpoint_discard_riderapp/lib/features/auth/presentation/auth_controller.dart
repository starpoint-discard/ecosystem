import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/core.dart';

/// What an auth screen is currently doing.
///
/// A single sealed-ish state rather than three booleans, so a screen cannot
/// render "loading" and "error" at the same time, and so the submit button has
/// exactly one thing to read.
class AuthUiState {
  const AuthUiState({
    this.isSubmitting = false,
    this.error,
    this.fieldErrors = const {},
    this.pendingEmail,
    this.justSent = false,
  });

  final bool isSubmitting;

  /// Message safe to show the user as written.
  final String? error;

  /// Field name to message, for inline validation.
  final Map<String, String> fieldErrors;

  /// The address a confirmation code was sent to, carried into the code screen.
  final String? pendingEmail;

  /// Set after a successful resend, so the countdown can restart.
  final bool justSent;

  bool get hasError => error != null || fieldErrors.isNotEmpty;

  AuthUiState copyWith({
    bool? isSubmitting,
    String? error,
    Map<String, String>? fieldErrors,
    String? pendingEmail,
    bool? justSent,
    bool clearError = false,
  }) => AuthUiState(
    isSubmitting: isSubmitting ?? this.isSubmitting,
    error: clearError ? null : (error ?? this.error),
    fieldErrors: clearError ? const {} : (fieldErrors ?? this.fieldErrors),
    pendingEmail: pendingEmail ?? this.pendingEmail,
    justSent: justSent ?? this.justSent,
  );
}

class AuthController extends StateNotifier<AuthUiState> {
  AuthController(this._repository, this._cache) : super(const AuthUiState());

  final AuthRepository _repository;
  final LocalCache _cache;

  /// Runs an auth call, mapping the outcome onto the UI state.
  ///
  /// Every action funnels through here so no screen has to remember to clear
  /// the spinner on the failure path, which is the usual way a form gets stuck.
  Future<bool> _run(Future<Result<void>> Function() action) async {
    state = state.copyWith(isSubmitting: true, clearError: true);
    final result = await action();
    return switch (result) {
      Ok() => _succeed(),
      Err(:final failure) => _fail(failure),
    };
  }

  bool _succeed() {
    state = state.copyWith(isSubmitting: false, clearError: true);
    return true;
  }

  bool _fail(Failure failure) {
    state = state.copyWith(
      isSubmitting: false,
      error: failure.message,
      fieldErrors: failure.fieldErrors,
    );
    return false;
  }

  Future<bool> signIn({required String email, required String password}) {
    final errors = <String, String>{};
    final emailError = AuthValidators.email(email);
    if (emailError != null) errors['email'] = emailError;
    if (password.isEmpty) errors['password'] = 'Enter your password';
    if (errors.isNotEmpty) {
      state = state.copyWith(isSubmitting: false, fieldErrors: errors);
      return Future.value(false);
    }
    return _run(() => _repository.signIn(email: email, password: password));
  }

  Future<bool> signUp({
    required String fullName,
    required String email,
    required String password,
    required String phone,
    required bool acceptedTerms,
    required bool acceptedPrivacy,
  }) async {
    final errors = <String, String>{};
    final nameError = AuthValidators.username(fullName);
    if (nameError != null) errors['fullName'] = nameError;
    final emailError = AuthValidators.email(email);
    if (emailError != null) errors['email'] = emailError;
    final phoneError = AuthValidators.phone(phone);
    if (phoneError != null) errors['phone'] = phoneError;
    final passwordError = AuthValidators.password(password);
    if (passwordError != null) errors['password'] = passwordError;

    if (errors.isNotEmpty) {
      state = state.copyWith(isSubmitting: false, fieldErrors: errors);
      return false;
    }
    if (!acceptedTerms || !acceptedPrivacy) {
      state = state.copyWith(
        isSubmitting: false,
        error: 'Accept the terms and the privacy policy to continue.',
      );
      return false;
    }

    final ok = await _run(
      () => _repository.signUp(
        email: email,
        password: password,
        fullName: fullName,
        phone: phone,
      ),
    );
    // The code screen needs to know where the code went.
    if (ok) state = state.copyWith(pendingEmail: email.trim());
    return ok;
  }

  Future<bool> verifySignUpCode({required String email, required String code}) {
    final codeError = AuthValidators.code(
      code,
      length: AuthRepository.codeLength,
    );
    if (codeError != null) {
      state = state.copyWith(
        isSubmitting: false,
        fieldErrors: {'code': codeError},
      );
      return Future.value(false);
    }
    return _run(() => _repository.verifySignUpCode(email: email, code: code));
  }

  Future<bool> resendSignUpCode(String email) async {
    final ok = await _run(() => _repository.resendSignUpCode(email));
    // Flipping this restarts the countdown on the code screen.
    if (ok) state = state.copyWith(justSent: !state.justSent);
    return ok;
  }

  Future<bool> sendPasswordReset(String email) {
    final emailError = AuthValidators.email(email);
    if (emailError != null) {
      state = state.copyWith(
        isSubmitting: false,
        fieldErrors: {'email': emailError},
      );
      return Future.value(false);
    }
    return _run(() => _repository.sendPasswordReset(email));
  }

  Future<bool> completePasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) {
    final errors = <String, String>{};
    final codeError = AuthValidators.code(
      code,
      length: AuthRepository.codeLength,
    );
    if (codeError != null) errors['code'] = codeError;
    final passwordError = AuthValidators.password(newPassword);
    if (passwordError != null) errors['password'] = passwordError;
    if (errors.isNotEmpty) {
      state = state.copyWith(isSubmitting: false, fieldErrors: errors);
      return Future.value(false);
    }
    return _run(
      () => _repository.completePasswordReset(
        email: email,
        code: code,
        newPassword: newPassword,
      ),
    );
  }

  Future<bool> acceptTerms() => _run(() async {
    final result = await _repository.acceptTerms();
    return result.map((_) {});
  });

  Future<bool> signOut() => _run(() async {
    final result = await _repository.signOut();
    // One person's pickups, addresses and profile must not be sitting on the
    // handset when the next person signs in on it. Cleared regardless of the
    // sign out result, because a failed sign out still ends the session
    // locally and leaving the data would be worse than clearing it twice.
    await _cache.clear();
    return result;
  });

  void clearErrors() => state = state.copyWith(clearError: true);
}

final authControllerProvider =
    StateNotifierProvider.autoDispose<AuthController, AuthUiState>(
      (ref) => AuthController(
        ref.watch(authRepositoryProvider),
        ref.watch(localCacheProvider),
      ),
    );
