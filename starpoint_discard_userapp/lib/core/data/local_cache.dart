import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// On-device cache for data that is expensive to fetch and cheap to stale.
///
/// This service runs on patchy connections in Ghana, so a cold start that shows
/// nothing until the network answers is a real usability failure rather than a
/// polish item. Cached reads let a screen paint immediately with what was true
/// last time, then correct itself when the fetch lands.
///
/// Deliberately not a database. Nothing here is a source of truth: it holds
/// reference data and list snapshots, every entry carries an expiry, and losing
/// the lot costs one refetch. Anything that must be durable lives in Postgres.
class LocalCache {
  LocalCache(this._prefs);

  final SharedPreferences _prefs;

  static const _prefix = 'spd.cache.';

  /// Reads a cached value, or null when it is missing, expired or unreadable.
  ///
  /// A corrupt entry is treated as a miss rather than an error: the shape may
  /// have changed across an app update, and refetching is always safe.
  T? read<T>(String key, T Function(Object json) decode, {Duration? maxAge}) {
    final raw = _prefs.getString('$_prefix$key');
    if (raw == null) return null;

    try {
      final envelope = jsonDecode(raw) as Map<String, dynamic>;
      final storedAt = DateTime.fromMillisecondsSinceEpoch(
        envelope['at'] as int,
      );

      final age = DateTime.now().difference(storedAt);
      final limit = maxAge ?? Duration(seconds: envelope['ttl'] as int? ?? 0);
      if (limit > Duration.zero && age > limit) return null;

      return decode(envelope['data'] as Object);
    } catch (_) {
      unawaitedRemove(key);
      return null;
    }
  }

  Future<void> write(
    String key,
    Object data, {
    Duration ttl = const Duration(hours: 6),
  }) {
    return _prefs.setString(
      '$_prefix$key',
      jsonEncode({
        'at': DateTime.now().millisecondsSinceEpoch,
        'ttl': ttl.inSeconds,
        'data': data,
      }),
    );
  }

  /// How old the cached entry is, so a screen can say "as of ..." rather than
  /// presenting stale data as current.
  Duration? ageOf(String key) {
    final raw = _prefs.getString('$_prefix$key');
    if (raw == null) return null;
    try {
      final envelope = jsonDecode(raw) as Map<String, dynamic>;
      return DateTime.now().difference(
        DateTime.fromMillisecondsSinceEpoch(envelope['at'] as int),
      );
    } catch (_) {
      return null;
    }
  }

  void unawaitedRemove(String key) {
    _prefs.remove('$_prefix$key');
  }

  /// Clears everything this cache owns, leaving other preferences alone.
  ///
  /// Called on sign out, because one person's pickups must not be sitting on
  /// the device when the next person signs in on the same handset.
  Future<void> clear() async {
    for (final key
        in _prefs.getKeys().where((k) => k.startsWith(_prefix)).toList()) {
      await _prefs.remove(key);
    }
  }

  // Keys are declared here rather than typed at call sites, so a rename is a
  // compile error instead of a silent permanent cache miss.
  static const catalogue = 'catalogue';
  static const profile = 'profile';
  static const addresses = 'addresses';
  static const plans = 'plans';
  static const wasteTypes = 'waste_types';
  static const appSettings = 'app_settings';
  static String pickups(bool activeOnly) =>
      'pickups.${activeOnly ? 'active' : 'all'}';
}

/// Resolved once during startup so the cache is available synchronously.
///
/// Overridden in `main` after `SharedPreferences.getInstance()`, which keeps
/// every consumer free of an await just to read a cached value.
final localCacheProvider = Provider<LocalCache>(
  (ref) => throw StateError('localCacheProvider must be overridden in main()'),
);

/// The raw preference store, for the few facts that are about the device rather
/// than about the signed in person.
///
/// [LocalCache] is deliberately not the place for those: everything it holds is
/// namespaced under one prefix and wiped by [LocalCache.clear] on sign out, so
/// one person's data cannot sit on a shared handset waiting for the next. A
/// device level fact such as "onboarding has been seen" has to outlive that,
/// and giving it a cache entry would mean the walkthrough reappeared every time
/// somebody signed out.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw StateError(
    'sharedPreferencesProvider must be overridden in main()',
  ),
);

/// Wraps a fetch so it serves cache first and refreshes behind it.
///
/// The pattern this encodes: paint immediately with whatever was true last
/// time, then replace it when the network answers. On failure the cached value
/// stands rather than the screen showing an error over data the user can
/// perfectly well read.
Future<T> cachedFetch<T>({
  required LocalCache cache,
  required String key,
  required Future<T> Function() fetch,
  required Object Function(T value) encode,
  required T Function(Object json) decode,
  Duration ttl = const Duration(hours: 6),
  void Function(T cached)? onCachedValue,
}) async {
  final cached = cache.read<T>(key, decode, maxAge: ttl);
  if (cached != null) onCachedValue?.call(cached);

  try {
    final fresh = await fetch();
    await cache.write(key, encode(fresh), ttl: ttl);
    return fresh;
  } catch (error) {
    if (cached != null) return cached;
    rethrow;
  }
}
