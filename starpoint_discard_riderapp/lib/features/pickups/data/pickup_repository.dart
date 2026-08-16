import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/core.dart';
import '../domain/pickup_models.dart';

/// Reads and writes pickups.
///
/// Booking, claiming, completing and cancelling all go through database
/// functions rather than table writes, because those are the operations a
/// client must not be trusted with. Pricing in particular is never sent from
/// here: `quote_pickup` returns it and `create_pickup` recalculates it.
class PickupRepository {
  PickupRepository(this._client);

  final SupabaseClient _client;

  // Selecting the joins by name keeps one round trip per list rather than an
  // N+1 walk over waste types and addresses.
  static const _pickupSelect = '''
    id, reference, status, scheduled_for, total_price, payment_method, location,
    notes, created_at, rider_id,
    waste_types(name), bin_sizes(name), addresses(street, locality, region, location),
    rider:rider_profiles!pickup_requests_rider_id_fkey(profiles!rider_profiles_id_fkey(full_name))
  ''';

  Future<Result<PickupCatalogue>> loadCatalogue() => guard(() async {
    final results = await Future.wait([
      _client
          .from('waste_types')
          .select('id, slug, name, description, accent_color, base_price')
          .eq('is_active', true)
          .order('sort_order'),
      _client
          .from('bin_sizes')
          .select('id, slug, name, capacity_litres, price_multiplier')
          .eq('is_active', true)
          .order('sort_order'),
      _client
          .from('service_addons')
          .select('id, slug, name, description, price')
          .eq('is_active', true)
          .order('sort_order'),
    ]);

    return PickupCatalogue(
      wasteTypes: (results[0] as List)
          .map((r) => WasteType.fromRow(r as Map<String, dynamic>))
          .toList(),
      binSizes: (results[1] as List)
          .map((r) => BinSize.fromRow(r as Map<String, dynamic>))
          .toList(),
      addons: (results[2] as List)
          .map((r) => ServiceAddon.fromRow(r as Map<String, dynamic>))
          .toList(),
    );
  });

  /// Authoritative price. The screen displays this; it never adds up its own.
  Future<Result<PickupQuote>> quote({
    required String wasteTypeId,
    required String binSizeId,
    List<String> addonIds = const [],
  }) => guard(() async {
    final rows =
        await _client.rpc(
              'quote_pickup',
              params: {
                'p_waste_type_id': wasteTypeId,
                'p_bin_size_id': binSizeId,
                'p_addon_ids': addonIds,
              },
            )
            as List;

    if (rows.isEmpty) {
      throw const Failure(
        FailureKind.notFound,
        'That combination is not available.',
      );
    }
    return PickupQuote.fromRow(rows.first as Map<String, dynamic>);
  });

  Future<Result<List<Address>>> loadAddresses() => guard(() async {
    final rows =
        await _client
                .from('addresses')
                .select(
                  'id, label, digital_address, street, locality, region, landmark, location, is_default',
                )
                .order('is_default', ascending: false)
                .order('created_at')
            as List;
    return rows.map((r) => Address.fromRow(r as Map<String, dynamic>)).toList();
  });

  Future<Result<Address>> saveAddress({
    String? id,
    required String label,
    required LatLng position,
    String? digitalAddress,
    String street = '',
    String locality = '',
    String region = '',
    String? landmark,
    bool isDefault = false,
  }) => guard(() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw const Failure(
        FailureKind.unauthorised,
        'Sign in to save an address.',
      );
    }

    final normalised = digitalAddress == null || digitalAddress.trim().isEmpty
        ? null
        : DigitalAddress.normalise(digitalAddress);
    if (normalised != null && !DigitalAddress.isValid(normalised)) {
      throw const Failure(
        FailureKind.validation,
        'A digital address looks like GA-183-9425.',
      );
    }

    // Only one default is allowed by a unique index, so the previous one has
    // to be stood down before this row claims the flag.
    if (isDefault) {
      await _client
          .from('addresses')
          .update({'is_default': false})
          .eq('user_id', userId)
          .eq('is_default', true);
    }

    final payload = {
      'user_id': userId,
      'label': label,
      'digital_address': normalised,
      'street': street,
      'locality': locality,
      'region': region,
      'landmark': landmark,
      'location': Address.toEwkt(position),
      'is_default': isDefault,
    };

