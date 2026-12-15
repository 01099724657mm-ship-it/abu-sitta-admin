import 'dart:async';
import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';


/// Local alert helpers for the admin app. Order, chat and driver
/// application alerts arrive through Firebase push (server triggers), so
/// the only local poller left here is the Facebook page activity check
/// (comments, mentions, likes) polled once a minute via the Graph API
/// when the admin saves a page token.
class AdminAlerts {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static Future<void> _ensureInit() async {
    if (_initialized) return;
    await _plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ));
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    _initialized = true;
  }

  static Future<void> start(SharedPreferences prefs) async {
    await _ensureInit();
    FacebookAlerts.start(prefs);
  }

  static Future<void> stop() async {
    FacebookAlerts.stop();
  }

  static Future<void> notify(
    String title,
    String body, {
    required String channelId,
    required String channelName,
    required int id,
  }) async {
    try {
      await _plugin.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            channelDescription: 'تنبيهات فورية لأدمن أبو سته',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
          ),
        ),
      );
    } catch (_) {}
  }
}

/// Polls the Facebook Graph API for new page notifications using the page
/// token saved from the Facebook tab.
class FacebookAlerts {
  static const _secure = FlutterSecureStorage();
  static Timer? _timer;
  static bool _primed = false;

  static Future<String> token() async =>
      await _secure.read(key: 'fb_page_token') ?? '';

  static Future<void> saveToken(String value) =>
      _secure.write(key: 'fb_page_token', value: value.trim());

  static Future<void> start(SharedPreferences prefs) async {
    if ((await token()).isEmpty) return;
    _timer?.cancel();
    _timer = Timer.periodic(
        const Duration(minutes: 1), (_) => _poll(prefs));
    _poll(prefs);
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
  }

  static Future<void> _poll(SharedPreferences prefs) async {
    final pageToken = await token();
    if (pageToken.isEmpty) return;
    try {
      final uri = Uri.parse(
          'https://graph.facebook.com/v21.0/me/notifications'
          '?fields=id,title,created_time&limit=15'
          '&access_token=$pageToken');
      final res =
          await http.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return;
      final items = ((jsonDecode(res.body) as Map)['data'] as List<dynamic>? ??
              const <dynamic>[])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      final seen =
          (prefs.getStringList('fb_seen_notification_ids') ?? []).toSet();
      final fresh = items
          .where((n) =>
              (n['id'] ?? '').toString().isNotEmpty &&
              !seen.contains(n['id'].toString()))
          .toList();
      if (fresh.isNotEmpty) {
        // The first poll only records what already exists.
        if (_primed) {
          for (var i = 0; i < fresh.length && i < 3; i++) {
            final title = (fresh[i]['title'] ?? 'نشاط جديد على صفحتك')
                .toString();
            await AdminAlerts.notify(
              'فيسبوك: نشاط جديد على الصفحة',
              title.length > 120 ? '${title.substring(0, 120)}…' : title,
              channelId: 'admin_facebook',
              channelName: 'إشعارات فيسبوك',
              id: 100 + i,
            );
          }
        }
        for (final n in fresh) {
          seen.add((n['id'] ?? '').toString());
        }
        final trimmed = seen.toList();
        if (trimmed.length > 100) {
          trimmed.removeRange(0, trimmed.length - 100);
        }
        await prefs.setStringList('fb_seen_notification_ids', trimmed);
      }
      _primed = true;
    } catch (_) {
      // Network or token error: try again next minute.
    }
  }
}
