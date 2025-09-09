import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart'; // ★ 追加：kDebugMode 用
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/battery_monitor_service.dart';

Future<void> _initAds() async {
  await MobileAds.instance.initialize();
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initNotifications();
  if (Platform.isAndroid) {
    await initializeBackgroundService();
  }
  await _initAds(); // 広告SDK初期化
  runApp(const BatteryNotifierApp());
}

class BatteryNotifierApp extends StatelessWidget {
  const BatteryNotifierApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Battery Notifier',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _battery = Battery();
  int _level = 0;
  BatteryState _state = BatteryState.unknown;
  bool _lowSound = true;
  bool _fullSound = true;
  bool _serviceRunning = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPrefs();
    _refreshBattery();

    // フォアグラウンドでの簡易更新（iOS想定）
    _battery.onBatteryStateChanged.listen((s) async {
      _state = s;
      _level = await _battery.batteryLevel;
      if (mounted) setState(() {});
    });

    _requestAndroidNotificationPermissionIfNeeded();
  }

  Future<void> _requestAndroidNotificationPermissionIfNeeded() async {
    if (!Platform.isAndroid) return;
    final androidPlugin = notifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.requestNotificationsPermission();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _lowSound = p.getBool('lowSound') ?? true;
      _fullSound = p.getBool('fullSound') ?? true;
    });
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('lowSound', _lowSound);
    await p.setBool('fullSound', _fullSound);
  }

  Future<void> _refreshBattery() async {
    _level = await _battery.batteryLevel;
    _state = await _battery.batteryState;
    if (mounted) setState(() {});
  }

  Future<void> _startService() async {
    if (Platform.isAndroid) {
      final service = FlutterBackgroundService();
      final isRunning = await service.isRunning();
      if (!isRunning) {
        await service.startService();
      }
      setState(() => _serviceRunning = true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('iOSは起動中のみ監視します（終了状態では不可）')),
      );
    }
  }

  Future<void> _stopService() async {
    if (Platform.isAndroid) {
      final service = FlutterBackgroundService();
      service.invoke('stopService');
      setState(() => _serviceRunning = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshBattery();
    }
  }

  @override
  Widget build(BuildContext context) {
    final charging = _state == BatteryState.charging || _state == BatteryState.full;

    return Scaffold(
      appBar: AppBar(title: const Text('Battery Notifier')),
      body: RefreshIndicator(
        onRefresh: _refreshBattery,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                title: Text('現在の残量：$_level%'),
                subtitle: Text('状態：${_state.name}'),
                trailing: Icon(charging ? Icons.battery_charging_full : Icons.battery_std),
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              title: const Text('5%以下になったら通知（音あり）'),
              subtitle: const Text('非充電時に5%以下で通知します'),
              value: _lowSound,
              onChanged: (v) async {
                setState(() => _lowSound = v);
                await _savePrefs();
              },
            ),
            SwitchListTile(
              title: const Text('95%に達したら通知（音あり）'),
              subtitle: const Text('充電中に95%で通知します'),
              value: _fullSound,
              onChanged: (v) async {
                setState(() => _fullSound = v);
                await _savePrefs();
              },
            ),
            const SizedBox(height: 12),
            if (Platform.isAndroid)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FilledButton.icon(
                    onPressed: _startService,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Android監視を開始（常駐）'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _stopService,
                    icon: const Icon(Icons.stop),
                    label: const Text('監視を停止'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '※ 省電力設定でアプリを「最適化しない」にすると安定します。\n'
                    '※ 常駐中はステータスバーに通知が出ます（Android仕様）。',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            if (Platform.isIOS)
              const Text(
                '※ iOSではアプリ起動中のみ動作します。アプリを終了（スワイプでキル）すると監視できません。',
                style: TextStyle(fontSize: 12),
              ),

            const SizedBox(height: 16),

            // 広告（デバッグ: テスト広告 / リリース: 本番ID）
            const Center(child: AdBanner()),

            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// シンプルなバナー広告ウィジェット
class AdBanner extends StatefulWidget {
  const AdBanner({super.key, this.size = AdSize.banner});
  final AdSize size;

  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  BannerAd? _ad;
  bool _loaded = false;

  String get _unitId {
    // ★ デバッグ時は常にテスト広告を使う（誤クリック対策）
    if (kDebugMode) return BannerAd.testAdUnitId;

    // ★ リリースビルド時の本番ID切替
    if (Platform.isIOS) {
      // あなたの iOS バナー広告ユニットID
      return 'ca-app-pub-3585644693335870/3848669414';
    } else {
      // Android は本番ユニットIDが用意できるまでテストを継続
      return BannerAd.testAdUnitId;
      // 本番IDができたら↓に差し替え
      // return 'ca-app-pub-xxxxxxxxxxxxxxxx/aaaaaaaaaa';
    }
  }

  @override
  void initState() {
    super.initState();
    _ad = BannerAd(
      size: widget.size,
      adUnitId: _unitId,
      listener: BannerAdListener(
        onAdLoaded: (_) => setState(() => _loaded = true),
        onAdFailedToLoad: (ad, err) {
          debugPrint('Banner failed to load: $err');
          ad.dispose();
        },
      ),
      request: const AdRequest(),
    )..load();
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _ad == null) return const SizedBox.shrink();
    return SizedBox(
      width: _ad!.size.width.toDouble(),
      height: _ad!.size.height.toDouble(),
      child: AdWidget(ad: _ad!),
    );
  }
}