    final row = id == null
        ? await _client.from('addresses').insert(payload).select().single()
        : await _client
              .from('addresses')
              .update(payload)
              .eq('id', id)
              .select()
              .single();

    return Address.fromRow(row);
  });

  Future<Result<void>> deleteAddress(String id) =>
      guard(() => _client.from('addresses').delete().eq('id', id));

  /// Books a pickup. The database prices it and applies any subscription cover.
  Future<Result<Pickup>> createPickup({
    required String addressId,
    required String wasteTypeId,
    required String binSizeId,
    required DateTime scheduledFor,
    required PaymentMethod paymentMethod,
    List<String> addonIds = const [],
    String? notes,
    List<String> photoPaths = const [],
    required String clientRequestId,
  }) => guard(() async {
    final row =
        await _client.rpc(
              'create_pickup',
              params: {
                'p_address_id': addressId,
                'p_waste_type_id': wasteTypeId,
                'p_bin_size_id': binSizeId,
                'p_scheduled_for': scheduledFor.toUtc().toIso8601String(),
                'p_payment_method': paymentMethod.wireName,
                'p_addon_ids': addonIds,
                'p_notes': notes,
                'p_photo_paths': photoPaths,
                // Generated once per attempt and reused on retry, so a double
                // tap or a retry after a timeout returns the existing booking
                // rather than creating and charging for a second one.
                'p_client_request_id': clientRequestId,
              },
            )
            as Map<String, dynamic>;
    return Pickup.fromRow(row);
  });

  /// One page of the customer's pickups.
  ///
  /// Paged rather than unbounded because a long standing customer accumulates
  /// hundreds, and fetching all of them costs bandwidth on a connection the
  /// customer pays for by the megabyte. One extra row is requested so the
  /// caller learns whether another page exists without a second count query.
  Future<Result<Page<Pickup>>> loadMyPickups({
    bool activeOnly = false,
    int offset = 0,
    int limit = Page.defaultSize,
  }) => guard(() async {
    var query = _client.from('pickup_requests').select(_pickupSelect);
    if (activeOnly) {
      query = query.inFilter('status', [
        'pending',
        'claimed',
        'en_route',
        'arrived',
        'collecting',
      ]);
    }
    final rows =
        await query
                .order('created_at', ascending: false)
                .range(offset, offset + limit)
            as List;

    final hasMore = rows.length > limit;
    final page = hasMore ? rows.sublist(0, limit) : rows;
    return Page(
      items: page
          .map((r) => Pickup.fromRow(r as Map<String, dynamic>))
          .toList(),
      hasMore: hasMore,
    );
  });

  Future<Result<Pickup>> loadPickup(String id) => guard(() async {
    final row = await _client
        .from('pickup_requests')
        .select(_pickupSelect)
        .eq('id', id)
        .single();
    return Pickup.fromRow(row);
  });

  /// Live updates for one pickup, so the tracking screen streams rather than polls.
  Stream<Pickup> watchPickup(String id) => _client
      .from('pickup_requests')
      .stream(primaryKey: ['id'])
      .eq('id', id)
      .map((rows) => Pickup.fromRow(rows.first));

  Future<Result<Pickup>> cancelPickup(String id, {String? reason}) =>
      guard(() async {
        final row =
            await _client.rpc(
                  'cancel_pickup',
                  params: {'p_pickup_id': id, 'p_reason': reason},
                )
                as Map<String, dynamic>;
        return Pickup.fromRow(row);
      });

  /// Edits a pending pickup. The database refuses once a rider has taken it.
  Future<Result<void>> updatePendingPickup(
    String id, {
    String? addressId,
    String? wasteTypeId,
    String? binSizeId,
    DateTime? scheduledFor,
    String? notes,
  }) => guard(
    () => _client
        .from('pickup_requests')
        .update({
          if (addressId != null) 'address_id': addressId,
          if (wasteTypeId != null) 'waste_type_id': wasteTypeId,
          if (binSizeId != null) 'bin_size_id': binSizeId,
          if (scheduledFor != null)
            'scheduled_for': scheduledFor.toUtc().toIso8601String(),
          if (notes != null) 'notes': notes,
        })
        .eq('id', id),
  );

  // ---------------------------------------------------------------------------
  // Rider side
  // ---------------------------------------------------------------------------

  /// Open jobs near the rider, nearest first, matched by PostGIS.
  Future<Result<List<NearbyJob>>> nearbyJobs({int radiusMetres = 15000}) =>
      guard(() async {
        final rows =
            await _client.rpc(
                  'nearby_pickups',
                  params: {'p_radius_metres': radiusMetres, 'p_limit': 50},
                )
                as List;
        return rows
            .map((r) => NearbyJob.fromRow(r as Map<String, dynamic>))
            .toList();
      });

  Future<Result<Pickup>> claimJob(String pickupId) => guard(() async {
    final row =
        await _client.rpc('claim_pickup', params: {'p_pickup_id': pickupId})
            as Map<String, dynamic>;
    return Pickup.fromRow(row);
  });

  Future<Result<List<Pickup>>> loadMyJobs({bool activeOnly = true}) =>
      guard(() async {
        final riderId = _client.auth.currentUser?.id;
        if (riderId == null) {
          throw const Failure(
            FailureKind.unauthorised,
            'Sign in to see your jobs.',
          );
        }
        var query = _client
            .from('pickup_requests')
            .select(_pickupSelect)
            .eq('rider_id', riderId);
        if (activeOnly) {
          query = query.inFilter('status', [
            'claimed',
            'en_route',
            'arrived',
            'collecting',
          ]);
        }
        final rows = await query.order('scheduled_for') as List;
        return rows
            .map((r) => Pickup.fromRow(r as Map<String, dynamic>))
            .toList();
      });

  /// Advances a job along the status machine. Illegal jumps are refused by a
  /// trigger, so this does not try to police the order itself.
  Future<Result<void>> advanceStatus(String pickupId, PickupStatus next) =>
      guard(
        () => _client
            .from('pickup_requests')
            .update({'status': next.wireName})
            .eq('id', pickupId),
      );

  Future<Result<Pickup>> completeJob(String pickupId) => guard(() async {
    final row =
        await _client.rpc('complete_pickup', params: {'p_pickup_id': pickupId})
            as Map<String, dynamic>;
    return Pickup.fromRow(row);
  });

  /// Everything the assigned rider needs for one job, including the customer's
  /// contact details while the job is live.
  Future<Result<Pickup>> loadJobDetails(String pickupId) => guard(() async {
    final rows =
        await _client.rpc('job_details', params: {'p_pickup_id': pickupId})
            as List;
    if (rows.isEmpty) {
      throw const Failure(FailureKind.notFound, 'That job no longer exists.');
    }
    final row = rows.first as Map<String, dynamic>;
    return Pickup(
      id: row['pickup_id'] as String,
      reference: (row['reference'] as String?) ?? '',
      status: PickupStatus.fromName(row['status'] as String?),
      scheduledFor: DateTime.parse(row['scheduled_for'] as String).toLocal(),
      totalPrice: (row['total_price'] as num?)?.toDouble() ?? 0,
      paymentMethod: PaymentMethod.fromName(row['payment_method'] as String?),
      position: LatLng(
        (row['pickup_lat'] as num).toDouble(),
        (row['pickup_lng'] as num).toDouble(),
      ),
      wasteTypeName: (row['waste_type'] as String?) ?? '',
      binSizeName: (row['bin_size'] as String?) ?? '',
      addressSummary: [
        row['street'],
        row['locality'],
        row['region'],
      ].whereType<String>().where((p) => p.isNotEmpty).join(', '),
      customerName: row['customer_name'] as String?,
      customerPhone: row['customer_phone'] as String?,
      notes: row['notes'] as String?,
    );
  });

  /// Caches a computed route so the customer's tracking screen can draw the
  /// same line and read the same instruction the rider is following.
  Future<Result<void>> saveRoute({
    required String pickupId,
    required String geometry,
    required double distanceMetres,
    required int durationSeconds,
    List<RouteStep> steps = const [],
    LatLng? origin,
  }) => guard(
    () => _client.rpc(
      'save_pickup_route',
      params: {
        'p_pickup_id': pickupId,
        'p_geometry': geometry,
        'p_distance_m': distanceMetres,
        'p_duration_s': durationSeconds,
        'p_steps': [
          for (final step in steps)
            {
              'instruction': step.instruction,
              'distance_m': step.distanceMetres,
              'duration_s': step.duration.inSeconds,
              'lat': step.location.latitude,
              'lng': step.location.longitude,
            },
        ],
        'p_origin_lat': origin?.latitude,
        'p_origin_lng': origin?.longitude,
      },
    ),
  );

  Future<Result<void>> setOnline(bool online) => guard(() async {
    final riderId = _client.auth.currentUser?.id;
    if (riderId == null) {
      throw const Failure(FailureKind.unauthorised, 'Sign in first.');
    }
    await _client
        .from('rider_profiles')
        .update({'is_online': online})
        .eq('id', riderId);
  });

  /// Reports position and, when a job is active, advances its trip progress.
  Future<Result<void>> pushPosition({
    required LatLng position,
    double? heading,
    double? speedMps,
    double? accuracyMetres,
    String? pickupId,
    double? distanceRemainingMetres,
    int? stepIndex,
    bool isOffRoute = false,
  }) => guard(
    () => _client.rpc(
      'push_rider_position',
      params: {
        'p_lat': position.latitude,
        'p_lng': position.longitude,
        'p_heading': heading,
        'p_speed_mps': speedMps,
        'p_accuracy_m': accuracyMetres,
        'p_pickup_id': pickupId,
        'p_distance_remaining_m': distanceRemainingMetres,
        'p_step_index': stepIndex,
        'p_is_off_route': isOffRoute,
      },
    ),
  );
}

