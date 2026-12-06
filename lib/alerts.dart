import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'backend.dart';

/// Local alerts for the admin app: new customer support messages and new
/// orders reach the store instantly through Supabase realtime, with a
/// short poll as a fallback when the realtime socket drops.
class AdminAlerts {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static Timer? _pollTimer;
  static RealtimeChannel? _channel;
  static bool _started = false;
  static bool _primed = false;
  static String? _lastMessageId;
  static String? _lastOrderId;

  static Future<void> start() async {
    if (!BasitAdminBackend.isConfigured) return;
    if (!_started) {
      await _plugin.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ));
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      _started = true;
    }
    await _prime();
    _listenRealtime();
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 25), (_) => _prime());
  }

  static Future<void> stop() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    try {
      await _channel?.unsubscribe();
    } catch (_) {}
    _channel = null;
  }

  /// Records the current newest rows without alerting, so the admin is only
  /// notified about messages and orders that arrive from now on.
  static Future<void> _prime() async {
    if (!BasitAdminBackend.hasStaffSession) return;
    try {
      final messages = await BasitAdminBackend.client
          .from('support_messages')
          .select('id')
          .order('created_at', ascending: false)
          .limit(1);
      if (messages is List && messages.isNotEmpty) {
        final id = ((messages.first as Map)['id'] ?? '').toString();
        if (_primed && id != _lastMessageId) {
          await _show('رسالة جديدة من عميل',
              'في رسالة جديدة في تبويب الرسائل — افتح التطبيق للرد عليها.',
              channelId: 'admin_messages', id: 1);
        }
        _lastMessageId = id;
      }
      final orders = await BasitAdminBackend.client
          .from('orders')
          .select('id')
          .order('created_at', ascending: false)
          .limit(1);
      if (orders is List && orders.isNotEmpty) {
        final id = ((orders.first as Map)['id'] ?? '').toString();
        if (_primed && id != _lastOrderId) {
          await _show('طلب جديد',
              'في طلب جديد في تبويب الطلبات — افتح التطبيق لتأكيده.',
              channelId: 'admin_orders', id: 2);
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
            table: 'support_messages',
            callback: (payload) {
              _show('رسالة جديدة من عميل',
                  'في رسالة جديدة في تبويب الرسائل — افتح التطبيق للرد عليها.',
                  channelId: 'admin_messages', id: 1);
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'orders',
            callback: (payload) {
              _show('طلب جديد',
                  'في طلب جديد في تبويب الطلبات — افتح التطبيق لتأكيده.',
                  channelId: 'admin_orders', id: 2);
            },
          )
          .subscribe();
    } catch (_) {
      // Realtime unavailable: the poll above still alerts.
    }
  }

  static Future<void> _show(
    String title,
    String body, {
    required String channelId,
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
            channelId == 'admin_messages' ? 'رسايل العملاء' : 'الطلبات الجديدة',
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
