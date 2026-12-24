import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:uuid/uuid.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

import '../data/local_ledger.dart';
import '../firebase_options.dart';

enum Alert {
  created('مصروف جديد'),
  updated('تعديل مصروف'),
  deleted('حذف مصروف'),
  daily('تذكير يومي • 9 مساءً'),
  monthly('تسوية الحسابات • يوم 1، 10 مساءً');

  const Alert(this.label);
  final String label;
}

const reminders = {
  Alert.daily: (
    'نسيت شي اليوم؟ 👀',
    'سجّل مصاريفك قبل ما تنساها، وخلّي حساباتك دايمًا مرتّبة.',
  ),
  Alert.monthly: (
    'مين إله ومين عليه؟ 👀',
    'خلص الشهر، صار وقت نراجع الحسابات ونصفّيها',
  ),
};

tz.TZDateTime nextReminder(Alert alert, Clock time) {
  final now = tz.TZDateTime.from(time.now(), tz.local);
  final monthly = alert == Alert.monthly;
  tz.TZDateTime candidate(int step) => monthly
      ? tz.TZDateTime(tz.local, now.year, now.month + step, 1, 22)
      : tz.TZDateTime(tz.local, now.year, now.month, now.day + step, 21);
  final next = candidate(0);
  return next.isAfter(now) ? next : candidate(1);
}

abstract interface class NotificationGateway {
  Future<bool> permission(bool request);
  Future<void> reconcile(Set<Alert> enabled, Clock time);
  Future<void> display(RemoteMessage message);
}

class LocalGateway implements NotificationGateway {
  final plugin = FlutterLocalNotificationsPlugin();
  late final ready = plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_receipt'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    ),
  );
  @override
  Future<bool> permission(bool request) async {
    await ready;
    final android = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          'expenses',
          'مصاريف البيت',
          importance: Importance.high,
        ),
      );
      if (request) await android.requestNotificationsPermission();
      return await android.areNotificationsEnabled() ?? false;
    }
    final ios = plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (request) {
      await ios?.requestPermissions(alert: true, badge: true, sound: true);
    }
    final options = await ios?.checkPermissions();
    return options?.isEnabled == true || options?.isProvisionalEnabled == true;
  }

  static const details = NotificationDetails(
    android: AndroidNotificationDetails(
      'expenses',
      'مصاريف البيت',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
  );
  @override
  Future<void> reconcile(Set<Alert> enabled, Clock time) async {
    await ready;
    final prefs = SharedPreferencesAsync();
    final pending = (await plugin.pendingNotificationRequests())
        .map((e) => e.id)
        .toSet();
    if (enabled.any(reminders.containsKey)) {
      zones.initializeTimeZones();
      tz.setLocalLocation(
        tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier),
      );
    }
    for (final entry in reminders.entries) {
      final id = 100 + entry.key.index;
      final key = 'reminder.v1.$id';
      if (!enabled.contains(entry.key)) {
        if (pending.contains(id)) await plugin.cancel(id: id);
        await prefs.remove(key);
        continue;
      }
      final signature =
          '${tz.local.name}|${entry.value}|${entry.key == Alert.daily ? 21 : 22}';
      if (pending.contains(id) && await prefs.getString(key) == signature) {
        continue;
      }
      await plugin.zonedSchedule(
        id: id,
        title: entry.value.$1,
        body: entry.value.$2,
        scheduledDate: nextReminder(entry.key, time),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: entry.key == Alert.daily
            ? DateTimeComponents.time
            : DateTimeComponents.dayOfMonthAndTime,
      );
      await prefs.setString(key, signature);
    }
  }

  @override
  Future<void> display(RemoteMessage message) async {
    await ready;
    await plugin.show(
      id:
          1000 +
          (message.data['eventId'] ?? message.messageId).hashCode.abs() %
              1000000,
      title: message.notification?.title,
      body: message.notification?.body,
      notificationDetails: details,
    );
  }
}

class Alerts extends ChangeNotifier {
  Alerts(this.uid, this.houseId, {required this.ledger});
  final String uid, houseId;
  final LedgerScope ledger;
  static final NotificationGateway gateway = LocalGateway();
  static Future<void> _queue = Future.value();
  static Alerts? _active;
  static final _prefs = SharedPreferencesAsync();
  static const _deviceKey = 'push.installation.v1';
  final enabled = <Alert>{};
  bool allowed = false, busy = true, failed = false, _closed = false;
  bool _signingOut = false;
  bool get _inactive => _closed || _signingOut;
  StreamSubscription<String>? _refresh;
  StreamSubscription<RemoteMessage>? _messages;
  Completer<String>? _registration;
  Timer? _retry;
  String? _fid;
  int _failures = 0;

  void start() {
    _active = this;
    syncNotifications(request: true);
  }