final pickupRepositoryProvider = Provider<PickupRepository>(
  (ref) => PickupRepository(ref.watch(supabaseClientProvider)),
);

/// The catalogue rarely changes, so it is cached on device and refreshed behind
/// whatever was shown. Without this the booking screen cannot render its waste
/// types or prices until the network answers, which on a poor connection means
/// staring at a spinner before you can even start a booking.
final catalogueProvider = FutureProvider<PickupCatalogue>((ref) async {
  final repository = ref.watch(pickupRepositoryProvider);
  final cache = ref.watch(localCacheProvider);

  final cached = cache.read<PickupCatalogue>(
    LocalCache.catalogue,
    (json) => _catalogueFromJson(json as Map<String, dynamic>),
    maxAge: const Duration(days: 1),
  );

  final result = await repository.loadCatalogue();
  return switch (result) {
    Ok(:final value) => () {
      cache.write(
        LocalCache.catalogue,
        _catalogueToJson(value),
        ttl: const Duration(days: 1),
      );
      return value;
    }(),
    // Falling back to cache rather than failing is the point: an offline
    // customer can still see what the service offers.
    Err(:final failure) => cached ?? (throw failure),
  };
});

Map<String, dynamic> _catalogueToJson(PickupCatalogue c) => {
  'wasteTypes': [
    for (final w in c.wasteTypes)
      {
        'id': w.id,
        'slug': w.slug,
        'name': w.name,
        'description': w.description,
        'accent_color': w.accentColor,
        'base_price': w.basePrice,
      },
  ],
  'binSizes': [
    for (final b in c.binSizes)
      {
        'id': b.id,
        'slug': b.slug,
        'name': b.name,
        'capacity_litres': b.capacityLitres,
        'price_multiplier': b.priceMultiplier,
      },
  ],
  'addons': [
    for (final a in c.addons)
      {
        'id': a.id,
        'slug': a.slug,
        'name': a.name,
        'description': a.description,
        'price': a.price,
      },
  ],
};

PickupCatalogue _catalogueFromJson(Map<String, dynamic> json) =>
    PickupCatalogue(
      wasteTypes: [
        for (final w in json['wasteTypes'] as List)
          WasteType.fromRow(w as Map<String, dynamic>),
      ],
      binSizes: [
        for (final b in json['binSizes'] as List)
          BinSize.fromRow(b as Map<String, dynamic>),
      ],
      addons: [
        for (final a in json['addons'] as List)
          ServiceAddon.fromRow(a as Map<String, dynamic>),
      ],
    );

final addressesProvider = FutureProvider.autoDispose<List<Address>>((
  ref,
) async {
  final result = await ref.watch(pickupRepositoryProvider).loadAddresses();
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});

/// First page of the customer's pickups. Later pages are pulled by the screen's
/// own paging controller rather than by widening this provider.
final myPickupsProvider = FutureProvider.autoDispose.family<Page<Pickup>, bool>(
  (ref, activeOnly) async {
    final result = await ref
        .watch(pickupRepositoryProvider)
        .loadMyPickups(activeOnly: activeOnly);
    return switch (result) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
  },
);
