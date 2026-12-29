import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/core.dart';
import '../domain/rider_application.dart';

/// Applying to ride, and the documents that decision rests on.
///
/// `register_as_rider` has existed since the first migration and nothing in
/// either app ever called it. The rider app showed a card reading "Apply to
/// ride. Submit your vehicle and licence details" with no form behind it, so
/// the only way to become a rider was for somebody to insert the row by hand.
///
/// Documents go into the private `rider-documents` bucket, where the path
/// convention is `<user id>/<file>` and the storage policy decides ownership
/// from that first segment alone. Only the owner and an administrator can read
/// them, which is the right arrangement for a copy of somebody's ID.
class RiderApplicationRepository {
  RiderApplicationRepository(this._client);

  final SupabaseClient _client;

  static const bucket = 'rider-documents';

  String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null) {
      throw const Failure(FailureKind.unauthorised, 'Sign in to apply.');
    }
    return id;
  }

  /// The rider's own application, or null when they have never applied.
  Future<Result<RiderApplication?>> load() => guard(() async {
    final row = await _client
        .from('rider_profiles')
        .select(
          'id, status, vehicle_type, vehicle_registration, licence_number, '
          'id_document_path, licence_document_path, rejection_reason, '
          'reviewed_at, created_at',
        )
        .eq('id', _userId)
        .maybeSingle();
    return row == null ? null : RiderApplication.fromRow(row);
  });

  /// Submits or updates the application.
  ///
  /// The database sets `pending` and only an admin can move it on, so
  /// re-submitting after a rejection is safe: it corrects the details and puts
  /// the application back in the queue rather than granting anything.
  Future<Result<RiderApplication>> submit({
    required RiderVehicle vehicle,
    String vehicleRegistration = '',
    String licenceNumber = '',
  }) => guard(() async {
    final row =
        await _client.rpc(
              'register_as_rider',
              params: {
                'p_vehicle_type': vehicle.wireName,
                'p_vehicle_registration': vehicleRegistration.trim().isEmpty
                    ? null
                    : vehicleRegistration.trim().toUpperCase(),
                'p_licence_number': licenceNumber.trim().isEmpty
                    ? null
                    : licenceNumber.trim().toUpperCase(),
              },
            )
            as Map<String, dynamic>;
    return RiderApplication.fromRow(row);
  });

  /// Uploads one document and records where it landed.
  ///
  /// The path is fixed per kind rather than timestamped, with `upsert`, so
  /// replacing a blurred photo leaves one file behind instead of a pile of
  /// attempts an administrator then has to choose between.
  Future<Result<String>> uploadDocument({
    required RiderDocument kind,
    required String filePath,
    required List<int> bytes,
    required String contentType,
  }) => guard(() async {
    final extension = _extensionOf(filePath, contentType);
    final objectPath = '$_userId/${kind.fileStem}.$extension';

    await _client.storage
        .from(bucket)
        .uploadBinary(
          objectPath,
          Uint8List.fromList(bytes),
          fileOptions: FileOptions(contentType: contentType, upsert: true),
        );

    // The column, not just the file: an uploaded document nothing points at is
    // invisible to the console reviewing it.
    await _client
        .from('rider_profiles')
        .update({kind.column: objectPath})
        .eq('id', _userId);

    return objectPath;
  });

  /// Picks the extension from the name, falling back to the declared type.
  ///
  /// Storage does not care, but an administrator opening the file does, and a
  /// PDF saved as `.jpg` opens as nothing.
  static String _extensionOf(String filePath, String contentType) {
    final dot = filePath.lastIndexOf('.');
    if (dot != -1 && dot < filePath.length - 1) {
      final found = filePath.substring(dot + 1).toLowerCase();
      if (_allowed.contains(found)) return found;
    }
    return switch (contentType) {
      'image/png' => 'png',
      'image/webp' => 'webp',
      'application/pdf' => 'pdf',
      _ => 'jpg',
    };
  }

  /// Mirrors the bucket's `allowed_mime_types`.
  static const _allowed = {'jpg', 'jpeg', 'png', 'webp', 'pdf'};
}

final riderApplicationRepositoryProvider = Provider<RiderApplicationRepository>(
  (ref) => RiderApplicationRepository(ref.watch(supabaseClientProvider)),
);

/// The signed in rider's application, refreshed on demand after a submission.
final riderApplicationProvider = FutureProvider.autoDispose<RiderApplication?>((
  ref,
) async {
  final result = await ref.watch(riderApplicationRepositoryProvider).load();
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});
