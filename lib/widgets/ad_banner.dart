import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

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
    if (kDebugMode) {
      return BannerAd.testAdUnitId; // テスト用
    }
    // ★本番は自分のユニットIDに置換
    if (Platform.isAndroid) {
      return 'ca-app-pub-xxxxxxxxxxxxxxxx/aaaaaaaaaa';
    } else {
      return 'ca-app-pub-xxxxxxxxxxxxxxxx/bbbbbbbbbb';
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
