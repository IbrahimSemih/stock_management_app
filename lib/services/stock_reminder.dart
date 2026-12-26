import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

/// Telefonun kendi zamanlayıcısıyla her gün gösterilen bildirim. İnternet ya
/// da sunucu kullanmaz; uygulama kapalıyken de çalışır.
class StockReminder {
  static const _id = 1;
  static const _channel = 'low_stock';
  static final _plugin = FlutterLocalNotificationsPlugin();

  Future<void>? _ready;

  /// Bildirime dokununca çağrılır; uygulama bildirimle açıldıysa da.
  VoidCallback? onOpened;

  Future<void> _prepare() => _ready ??= () async {
        try {
          await _plugin.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('ic_stat_stock'),
              // İzin, hatırlatma açılırken istenir.
              iOS: DarwinInitializationSettings(
                requestAlertPermission: false,
                requestBadgePermission: false,
                requestSoundPermission: false,
              ),
            ),
            onDidReceiveNotificationResponse: (_) => onOpened?.call(),
          );
        } catch (_) {
          _ready = null; // Sonraki istek yeniden dener.
          rethrow;
        }
      }();

  /// Uygulamayı bu bildirim mi açtı?
  Future<bool> launchedApp() async {
    await _prepare();
    final details = await _plugin.getNotificationAppLaunchDetails();
    return details?.didNotificationLaunchApp ?? false;
  }

  /// Bildirim iznini ister; verilmediyse false.
  Future<bool> askPermission() async {
    await _prepare();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                  IOSFlutterLocalNotificationsPlugin>()
              ?.requestPermissions(alert: true, sound: true) ??
          false;
    }
    return await _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission() ??
        false;
  }

  /// Her gün [minutes] saatinde (gece yarısından beri dakika) gösterir;
  /// öncekinin yerine geçer.
  Future<void> schedule({
    required int minutes,
    required String title,
    required String body,
    required String channelName,
  }) async {
    await _prepare();
    await _plugin.zonedSchedule(
      id: _id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(next(minutes, DateTime.now()), tz.UTC),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channel,
          channelName,
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      // Dakikası dakikasına olması gerekmez; kesin alarm özel izin ister.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  Future<void> cancel() async {
    await _prepare();
    await _plugin.cancel(id: _id);
  }

  /// [now] anından sonra saatin ilk [minutes] olduğu an.
  @visibleForTesting
  static DateTime next(int minutes, DateTime now) {
    DateTime on(int day) => DateTime(
          now.year,
          now.month,
          day,
          minutes ~/ 60,
          minutes % 60,
        );
    final today = on(now.day);
    return today.isAfter(now) ? today : on(now.day + 1);
  }
}
