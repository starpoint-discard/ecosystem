import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import '../../../core/core.dart';

/// A waste stream from the catalogue, priced by the database.
class WasteType {
  const WasteType({
    required this.id,
    required this.slug,
    required this.name,
    required this.description,
    required this.accentColor,
    required this.basePrice,
  });

  final String id;
  final String slug;
  final String name;
  final String description;
  final String accentColor;
  final double basePrice;

  /// The design system stream, so the tint matches the Waste Types screen.
  WasteStream? get stream => WasteStream.fromSlug(slug);

  factory WasteType.fromRow(Map<String, dynamic> row) => WasteType(
    id: row['id'] as String,
    slug: row['slug'] as String,
    name: row['name'] as String,
    description: (row['description'] as String?) ?? '',
    accentColor: (row['accent_color'] as String?) ?? '#ffffff',
    basePrice: (row['base_price'] as num).toDouble(),
  );
}

class BinSize {
  const BinSize({
    required this.id,
    required this.slug,
    required this.name,
    required this.capacityLitres,
    required this.priceMultiplier,
  });

  final String id;
  final String slug;
  final String name;
  final int capacityLitres;
  final double priceMultiplier;

  factory BinSize.fromRow(Map<String, dynamic> row) => BinSize(
    id: row['id'] as String,
    slug: row['slug'] as String,
    name: row['name'] as String,
    capacityLitres: (row['capacity_litres'] as num).toInt(),
    priceMultiplier: (row['price_multiplier'] as num).toDouble(),
  );
}

class ServiceAddon {
  const ServiceAddon({
    required this.id,
    required this.slug,
    required this.name,
    required this.description,
    required this.price,
  });

  final String id;
  final String slug;
  final String name;
  final String description;
  final double price;

  factory ServiceAddon.fromRow(Map<String, dynamic> row) => ServiceAddon(
    id: row['id'] as String,
    slug: row['slug'] as String,
    name: row['name'] as String,
    description: (row['description'] as String?) ?? '',
    price: (row['price'] as num).toDouble(),
  );
}

/// Everything the catalogue offers, fetched once per session.
class PickupCatalogue {
  const PickupCatalogue({
    required this.wasteTypes,
    required this.binSizes,
    required this.addons,
  });

  final List<WasteType> wasteTypes;
  final List<BinSize> binSizes;
  final List<ServiceAddon> addons;

  ServiceAddon? addonBySlug(String slug) {
    for (final addon in addons) {
      if (addon.slug == slug) return addon;
    }
    return null;
  }
}

/// A price the database calculated. Never computed on the client.
class PickupQuote {
  const PickupQuote({
    required this.basePrice,
    required this.addonsPrice,
    required this.totalPrice,
  });

  final double basePrice;
  final double addonsPrice;
  final double totalPrice;

  static const zero = PickupQuote(basePrice: 0, addonsPrice: 0, totalPrice: 0);

  factory PickupQuote.fromRow(Map<String, dynamic> row) => PickupQuote(
    basePrice: (row['base_price'] as num).toDouble(),
    addonsPrice: (row['addons_price'] as num).toDouble(),
    totalPrice: (row['total_price'] as num).toDouble(),
  );
}

enum PickupStatus {
  pending,
  claimed,
  enRoute,
  arrived,
  collecting,
  completed,
  cancelled,
  failed;

  static PickupStatus fromName(String? value) => switch (value) {
    'claimed' => PickupStatus.claimed,
    'en_route' => PickupStatus.enRoute,
    'arrived' => PickupStatus.arrived,
    'collecting' => PickupStatus.collecting,
    'completed' => PickupStatus.completed,
    'cancelled' => PickupStatus.cancelled,
    'failed' => PickupStatus.failed,
    _ => PickupStatus.pending,
  };

  /// The database spelling, for filters and updates.
  String get wireName => switch (this) {
    PickupStatus.enRoute => 'en_route',
    _ => name,
  };

  String get label => switch (this) {
    PickupStatus.pending => 'Waiting for a rider',
    PickupStatus.claimed => 'Rider assigned',
    PickupStatus.enRoute => 'On the way',
    PickupStatus.arrived => 'Rider has arrived',
    PickupStatus.collecting => 'Collecting',
    PickupStatus.completed => 'Completed',
    PickupStatus.cancelled => 'Cancelled',
    PickupStatus.failed => 'Not completed',
  };

  bool get isActive => switch (this) {
    PickupStatus.pending ||
    PickupStatus.claimed ||
    PickupStatus.enRoute ||
    PickupStatus.arrived ||
    PickupStatus.collecting => true,
    _ => false,
  };

  /// A customer may cancel until the rider is at the door.
  bool get isCancellable => switch (this) {
    PickupStatus.pending ||
    PickupStatus.claimed ||
    PickupStatus.enRoute => true,
    _ => false,
  };

