library;

/// Domain types for authentication, shared by both apps.

enum UserRole {
  user,
  rider,
  admin;

  static UserRole fromName(String? value) => switch (value) {
        'rider' => UserRole.rider,
        'admin' => UserRole.admin,
        _ => UserRole.user,
      };
}

/// The signed in person, as the apps understand them.
///
/// Deliberately narrower than the Supabase `User`: screens need identity and
/// role, not a token payload, and keeping the boundary here means swapping the
/// backend would not ripple through the presentation layer.
class SpdUser {
  const SpdUser({
    required this.id,
    required this.role,
    required this.fullName,
    this.email,
    this.phone,
    this.avatarUrl,
    this.acceptedTermsAt,
    this.isActive = true,
  });

  final String id;
  final UserRole role;
  final String fullName;
  final String? email;
  final String? phone;
  final String? avatarUrl;
  final DateTime? acceptedTermsAt;
  final bool isActive;

  bool get hasAcceptedTerms => acceptedTermsAt != null;

  /// First name only, for the `Hello, name` greeting on both home screens.
  String get displayName {
    final trimmed = fullName.trim();
    if (trimmed.isEmpty) return 'there';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  factory SpdUser.fromRow(Map<String, dynamic> row) => SpdUser(
        id: row['id'] as String,
        role: UserRole.fromName(row['role'] as String?),
        fullName: (row['full_name'] as String?) ?? '',
        email: row['email'] as String?,
        phone: row['phone'] as String?,
        avatarUrl: row['avatar_url'] as String?,
        acceptedTermsAt: switch (row['accepted_terms_at']) {
          final String value => DateTime.tryParse(value),
          _ => null,
        },
        isActive: (row['is_active'] as bool?) ?? true,
      );

  SpdUser copyWith({String? fullName, String? avatarUrl, DateTime? acceptedTermsAt}) => SpdUser(
        id: id,
        role: role,
        fullName: fullName ?? this.fullName,
        email: email,
        phone: phone,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        acceptedTermsAt: acceptedTermsAt ?? this.acceptedTermsAt,
        isActive: isActive,
      );
}

/// Ghana MSISDN handling.
///
/// The design shows `+233XXXXXXXXX` as the placeholder, but people type their
/// number the way they say it, usually starting `0`. Normalising here means the
/// database only ever sees E.164, which is what its check constraint expects.
abstract final class GhanaPhone {
  static const countryCode = '+233';

  /// Returns E.164, or null when the input cannot be a Ghanaian mobile number.
  static String? normalise(String input) {
    var digits = input.replaceAll(RegExp(r'[\s()-]'), '');

    if (digits.startsWith('+233')) {
      digits = digits.substring(4);
    } else if (digits.startsWith('233')) {
      digits = digits.substring(3);
    } else if (digits.startsWith('0')) {
      digits = digits.substring(1);
    }

    if (!RegExp(r'^\d{9}$').hasMatch(digits)) return null;
    return '$countryCode$digits';
  }

  static bool isValid(String input) => normalise(input) != null;

  /// Groups the national part for display, for example +233 54 749 9601.
  static String format(String e164) {
    final normalised = normalise(e164);
    if (normalised == null) return e164;
    final n = normalised.substring(4);
    return '$countryCode ${n.substring(0, 2)} ${n.substring(2, 5)} ${n.substring(5)}';
  }

  /// Hides the middle digits, for confirmation screens and receipts.
  static String mask(String e164) {
    final normalised = normalise(e164);
    if (normalised == null) return e164;
    final n = normalised.substring(4);
    return '$countryCode ${n.substring(0, 2)} *** ${n.substring(n.length - 2)}';
  }
}

/// Validation shared by both apps' sign up forms.
abstract final class AuthValidators {
  static String? username(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return 'Enter your name';
    if (trimmed.length < 2) return 'That name is too short';
    if (trimmed.length > 60) return 'That name is too long';
    return null;
  }

  static String? email(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return 'Enter your email';
    // Deliberately permissive: the authoritative check is the confirmation
    // message actually arriving, not a regex trying to encode RFC 5322.
    if (!RegExp(r'^[^@\s]+@[^@\s.]+\.[^@\s]+$').hasMatch(trimmed)) {
      return 'That email does not look right';
    }
    return null;
  }

  static String? phone(String value) {
    if (value.trim().isEmpty) return 'Enter your phone number';
    if (!GhanaPhone.isValid(value)) return 'Enter a Ghana number, for example 054 749 9601';
    return null;
  }

  static String? code(String value, {int length = 6}) {
    if (value.isEmpty) return 'Enter the code we sent you';
    if (value.length != length) return 'The code is $length digits';
    return null;
  }

  /// Mirrors the password policy configured on the Supabase project: at least
  /// eight characters with a lower case letter, an upper case letter and a
  /// digit. Checking it here means the user is told what is wrong before a
  /// round trip, and the server still enforces it regardless.
  static String? password(String value) {
    if (value.isEmpty) return 'Choose a password';
    if (value.length < 8) return 'Use at least 8 characters';
    if (!RegExp(r'[a-z]').hasMatch(value)) return 'Include a lower case letter';
    if (!RegExp(r'[A-Z]').hasMatch(value)) return 'Include an upper case letter';
    if (!RegExp(r'\d').hasMatch(value)) return 'Include a number';
    return null;
  }
}
