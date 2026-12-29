// The rider application, as the database models it.
//
// `rider_profiles` carries the application, the verification decision and the
// performance figures in one row, with a trigger stopping a rider editing the
// verification and performance halves. These types cover only the half a rider
// owns, plus the decision as something to read.

/// What the rider collects with. Mirrors the `rider_profiles_vehicle_type`
/// check constraint, so an unknown value here would be rejected by the
/// database rather than stored.
enum RiderVehicle {
  motorcycle(
    'motorcycle',
    'Motorcycle',
    'Small loads, quickest through traffic',
  ),
  tricycle('tricycle', 'Tricycle', 'The usual choice. Household bins and bags'),
  van('van', 'Van', 'Bulky items and several bins at once'),
  truck('truck', 'Truck', 'Construction waste and commercial volumes');

  const RiderVehicle(this.wireName, this.label, this.description);

  final String wireName;
  final String label;
  final String description;

  static RiderVehicle fromWire(String? value) => RiderVehicle.values.firstWhere(
    (v) => v.wireName == value,
    orElse: () => RiderVehicle.tricycle,
  );
}

/// The two documents a verification decision rests on.
enum RiderDocument {
  identity(
    'id_document_path',
    'id',
    'Identity document',
    'Ghana Card, passport or voter ID. Both sides if it has two.',
  ),
  licence(
    'licence_document_path',
    'licence',
    'Driving licence',
    'The licence for the vehicle you selected above.',
  );

  const RiderDocument(this.column, this.fileStem, this.label, this.hint);

  /// The `rider_profiles` column holding the stored path.
  final String column;

  /// The object name inside the rider's own folder, without an extension.
  final String fileStem;

  final String label;
  final String hint;
}

/// Where an application stands. Mirrors the `rider_status` enum.
enum RiderApplicationStatus {
  pending('pending', 'Awaiting review'),
  inReview('in_review', 'Under review'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Not approved'),
  suspended('suspended', 'Suspended');

  const RiderApplicationStatus(this.wireName, this.label);

  final String wireName;
  final String label;

  /// Whether the rider can still change what they submitted.
  ///
  /// An approved rider editing their own vehicle details would be changing the
  /// basis of a decision already made, so the form closes. A rejected one can
  /// correct and resubmit, which is the whole point of being told why.
  bool get isEditable => switch (this) {
    RiderApplicationStatus.pending ||
    RiderApplicationStatus.inReview ||
    RiderApplicationStatus.rejected => true,
    RiderApplicationStatus.approved ||
    RiderApplicationStatus.suspended => false,
  };

  static RiderApplicationStatus fromWire(String? value) =>
      RiderApplicationStatus.values.firstWhere(
        (s) => s.wireName == value,
        orElse: () => RiderApplicationStatus.pending,
      );
}

class RiderApplication {
  const RiderApplication({
    required this.status,
    required this.vehicle,
    this.vehicleRegistration,
    this.licenceNumber,
    this.idDocumentPath,
    this.licenceDocumentPath,
    this.rejectionReason,
    this.reviewedAt,
  });

  final RiderApplicationStatus status;
  final RiderVehicle vehicle;
  final String? vehicleRegistration;
  final String? licenceNumber;
  final String? idDocumentPath;
  final String? licenceDocumentPath;
  final String? rejectionReason;
  final DateTime? reviewedAt;

  factory RiderApplication.fromRow(Map<String, dynamic> row) =>
      RiderApplication(
        status: RiderApplicationStatus.fromWire(row['status'] as String?),
        vehicle: RiderVehicle.fromWire(row['vehicle_type'] as String?),
        vehicleRegistration: row['vehicle_registration'] as String?,
        licenceNumber: row['licence_number'] as String?,
        idDocumentPath: row['id_document_path'] as String?,
        licenceDocumentPath: row['licence_document_path'] as String?,
        rejectionReason: row['rejection_reason'] as String?,
        reviewedAt: switch (row['reviewed_at']) {
          final String value => DateTime.tryParse(value)?.toLocal(),
          _ => null,
        },
      );

  /// The stored path for one document kind, or null if it was never uploaded.
  String? pathFor(RiderDocument document) => switch (document) {
    RiderDocument.identity => idDocumentPath,
    RiderDocument.licence => licenceDocumentPath,
  };

  /// Whether everything a reviewer needs is present.
  ///
  /// The console can now open these documents, and says plainly that approving
  /// with none uploaded means approving somebody whose identity has not been
  /// checked. Saying the same thing on this side is what stops that happening.
  bool get isComplete =>
      idDocumentPath != null &&
      licenceDocumentPath != null &&
      (licenceNumber ?? '').isNotEmpty;
}
