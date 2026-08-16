import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/result.dart';
import '../data/supabase_bootstrap.dart';
import 'auth_models.dart';

/// Authentication against Supabase.
///
/// Email and password, with an emailed one time code confirming the address.
/// The Figma flow shows a phone number and a four digit SMS code, but SMS
/// delivery is a carrier cost with no free option, and Supabase enforces a
/// six digit minimum on codes. So the screens keep their designed layout while
/// the field becomes email and the code becomes six digits. Phone number is
/// still collected at sign up as profile data, simply unverified until an SMS
/// provider is configured.
class AuthRepository {
  AuthRepository(this._client);

  final SupabaseClient _client;

  /// Length of the emailed confirmation code. Supabase will not go below six.
  static const codeLength = 6;

  GoTrueClient get _auth => _client.auth;

  Session? get currentSession => _auth.currentSession;
  String? get currentUserId => _auth.currentUser?.id;
  bool get isSignedIn => _auth.currentUser != null;

  /// Emits on sign in, token refresh and sign out.
  Stream<AuthState> get authChanges => _auth.onAuthStateChange;

  /// Creates the account and sends a confirmation code to the address.
  ///
  /// The profile row is written by the `handle_new_user` trigger, which always
  /// assigns the `user` role. Role is never taken from this metadata, because
  /// anything a client can set during sign up it can set to `admin`.
  Future<Result<void>> signUp({
    required String email,
    required String password,
    required String fullName,
    String? phone,
  }) =>
      guard(() async {
        final normalisedPhone = phone == null || phone.trim().isEmpty
            ? null
            : GhanaPhone.normalise(phone);

        if (phone != null && phone.trim().isNotEmpty && normalisedPhone == null) {
          throw const Failure(FailureKind.validation, 'Enter a valid Ghana phone number.');
        }

        await _auth.signUp(
          email: email.trim(),
          password: password,
          data: {
            'full_name': fullName.trim(),
            if (normalisedPhone != null) 'phone': normalisedPhone,
          },
        );
      });

  Future<Result<void>> signIn({required String email, required String password}) =>
      guard(() async {
        await _auth.signInWithPassword(email: email.trim(), password: password);
      });

  /// Confirms a newly created account with the code from the email.
  Future<Result<void>> verifySignUpCode({required String email, required String code}) =>
      guard(() async {
        await _auth.verifyOTP(
          email: email.trim(),
          token: code.trim(),
          type: OtpType.signup,
        );
      });

  /// Confirms a password reset with the code from the email, then sets the new
  /// password. Verifying first is what gives us an authenticated session to
  /// update the password within.
  Future<Result<void>> completePasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) =>
      guard(() async {
        await _auth.verifyOTP(
          email: email.trim(),
          token: code.trim(),
          type: OtpType.recovery,
        );
        await _auth.updateUser(UserAttributes(password: newPassword));
      });

  Future<Result<void>> sendPasswordReset(String email) =>
      guard(() => _auth.resetPasswordForEmail(email.trim()));

  /// Sends a fresh confirmation code for an account that is not yet confirmed.
  Future<Result<void>> resendSignUpCode(String email) =>
      guard(() => _auth.resend(type: OtpType.signup, email: email.trim()));

  Future<Result<void>> signOut() => guard(() => _auth.signOut());

  /// The signed in person's profile, or null when signed out.
  Future<Result<SpdUser?>> loadProfile() => guard(() async {
        final id = currentUserId;
        if (id == null) return null;

        final row = await _client
            .from('profiles')
            .select('id, role, full_name, email, phone, avatar_url, accepted_terms_at, is_active')
            .eq('id', id)
            .maybeSingle();

        return row == null ? null : SpdUser.fromRow(row);
      });

  Future<Result<SpdUser>> updateProfile({String? fullName, String? avatarUrl}) =>
      guard(() async {
        final id = currentUserId;
        if (id == null) {
          throw const Failure(FailureKind.unauthorised, 'Sign in to update your profile.');
        }

        final row = await _client
            .from('profiles')
            .update({
              if (fullName != null) 'full_name': fullName.trim(),
              if (avatarUrl != null) 'avatar_url': avatarUrl,
            })
            .eq('id', id)
            .select()
            .single();

        return SpdUser.fromRow(row);
      });

  /// Records that the legal terms were accepted, which the sign up flow gates on.
  Future<Result<SpdUser>> acceptTerms() => guard(() async {
        final id = currentUserId;
        if (id == null) {
          throw const Failure(FailureKind.unauthorised, 'Sign in first.');
        }

        final row = await _client
            .from('profiles')
            .update({'accepted_terms_at': DateTime.now().toUtc().toIso8601String()})
            .eq('id', id)
            .select()
            .single();

        return SpdUser.fromRow(row);
      });

  /// Registers the signed in user as a rider awaiting review.
  ///
  /// Applying never grants approval: the database function sets `pending`, and
  /// only an admin can move that forward.
  Future<Result<void>> registerAsRider({
    required String vehicleType,
    String? vehicleRegistration,
    String? licenceNumber,
  }) =>
      guard(() async {
        await _client.rpc('register_as_rider', params: {
          'p_vehicle_type': vehicleType,
          'p_vehicle_registration': vehicleRegistration,
          'p_licence_number': licenceNumber,
        });
      });
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.watch(supabaseClientProvider)),
);

/// The signed in person's profile, refreshed whenever the session changes.
///
/// Watching auth state rather than fetching once means a sign out, a token
/// refresh, or a role change picked up on the next session all flow through to
/// the router without any screen having to remember to reload.
final currentProfileProvider = FutureProvider<SpdUser?>((ref) async {
  final authState = ref.watch(authStateProvider);
  final signedIn = authState.valueOrNull?.session != null ||
      ref.watch(authRepositoryProvider).isSignedIn;
  if (!signedIn) return null;

  final result = await ref.watch(authRepositoryProvider).loadProfile();
  return switch (result) {
    Ok(:final value) => value,
    // A failure here must not strand the user on a spinner. Treating it as
    // signed out sends them to sign in, which is recoverable.
    Err() => null,
  };
});