  /// Only a pending job can still have its details changed.
  bool get isEditable => this == PickupStatus.pending;
}

enum PaymentMethod {
  mobileMoney('mobile_money', 'Mobile Money'),
  cashOnPickup('cash_on_pickup', 'Cash on Pick-Up');

  const PaymentMethod(this.wireName, this.label);

  final String wireName;
  final String label;

  static PaymentMethod fromName(String? value) => value == 'mobile_money'
      ? PaymentMethod.mobileMoney
      : PaymentMethod.cashOnPickup;
}

/// A saved address the customer collects from.
class Address {
  const Address({
    required this.id,
    required this.label,
    required this.position,
    this.digitalAddress,
    this.street = '',
    this.locality = '',
    this.region = '',
    this.landmark,
    this.isDefault = false,
  });

  final String id;
  final String label;
  final LatLng position;
  final String? digitalAddress;
  final String street;
  final String locality;
  final String region;
  final String? landmark;
  final bool isDefault;

  /// One line summary, as shown under the map on the request screen.
  String get summary => summaryFrom(street, locality, region);

  /// The same summary, built straight from an embedded address map.
  ///
  /// A pickup embeds only `street, locality, region` and needs nothing else
  /// from the address, so it must not have to construct a whole [Address] to
  /// read one line of text. Doing that is what broke every pickup read: the
  /// embed carries no `id`, and [Address.fromRow] requires one.
  static String summaryOfRow(Map<String, dynamic>? row) => row == null
      ? ''
      : summaryFrom(
          (row['street'] as String?) ?? '',
          (row['locality'] as String?) ?? '',
          (row['region'] as String?) ?? '',
        );

  static String summaryFrom(String street, String locality, String region) {
    final parts = [street, locality, region].where((p) => p.isNotEmpty);
    return parts.isEmpty ? 'Dropped pin' : parts.join(', ');
  }

  /// PostGIS reads and writes points as EWKT, which keeps the SRID explicit.
  static LatLng? parsePoint(Object? value) {
    if (value is Map && value['coordinates'] is List) {
      final coords = value['coordinates'] as List;
      return LatLng(
        (coords[1] as num).toDouble(),
        (coords[0] as num).toDouble(),
      );
    }
    if (value is String) {
      final match = RegExp(
        r'POINT\s*\(\s*(-?[\d.]+)\s+(-?[\d.]+)\s*\)',
      ).firstMatch(value);
      if (match != null) {
        return LatLng(
          double.parse(match.group(2)!),
          double.parse(match.group(1)!),
        );
      }
      return _pointFromEwkbHex(value);
    }
    return null;
  }

  /// Decodes the hex PostGIS actually sends back.
  ///
  /// This is the format that matters, and it was the one shape this parser did
  /// not handle. The app writes a point as EWKT through [toEwkt], and the tests
  /// asserted that same text, but PostgREST reads a geography column back as
  /// **EWKB hex**: `0101000020E6100000...`. That matched neither branch above,
  /// so every pickup fell through to the Accra fallback and was drawn, listed
  /// and navigated to at one hardcoded point rather than where it actually was.
  ///
  /// Layout: one byte of endianness, a four byte type with the SRID flag set,
  /// a four byte SRID, then longitude and latitude as doubles. Only a single
  /// point is decoded, which is the only geometry any column here stores.
  static LatLng? _pointFromEwkbHex(String value) {
    final hex = value.trim();
    // 21 bytes minimum: 1 + 4 + 4 + 16, as 42 hex characters.
    if (hex.length < 42 || hex.length.isOdd) return null;

    final bytes = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < bytes.length; i++) {
      final byte = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
      if (byte == null) return null;
      bytes[i] = byte;
    }

    final data = ByteData.sublistView(bytes);
    final little = bytes[0] == 1;
    final endian = little ? Endian.little : Endian.big;
    if (bytes[0] != 0 && bytes[0] != 1) return null;

    final type = data.getUint32(1, endian);
    // Low bits carry the geometry type; 0x20000000 marks an embedded SRID.
    final hasSrid = (type & 0x20000000) != 0;
    if ((type & 0xFF) != 1) return null;

    final offset = hasSrid ? 9 : 5;
    if (bytes.length < offset + 16) return null;

