import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show Supabase, FunctionException;

enum Plan {
  personal('personal_monthly', 1, 'شخصي', r'$0.99'),
  house('house4_monthly', 4, 'البيت', r'$2.99'),
  large('house6_monthly', 6, 'البيت الكبير', r'$3.99'),
  extended('house8_monthly', 8, 'البيت الموسّع', r'$4.99');

  const Plan(this.id, this.size, this.label, this.price);
  final String id, label, price;
  final int size;
}

typedef Data = Map<String, dynamic>;

class Plans extends ChangeNotifier {
  Plans(this.uid, this.houseId);
  final String uid, houseId;
  final _store = InAppPurchase.instance;
  final products = <String, ProductDetails>{};
  final _streams = <StreamSubscription>[];
  bool _loaded = false;
  Data? _home, _personal, _review, _elsewhere;
  Timer? _expiry, _retry;
  int _generation = 0;
  bool _reading = false, _again = false;
  DateTime _until(Data data) => DateTime.parse(data['until'] as String);
  bool _closed = false, busy = false, loading = true;
  String? message;
  String get platform => Platform.isIOS ? 'ios' : 'android';
  bool get ready => _loaded;
  bool _active(Data? p) => p != null && _until(p).isAfter(DateTime.now());
  bool get personal => _active(_personal);
  bool get covered => _active(_home) && (_home!['seats'] as List).contains(uid);
  int get capacity => _active(_home) ? _home!['size'] as int : 0;
  bool get buyer => capacity > 0 && _home!['buyer'] == uid;
  bool get reviewAccess => _active(_review);
  bool get otherHouse => _active(_elsewhere);
  int get ownedSize => buyer ? capacity : personal ? 1 : 0;
  bool get otherStore =>
      (buyer && _home!['platform'] != platform) ||
      (personal && _personal!['platform'] != platform);
  bool get apple => Platform.isIOS;
  bool eligible(Plan p, int residents) {
    if (!ready || loading || busy || !products.containsKey(p.id)) return false;
    if (reviewAccess || otherStore || otherHouse || (buyer && personal)) {
      return false;
    }
    if (p.size == 1) return !personal && (!covered || buyer);
    return residents >= 2 && (capacity == 0 || (buyer && p.size != capacity));
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  void start() {
    unawaited(refresh());
    _streams.add(
      _store.purchaseStream
          .asyncMap((items) async {
            for (final p in items) {
              if (!Plan.values.any((v) => v.id == p.productID)) continue;
              if (p.status == PurchaseStatus.pending) {
                busy = false;
                message = 'الدفع قيد الانتظار';
                _changed();
                continue;
              }
              try {
                if (p.status == PurchaseStatus.purchased ||
                    p.status == PurchaseStatus.restored) {
                  final params = {
                    'platform': platform,
                    'proof': Platform.isIOS
                        ? p.purchaseID
                        : p.verificationData.serverVerificationData,
                  };
                  final result = await _invoke('verify', params);
                  if (_closed) return;
                  final active = result['active'] == true;
                  await refresh();
                  if (_closed) return;
                  if (Platform.isAndroid) {
                    if (active &&
                        result['acknowledged'] != true &&
                        p.pendingCompletePurchase) {
                      await _store.completePurchase(p);
                    }
                    message = active
                        ? 'تم التحقق من الاشتراك'
                        : 'الاشتراك غير فعّال';
                    busy = false;
                    _changed();
                    continue;
                  }
                  message = active ? 'تم التحقق من الاشتراك' : 'الاشتراك منتهي';
                } else {
                  message = p.status == PurchaseStatus.error
                      ? 'تعذّر إتمام الشراء'
                      : 'تم إلغاء الشراء';
                }
                if (p.pendingCompletePurchase) await _store.completePurchase(p);
              } catch (error) {
                message = _error(
                  error,
                  'تعذّر التحقق من الاشتراك. أعد المحاولة عبر استعادة المشتريات.',
                );
              }
              busy = false;
              _changed();
            }
          })
          .listen(
            (_) {},
            onError: (_) {
              busy = false;
              message = 'تعذّر الاتصال بالمتجر';
              _changed();
            },
          ),
    );
  }

  Future<Data> _invoke(String action, Data params) async {
    final client = Supabase.instance.client;
    if (_closed || client.auth.currentUser?.id != uid) {
      throw StateError('Account changed');
    }
    final response = await client.functions
        .invoke('store-billing', body: {'action': action, ...params})
        .timeout(const Duration(seconds: 35));
    if (_closed || client.auth.currentUser?.id != uid) {
      throw StateError('Account changed');
    }
    return response.data as Data;
  }

  String _error(Object error, String fallback) {
    if (error is! FunctionException || error.details is! Map) return fallback;
    return switch (error.details['code']) {
      'checkout_busy' => 'بدأ أحد السكان شراء باقة للبيت. حاول بعد عشر دقائق.',
      'already_covered' => 'يوجد اشتراك فعّال. راجع حالة الباقات.',
      'other_home' => 'لديك باقة لبيت آخر. راجع اشتراكاتك في المتجر.',
      'other_store' => 'غيّر الباقة من المتجر الذي اشتريت منه الاشتراك.',
      'restore_first' => 'استعد مشترياتك بحساب المتجر الأصلي قبل تغيير الباقة.',
      'need_residents' => 'يتطلب شراء باقة البيت وجود شخصين على الأقل.',
      'wrong_owner' => 'هذه العملية مرتبطة بحساب آخر أو بيت سابق.',
      'pending' => 'الدفع قيد الانتظار.',
      'unavailable' => 'الشراء غير متاح حاليًا.',
      _ => fallback,
    };
  }

  Future<void> refresh() async {
    if (_closed) return;
    if (_reading) {
      _again = true;
      return;
    }
    _reading = true;
    _retry?.cancel();
    try {
      final client = Supabase.instance.client;
      if (client.auth.currentUser?.id != uid) return;
      final data =
          await client
                  .rpc('plan_status', params: {'target': houseId})
                  .timeout(const Duration(seconds: 12))
              as Data;
      if (_closed || client.auth.currentUser?.id != uid) return;
      _personal = data['personal_end'] == null
          ? null
          : {'until': data['personal_end'], 'platform': data['personal_platform']};
      _review = data['review_end'] == null ? null : {'until': data['review_end']};
      _elsewhere = data['other_home_end'] == null
          ? null
          : {'until': data['other_home_end']};
      _home = data['house_end'] == null
          ? null
          : {
              'until': data['house_end'],
              'buyer': data['buyer'] == true ? uid : null,
              'platform': data['platform'],
              'size': data['capacity'],
              'seats': [if (data['covered'] == true) uid],
            };
      _loaded = true;
      _tick();
    } catch (_) {
      if (_closed) return;
      _loaded = false;
      _changed();
      _retry = Timer(const Duration(seconds: 45), refresh);
    } finally {
      _reading = false;
      if (_again && !_closed) {
        _again = false;
        unawaited(refresh());
      }
    }
  }

  void _tick() {
    _expiry?.cancel();
    final dates = [
      for (final data in [_personal, _home, _review, _elsewhere])
        if (_active(data)) _until(data!),
    ]..sort();
    if (dates.isNotEmpty) {
      _expiry = Timer(
        dates.first.difference(DateTime.now()) +
            const Duration(milliseconds: 100),
        refresh,
      );
    }
    _changed();
  }

  Future<void> load() async {
    loading = true;
    final generation = ++_generation;
    _changed();
    unawaited(refresh());
    try {
      final available = await _store.isAvailable();
      if (_closed || generation != _generation) return;
      products.clear();
      if (available) {
        final result = await _store.queryProductDetails(
          Plan.values.map((p) => p.id).toSet(),
        );
        if (_closed || generation != _generation) return;
        products
          ..clear()
          ..addEntries(result.productDetails.map((p) => MapEntry(p.id, p)));
      }
    } catch (_) {
      message = 'تعذّر تحميل الباقات من المتجر';
    } finally {
      if (generation == _generation) {
        loading = false;
        _changed();
      }
    }
  }

  Future<void> buy(Plan plan, int members) async {
    if (!eligible(plan, members)) return;
    busy = true;
    message = null;
    _changed();
    try {
      final product = products[plan.id]!;
      ChangeSubscriptionParam? change;
      String? previousReceipt;
      final oldSize = ownedSize;
      if (Platform.isAndroid && oldSize > 0) {
        final previous = await _store
            .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>()
            .queryPastPurchases();
        if (_closed) return;
        final previousId = Plan.values.firstWhere((v) => v.size == oldSize).id;
        final matches = previous.pastPurchases.where(
          (p) => p.productID == previousId,
        );
        if (previous.error != null || matches.length != 1) {
          busy = false;
          message = 'استعد مشترياتك بحساب Google Play الأصلي قبل تغيير الباقة.';
          _changed();
          return;
        }
        final old = matches.single;
        previousReceipt = old.verificationData.serverVerificationData;
        change = ChangeSubscriptionParam(
          oldPurchaseDetails: old,
          replacementMode: plan.size > oldSize
              ? ReplacementMode.chargeProratedPrice
              : ReplacementMode.withoutProration,
        );
      }
      final reply = await _invoke('begin', {
        'platform': platform,
        'houseId': houseId,
        'product': plan.id,
        'previousReceipt': ?previousReceipt,
      });
      if (_closed) return;
      final binding = reply['binding'] as String;
      final param = product is GooglePlayProductDetails
          ? GooglePlayPurchaseParam(
              productDetails: product,
              applicationUserName: binding,
              offerToken: product.offerToken,
              changeSubscriptionParam: change,
            )
          : PurchaseParam(
              productDetails: product,
              applicationUserName: binding,
            );
      if (!await _store.buyNonConsumable(purchaseParam: param)) {
        throw StateError('Unavailable');
      }
    } catch (error) {
      busy = false;
      message = _error(
        error,
        'تعذّر بدء الاشتراك. تحقق من عضويتك والمتجر وحاول مجددًا.',
      );
      unawaited(refresh());
      _changed();
    }
  }

  Future<void> restore() async {
    if (busy || _closed) return;
    busy = true;
    message = 'جارٍ استعادة المشتريات…';
    _changed();
    try {
      await _store.restorePurchases();
      await refresh();
      if (message == 'جارٍ استعادة المشتريات…') {
        message = 'تم طلب الاستعادة من المتجر';
      }
    } catch (_) {
      message = 'تعذّرت استعادة المشتريات';
    } finally {
      busy = false;
      _changed();
    }
  }

  Future<void> policy(String page) async {
    try {
      if (await launchUrl(
        Uri.https('structacode.dev', '/apps/sajelha/$page/'),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    message = 'تعذّر فتح الصفحة. حاول مجددًا.';
    _changed();
  }

  Future<void> manage() async {
    try {
      if (await launchUrl(
        Uri.parse(
          Platform.isIOS
              ? 'https://apps.apple.com/account/subscriptions'
              : 'https://play.google.com/store/account/subscriptions',
        ),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    message = 'افتح صفحة الاشتراكات في المتجر لإدارة التجديد';
    _changed();
  }

  @override
  void dispose() {
    _closed = true;
    _retry?.cancel();
    _expiry?.cancel();
    for (final s in _streams) {
      s.cancel();
    }
    super.dispose();
  }
}
