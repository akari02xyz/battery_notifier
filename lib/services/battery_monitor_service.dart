import 'dart:async';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_background_service/android.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'; // for WidgetsFlutterBinding
import 'package:flutter/services.dart';

const _channelId = 'battery_notifier_channel';
const _channelName = 'Battery Notifier';
const _lowId = 1001;
const _fullId = 1002;

/// ヒステリシス
const _lowThreshold = 5;
const _lowReset = 7;
const _fullThreshold = 95;
const _fullReset = 90;

final FlutterLocalNotificationsPlugin notifications =
    FlutterLocalNotificationsPlugin();

Future<void> initNotifications() async {
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  final iosInit = DarwinInitializationSettings(
    requestAlertPermission: true,
    requestBadgePermission: false,
    requestSoundPermission: true,
  );
  final init = InitializationSettings(android: androidInit, iOS: iosInit);
  await notifications.initialize(init);

  // Android 通知チャネル作成
  if (Platform.isAndroid) {
    final android =
        AndroidNotificationChannel(_channelId, _channelName, importance: Importance.high);
    final androidPlugin = notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(android);
  }
}

Future<void> showBatteryNotification({
  required int id,
  required String title,
  required String body,
  required bool playSound,
}) async {
  final android = AndroidNotificationDetails(
    _channelId,
    _channelName,
    priority: Priority.high,
    importance: Importance.high,
    playSound: playSound,
    // 音を消すときは null or 無音設定
    sound: playSound ? null : const RawResourceAndroidNotificationSound(''),
    // Android 13+ でバイブのみ通知にしたい場合は playSound:false でOK
  );
  final ios = DarwinNotificationDetails(
    presentAlert: true,
    presentSound: playSound,
  );

  await notifications.show(
    id,
    title,
    body,
    NotificationDetails(android: android, iOS: ios),
  );
}

/// Android：フォアグラウンドサービス初期化
Future<void> initializeBackgroundService() async {
  final service = FlutterBackgroundService();

  await service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: onStart,
      autoStart: false, // ユーザーが明示開始
      isForegroundMode: true,
      notificationChannelId: _channelId,
      initialNotificationTitle: 'Battery Notifier 実行中',
      initialNotificationContent: 'バッテリーを監視しています…',
      foregroundServiceNotificationId: 9999,
    ),
    iosConfiguration: IosConfiguration(
      // iOSは常駐不可。ここでは前面時だけDart側で監視する方針。
      autoStart: false,
      onForeground: onStart,
      onBackground: _iosBackgroundHandler,
    ),
  );
}

/// iOS 背景ハンドラ（実質使わない）
bool _iosBackgroundHandler(ServiceInstance service) {
  return true;
}

/// サービスのエントリポイント（別Isolate）
@pragma('vm:entry-point')
Future<void> onStart(ServiceInstance service) async {
  // プラグイン登録
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  final battery = Battery();
  final prefs = await SharedPreferences.getInstance();
  await initNotifications();

  // 直近状態（重複通知防止）
  bool lowSent = prefs.getBool('lowSent') ?? false;
  bool fullSent = prefs.getBool('fullSent') ?? false;

  // 監視ループ
  Timer.periodic(const Duration(seconds: 30), (timer) async {
    try {
      final level = await battery.batteryLevel; // 0..100
      final state = await battery.batteryState; // charging/discharging/full/unknown

      // 設定
      final lowSound = prefs.getBool('lowSound') ?? true;
      final fullSound = prefs.getBool('fullSound') ?? true;

      // 低残量（非充電時）
      final isCharging = state == BatteryState.charging || state == BatteryState.full;

      if (!isCharging && level <= _lowThreshold && !lowSent) {
        await showBatteryNotification(
          id: _lowId,
          title: 'バッテリー残量が少なくなっています',
          body: '$level%（5%以下で通知）',
          playSound: lowSound,
        );
        lowSent = true;
        await prefs.setBool('lowSent', true);
      }
      if (level >= _lowReset && lowSent) {
        // リセット
        lowSent = false;
        await prefs.setBool('lowSent', false);
      }

      // 充電95%以上
      if (isCharging && level >= _fullThreshold && !fullSent) {
        await showBatteryNotification(
          id: _fullId,
          title: '充電がほぼ完了しました',
          body: '$level%（95%で通知）',
          playSound: fullSound,
        );
        fullSent = true;
        await prefs.setBool('fullSent', true);
      }
      if (level <= _fullReset && fullSent) {
        fullSent = false;
        await prefs.setBool('fullSent', false);
      }

      // Android フォアグラウンド通知の本文を更新（任意）
      if (service is AndroidServiceInstance) {
        await service.setForegroundNotificationInfo(
          title: 'Battery Notifier 実行中',
          content: '残量: $level% / 状態: ${describeEnum(state)}',
        );
      }
    } catch (_) {
      // 例外は握りつぶし
    }
  });

  // 停止要求ハンドリング
  service.on('stopService').listen((_) {
    service.stopSelf();
  });
}