    final longitude = data.getFloat64(offset, endian);
    final latitude = data.getFloat64(offset + 8, endian);
    if (latitude.abs() > 90 || longitude.abs() > 180) return null;
    return LatLng(latitude, longitude);
  }

  static String toEwkt(LatLng position) =>
      'SRID=4326;POINT(${position.longitude} ${position.latitude})';

  factory Address.fromRow(Map<String, dynamic> row) => Address(
    id: row['id'] as String,
    label: (row['label'] as String?) ?? 'Home',
    position: parsePoint(row['location']) ?? const LatLng(5.556, -0.1969),
    digitalAddress: row['digital_address'] as String?,
    street: (row['street'] as String?) ?? '',
    locality: (row['locality'] as String?) ?? '',
    region: (row['region'] as String?) ?? '',
    landmark: row['landmark'] as String?,
    isDefault: (row['is_default'] as bool?) ?? false,
  );
}

/// A booked pickup, as both apps read it.
class Pickup {
  const Pickup({
    required this.id,
    required this.reference,
    required this.status,
    required this.scheduledFor,
    required this.totalPrice,
    required this.paymentMethod,
    required this.position,
    this.wasteTypeName = '',
    this.binSizeName = '',
    this.addressSummary = '',
    this.riderId,
    this.riderName,
    this.customerName,
    this.customerPhone,
    this.notes,
    this.createdAt,
  });

  final String id;
  final String reference;
  final PickupStatus status;
  final DateTime scheduledFor;
  final double totalPrice;
  final PaymentMethod paymentMethod;
  final LatLng position;
  final String wasteTypeName;
  final String binSizeName;
  final String addressSummary;
  final String? riderId;
  final String? riderName;

  /// Present only when the pickup was read through `job_details`, and only
  /// while the job is live. The database withholds contact details otherwise.
  final String? customerName;
  final String? customerPhone;

  final String? notes;
  final DateTime? createdAt;

  factory Pickup.fromRow(Map<String, dynamic> row) {
    // PostgREST returns embedded relations as nested maps, so a join arrives
    // as a child object rather than a flattened column.
    final wasteType = row['waste_types'] as Map<String, dynamic>?;
    final binSize = row['bin_sizes'] as Map<String, dynamic>?;
    final address = row['addresses'] as Map<String, dynamic>?;
    // rider_id points at rider_profiles, so the operator's name arrives nested
    // inside that row rather than directly on the embed.
    final riderProfile = row['rider'] as Map<String, dynamic>?;
    final rider = riderProfile?['profiles'] as Map<String, dynamic>?;

    return Pickup(
      id: row['id'] as String,
      reference: (row['reference'] as String?) ?? '',
      status: PickupStatus.fromName(row['status'] as String?),
      scheduledFor: DateTime.parse(row['scheduled_for'] as String).toLocal(),
      totalPrice: (row['total_price'] as num?)?.toDouble() ?? 0,
      paymentMethod: PaymentMethod.fromName(row['payment_method'] as String?),
      position:
          Address.parsePoint(row['location']) ?? const LatLng(5.556, -0.1969),
      wasteTypeName: (wasteType?['name'] as String?) ?? '',
      binSizeName: (binSize?['name'] as String?) ?? '',
      addressSummary: Address.summaryOfRow(address),
      riderId: row['rider_id'] as String?,
      riderName: rider?['full_name'] as String?,
      customerName: row['customer_name'] as String?,
      customerPhone: row['customer_phone'] as String?,
      notes: row['notes'] as String?,
      createdAt: switch (row['created_at']) {
        final String value => DateTime.tryParse(value)?.toLocal(),
        _ => null,
      },
    );
  }
}

/// An open job as the rider's feed shows it, with distance already computed.
class NearbyJob {
  const NearbyJob({
    required this.id,
    required this.reference,
    required this.scheduledFor,
    required this.totalPrice,
    required this.wasteType,
    required this.binSize,
    required this.locality,
    required this.distanceMetres,
    this.position,
  });

  final String id;
  final String reference;
  final DateTime scheduledFor;
  final double totalPrice;
  final String wasteType;
  final String binSize;
  final String locality;
  final double distanceMetres;

  /// Where the job is, so it can be drawn rather than only described.
  ///
  /// Nullable because an offer notification written before this existed has no
  /// coordinates in it, and a rider should still see that job.
  final LatLng? position;

  String get distanceLabel => formatDistance(distanceMetres);

  factory NearbyJob.fromRow(Map<String, dynamic> row) => NearbyJob(
    id: row['id'] as String,
    reference: (row['reference'] as String?) ?? '',
    scheduledFor: DateTime.parse(row['scheduled_for'] as String).toLocal(),
    totalPrice: (row['total_price'] as num?)?.toDouble() ?? 0,
    wasteType: (row['waste_type'] as String?) ?? '',
    binSize: (row['bin_size'] as String?) ?? '',
    locality: (row['locality'] as String?) ?? '',
    distanceMetres: (row['distance_m'] as num?)?.toDouble() ?? 0,
    position: switch ((row['lat'], row['lng'])) {
      (final num lat, final num lng) => LatLng(lat.toDouble(), lng.toDouble()),
      _ => null,
    },
  );
}
