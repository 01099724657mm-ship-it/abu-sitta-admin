import 'dart:async';
import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'backend.dart';

/// Local alerts for the admin app: new customer support messages and new
/// orders reach the store instantly through Supabase realtime, with a
/// short poll as a fallback when the realtime socket drops. Facebook page
/// activity (comments, mentions, likes) is polled once a minute via the
/// Graph API when the admin saves a page token.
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
    if (!BasitAdminBackend.isConfigured) return;
    await _ensureInit();
    await _prime();
    _listenRealtime();
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 25), (_) => _prime());
    FacebookAlerts.start(prefs);
  }

  static Future<void> stop() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    FacebookAlerts.stop();
    try {
      await _channel?.unsubscribe();
    } catch (_) {}
    _channel = null;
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

  static Timer? _pollTimer;
  static RealtimeChannel? _channel;
  static bool _primed = false;
  static String? _lastMessageId;
  static String? _lastOrderId;
  static String? _lastJobId;

  /// Records the current newest rows without alerting, so the admin is only
  /// notified about messages and orders that arrive from now on.
  static Future<void> _prime() async {
    if (!BasitAdminBackend.hasStaffSession) return;
    try {
      final messages = await BasitAdminBackend.client
          .from('chat_messages')
          .select('id, sender')
          .order('created_at', ascending: false)
          .limit(1);
      if (messages.isNotEmpty) {
        final row = messages.first as Map;
        final id = (row['id'] ?? '').toString();
        final fromCustomer = row['sender']?.toString() == 'customer';
        if (_primed && fromCustomer && id != _lastMessageId) {
          await notify(
            'رسالة جديدة من عميل',
            'في رسالة جديدة في تبويب الرسائل — افتح التطبيق للرد عليها.',
            channelId: 'admin_messages',
            channelName: 'رسايل العملاء',
            id: 1,
          );
        }
        _lastMessageId = id;
      }
      final jobs = await BasitAdminBackend.client
          .from('job_applications')
          .select('id')
          .order('created_at', ascending: false)
          .limit(1);
      if (jobs.isNotEmpty) {
        final id = ((jobs.first as Map)['id'] ?? '').toString();
        if (_primed && id != _lastJobId) {
          await notify(
            'طلب عمل جديد',
            'حد قدم في «اعمل معنا» — شوف تفاصيله في تبويب الوظائف.',
            channelId: 'admin_jobs',
            channelName: 'طلبات العمل',
            id: 3,
          );
        }
        _lastJobId = id;
      }
      final orders = await BasitAdminBackend.client
          .from('orders')
          .select('id')
          .order('created_at', ascending: false)
          .limit(1);
      if (orders.isNotEmpty) {
        final id = ((orders.first as Map)['id'] ?? '').toString();
        if (_primed && id != _lastOrderId) {
          await notify(
            'طلب جديد',
            'في طلب جديد في تبويب الطلبات — افتح التطبيق لتأكيده.',
            channelId: 'admin_orders',
            channelName: 'الطلبات الجديدة',
            id: 2,
          );
        }
        _lastOrderId = id;
      }
      _primed = true;
    } catch (_) {
      // Offline: try again on the next poll.
    }
  }

  static void _listenRealtime() {
    if (_channel != null) return;
    try {
      _channel = BasitAdminBackend.client
          .channel('admin-alerts')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'chat_messages',
            callback: (payload) {
              final record = payload.newRecord;
              if (record['sender']?.toString() != 'customer') return;
              notify(
                'رسالة جديدة من عميل',
                'في رسالة جديدة في تبويب الرسائل — افتح التطبيق للرد عليها.',
                channelId: 'admin_messages',
                channelName: 'رسايل العملاء',
                id: 1,
              );
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'orders',
            callback: (payload) {
              notify(
                'طلب جديد',
                'في طلب جديد في تبويب الطلبات — افتح التطبيق لتأكيده.',
                channelId: 'admin_orders',
                channelName: 'الطلبات الجديدة',
                id: 2,
              );
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'job_applications',
            callback: (payload) {
              notify(
                'طلب عمل جديد',
                'حد قدم في «اعمل معنا» — شوف تفاصيله في تبويب الوظائف.',
                channelId: 'admin_jobs',
                channelName: 'طلبات العمل',
                id: 3,
              );
            },
          )
          .subscribe();
    } catch (_) {
      // Realtime unavailable: the poll above still alerts.
    }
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
