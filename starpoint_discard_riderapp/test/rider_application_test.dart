import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';
import 'package:starpoint_discard_riderapp/features/riders/data/rider_application_repository.dart';
import 'package:starpoint_discard_riderapp/features/riders/domain/rider_application.dart';
import 'package:starpoint_discard_riderapp/features/riders/presentation/rider_application_page.dart';

/// Applying to ride.
///
/// `register_as_rider` shipped in the first migration and nothing ever called
/// it. The dashboard showed a card reading "Apply to ride. Submit your vehicle
/// and licence details to start accepting jobs" with no form behind it and no
/// way to upload a document, so a rider could only be created by hand in SQL.
/// Meanwhile the console approved riders without rendering the documents at
/// all, so both ends of verification were missing at once.
///
/// These tests pin the two things that decide whether this is usable: that
/// nothing is submitted without what a reviewer needs, and that an application
/// already decided cannot be quietly edited underneath the decision.
class _FakeRepository implements RiderApplicationRepository {
  _FakeRepository({this.existing});

  RiderApplication? existing;

  final submissions =
      <({RiderVehicle vehicle, String registration, String licence})>[];
  final uploads = <RiderDocument>[];

  @override
  Future<Result<RiderApplication?>> load() async => Ok(existing);

  @override
  Future<Result<RiderApplication>> submit({
    required RiderVehicle vehicle,
    String vehicleRegistration = '',
    String licenceNumber = '',
  }) async {
    submissions.add((
      vehicle: vehicle,
      registration: vehicleRegistration.trim().toUpperCase(),
      licence: licenceNumber.trim().toUpperCase(),
    ));
    final applied = RiderApplication(
      status: RiderApplicationStatus.pending,
      vehicle: vehicle,
      vehicleRegistration: vehicleRegistration,
      licenceNumber: licenceNumber,
      idDocumentPath: existing?.idDocumentPath,
      licenceDocumentPath: existing?.licenceDocumentPath,
    );
    existing = applied;
    return Ok(applied);
  }

  @override
  Future<Result<String>> uploadDocument({
    required RiderDocument kind,
    required String filePath,
    required List<int> bytes,
    required String contentType,
  }) async {
    uploads.add(kind);
    return Ok('rider/${kind.fileStem}.jpg');
  }
}

RiderApplication _application({
  RiderApplicationStatus status = RiderApplicationStatus.pending,
  RiderVehicle vehicle = RiderVehicle.tricycle,
  String? registration = 'GT 1234-24',
  String? licence = 'DL-0099',
  String? idPath = 'rider/id.jpg',
  String? licencePath = 'rider/licence.jpg',
  String? reason,
}) => RiderApplication(
  status: status,
  vehicle: vehicle,
  vehicleRegistration: registration,
  licenceNumber: licence,
  idDocumentPath: idPath,
  licenceDocumentPath: licencePath,
  rejectionReason: reason,
);

Future<_FakeRepository> _pump(
  WidgetTester tester, {
  RiderApplication? existing,
}) async {
  // Tall, so every vehicle option and both document tiles are built. A
  // ListView only builds what is near the viewport, and an assertion about
  // "every option" would otherwise quietly cover the first two.
  tester.view.physicalSize = const Size(1080, 7200);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final repository = _FakeRepository(existing: existing);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        riderApplicationRepositoryProvider.overrideWithValue(repository),
        riderApplicationProvider.overrideWith((ref) async => existing),
      ],
      child: MaterialApp(
        theme: SpdTheme.dark,
        home: const RiderApplicationPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repository;
}

