import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// The sound and the heads up banner for a new job.
///
/// `flutter_local_notifications` has been a dependency since the first rider
/// build and nothing ever called it, so a rider with the app in their pocket
/// learned about a job by taking the phone out and looking. A courier app that
/// only works while you stare at it is not a courier app.
///
/// This is a local notification rather than a push, deliberately. The offer
/// already arrives over the Realtime socket the app holds open while online,
/// so there is nothing for a push service to add while the app is running, and
/// no Firebase credentials are needed to ship it. The limit is honest and
/// worth writing down: with the app killed by the system there is no socket
/// and no alert. Closing that gap needs FCM and a server key, which is a
/// separate piece of work.
class JobAlerts {
  JobAlerts(this._plugin);

  final FlutterLocalNotificationsPlugin _plugin;

  static const _channelId = 'job_offers';

  /// Max importance, so Android shows it over whatever is on screen and makes
  /// a sound. A job offer that arrives silently in the shade is a job lost.
  static const _android = AndroidNotificationDetails(
    _channelId,
    'Job offers',
    channelDescription: 'A pickup has come up near you.',
    importance: Importance.max,
    priority: Priority.high,
    category: AndroidNotificationCategory.call,
    fullScreenIntent: true,
    enableVibration: true,
  );

  var _ready = false;

  /// Prepares the plugin and asks for permission to post.
  ///
  /// Safe to call more than once and safe to fail: a rider who refuses
  /// notifications still sees offers in the app, so nothing here is allowed to
  /// throw into a screen.
  Future<void> start() async {
    if (_ready) return;
    try {
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      _ready = true;
    } catch (_) {
      // No notification channel is a degraded experience, not a broken app.
    }
  }

  /// Rings once for one offer.
  ///
  /// The id is derived from the offer so the same job cannot stack up two
  /// banners if the row is delivered twice.
  Future<void> ring({
    required String offerId,
    required String title,
    required String body,
  }) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        offerId.hashCode & 0x7fffffff,
        title,
        body,
        const NotificationDetails(
          android: _android,
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
          ),
        ),
      );
    } catch (_) {
      // Same reasoning as above.
    }
  }

  /// Takes the banner away once the job is gone, so a rider does not tap an
  /// offer somebody else already took.
  Future<void> clear(String offerId) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(offerId.hashCode & 0x7fffffff);
    } catch (_) {
      // Nothing to do: the banner is cosmetic at this point.
    }
  }
}
