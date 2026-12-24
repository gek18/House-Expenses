import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _unit(String android, String ios) =>
    'ca-app-pub-3940256099942544/${Platform.isAndroid ? android : ios}';

class AdScope extends InheritedNotifier<Ads> {
  const AdScope({super.key, required super.notifier, required super.child});
  static Ads? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AdScope>()?.notifier;
}

class Ads extends ChangeNotifier {
  Ads({this.account = ''}) {
    _preferences = _readPreferences();
  }
  final String account;
  late final Future<void> _preferences;
  bool personalized = false;
  int _policyRevision = 0;
  String get _personalizationKey => 'adPersonalization.$account';
  Future<void> _readPreferences() async {
    try {
      final optIn = await _prefs.getBool(_personalizationKey) ?? false;
      if (_closed) return;
      personalized = optIn;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setPersonalized(bool value) async {
    await _preferences;
    if (_closed) return;
    personalized = value;
    _policyRevision++;
    _clear();
    notifyListeners();
    try {
      await _prefs.setBool(_personalizationKey, value);
    } catch (_) {
      if (_closed) return;
      personalized = false;
      _policyRevision++;
      _clear();
      notifyListeners();
    }
    _preload();
  }

  AdRequest get request =>
      AdRequest(nonPersonalizedAds: personalized ? null : true);
  final _watch = Stopwatch()..start();
  final _prefs = SharedPreferencesAsync();
  static const _key = 'lastFullScreen';
  int? _last;
  bool _closed = false,
      _consent = false,
      _free = false,
      _loading = false,
      _asked = false;
  bool privacy = false;
  bool get enabled => !_closed && _free && _consent;
  InterstitialAd? _ad;
  Timer? _expiry;
  Timer? _retry;

  void pause() => _watch
    ..stop()
    ..reset();
  void resume() {
    _watch.start();
    _preload();
  }

  void setFree(bool free) {
    if (_closed || _free == free) return;
    _free = free;
    if (!free) {
      _clear();
    } else if (!_asked) {
      _asked = true;
      _request();
    } else {
      _preload();
    }
    notifyListeners();
  }

  Future<void> _request() async {
    try {
      await _preferences;
      if (_closed) return;
      _last = await _prefs.getInt(_key) ?? 0;
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () {
          ConsentForm.loadAndShowConsentFormIfRequired((_) => _check());
        },
        (_) => _check(),
      );
    } catch (_) {
      _asked = false;
    }
  }

  Future<void> _check() async {
    try {
      final info = ConsentInformation.instance;
      privacy =
          await info.getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
      final allowed = await info.canRequestAds();
      if (allowed) await MobileAds.instance.initialize();
      if (_closed) return;
      _consent = allowed;
      notifyListeners();
      _preload();
    } catch (_) {
      _asked = false;
    }
  }

  void options() {
    _policyRevision++;
    _consent = false;
    _clear();
    notifyListeners();
    ConsentForm.showPrivacyOptionsForm((_) => _check());
  }

  int get _wait =>
      (_last ?? 0) +
      const Duration(hours: 6).inMilliseconds -
      DateTime.now().millisecondsSinceEpoch;
  void _clear() {
    _expiry?.cancel();
    _retry?.cancel();
    _ad?.dispose();
    _ad = null;
  }

  Future<void> _preload() async {
    if (!enabled || _last == null || _loading || _ad != null) return;
    _retry?.cancel();
    if (_wait > 0) {
      _retry = Timer(Duration(milliseconds: _wait), _preload);
      return;
    }
    _loading = true;
    final revision = _policyRevision;
    try {
      await InterstitialAd.load(
        adUnitId: _unit('1033173712', '4411468910'),
        request: request,
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _loading = false;
            if (!enabled || revision != _policyRevision) {
              ad.dispose();
              _preload();
              return;
            }
            _ad = ad;
            _expiry = Timer(const Duration(minutes: 55), () {
              _clear();
              _preload();
            });
          },
          onAdFailedToLoad: (_) {
            _loading = false;
          },
        ),
      );
    } catch (_) {
      _loading = false;
    }
  }

  void finishedReview() {
    final ad = _ad;
    if (!enabled ||
        !_watch.isRunning ||
        _watch.elapsed.inSeconds < 30 ||
        _wait > 0 ||
        ad == null) {
      return;
    }
    _ad = null;
    _expiry?.cancel();
    _last = DateTime.now().millisecondsSinceEpoch;
    _prefs.setInt(_key, _last!).catchError((_) {});
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (a) {
        a.dispose();
        _preload();
      },
      onAdFailedToShowFullScreenContent: (a, _) {
        a.dispose();
        _preload();
      },
    );
    ad.show().catchError((_) {
      ad.dispose();
    });
  }

  @override
  void dispose() {
    _closed = true;
    _clear();
    super.dispose();
  }
}

class AdSlot extends StatelessWidget {
  const AdSlot({super.key, this.native = false});
  final bool native;
  @override
  Widget build(BuildContext context) {
    final ads = AdScope.of(context);
    if (ads == null || !ads.enabled) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (_, bounds) {
        final width = bounds.maxWidth.floor();
        if (width < 280) return const SizedBox.shrink();
        return _Placement(
          key: ValueKey((width, native, ads._policyRevision)),
          request: ads.request,
          width: width,
          native: native,
        );
      },
    );
  }
}

class _Placement extends StatefulWidget {
  const _Placement({
    required super.key,
    required this.width,
    required this.native,
    required this.request,
  });
  final int width;
  final AdRequest request;
  final bool native;
  @override
  State<_Placement> createState() => _PlacementState();
}

class _PlacementState extends State<_Placement> {
  AdWithView? _ad;
  bool _loaded = false, _failed = false;
  int _height = 90;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _ready(Ad ad) {
    if (mounted) setState(() => _loaded = true);
  }

  void _fail(Ad ad, LoadAdError error) {
    if (!mounted) return;
    ad.dispose();
    setState(() {
      _ad = null;
      _failed = true;
    });
  }

  Future<void> _load() async {
    try {
      if (widget.native) {
        _height = 120;
        _ad = NativeAd(
          adUnitId: _unit('2247696110', '3986624511'),
          request: widget.request,
          nativeTemplateStyle: NativeTemplateStyle(
            templateType: TemplateType.small,
          ),
          listener: NativeAdListener(
            onAdLoaded: _ready,
            onAdFailedToLoad: _fail,
          ),
        );
      } else {
        final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(
          widget.width,
        );
        if (!mounted) return;
        if (size == null) {
          setState(() => _failed = true);
          return;
        }
        _height = size.height;
        _ad = BannerAd(
          size: size,
          adUnitId: _unit('9214589741', '2435281174'),
          request: widget.request,
          listener: BannerAdListener(
            onAdLoaded: _ready,
            onAdFailedToLoad: _fail,
          ),
        );
      }
      await _ad!.load();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _failed
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: SizedBox(
            height: _height.toDouble(),
            width: widget.width.toDouble(),
            child: _loaded ? AdWidget(ad: _ad!) : null,
          ),
        );
}