  Future<void> syncNotifications({
    Alert? toggle,
    bool request = false,
    String? registered,
  }) {
    if (_inactive) return Future.value();
    busy = true;
    notifyListeners();
    return _queue = _queue.then((_) async {
      if (_inactive) return;
      _retry?.cancel();
      try {
        failed = false;
        final key = 'alerts.$uid';
        final saved = await ledger.alertPreferences();
        final stored = saved ?? await _prefs.getStringList(key);
        enabled
          ..clear()
          ..addAll(
            Alert.values.where(
              (a) => stored == null || stored.contains(a.name),
            ),
          );
        if (toggle != null && !enabled.remove(toggle)) enabled.add(toggle);
        if (toggle != null || saved == null) {
          final names = enabled.map((a) => a.name).toList();
          await ledger.setAlertPreferences(names);
          if (stored != null && saved == null) await _prefs.remove(key);
        }
        if (_inactive) return;
        allowed = await gateway.permission(request);
        if (_inactive) return;
        try {
          await gateway.reconcile(allowed ? enabled : {}, clock);
        } catch (_) {
          failed = true;
        }
        if (_inactive) return;
        final channels = [
          if (allowed)
            for (final a in enabled)
              if (!reminders.containsKey(a)) a.name,
        ];
        // Apply a preference change to the existing registration immediately.
        await _syncDevice(
          channels,
          registered ?? (toggle != null ? _fid : null),
        );
        _failures = 0;
      } catch (_) {
        failed = true;
        if (!_inactive) {
          final seconds = [5, 20, 60, 300][_failures.clamp(0, 3)];
          _failures++;
          _retry = Timer(Duration(seconds: seconds), () => syncNotifications());
        }
      } finally {
        if (!_inactive) {
          busy = false;
          notifyListeners();
        }
      }
    });
  }

  Future<void> _syncDevice(List<String> channels, String? registered) async {
    // Reminders already work locally even when Firebase cannot initialize.
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    if (_inactive) return;
    final fcm = FirebaseMessaging.instance;
    if (channels.isEmpty) {
      await _detach(fcm);
      return;
    }
    _messages ??= FirebaseMessaging.onMessage.listen((message) {
      if (!_inactive &&
          allowed &&
          message.data['uid'] == uid &&
          message.data['houseId'] == houseId &&
          enabled.any((a) => a.name == message.data['kind'])) {
        gateway.display(message).catchError((_) {});
      }
    });
    _refresh ??= fcm.onRegistered.listen(
      (fid) {
        if (_inactive) return;
        _fid = fid;
        final waiting = _registration;
        if (waiting != null && !waiting.isCompleted) {
          waiting.complete(fid);
        } else if (waiting == null) {
          syncNotifications(registered: fid);
        }
      },
      onError: (Object error) {
        final waiting = _registration;
        if (waiting != null && !waiting.isCompleted) {
          waiting.completeError(error);
        }
      },
    );
    if (registered == null) {
      if (!fcm.isAutoInitEnabled ||
          Platform.isIOS && await fcm.getAPNSToken() == null) {
        await fcm.setAutoInitEnabled(true);
      }
      if (Platform.isIOS && await fcm.getAPNSToken() == null) {
        throw StateError('APNs registration pending');
      }
      if (_inactive) return;
      final waiting = _registration = Completer<String>();
      try {
        final result = await Future.wait<dynamic>([
          waiting.future,
          fcm.register(),
        ]).timeout(const Duration(seconds: 12));
        registered = result.first as String;
      } finally {
        _registration = null;
      }
    }
    if (_inactive) return;
    _fid = registered;
    var device = await _prefs.getString(_deviceKey);
    if (device == null) {
      device = const Uuid().v4();
      await _prefs.setString(_deviceKey, device);
    }
    if (!_inactive) await _upload(uid, device, registered, channels);
  }

  static Future<void> _upload(
    String uid,
    String device,
    String? fid,
    List<String> channels,
  ) async {
    final client = Supabase.instance.client;
    if (client.auth.currentUser?.id != uid) return;
    await client
        .rpc(
          'set_push_device',
          params: {
            'device': device,
            'registration': fid,
            for (final name in ['created', 'updated', 'deleted'])
              name: channels.contains(name),
          },
        )
        .timeout(const Duration(seconds: 8));
  }

  Future<void> _detach(FirebaseMessaging fcm) async {
    try {
      final device = await _prefs.getString(_deviceKey);
      if (device != null) await _upload(uid, device, null, const []);
    } finally {
      _fid = null;
      if (fcm.isAutoInitEnabled) {
        await fcm.setAutoInitEnabled(false);
        await fcm.unregister().timeout(const Duration(seconds: 5));
      }
    }
  }

  static Future<void> unregister() async {
    final current = _active;
    if (current != null) {
      current._signingOut = true;
      current._retry?.cancel();
    }
    _queue = _queue.then((_) async {
      try {
        await gateway.reconcile({}, clock);
      } catch (_) {}
      try {
        if (current != null && Firebase.apps.isNotEmpty) {
          await current._detach(FirebaseMessaging.instance);
        } else {
          final who = Supabase.instance.client.auth.currentUser?.id;
          final device = await _prefs.getString(_deviceKey);
          if (who != null && device != null) {
            await _upload(who, device, null, const []);
          }
        }
      } catch (_) {}
    });
    await _queue;
  }

  @override
  void dispose() {
    _closed = true;
    if (_active == this) _active = null;
    _retry?.cancel();
    _messages?.cancel();
    _refresh?.cancel();
    _queue = _queue
        .then((_) => gateway.reconcile({}, clock))
        .catchError((_) {});
    super.dispose();
  }
}
