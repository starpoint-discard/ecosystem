import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// Validation runs before any network call, so these rules decide what a user
/// is told about their own input. They are also the client half of the password
/// policy configured on the Supabase project, and must not drift from it.
void main() {
  group('GhanaPhone.normalise', () {
    test('accepts the local form people actually type', () {
      expect(GhanaPhone.normalise('0547499601'), '+233547499601');
      expect(GhanaPhone.normalise('054 749 9601'), '+233547499601');
      expect(GhanaPhone.normalise('054-749-9601'), '+233547499601');
      expect(GhanaPhone.normalise('(054) 749 9601'), '+233547499601');
    });

    test('accepts international forms', () {
      expect(GhanaPhone.normalise('+233547499601'), '+233547499601');
      expect(GhanaPhone.normalise('233547499601'), '+233547499601');
      expect(GhanaPhone.normalise('+233 54 749 9601'), '+233547499601');
    });

    test('rejects anything that cannot be a Ghana mobile number', () {
      for (final input in [
        '',
        '54749960', // eight digits
        '05474996011', // ten digits
        '+44 7700 900000',
        'not a number',
        '+233',
      ]) {
        expect(GhanaPhone.normalise(input), isNull, reason: '"$input"');
      }
    });

    test('every accepted form matches the database check constraint', () {
      // profiles.phone is constrained to ^\+233[0-9]{9}$, so normalise must
      // never produce something the insert would then reject.
      final pattern = RegExp(r'^\+233[0-9]{9}$');
      for (final input in ['0547499601', '+233201234567', '233241111111']) {
        expect(
          pattern.hasMatch(GhanaPhone.normalise(input)!),
          isTrue,
          reason: input,
        );
      }
    });
  });

  group('GhanaPhone formatting', () {
    test('format groups the national part', () {
      expect(GhanaPhone.format('+233547499601'), '+233 54 749 9601');
      expect(GhanaPhone.format('0547499601'), '+233 54 749 9601');
    });

    test('mask hides the middle digits', () {
      expect(GhanaPhone.mask('+233547499601'), '+233 54 *** 01');
    });

    test('formatting an unparseable value returns it unchanged', () {
      expect(GhanaPhone.format('nonsense'), 'nonsense');
      expect(GhanaPhone.mask('nonsense'), 'nonsense');
    });
  });

  group('AuthValidators.password', () {
    test('accepts a password meeting the configured policy', () {
      expect(AuthValidators.password('Password1'), isNull);
      expect(AuthValidators.password('aB3defgh'), isNull);
    });

    test('states the specific rule that failed', () {
      expect(AuthValidators.password(''), 'Choose a password');
      expect(AuthValidators.password('Ab3'), 'Use at least 8 characters');
      expect(
        AuthValidators.password('PASSWORD1'),
        'Include a lower case letter',
      );
      expect(
        AuthValidators.password('password1'),
        'Include an upper case letter',
      );
      expect(AuthValidators.password('Passwords'), 'Include a number');
    });

    test('matches the eight character minimum set on the project', () {
      expect(
        AuthValidators.password('Abcdefg1'),
        isNull,
        reason: 'exactly 8 is allowed',
      );
      expect(AuthValidators.password('Abcdef1'), isNotNull, reason: '7 is not');
    });
  });

  group('AuthValidators.email', () {
    test('accepts ordinary addresses', () {
      for (final email in ['spd123@gmail.com', 'a.b+tag@sub.example.co.uk']) {
        expect(AuthValidators.email(email), isNull, reason: email);
      }
    });

    test('rejects malformed addresses', () {
      for (final email in ['', 'nope', 'a@b', 'a@@b.com', 'a b@c.com']) {
        expect(AuthValidators.email(email), isNotNull, reason: '"$email"');
      }
    });
  });

  group('AuthValidators.code', () {
    test('defaults to the six digits Supabase issues', () {
      expect(AuthValidators.code('123456'), isNull);
      expect(AuthValidators.code('1234'), 'The code is 6 digits');
      expect(AuthValidators.code(''), 'Enter the code we sent you');
    });

    test('agrees with the repository constant', () {
      expect(AuthRepository.codeLength, 6);
      expect(AuthValidators.code('1' * AuthRepository.codeLength), isNull);
    });
  });

  group('AuthValidators.username', () {
    test('accepts a real name and rejects the degenerate cases', () {
      expect(AuthValidators.username('Kwabena Nto'), isNull);
      expect(AuthValidators.username(''), 'Enter your name');
      expect(AuthValidators.username('K'), 'That name is too short');
      expect(AuthValidators.username('x' * 61), 'That name is too long');
    });
  });

  group('SpdUser', () {
    test('reads a profile row from the database', () {
      final user = SpdUser.fromRow({
        'id': 'abc',
        'role': 'rider',
        'full_name': 'Kojo Kay',
        'email': 'kojokay23@gmail.com',
        'phone': '+233543201250',
        'avatar_url': null,
        'accepted_terms_at': '2026-08-16T10:00:00Z',
        'is_active': true,
      });
      expect(user.role, UserRole.rider);
      expect(user.displayName, 'Kojo');
      expect(user.hasAcceptedTerms, isTrue);
    });

    test(
      'an unknown or missing role falls back to the least privileged one',
      () {
        expect(UserRole.fromName(null), UserRole.user);
        expect(UserRole.fromName('superuser'), UserRole.user);
        expect(UserRole.fromName('admin'), UserRole.admin);
      },
    );

    test('displayName degrades gracefully when the name is empty', () {
      final user = SpdUser.fromRow({
        'id': 'x',
        'role': 'user',
        'full_name': '  ',
      });
      expect(user.displayName, 'there');
      expect(user.hasAcceptedTerms, isFalse);
    });
  });
}
