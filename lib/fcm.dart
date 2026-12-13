import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// FCM push notifications for one Abu Sitta app.
///
/// Firebase options are passed in code (no google-services.json needed).
/// Notification messages show automatically while the app is in the
/// background or closed; the onMessage listener covers the foreground.
/// Device tokens are stored in Supabase `device_tokens` so the server can
/// target each signed-in user.
class PushNotifications {
  static const _channelId = 'abu_sitta_push';
  static const _channelName = 'تنبيهات أبو سته';
  static bool _initialized = false;
  static String? _lastToken;

  static Future<void> initialize({
    required String role,
    required String apiKey,
    required String appId,
  }) async {
    if (_initialized) return;
    _initialized = true;
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: '483919556951',
        projectId: 'abu-sitta',
        storageBucket: 'abu-sitta.firebasestorage.app',
      ),
    );
    final messaging = FirebaseMessaging.instance;
    try {
      await messaging.requestPermission();
    } catch (_) {
      // Permission refused: pushes just will not display; keep going.
    }
    await _ensureChannel();
    FirebaseMessaging.onMessage.listen((message) {
      _show(
        (message.notification?.title ?? '').trim(),
        (message.notification?.body ?? '').trim(),
      );
    });
    // Keep the stored token fresh, and upload it whenever a user signs in.
    try {
      _lastToken = await messaging.getToken();
    } catch (_) {
      // Bad/placeholder app id or offline: pushes stay off, app works.
    }
    FirebaseMessaging.onTokenRefresh.listen((token) {
      _lastToken = token;
      syncToken(role);
    });
    Supabase.instance.client.auth.onAuthStateChange.listen((state) {
      if (state.event == AuthChangeEvent.signedIn ||
          state.event == AuthChangeEvent.initialSession) {
        syncToken(role);
      }
    });
    await syncToken(role);
  }

  /// Uploads the current token for the signed-in user (no-op when signed
  /// out — the auth listener above retries on the next sign-in).
  static Future<void> syncToken(String role) async {
    final token = _lastToken;
    if (token == null) return;
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) return;
      await Supabase.instance.client.from('device_tokens').upsert({
        'token': token,
        'user_id': user.id,
        'role': role,
        'platform': 'android',
      }, onConflict: 'token');
    } catch (_) {
      // Offline or table not ready yet: next token event retries.
    }
  }

  static Future<void> _ensureChannel() async {
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      final android = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createChannel(const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: 'تحديثات الطلبات والرسائل',
        importance: Importance.max,
      ));
    } catch (_) {}
  }

  static Future<void> _show(String title, String body) async {
    if (title.isEmpty && body.isEmpty) return;
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: 'تحديثات الطلبات والرسائل',
          importance: Importance.max,
          priority: Priority.high,
        ),
      );
      await FlutterLocalNotificationsPlugin().show(
        DateTime.now().millisecondsSinceEpoch.remainder(1 << 31),
        title.isEmpty ? 'أبو سته' : title,
        body.isEmpty ? 'افتح التطبيق للتفاصيل' : body,
        details,
      );
    } catch (_) {}
  }
}