void main() {
  group('a rider who has never applied', () {
    testWidgets('is offered every vehicle the database accepts', (
      tester,
    ) async {
      await _pump(tester);

      // The four values in the `rider_profiles_vehicle_type` check constraint.
      // A fifth option here would be a row the database refuses to store.
      for (final vehicle in RiderVehicle.values) {
        expect(
          find.text(vehicle.label),
          findsOneWidget,
          reason: vehicle.wireName,
        );
      }
      expect(RiderVehicle.values.length, 4);
    });

    testWidgets('sees both documents as outstanding', (tester) async {
      await _pump(tester);

      expect(find.text('Identity document'), findsOneWidget);
      expect(find.text('Driving licence'), findsOneWidget);
      expect(find.text('Upload'), findsNWidgets(2));
      expect(find.text('Uploaded'), findsNothing);
      expect(find.text('Send application'), findsOneWidget);
    });

    testWidgets('cannot submit without saying what they collect with', (
      tester,
    ) async {
      final repository = await _pump(tester);

      await tester.tap(find.text('Send application'));
      await tester.pumpAndSettle();

      expect(find.text('Choose what you collect with.'), findsOneWidget);
      expect(repository.submissions, isEmpty, reason: 'nothing may be sent');
    });

    testWidgets('cannot submit without a licence number', (tester) async {
      final repository = await _pump(tester);

      await tester.tap(find.text('Tricycle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send application'));
      await tester.pumpAndSettle();

      // A licence number is what makes the uploaded licence checkable.
      expect(find.textContaining('licence number is needed'), findsOneWidget);
      expect(repository.submissions, isEmpty);
    });

    testWidgets('submits the chosen vehicle, with details in capitals', (
      tester,
    ) async {
      final repository = await _pump(tester);

      await tester.tap(find.text('Van'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'As shown on your plate'),
        'gt 4455-25',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'As printed on your licence'),
        'dl-0099 ',
      );
      await tester.tap(find.text('Send application'));
      await tester.pumpAndSettle();

      expect(repository.submissions, hasLength(1));
      expect(repository.submissions.single.vehicle, RiderVehicle.van);
      // A registration is read off a plate and typed how it is read. Storing
      // it two ways makes it two registrations to an administrator searching.
      expect(repository.submissions.single.registration, 'GT 4455-25');
      expect(repository.submissions.single.licence, 'DL-0099');
    });
  });

  group('an application already submitted', () {
    testWidgets('says plainly when it is not in the review queue', (
      tester,
    ) async {
      await _pump(
        tester,
        existing: _application(idPath: null, licencePath: null),
      );

      // Telling a rider they are awaiting review when no document has been
      // uploaded leaves them waiting for a decision nobody can make.
      expect(find.textContaining('not complete yet'), findsOneWidget);
      expect(find.text('Upload'), findsNWidgets(2));
    });

    testWidgets('shows which documents are already in', (tester) async {
      await _pump(tester, existing: _application(licencePath: null));

      expect(find.text('Uploaded'), findsOneWidget);
      expect(find.text('Replace'), findsOneWidget);
      expect(find.text('Upload'), findsOneWidget);
    });

    testWidgets('prefills what was sent before, so nothing is retyped', (
      tester,
    ) async {
      await _pump(tester, existing: _application(vehicle: RiderVehicle.truck));

      expect(find.text('GT 1234-24'), findsOneWidget);
      expect(find.text('DL-0099'), findsOneWidget);
      expect(find.text('Save and resubmit'), findsOneWidget);
    });

    testWidgets('a rejection shows the reason and can be corrected', (
      tester,
    ) async {
      final repository = await _pump(
        tester,
        existing: _application(
          status: RiderApplicationStatus.rejected,
          reason: 'The licence photograph was unreadable.',
        ),
      );

      expect(
        find.text('The licence photograph was unreadable.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Save and resubmit'));
      await tester.pumpAndSettle();

      // Resubmitting is safe: the database sets `pending` and only an admin
      // can move it on, so this corrects details rather than granting anything.
      expect(repository.submissions, hasLength(1));
    });

    testWidgets('an approved rider cannot edit the basis of the decision', (
      tester,
    ) async {
      await _pump(
        tester,
        existing: _application(status: RiderApplicationStatus.approved),
      );

      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Save and resubmit'), findsNothing);
      expect(find.text('Send application'), findsNothing);
      // The vehicle picker is gone entirely, rather than present and ignored.
      expect(find.text('What do you collect with?'), findsNothing);
      expect(
        find.textContaining('fixed while your account is'),
        findsOneWidget,
      );
    });

    testWidgets(
      'a suspended rider is told to contact support, not to reapply',
      (tester) async {
        await _pump(
          tester,
          existing: _application(status: RiderApplicationStatus.suspended),
        );

        expect(find.text('Suspended'), findsOneWidget);
        expect(find.text('Save and resubmit'), findsNothing);
      },
    );
  });

  group('the application model', () {
    test('reads a row the way PostgREST returns it', () {
      final application = RiderApplication.fromRow({
        'id': 'rider-1',
        'status': 'in_review',
        'vehicle_type': 'motorcycle',
        'vehicle_registration': 'GN 7788-24',
        'licence_number': 'DL-5566',
        'id_document_path': 'rider-1/id.jpg',
        'licence_document_path': null,
        'rejection_reason': null,
        'reviewed_at': '2026-10-20T09:30:00Z',
      });

      expect(application.status, RiderApplicationStatus.inReview);
      expect(application.vehicle, RiderVehicle.motorcycle);
      expect(application.pathFor(RiderDocument.identity), 'rider-1/id.jpg');
      expect(application.pathFor(RiderDocument.licence), isNull);
      expect(application.isComplete, isFalse);
      expect(application.reviewedAt?.toUtc().hour, 9);
    });

    test('an unknown status is treated as pending, not as approved', () {
      // A value this app has not been taught about must never be read as
      // permission to work.
      final application = RiderApplication.fromRow({
        'status': 'something_new',
        'vehicle_type': 'spaceship',
      });

      expect(application.status, RiderApplicationStatus.pending);
      expect(application.status.isEditable, isTrue);
      expect(application.vehicle, RiderVehicle.tricycle);
    });

    test('completeness needs both documents and a licence number', () {
      expect(_application().isComplete, isTrue);
      expect(_application(idPath: null).isComplete, isFalse);
      expect(_application(licencePath: null).isComplete, isFalse);
      expect(_application(licence: '').isComplete, isFalse);
      expect(_application(licence: null).isComplete, isFalse);
    });

    test('only an undecided application is editable', () {
      expect(RiderApplicationStatus.pending.isEditable, isTrue);
      expect(RiderApplicationStatus.inReview.isEditable, isTrue);
      expect(RiderApplicationStatus.rejected.isEditable, isTrue);
      expect(RiderApplicationStatus.approved.isEditable, isFalse);
      expect(RiderApplicationStatus.suspended.isEditable, isFalse);
    });

    test('each document maps to the column the console reads', () {
      expect(RiderDocument.identity.column, 'id_document_path');
      expect(RiderDocument.licence.column, 'licence_document_path');
    });
  });
}
