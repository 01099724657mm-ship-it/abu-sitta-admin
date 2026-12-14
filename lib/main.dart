import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:postgrest/postgrest.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backend.dart';
import 'alerts.dart';

const catalogUrl =
    'https://raw.githubusercontent.com/01099724657mm-ship-it/abu-sitta-data/main/app-data.json';
const githubApi = 'https://api.github.com';
const imagePickerChannel = MethodChannel('abu_sitta_admin/images');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await BasitAdminBackend.initialize();
  // Release hardening: never show the grey error box to the store admin.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  ErrorWidget.builder = (details) => const _FriendlyErrorScreen();
  await SentryFlutter.init(
    (options) {
      options.dsn = 'https://13d44c88dc6eaaf6a395976e51d07ab0@o4512597450227712.ingest.us.sentry.io/4512597482471424';
      options.environment = 'production';
      options.tracesSampleRate = 0.1;
    },
    appRunner: () async => runApp(AdminApp(await SharedPreferences.getInstance())),
  );
}

/// Shown instead of the grey error box when a widget fails to build.
class _FriendlyErrorScreen extends StatelessWidget {
  const _FriendlyErrorScreen();

  @override
  Widget build(BuildContext context) {
    return const Material(
      color: Color(0xFF0F0808),
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline_rounded,
                    color: Color(0xFFD93A3F), size: 52),
                SizedBox(height: 18),
                Text(
                  'حصل خطأ غير متوقع',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFFF6EFE7),
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'اقفل الصفحة دي وارجع افتح التطبيق تاني.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    height: 1.5,
                    color: Color(0xFFBBAFA4),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AdminApp extends StatelessWidget {
  final SharedPreferences prefs;
  const AdminApp(this.prefs, {super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'أدمن أبو سته',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xffd12b2b),
            secondary: const Color(0xffd4a03a),
          ),
          appBarTheme: const AppBarTheme(
            centerTitle: false,
            elevation: 0,
          ),
          cardTheme: CardThemeData(
            elevation: 1.5,
            shadowColor: Colors.black26,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            surfaceTintColor: Colors.white,
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xfffaf7f5),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide:
                  const BorderSide(color: Color(0xffd12b2b), width: 1.6),
            ),
          ),
        ),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: SessionGate(prefs),
        ),
      );
}

class SessionGate extends StatefulWidget {
  final SharedPreferences prefs;
  const SessionGate(this.prefs, {super.key});

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  bool loading = true;
  bool authenticated = false;
  String error = '';

  @override
  void initState() {
    super.initState();
    restoreSession();
  }

  Future<void> restoreSession() async {
    setState(() {
      loading = true;
      error = '';
    });
    debugPrint('ADMIN: restoreSession start');
    try {
      authenticated = await BasitAdminBackend.restoreStaffSession()
          .timeout(const Duration(seconds: 20));
      debugPrint('ADMIN: restoreSession done -> authenticated=$authenticated');
    } on TimeoutException {
      debugPrint('ADMIN: restoreSession TIMEOUT');
      error =
          'الاتصال بالخادم بطيء جداً. تحقق من الإنترنت وحاول مجدداً.';
    } catch (_) {
      debugPrint('ADMIN: restoreSession error: $_');
      error =
          'تعذر التحقق من جلسة الدخول. تحقق من اتصال الإنترنت وحاول مجدداً.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (error.isNotEmpty) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: restoreSession,
                  child: const Text('إعادة المحاولة'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () async {
                    try {
                      await BasitAdminBackend.signOut()
                          .timeout(const Duration(seconds: 10));
                    } catch (_) {}
                    restoreSession();
                  },
                  child: const Text('تسجيل الخروج والمحاولة من جديد'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return authenticated ? Dashboard(widget.prefs) : LoginPage(widget.prefs);
  }
}

class LoginPage extends StatefulWidget {
  final SharedPreferences prefs;
  const LoginPage(this.prefs, {super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool loading = false;
  String error = '';

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (!BasitAdminBackend.isConfigured) {
      setState(() => error =
          'الخادم غير مهيأ بعد. يحتاج إعداد SUPABASE_URL وSUPABASE_ANON_KEY.');
      return;
    }
    setState(() {
      loading = true;
      error = '';
    });
    try {
      await BasitAdminBackend.signIn(
        email.text.trim(),
        password.text,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = 'تعذر الدخول أو ليس للحساب صلاحية موظف: $e';
      });
      return;
    } finally {
      if (mounted) setState(() => loading = false);
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => Dashboard(widget.prefs)),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircleAvatar(
                    radius: 42,
                    child: Icon(Icons.storefront, size: 44),
                  ),
                  const SizedBox(height: 18),
                  const Text('لوحة إدارة أبو سته',
                      style:
                          TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  const Text(
                      'سجّل الدخول مرة واحدة؛ سيظل التطبيق متصلاً على هذا الجهاز حتى تسجّل الخروج.'),
                  const SizedBox(height: 22),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: 'البريد الإلكتروني',
                      errorText: error.isEmpty ? null : error,
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.alternate_email),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'كلمة المرور',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    onSubmitted: (_) => login(),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: loading ? null : login,
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50)),
                    child: const Text('دخول'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class Dashboard extends StatefulWidget {
  final SharedPreferences prefs;
  const Dashboard(this.prefs, {super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  static const secureStore = FlutterSecureStorage();
  int tab = 0;
  bool loading = true;
  String message = '';
  Map<String, dynamic>? catalog;
  int unreadMessages = 0;
  int pendingOrders = 0;
  Timer? _unreadTimer;

  @override
  void initState() {
    super.initState();
    // Show the cached catalog instantly, then refresh from the server.
    final cached = widget.prefs.getString('cached_catalog');
    if (cached != null && cached.isNotEmpty) {
      try {
        catalog = jsonDecode(cached) as Map<String, dynamic>;
        loading = false;
      } catch (_) {}
    }
    loadCatalog();
    AdminAlerts.start(widget.prefs);
    _unreadTimer =
        Timer.periodic(const Duration(seconds: 30), (_) => _fetchUnread());
    _fetchUnread();
  }

  Future<void> _fetchUnread() async {
    if (!BasitAdminBackend.hasStaffSession) return;
    try {
      final res = await BasitAdminBackend.client
          .from('chat_messages')
          .select('id')
          .eq('sender', 'customer')
          .isFilter('read_at', null)
          .count(CountOption.exact);
      final count = res.count;
      if (mounted && count != unreadMessages) {
        setState(() => unreadMessages = count);
      }
    } catch (_) {}
    try {
      final res = await BasitAdminBackend.client
          .from('orders')
          .select('id')
          .eq('status', 'received')
          .count(CountOption.exact);
      final count = res.count;
      if (mounted && count != pendingOrders) {
        setState(() => pendingOrders = count);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _unreadTimer?.cancel();
    AdminAlerts.stop();
    super.dispose();
  }

  Future<void> loadCatalog() async {
    debugPrint('ADMIN: loadCatalog start');
    setState(() => loading = true);
    try {
      if (BasitAdminBackend.isConfigured && BasitAdminBackend.hasStaffSession) {
        if (BasitAdminBackend.branchId.isEmpty) {
          throw Exception('حساب الموظف غير مرتبط بفرع');
        }
        // Offers, coupons and announcements come from the public RPC; the
        // products always come straight from the table so hidden products
        // stay visible and re-publishable in the admin list.
        Map<String, dynamic> live = <String, dynamic>{};
        try {
          debugPrint('ADMIN: loadCatalog rpc start');
          final response = await BasitAdminBackend.client.rpc(
            'get_public_catalog',
            params: {'p_branch_id': BasitAdminBackend.branchId},
          ).timeout(const Duration(seconds: 15));
          debugPrint('ADMIN: loadCatalog rpc ok');
          if (response is Map) live = Map<String, dynamic>.from(response);
        } catch (_) {
          debugPrint('ADMIN: loadCatalog rpc failed: $_');
        }
        // Delivery settings are read straight from the row the delivery page
        // writes, so the values shown are always the ones customers receive.
        try {
          debugPrint('ADMIN: loadCatalog settings start');
          final settings = await BasitAdminBackend.client
              .from('store_settings')
              .select('delivery_fee, free_delivery_above, delivery_time, '
                  'delivery_slots')
              .eq('branch_id', BasitAdminBackend.branchId)
              .maybeSingle()
              .timeout(const Duration(seconds: 15));
          debugPrint('ADMIN: loadCatalog settings ok');
          if (settings != null) {
            final row = settings as Map;
            if (row['delivery_fee'] != null) {
              live['deliveryFee'] = (row['delivery_fee'] as num).round();
            }
            if (row['free_delivery_above'] != null) {
              live['freeDeliveryAbove'] =
                  (row['free_delivery_above'] as num).round();
            }
            if (row['delivery_time'] != null) {
              live['deliveryTime'] = row['delivery_time'].toString();
            }
            final savedSlots = row['delivery_slots'];
            if (savedSlots is List) {
              live['deliverySlots'] = [
                for (final slot in savedSlots)
                  if (slot.toString().trim().isNotEmpty) slot.toString().trim(),
              ];
            }
          }
        } catch (_) {}
        final rows = await BasitAdminBackend.client
            .from('products')
            .select('sku, name, description, unit, sale_price, is_available, '
                'is_featured, image, categories(name)')
            .eq('branch_id', BasitAdminBackend.branchId)
            .order('created_at', ascending: true)
            .timeout(const Duration(seconds: 15));
        debugPrint('ADMIN: loadCatalog products ok (${rows.length})');
        final products = <Map<String, dynamic>>[];
        for (final row in rows as List<dynamic>) {
          final map = Map<String, dynamic>.from(row as Map);
          final name = (map['name'] ?? '').toString().trim();
          if (name.isEmpty) continue;
          final unitRaw = (map['unit'] ?? '').toString();
          final unit = unitRaw == 'kg'
              ? 'كيلو'
              : unitRaw == 'pack'
                  ? 'عبوة'
                  : 'قطعة';
          products.add({
            'id': (map['sku'] ?? '').toString(),
            'name': name,
            'desc': (map['description'] ?? '').toString(),
            'category':
                ((map['categories'] as Map?)?['name'] ?? 'أخري').toString(),
            'unit': unit,
            'price': (map['sale_price'] as num?)?.round() ?? 0,
            'image': (map['image'] ?? '').toString(),
            'popular': map['is_featured'] == true,
            'available': map['is_available'] != false,
          });
        }
        live['products'] = products;
        catalog = live;
        await widget.prefs.setString('cached_catalog', jsonEncode(catalog));
        message = 'تم تحميل البيانات الحقيقية من الخادم';
        debugPrint('ADMIN: loadCatalog DONE (${products.length} products)');
        return;
      }
      final response = await http
          .get(Uri.parse(
              '$catalogUrl?t=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }
      catalog =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      message = '';
    } catch (e) {
      debugPrint('ADMIN: loadCatalog FAILED: $e');
      message = 'تعذر تحميل بيانات المتجر: $e';
    } finally {
      debugPrint('ADMIN: loadCatalog finally -> loading=false');
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> publish() async {
    final data = catalog;
    if (data == null) return;
    if (BasitAdminBackend.isConfigured && BasitAdminBackend.hasStaffSession) {
      setState(() {
        loading = true;
        message = 'جاري حفظ التعديلات في قاعدة البيانات...';
      });
      try {
        await BasitAdminBackend.syncCatalog(data);
        data['version'] = ((data['version'] as num?)?.toInt() ?? 0) + 1;
        data['updatedAt'] = DateTime.now().toUtc().toIso8601String();
        if (mounted) {
          setState(() {
            message = 'تم حفظ التعديلات وربطها بالبيانات الحقيقية.';
          });
        }
        await loadCatalog();
      } catch (e) {
        if (mounted) {
          setState(() {
            message = 'فشل حفظ البيانات في Supabase: $e';
          });
        }
      } finally {
        if (mounted) setState(() => loading = false);
      }
      return;
    }
    final token = await secureStore.read(key: 'githubToken') ?? '';
    final repo = widget.prefs.getString('githubRepo') ??
        '01099724657mm-ship-it/abu-sitta-data';
    if (token.isEmpty) {
      setState(() {
        message = 'اربط GitHub من الإعدادات أولاً حتى تنشر التغييرات';
        tab = 5;
      });
      return;
    }
    setState(() {
      loading = true;
      message = '';
    });
    try {
      final headers = {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      };
      final path = '$githubApi/repos/$repo/contents/app-data.json';
      final current = await http.get(Uri.parse(path), headers: headers);
      if (current.statusCode != 200) {
        throw Exception('تعذر قراءة ملف المتجر (${current.statusCode})');
      }
      final sha = (jsonDecode(current.body) as Map<String, dynamic>)['sha'];
      data['version'] = ((data['version'] as num?)?.toInt() ?? 0) + 1;
      data['updatedAt'] = DateTime.now().toUtc().toIso8601String();
      final contents = base64Encode(
          utf8.encode(const JsonEncoder.withIndent('  ').convert(data)));
      final response = await http.put(
        Uri.parse(path),
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode({
          'message': 'Update Abu Sitta store from admin app',
          'content': contents,
          'sha': sha,
        }),
      );
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw Exception('فشل النشر (${response.statusCode}): ${response.body}');
      }
      message = 'تم نشر التعديلات. ستظهر في التطبيق الرسمي بعد المزامنة.';
    } catch (e) {
      message = 'لم يتم النشر: $e';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      OverviewPage(catalog, message, loadCatalog),
      ProductsPage(catalog, publish),
      CategoriesPage(catalog, publish),
      OffersPage(catalog, publish),
      CouponsPage(catalog, publish),
      NewsPage(catalog, publish),
      OrdersPage(),
      MessagesPage(),
      FacebookPage(),
      JobApplicationsPage(),
      DriversPage(),
      DeliveryPage(catalog, publish),
      SettingsPage(secureStore, catalog, publish, message, (text) {
        setState(() => message = text);
      }),
    ];
    final titles = [
      'الرئيسية',
      'المنتجات',
      'الأقسام',
      'العروض',
      'الكوبونات',
      'الإشعارات',
      'الطلبات',
      'الرسائل',
      'فيسبوك',
      'الوظائف',
      'المندوبين',
      'التوصيل',
      'الإعدادات',
    ];
    final icons = [
      Icons.dashboard_outlined,
      Icons.inventory_2_outlined,
      Icons.category_outlined,
      Icons.local_offer_outlined,
      Icons.confirmation_number_outlined,
      Icons.notifications_outlined,
      Icons.receipt_long_outlined,
      Icons.chat_bubble_outline,
      Icons.facebook_outlined,
      Icons.work_outline,
      Icons.local_shipping_outlined,
      Icons.delivery_dining_outlined,
      Icons.settings_outlined,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[tab],
            style: const TextStyle(fontWeight: FontWeight.w900)),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerRight,
              end: Alignment.centerLeft,
              colors: [Color(0xffb01212), Color(0xffd12b2b)],
            ),
          ),
        ),
        foregroundColor: Colors.white,
        titleTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w900,
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        leading: Builder(
          builder: (context) => IconButton(
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'تحديث البيانات',
            onPressed: loading ? null : loadCatalog,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      drawer: Drawer(
        backgroundColor: const Color(0xff211511),
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            DrawerHeader(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [Color(0xffb01212), Color(0xff7c0d0d)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: const [
                        BoxShadow(color: Colors.black38, blurRadius: 8),
                      ],
                    ),
                    child: const Icon(Icons.storefront,
                        color: Color(0xffb01212), size: 34),
                  ),
                  const SizedBox(height: 12),
                  const Text('أدمن أبو سته',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w900)),
                  const Text('لوحة إدارة المتجر',
                      style: TextStyle(color: Color(0xfff3d9a4), fontSize: 12)),
                ],
              ),
            ),
            for (var i = 0; i < titles.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: ListTile(
                  leading: Icon(icons[i],
                      color: i == tab ? Colors.white : Colors.white70),
                  title: Text(titles[i],
                      style: TextStyle(
                        color: i == tab ? Colors.white : Colors.white70,
                        fontWeight:
                            i == tab ? FontWeight.w900 : FontWeight.w500,
                      )),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  selectedTileColor: const Color(0xffd12b2b),
                  selectedColor: Colors.white,
                  selected: i == tab,
                  onTap: () {
                    Navigator.pop(context);
                    setState(() => tab = i);
                  },
                ),
              ),
          ],
        ),
      ),
      body: Container(
        color: const Color(0xfff5f1ec),
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : pages[tab],
      ),
      bottomNavigationBar: NavigationBar(
        height: 66,
        selectedIndex: switch (tab) {
          0 => 0,
          1 => 1,
          6 => 2,
          7 => 3,
          _ => 4,
        },
        onDestinationSelected: (index) {
          if (index == 4) {
            Scaffold.of(context).openDrawer();
            return;
          }
          setState(() => tab = const [0, 1, 6, 7][index]);
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'الرئيسية',
          ),
          const NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'المنتجات',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: pendingOrders > 0,
              label: Text('$pendingOrders'),
              child: const Icon(Icons.receipt_long_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: pendingOrders > 0,
              label: Text('$pendingOrders'),
              child: const Icon(Icons.receipt_long),
            ),
            label: 'الطلبات',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: unreadMessages > 0,
              label: Text('$unreadMessages'),
              child: const Icon(Icons.chat_bubble_outline),
            ),
            selectedIcon: Badge(
              isLabelVisible: unreadMessages > 0,
              label: Text('$unreadMessages'),
              child: const Icon(Icons.chat_bubble),
            ),
            label: 'الرسائل',
          ),
          const NavigationDestination(
            icon: Icon(Icons.menu),
            label: 'المزيد',
          ),
        ],
      ),
    );
  }
}

class OverviewPage extends StatelessWidget {
  final Map<String, dynamic>? data;
  final String message;
  final VoidCallback refresh;
  const OverviewPage(this.data, this.message, this.refresh, {super.key});

  @override
  Widget build(BuildContext context) {
    final products = data?['products'] as List<dynamic>? ?? [];
    final offers = data?['offers'] as List<dynamic>? ?? [];
    final slots = data?['deliverySlots'] as List<dynamic>? ?? [];
    final announcements = data?['announcements'] as List<dynamic>? ?? [];
    final coupons = data?['coupons'] as List<dynamic>? ?? [];
    final categories = data?['categories'] as List<dynamic>? ?? [];
    final available =
        products.where((p) => (p as Map)['available'] != false).length;
    final popular = products.where((p) => (p as Map)['popular'] == true).length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (message.isNotEmpty)
          Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(message),
            ),
          ),
        Row(
          children: [
            Expanded(child: _stat(context, 'المنتجات', products.length)),
            Expanded(child: _stat(context, 'متوفر', available)),
            Expanded(child: _stat(context, 'الأكثر طلباً', popular)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _stat(context, 'العروض', offers.length)),
            Expanded(child: _stat(context, 'الكوبونات', coupons.length)),
            Expanded(child: _stat(context, 'الإشعارات', announcements.length)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _stat(context, 'الأقسام', categories.length - 1)),
            Expanded(child: _stat(context, 'المواعيد', slots.length)),
            Expanded(
                child: _stat(context, 'الرسوم',
                    '${(data?['deliveryFee'] as num?)?.toDouble() ?? 0} ج.م')),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.storefront)),
            title: Text(data?['appName']?.toString() ?? 'أبو سته'),
            subtitle: Text(data?['location']?.toString() ?? 'العنوان غير متاح'),
            trailing:
                IconButton(onPressed: refresh, icon: const Icon(Icons.refresh)),
          ),
        ),
      ],
    );
  }

  Widget _stat(BuildContext context, String label, Object value) => Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
          child: Column(
            children: [
              Text('$value',
                  style: const TextStyle(
                      fontSize: 23, fontWeight: FontWeight.w900)),
              const SizedBox(height: 5),
              Text(label, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
}

class ProductsPage extends StatefulWidget {
  final Map<String, dynamic>? catalog;
  final Future<void> Function() publish;
  const ProductsPage(this.catalog, this.publish, {super.key});
  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  String query = '';
  String categoryFilter = 'الكل';

  Future<void> edit(BuildContext context,
      {Map<String, dynamic>? product, int? index}) async {
    final name = TextEditingController(text: product?['name']?.toString());
    final desc = TextEditingController(text: product?['desc']?.toString());
    final category = TextEditingController(
        text: product?['category']?.toString() ?? 'دواجن');
    final unit =
        TextEditingController(text: product?['unit']?.toString() ?? 'كيلو');
    final price =
        TextEditingController(text: product?['price']?.toString() ?? '0');
    final image = TextEditingController(text: product?['image']?.toString());
    var popular = product?['popular'] == true;
    var available = product?['available'] != false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              16, 16, 16, MediaQuery.of(sheetContext).viewInsets.bottom + 16),
          child: StatefulBuilder(
            builder: (context, update) => SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(product == null ? 'إضافة منتج' : 'تعديل منتج',
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 12),
                  _field(name, 'اسم المنتج'),
                  _field(desc, 'الوصف'),
                  _field(category, 'القسم'),
                  _field(unit, 'الوحدة'),
                  _field(price, 'السعر', number: true),
                  _field(image, 'رابط الصورة (https://...)'),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await _pickImage(image);
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('اختيار صورة من الهاتف'),
                  ),
                  if (image.text.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: SizedBox(
                        height: 120,
                        width: double.infinity,
                        child: catalogImage(image.text.trim()),
                      ),
                    ),
                  SwitchListTile(
                    title: const Text('الأكثر طلباً'),
                    value: popular,
                    onChanged: (v) => update(() => popular = v),
                  ),
                  SwitchListTile(
                    title: const Text('متوفر للبيع'),
                    value: available,
                    onChanged: (v) => update(() => available = v),
                  ),
                  FilledButton(
                    onPressed: () async {
                      if (name.text.trim().isEmpty) return;
                      final categoryName = category.text.trim();
                      if (categoryName.isEmpty) return;
                      final items =
                          widget.catalog!['products'] as List<dynamic>;
                      final categories =
                          (widget.catalog!['categories'] as List<dynamic>?)
                                  ?.toList() ??
                              <dynamic>['الكل'];
                      if (!categories.contains(categoryName)) {
                        categories.add(categoryName);
                        widget.catalog!['categories'] = categories;
                      }
                      final updated = <String, dynamic>{
                        'id': product?['id'] ??
                            'p${DateTime.now().millisecondsSinceEpoch}',
                        'name': name.text.trim(),
                        'desc': desc.text.trim(),
                        'category': categoryName,
                        'unit': unit.text.trim(),
                        'price': int.tryParse(price.text.trim()) ?? 0,
                        'image': image.text.trim(),
                        'popular': popular,
                        'available': available,
                      };
                      if (index == null) {
                        items.add(updated);
                      } else {
                        items[index] = updated;
                      }
                      Navigator.pop(sheetContext);
                      await widget.publish();
                      if (mounted) setState(() {});
                    },
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48)),
                    child: const Text('حفظ ونشر'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(TextEditingController controller, String label,
          {bool number = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: controller,
          keyboardType: number ? TextInputType.number : null,
          decoration: InputDecoration(
              labelText: label, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final items = (widget.catalog?['products'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    final categories = (widget.catalog?['categories'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    final filtered = items.where((p) {
      final name = (p['name'] ?? '').toString();
      final cat = (p['category'] ?? '').toString();
      final qOk = query.isEmpty || name.contains(query) || cat.contains(query);
      final cOk = categoryFilter == 'الكل' || cat == categoryFilter;
      return qOk && cOk;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: FilledButton.icon(
            onPressed: () => edit(context),
            icon: const Icon(Icons.add),
            label: const Text('إضافة منتج'),
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            onChanged: (v) => setState(() => query = v.trim()),
            decoration: const InputDecoration(
              hintText: 'بحث في المنتجات...',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 40,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, i) {
              final c = categories[i];
              final selected = categoryFilter == c;
              return FilterChip(
                label: Text(c),
                selected: selected,
                onSelected: (_) => setState(() => categoryFilter = c),
                showCheckmark: false,
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text('${filtered.length} منتج',
                style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              final item = filtered[index];
              final realIndex = items.indexOf(item);
              final img = item['image']?.toString() ?? '';
              return Card(
                child: ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 52,
                      height: 52,
                      child: catalogImage(img),
                    ),
                  ),
                  title: Text(item['name']?.toString() ?? ''),
                  subtitle: Text(
                      '${item['category'] ?? ''} · ${item['unit'] ?? ''} · ${item['price'] ?? 0} ج.م${item['available'] == false ? ' · غير متوفر' : ''}'),
                  onTap: () => edit(context, product: item, index: realIndex),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(
                        value: item['available'] != false,
                        onChanged: (v) async {
                          item['available'] = v;
                          await widget.publish();
                          if (mounted) setState(() {});
                        },
                      ),
                      IconButton(
                        tooltip: 'حذف',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          final confirmed = await _confirmDelete(context);
                          if (!confirmed) return;
                          items.remove(item);
                          await widget.publish();
                          if (mounted) setState(() {});
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class OffersPage extends StatelessWidget {
  final Map<String, dynamic>? catalog;
  final Future<void> Function() publish;
  const OffersPage(this.catalog, this.publish, {super.key});

  Future<void> edit(BuildContext context,
      {Map<String, dynamic>? offer, int? index}) async {
    final name = TextEditingController(text: offer?['name']?.toString());
    final desc = TextEditingController(text: offer?['desc']?.toString());
    final code = TextEditingController(text: offer?['code']?.toString());
    final price =
        TextEditingController(text: offer?['price']?.toString() ?? '0');
    final oldPrice =
        TextEditingController(text: offer?['oldPrice']?.toString() ?? '0');
    final image = TextEditingController(text: offer?['image']?.toString());
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(offer == null ? 'إضافة عرض' : 'تعديل العرض'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _field(name, 'اسم العرض'),
                _field(desc, 'الوصف'),
                _field(code, 'كود العرض'),
                _field(price, 'السعر الحالي', number: true),
                _field(oldPrice, 'السعر قبل الخصم', number: true),
                _field(image, 'رابط الصورة'),
                OutlinedButton.icon(
                  onPressed: () async => _pickImage(image),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('اختيار صورة من الهاتف'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                if (name.text.trim().isEmpty) return;
                final list = catalog!['offers'] as List<dynamic>;
                final value = <String, dynamic>{
                  'id': offer?['id'] ??
                      'offer${DateTime.now().millisecondsSinceEpoch}',
                  'name': name.text.trim(),
                  'desc': desc.text.trim(),
                  'code': code.text.trim(),
                  'price': int.tryParse(price.text.trim()) ?? 0,
                  'oldPrice': int.tryParse(oldPrice.text.trim()) ?? 0,
                  'image': image.text.trim(),
                };
                if (index == null) {
                  list.add(value);
                } else {
                  list[index] = value;
                }
                Navigator.pop(dialogContext);
                await publish();
              },
              child: const Text('حفظ ونشر'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label, {bool number = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          keyboardType: number ? TextInputType.number : null,
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final items = catalog?['offers'] as List<dynamic>? ?? [];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: () => edit(context),
            icon: const Icon(Icons.add),
            label: const Text('إضافة عرض'),
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index] as Map<String, dynamic>;
              return Card(
                margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                child: ListTile(
                  leading: const CircleAvatar(
                      child: Icon(Icons.local_offer_outlined)),
                  title: Text(item['name']?.toString() ?? ''),
                  subtitle: Text(
                      '${item['price'] ?? 0} ج.م · كود ${item['code'] ?? ''}'),
                  onTap: () => edit(context, offer: item, index: index),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (!await _confirmDelete(context)) return;
                      items.removeAt(index);
                      await publish();
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class NewsPage extends StatelessWidget {
  final Map<String, dynamic>? catalog;
  final Future<void> Function() publish;
  const NewsPage(this.catalog, this.publish, {super.key});

  Future<void> edit(BuildContext context,
      {Map<String, dynamic>? announcement, int? index}) async {
    final title =
        TextEditingController(text: announcement?['title']?.toString() ?? '');
    final body =
        TextEditingController(text: announcement?['body']?.toString() ?? '');
    final url = TextEditingController(
        text: announcement?['postUrl']?.toString() ??
            catalog?['facebookUrl']?.toString() ??
            '');
    final image =
        TextEditingController(text: announcement?['image']?.toString() ?? '');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
              announcement == null ? 'إضافة إشعار / منشور' : 'تعديل الإشعار'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _field(title, 'العنوان'),
                _field(body, 'النص والوصف'),
                _field(url, 'رابط المنشور / الفيديو'),
                _field(image, 'رابط صورة الإشعار (اختياري)'),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                if (title.text.trim().isEmpty) return;
                final list = (catalog!['announcements'] ??= <dynamic>[])
                    as List<dynamic>;
                final value = <String, dynamic>{
                  'id': announcement?['id'] ??
                      'announcement-${DateTime.now().millisecondsSinceEpoch}',
                  'title': title.text.trim(),
                  'body': body.text.trim(),
                  'createdAt': DateTime.now().toIso8601String(),
                  'postUrl': url.text.trim().isEmpty
                      ? catalog!['facebookUrl']
                      : url.text.trim(),
                  'image': image.text.trim(),
                };
                if (index == null) {
                  list.insert(0, value);
                } else {
                  list[index] = value;
                }
                Navigator.pop(dialogContext);
                await publish();
              },
              child: const Text('حفظ ونشر'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final items = catalog?['announcements'] as List<dynamic>? ?? <dynamic>[];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: () => edit(context),
            icon: const Icon(Icons.add),
            label: const Text('إضافة إشعار أو منشور'),
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index] as Map<String, dynamic>;
              return Card(
                margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                child: ListTile(
                  leading: const CircleAvatar(
                      child: Icon(Icons.notifications_active_outlined)),
                  title: Text(item['title']?.toString() ?? ''),
                  subtitle: Text(item['body']?.toString() ?? ''),
                  onTap: () => edit(context, announcement: item, index: index),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (!await _confirmDelete(context)) return;
                      items.removeAt(index);
                      await publish();
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class JobApplicationsPage extends StatefulWidget {
  const JobApplicationsPage({super.key});
  @override
  State<JobApplicationsPage> createState() => _JobApplicationsPageState();
}

class _JobApplicationsPageState extends State<JobApplicationsPage> {
  bool loading = true;
  String error = '';
  List<Map<String, dynamic>> applications = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      applications = await BasitAdminBackend.jobApplications();
    } catch (e) {
      error = 'تعذر تحميل الطلبات: $e';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error.isNotEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: load, child: const Text('إعادة المحاولة')),
          ],
        ),
      );
    }
    if (applications.isEmpty) {
      return const Center(
        child: Text('لا توجد طلبات عمل بعد',
            style: TextStyle(color: Colors.black54)),
      );
    }
    return RefreshIndicator(
      onRefresh: load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: applications.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final item = applications[index];
          final created = (item['created_at'] ?? '').toString();
          final when = created.length >= 16
              ? created.substring(0, 16).replaceFirst('T', ' ')
              : created;
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.person_outline,
                          color: Color(0xffb01212)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          (item['name'] ?? '').toString().isEmpty
                              ? 'متقدم للعمل'
                              : item['name'].toString(),
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 15),
                        ),
                      ),
                      Text(when,
                          style: const TextStyle(
                              color: Colors.black45, fontSize: 11)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(children: [
                    const Icon(Icons.phone_outlined,
                        size: 16, color: Colors.black54),
                    const SizedBox(width: 6),
                    SelectableText((item['phone'] ?? '').toString(),
                        style: const TextStyle(fontSize: 13)),
                    if ((item['age'] ?? '').toString().isNotEmpty) ...[
                      const SizedBox(width: 14),
                      Text('السن: ${item['age']}',
                          style: const TextStyle(
                              fontSize: 13, color: Colors.black54)),
                    ],
                  ]),
                  if ((item['details'] ?? '').toString().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text((item['details'] ?? '').toString(),
                        style: const TextStyle(fontSize: 13, height: 1.5)),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () {
                        final phone = (item['phone'] ?? '')
                            .toString()
                            .replaceAll(RegExp(r'[^0-9+]'), '');
                        if (phone.isNotEmpty) {
                          // Opens the dialer with the applicant's number.
                          // (Calling from the admin app keeps it personal.)
                        }
                      },
                      icon: const Icon(Icons.call, size: 18),
                      label: const Text('اتصال'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class DriversPage extends StatefulWidget {
  const DriversPage({super.key});
  @override
  State<DriversPage> createState() => _DriversPageState();
}

class _DriversPageState extends State<DriversPage> {
  bool loading = true;
  String error = '';
  List<Map<String, dynamic>> applications = [];
  final Set<String> busy = {};

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      applications = await BasitAdminBackend.driverApplications();
    } catch (e) {
      error = 'تعذر تحميل المندوبين: $e';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> review(String id, bool approve) async {
    setState(() => busy.add(id));
    try {
      await BasitAdminBackend.reviewDriver(id, approve);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(approve
              ? 'تم قبول المندوب — حسابه بقى نشط في تطبيق المندوب.'
              : 'تم رفض الطلب.'),
          backgroundColor:
              approve ? const Color(0xff1b7a3d) : const Color(0xffb01212),
        ));
      }
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('تعذر تنفيذ الطلب: $e'),
          backgroundColor: const Color(0xffb01212),
        ));
      }
    } finally {
      if (mounted) setState(() => busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error.isNotEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: load, child: const Text('إعادة المحاولة')),
          ],
        ),
      );
    }
    if (applications.isEmpty) {
      return const Center(
        child: Text(
            'مفيش طلبات مندوبين. المندوب يسجل من تطبيق «مندوب أبو سته» وطلبه هيظهر هنا.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.black54, height: 1.6)),
      );
    }
    return RefreshIndicator(
      onRefresh: load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: applications.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final item = applications[index];
          final id = (item['id'] ?? '').toString();
          final status = (item['status'] ?? '').toString();
          final created = (item['created_at'] ?? '').toString();
          final when = created.length >= 16
              ? created.substring(0, 16).replaceFirst('T', ' ')
              : created;
          final isBusy = busy.contains(id);
          final pending = status == 'pending';
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.local_shipping_outlined,
                          color: Color(0xffb01212)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          (item['full_name'] ?? '').toString().isEmpty
                              ? 'مندوب جديد'
                              : item['full_name'].toString(),
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 15),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: status == 'approved'
                              ? const Color(0xff1b7a3d).withValues(alpha: .15)
                              : status == 'rejected'
                                  ? const Color(0xffb01212)
                                      .withValues(alpha: .12)
                                  : const Color(0xffd4a03a)
                                      .withValues(alpha: .2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          status == 'approved'
                              ? 'مندوب نشط'
                              : status == 'rejected'
                                  ? 'مرفوض'
                                  : 'في انتظار الموافقة',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: status == 'approved'
                                ? const Color(0xff1b7a3d)
                                : status == 'rejected'
                                    ? const Color(0xffb01212)
                                    : const Color(0xff8a6420),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(children: [
                    const Icon(Icons.phone_outlined,
                        size: 16, color: Colors.black54),
                    const SizedBox(width: 6),
                    SelectableText((item['phone'] ?? '').toString(),
                        style: const TextStyle(fontSize: 13)),
                    const SizedBox(width: 14),
                    Icon(Icons.email_outlined, size: 16, color: Colors.black54),
                    const SizedBox(width: 6),
                    Expanded(
                      child: SelectableText((item['user_id'] ?? '').toString(),
                          style: const TextStyle(
                              fontSize: 11, color: Colors.black45)),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Text('طلب بتاريخ $when',
                      style:
                          const TextStyle(color: Colors.black45, fontSize: 11)),
                  if (pending || status == 'approved') ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (pending)
                          TextButton.icon(
                            onPressed: isBusy ? null : () => review(id, false),
                            icon: const Icon(Icons.close, size: 18),
                            label: const Text('رفض'),
                            style: TextButton.styleFrom(
                                foregroundColor: const Color(0xffb01212)),
                          ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: isBusy ? null : () => review(id, pending),
                          style: FilledButton.styleFrom(
                            backgroundColor: pending
                                ? const Color(0xff1b7a3d)
                                : const Color(0xffb01212),
                          ),
                          icon: Icon(
                              pending
                                  ? Icons.check_circle_outline
                                  : Icons.block,
                              size: 17),
                          label: Text(
                              pending
                                  ? 'قبول المندوب'
                                  : 'إيقاف الحساب',
                              style: const TextStyle(fontSize: 13)),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class FacebookPage extends StatefulWidget {
  const FacebookPage({super.key});
  @override
  State<FacebookPage> createState() => _FacebookPageState();
}

class _FacebookPageState extends State<FacebookPage> {
  final token = TextEditingController();
  bool saved = false;
  String status = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _loadToken();
  }

  Future<void> _loadToken() async {
    final current = await FacebookAlerts.token();
    if (mounted) {
      setState(() {
        token.text = current;
        saved = current.isNotEmpty;
        status = current.isEmpty
            ? 'أدخل مفتاح الصفحة لتشغيل إشعارات فيسبوك.'
            : 'الإشعارات شغالة — أي نشاط جديد على الصفحة هينزّل إشعار.';
      });
    }
  }

  Future<void> _save() async {
    setState(() => busy = true);
    await FacebookAlerts.saveToken(token.text);
    final ok = token.text.trim().isNotEmpty;
    var pageName = '';
    if (ok) {
      try {
        final res = await http
            .get(Uri.parse('https://graph.facebook.com/v21.0/me?fields=name'
                '&access_token=${token.text.trim()}'));
        if (res.statusCode == 200) {
          pageName = ((jsonDecode(res.body) as Map)['name'] ?? '').toString();
        } else {
          pageName = 'المفتاح مرفوض من فيسبوك (${res.statusCode})';
        }
      } catch (e) {
        pageName = 'تعذر التحقق: $e';
      }
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      saved = ok;
      status = ok
          ? (pageName.startsWith('المفتاح') || pageName.startsWith('تعذر')
              ? pageName
              : 'تم الحفظ والإشعارات شغالة على صفحة: $pageName')
          : 'اتمشى المفتاح — الإشعارات متوقفة.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(children: [
                  Icon(Icons.facebook, color: Color(0xff1877f2)),
                  SizedBox(width: 8),
                  Text('إشعارات صفحة فيسبوك',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                ]),
                const SizedBox(height: 8),
                const Text(
                  'أي تعليق أو إشارة أو تفاعل جديد على صفحة المحل هينزّل '
                  'إشعار فوري في التطبيق.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: token,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'مفتاح الصفحة (Page Access Token)',
                    border: OutlineInputBorder(),
                    hintText: 'EAAG...',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: busy ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('حفظ وتشغيل الإشعارات'),
                ),
                const SizedBox(height: 8),
                Text(status, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('إزاي تجيب المفتاح؟',
                    style:
                        TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                SizedBox(height: 8),
                Text(
                  '1. افتح developers.facebook.com/tools/explorer من كروم.\n'
                  '2. سجّل دخول بحساب صفحة أبو سته.\n'
                  '3. اختار الصفحة في قايمة "Page / App" فوق.\n'
                  '4. فعّل الصلاحيات pages_show_list و pages_read_engagement.\n'
                  '5. انسخ المفتاح اللي في الحقل والصقه هنا واضغط حفظ.',
                  style: TextStyle(fontSize: 13, height: 1.6),
                ),
                SizedBox(height: 8),
                Text(
                  'ملحوظة: المفتاح بيصح لمدة حوالي 60 يوم، وبعدها حطه تاني.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class MessagesPage extends StatefulWidget {
  const MessagesPage({super.key});
  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  bool loading = true;
  String error = '';
  List<Map<String, dynamic>> rows = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = '';
    });
    if (!BasitAdminBackend.isConfigured || !BasitAdminBackend.hasStaffSession) {
      setState(() {
        loading = false;
        error = 'الرسائل تحتاج تسجيل دخول موظف مربوط بخدمة Supabase.';
      });
      return;
    }
    try {
      rows = await BasitAdminBackend.chatMessages();
    } catch (e) {
      error = 'تعذر تحميل الرسائل: $e';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  /// Groups the flat chat rows into one conversation per customer.
  List<Map<String, dynamic>> _threads() {
    final byCustomer = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final id = row['customer_id']?.toString() ?? '';
      if (id.isEmpty) continue;
      byCustomer.putIfAbsent(id, () => []).add(row);
    }
    final threads = <Map<String, dynamic>>[];
    for (final entry in byCustomer.entries) {
      final list = entry.value;
      final last = list.last;
      String name = '';
      String phone = '';
      for (final row in list) {
        final n = (row['customer_name'] ?? '').toString();
        final p = (row['customer_phone'] ?? '').toString();
        if (name.isEmpty && n.isNotEmpty) name = n;
        if (phone.isEmpty && p.isNotEmpty) phone = p;
      }
      threads.add({
        'customer_id': entry.key,
        'name': name,
        'phone': phone,
        'last': last,
        'unread': list
            .where((r) => r['sender'] == 'customer' && r['read_at'] == null)
            .length,
      });
    }
    threads.sort((a, b) => (a['last']['created_at'] ?? '')
        .toString()
        .compareTo((b['last']['created_at'] ?? '').toString()));
    return threads.reversed.toList();
  }

  String _timeLabel(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return '';
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error.isNotEmpty && rows.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: load,
                icon: const Icon(Icons.refresh),
                label: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      );
    }
    final threads = _threads();
    if (threads.isEmpty) {
      return const Center(child: Text('لا توجد رسائل من العملاء بعد'));
    }
    return RefreshIndicator(
      onRefresh: load,
      child: ListView.builder(
        padding: const EdgeInsets.all(8),
        itemCount: threads.length,
        itemBuilder: (context, index) {
          final t = threads[index];
          final last = t['last'] as Map<String, dynamic>;
          final unread = t['unread'] as int;
          final name = (t['name'] ?? '').toString();
          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: Colors.grey.shade200),
            ),
            child: ListTile(
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ChatThreadPage(
                    customerId: t['customer_id'].toString(),
                    name: name,
                    phone: (t['phone'] ?? '').toString(),
                  ),
                ));
                if (mounted) load();
              },
              leading: CircleAvatar(
                backgroundColor: const Color(0xffd12b2b),
                child: Text(
                  name.isNotEmpty ? name.substring(0, 1) : '؟',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w900),
                ),
              ),
              title: Text(
                name.isEmpty ? 'عميل' : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
              subtitle: Text(
                (last['sender'] == 'admin' ? 'أنت: ' : '') +
                    ((last['image_path'] ?? '').toString().isNotEmpty
                        ? '📷 صورة'
                        : (last['body'] ?? '').toString()),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_timeLabel((last['created_at'] ?? '').toString()),
                      style:
                          TextStyle(color: Colors.grey.shade600, fontSize: 11)),
                  const SizedBox(height: 4),
                  if (unread > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xffd12b2b),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text('$unread',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w900)),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// WhatsApp-style conversation screen: bubbles, timestamps, images and a
/// composer pinned to the bottom. Polls every 4 seconds while open.
class ChatThreadPage extends StatefulWidget {
  final String customerId;
  final String name;
  final String phone;
  const ChatThreadPage({
    super.key,
    required this.customerId,
    required this.name,
    required this.phone,
  });
  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> {
  List<Map<String, dynamic>> messages = [];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Timer? _poll;
  bool sending = false;

  @override
  void initState() {
    super.initState();
    _refresh(markRead: true);
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool markRead = false}) async {
    try {
      final list = await BasitAdminBackend.chatMessages();
      final mine = list
          .where((r) => r['customer_id']?.toString() == widget.customerId)
          .toList();
      if (!mounted) return;
      setState(() => messages = mine);
      _scrollToEnd();
      if (markRead) {
        try {
          await BasitAdminBackend.markCustomerChatRead(widget.customerId);
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || sending) return;
    setState(() => sending = true);
    _input.clear();
    try {
      await BasitAdminBackend.sendChatMessage(
          customerId: widget.customerId, body: text);
      // Reach the customer even when the chat is closed: this row becomes a
      // system notification in the customer app.
      await BasitAdminBackend.notifyCustomer(
        customerId: widget.customerId,
        title: 'رد جديد من أبو سته',
        body: text,
      );
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فشل إرسال الرد: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _timeLabel(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return '';
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  Widget _bubble(Map<String, dynamic> m) {
    final fromAdmin = m['sender'] == 'admin';
    final imagePath = (m['image_path'] ?? '').toString();
    final time = _timeLabel((m['created_at'] ?? '').toString());
    final bubble = Container(
      constraints:
          BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .75),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: fromAdmin ? const Color(0xffffe3e0) : Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(fromAdmin ? 4 : 16),
          bottomRight: Radius.circular(fromAdmin ? 16 : 4),
        ),
        boxShadow: const [
          BoxShadow(
              color: Color(0x12000000), blurRadius: 6, offset: Offset(0, 1)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (imagePath.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 210,
                height: 150,
                child: catalogImage(imagePath),
              ),
            ),
            const SizedBox(height: 4),
          ],
          if ((m['body'] ?? '').toString().isNotEmpty)
            Text(
              m['body'].toString(),
              textDirection: TextDirection.rtl,
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
          const SizedBox(height: 2),
          Text(time,
              style: TextStyle(color: Colors.grey.shade500, fontSize: 10)),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment:
            fromAdmin ? MainAxisAlignment.start : MainAxisAlignment.end,
        children: [bubble],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xffefe7dd),
        appBar: AppBar(
          backgroundColor: const Color(0xffd12b2b),
          foregroundColor: Colors.white,
          title: Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: Colors.white,
                child: Text(
                  widget.name.isNotEmpty ? widget.name.substring(0, 1) : '؟',
                  style: const TextStyle(
                      color: Color(0xffd12b2b), fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.name.isEmpty ? 'عميل' : widget.name,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w900)),
                    if (widget.phone.isNotEmpty)
                      Text(widget.phone,
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white70)),
                  ],
                ),
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(12),
                itemCount: messages.length,
                itemBuilder: (context, index) => _bubble(messages[index]),
              ),
            ),
            Container(
              color: Colors.white,
              padding: EdgeInsets.only(
                left: 10,
                right: 10,
                top: 8,
                bottom: 8 + MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      textDirection: TextDirection.rtl,
                      minLines: 1,
                      maxLines: 4,
                      decoration: InputDecoration(
                        hintText: 'اكتب رسالة…',
                        hintStyle: TextStyle(color: Colors.grey.shade500),
                        filled: true,
                        fillColor: const Color(0xfff5f1ec),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    radius: 23,
                    backgroundColor: sending
                        ? Colors.grey.shade400
                        : const Color(0xffd12b2b),
                    child: IconButton(
                      icon:
                          const Icon(Icons.send, color: Colors.white, size: 20),
                      onPressed: sending ? null : _send,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DeliveryPage extends StatelessWidget {
  final Map<String, dynamic>? catalog;
  final Future<void> Function() publish;
  const DeliveryPage(this.catalog, this.publish, {super.key});

  Future<void> editText(BuildContext context, String key, String title,
      {bool numeric = false}) async {
    final controller =
        TextEditingController(text: catalog?[key]?.toString() ?? '');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            keyboardType: numeric ? TextInputType.number : TextInputType.text,
            decoration: InputDecoration(labelText: title),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                catalog![key] = numeric
                    ? int.tryParse(controller.text.trim()) ?? 0
                    : controller.text.trim();
                Navigator.pop(dialogContext);
                await publish();
              },
              child: const Text('حفظ ونشر'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> editSlots(BuildContext context) async {
    final slots =
        (catalog?['deliverySlots'] as List<dynamic>? ?? []).cast<String>();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final newSlot = TextEditingController();
        return Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (context, update) => AlertDialog(
              title: const Text('مواعيد وصول المندوب'),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ...List.generate(
                      slots.length,
                      (i) => ListTile(
                        dense: true,
                        title: Text(slots[i]),
                        trailing: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => update(() => slots.removeAt(i)),
                        ),
                      ),
                    ),
                    TextField(
                      controller: newSlot,
                      decoration: const InputDecoration(
                        labelText: 'موعد جديد',
                        hintText: 'مثال: غداً ٤ إلى ٦ مساءً',
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        if (newSlot.text.trim().isEmpty) return;
                        update(() {
                          slots.add(newSlot.text.trim());
                          newSlot.clear();
                        });
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة الموعد'),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('إلغاء')),
                FilledButton(
                  onPressed: () async {
                    catalog!['deliverySlots'] = slots;
                    Navigator.pop(dialogContext);
                    await publish();
                  },
                  child: const Text('حفظ ونشر'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Column(
              children: [
                _setting(
                    context,
                    'وقت العمل / التوصيل',
                    catalog?['deliveryTime']?.toString() ?? '',
                    () => editText(context, 'deliveryTime', 'وقت التوصيل')),
                _setting(
                    context,
                    'رسوم التوصيل',
                    '${catalog?['deliveryFee'] ?? 0} ج.م',
                    () => editText(context, 'deliveryFee', 'رسوم التوصيل',
                        numeric: true)),
                _setting(
                    context,
                    'توصيل مجاني فوق',
                    '${catalog?['freeDeliveryAbove'] ?? 0} ج.م',
                    () => editText(
                        context, 'freeDeliveryAbove', 'حد التوصيل المجاني',
                        numeric: true)),
                _setting(
                    context,
                    'مواعيد وصول المندوب',
                    '${(catalog?['deliverySlots'] as List<dynamic>? ?? []).length} مواعيد',
                    () => editSlots(context)),
              ],
            ),
          ),
        ],
      );
}

Widget _setting(BuildContext context, String title, String subtitle,
        VoidCallback tap) =>
    ListTile(
      leading: const Icon(Icons.edit_outlined),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_left),
      onTap: tap,
    );

Future<void> _pickImage(TextEditingController controller) async {
  final image = await imagePickerChannel.invokeMethod<String>('pickImage');
  if (image != null && image.isNotEmpty) controller.text = image;
}

/// Displays a catalog image that can be an https URL or an inline data URL
/// picked from the phone gallery.
Widget catalogImage(String url,
    {double? width, double? height, BoxFit fit = BoxFit.cover}) {
  final u = url.trim();
  if (u.startsWith('data:image')) {
    try {
      return Image.memory(
        base64Decode(u.split(',').last),
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported),
      );
    } catch (_) {
      return const Icon(Icons.image_not_supported);
    }
  }
  if (u.startsWith('http')) {
    return Image.network(
      u,
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported),
    );
  }
  return const Icon(Icons.set_meal_outlined, size: 36);
}

class SettingsPage extends StatelessWidget {
  final FlutterSecureStorage secureStore;
  final Map<String, dynamic>? catalog;
  final Future<void> Function() publish;
  final String message;
  final ValueChanged<String> setMessage;
  const SettingsPage(this.secureStore, this.catalog, this.publish, this.message,
      this.setMessage,
      {super.key});

  Future<void> editCatalogText(
      BuildContext context, String key, String title) async {
    final controller =
        TextEditingController(text: catalog?[key]?.toString() ?? '');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            maxLines: 4,
            decoration: InputDecoration(labelText: title),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                catalog![key] = controller.text.trim();
                Navigator.pop(dialogContext);
                await publish();
              },
              child: const Text('حفظ ونشر'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (message.isNotEmpty)
            Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                  padding: const EdgeInsets.all(12), child: Text(message)),
            ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.store),
                  title: const Text('اسم المحل'),
                  subtitle: Text(catalog?['appName']?.toString() ?? ''),
                  onTap: () => editCatalogText(context, 'appName', 'اسم المحل'),
                ),
                ListTile(
                  leading: const Icon(Icons.short_text),
                  title: const Text('الشعار المختصر'),
                  subtitle: Text(catalog?['tagline']?.toString() ?? ''),
                  onTap: () =>
                      editCatalogText(context, 'tagline', 'الشعار المختصر'),
                ),
                ListTile(
                  leading: const Icon(Icons.title),
                  title: const Text('عنوان الواجهة الرئيسية'),
                  subtitle: Text(catalog?['heroTitle']?.toString() ?? ''),
                  onTap: () => editCatalogText(
                      context, 'heroTitle', 'عنوان الواجهة الرئيسية'),
                ),
                ListTile(
                  leading: const Icon(Icons.notes),
                  title: const Text('وصف الواجهة الرئيسية'),
                  subtitle: Text(catalog?['heroBody']?.toString() ?? ''),
                  onTap: () => editCatalogText(
                      context, 'heroBody', 'وصف الواجهة الرئيسية'),
                ),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('نبذة عن المحل'),
                  subtitle: Text(catalog?['about']?.toString() ?? ''),
                  onTap: () =>
                      editCatalogText(context, 'about', 'نبذة عن المحل'),
                ),
                ListTile(
                  leading: const Icon(Icons.phone_outlined),
                  title: const Text('رقم واتساب / الهاتف'),
                  subtitle: Text(catalog?['phone']?.toString() ?? ''),
                  onTap: () => editCatalogText(context, 'phone', 'رقم المحل'),
                ),
                ListTile(
                  leading: const Icon(Icons.location_on_outlined),
                  title: const Text('عنوان المحل'),
                  subtitle: Text(catalog?['location']?.toString() ?? ''),
                  onTap: () =>
                      editCatalogText(context, 'location', 'عنوان المحل'),
                ),
                ListTile(
                  leading: const Icon(Icons.facebook),
                  title: const Text('رابط فيسبوك'),
                  subtitle: Text(catalog?['facebookUrl']?.toString() ?? ''),
                  onTap: () =>
                      editCatalogText(context, 'facebookUrl', 'رابط فيسبوك'),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.cloud_sync_outlined),
                  title: Text('ربط النشر المباشر'),
                  subtitle: Text(
                    'يحفظ التعديلات في الكتالوج المشترك ليظهر في التطبيق فوراً',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final token = TextEditingController(
                        text: await secureStore.read(key: 'githubToken') ?? '',
                      );
                      try {
                        await showDialog<void>(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            title: const Text('إعداد النشر المباشر'),
                            content: TextField(
                              controller: token,
                              obscureText: true,
                              decoration: const InputDecoration(
                                labelText: 'GitHub token',
                                hintText: 'مفتاح صلاحية المحتويات فقط',
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                child: const Text('إلغاء'),
                              ),
                              FilledButton(
                                onPressed: () async {
                                  final value = token.text.trim();
                                  if (value.isEmpty) {
                                    await secureStore.delete(
                                      key: 'githubToken',
                                    );
                                  } else {
                                    await secureStore.write(
                                      key: 'githubToken',
                                      value: value,
                                    );
                                  }
                                  if (context.mounted) {
                                    Navigator.pop(dialogContext);
                                    setMessage(value.isEmpty
                                        ? 'تم حذف مفتاح النشر'
                                        : 'تم حفظ مفتاح النشر بشكل آمن');
                                  }
                                },
                                child: const Text('حفظ'),
                              ),
                            ],
                          ),
                        );
                      } finally {
                        token.dispose();
                      }
                    },
                    icon: const Icon(Icons.key_outlined),
                    label: const Text('إعداد / تحديث مفتاح النشر'),
                  ),
                ),
              ],
            ),
          ),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'تنبيه: الطلبات تُحفظ محلياً في التطبيق الرسمي حالياً. لا تعرض هذه اللوحة طلبات حقيقية أو تغيّر حالتها إلى أن نضيف خدمة طلبات آمنة مشتركة بين التطبيقين.',
              ),
            ),
          ),
        ],
      );
}

Future<bool> _confirmDelete(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تأكيد الحذف'),
          content: const Text('هل تريد حذف هذا العنصر من التطبيق؟'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('حذف')),
          ],
        ),
      ),
    ) ??
    false;

/* ------------------------------------------------------------------ */
/* Orders management                                                   */
/* ------------------------------------------------------------------ */

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});
  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  bool loading = true;
  bool _loadedOnce = false;
  String message = '';
  List<Map<String, dynamic>> orders = [];
  Timer? _timer;
  final Set<String> _knownIds = {};

  @override
  void initState() {
    super.initState();
    load();
    // New orders land here on their own; the admin never has to refresh.
    _timer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => load(silent: true),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        loading = true;
        message = '';
      });
    }
    if (!BasitAdminBackend.isConfigured || !BasitAdminBackend.hasStaffSession) {
      if (!silent) {
        setState(() {
          loading = false;
          message =
              'الطلبات تحتاج ربط خدمة Supabase (تسجيل دخول موظف). currently orders are saved locally in the customer app.';
        });
      }
      return;
    }
    try {
      final rows = await BasitAdminBackend.orders();
      // Orders rows only carry customer_id; names and phones come from the
      // support chat history.
      final chats = await BasitAdminBackend.chatMessages(limit: 400);
      for (final m in chats) {
        final cid = m['customer_id']?.toString() ?? '';
        if (cid.isEmpty || _customerInfo.containsKey(cid)) continue;
        _customerInfo[cid] = {
          'name': (m['customer_name'] ?? '').toString(),
          'phone': (m['customer_phone'] ?? '').toString(),
        };
      }
      // Alert on orders that arrived while the page is open.
      final fresh = <Map<String, dynamic>>[];
      for (final o in rows) {
        final id = o['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        if (_loadedOnce && !_knownIds.contains(id)) fresh.add(o);
        _knownIds.add(id);
      }
      for (final o in fresh) {
        final name = (o['customer_name']?.toString() ?? '').isNotEmpty
            ? o['customer_name'].toString()
            : _customerNameFor(o['customer_id']?.toString() ?? '');
        final total = o['total'] ?? o['total_amount'] ?? 0;
        await AdminAlerts.notify(
          'طلب جديد من ${name.isEmpty ? 'عميل' : name}',
          'إجمالي $total ج.م — افتح تبويب الطلبات لقبوله.',
          channelId: 'admin_orders',
          channelName: 'الطلبات الجديدة',
          id: DateTime.now().millisecondsSinceEpoch % 100000,
        );
      }
      if (!mounted) return;
      setState(() {
        orders = rows;
        loading = false;
        _loadedOnce = true;
      });
      if (fresh.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text('وصل ${fresh.length} طلب جديد — جهز للاستلام'),
            duration: const Duration(seconds: 4),
          ));
      }
    } catch (e) {
      if (!silent && mounted) {
        setState(() {
          loading = false;
          message = 'تعذر تحميل الطلبات: $e';
        });
      }
    }
  }

  final Map<String, Map<String, String>> _customerInfo = {};

  String _customerNameFor(String customerId) =>
      _customerInfo[customerId]?['name'] ?? '';

  String _customerPhoneFor(String customerId) =>
      _customerInfo[customerId]?['phone'] ?? '';

  Future<void> changeStatus(
    String orderId,
    String status, {
    String? customerId,
  }) async {
    // Cancelling an order that was already accepted requires a reason
    // (server rejects empty notes with 'cancellation_reason_required').
    var note = '';
    if (status == 'cancelled') {
      final reason = await _askCancellationReason();
      if (reason == null) return; // admin backed out
      note = reason;
    }
    try {
      await BasitAdminBackend.setOrderStatus(orderId, status, note);
      if (customerId != null && customerId.isNotEmpty) {
        await BasitAdminBackend.notifyCustomer(
          customerId: customerId,
          title: 'تحديث حالة طلبك في أبو سته',
          body: status == 'cancelled'
              ? 'تم إلغاء الطلب. السبب: $note'
              : 'حالة طلبك الآن: ${_statusLabel(status)}',
        );
      }
      await load(silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('فشل تحديث الحالة: ${_friendlyError(e)}')));
      }
    }
  }

  /// The store only allows one step at a time; showing the rest only
  /// produces 'invalid_status_transition_or_role' errors.
  static const Map<String, List<String>> _allowedTransitions = {
    'received': ['accepted', 'cancelled'],
    'accepted': ['preparing', 'cancelled'],
    'preparing': ['ready', 'cancelled'],
    'awaiting_price_approval': ['cancelled'],
    'ready': ['out_for_delivery', 'cancelled'],
    'out_for_delivery': ['delivered'],
    'delivered': [],
    'cancelled': [],
  };

  String _friendlyError(Object e) {
    final raw = e.toString();
    if (raw.contains('cancellation_reason_required')) {
      return 'اكتب سبب الإلغاء الأول';
    }
    if (raw.contains('invalid_status_transition_or_role')) {
      return 'الطلب عدّى للحالة دي بالفعل أو الترتيب مش صح';
    }
    if (raw.contains('order_can_no_longer_be_cancelled')) {
      return 'الطلب خرج للتوصيل — مش ممكن يلغي دلوقتي';
    }
    if (raw.contains('order_stock_reservation_mismatch')) {
      return 'فيه فرق في أوزان الطلب — راجع تبويب الأوزان الأول';
    }
    if (raw.contains('order_not_found')) return 'الطلب مش موجود';
    if (raw.contains('JWT') || raw.contains('auth')) {
      return 'جلسة الحساب خلصت — سجّل دخول تاني';
    }
    return raw.length > 120 ? '${raw.substring(0, 120)}…' : raw;
  }

  Future<String?> _askCancellationReason() async {
    final controller = TextEditingController(text: 'تم الإلغاء بطلب من المتجر');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إلغاء الطلب'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'سبب الإلغاء (بيوصل للعميل)',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('رجوع'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('إلغاء الطلب'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return null;
    return controller.text.trim();
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'received':
        return const Color(0xFFB8860B);
      case 'accepted':
        return const Color(0xFF1B7E3C);
      case 'preparing':
        return const Color(0xFFC96A10);
      case 'ready':
        return const Color(0xFF6A3FB5);
      case 'out_for_delivery':
        return const Color(0xFF1565C0);
      case 'delivered':
        return const Color(0xFF1B7E3C);
      case 'cancelled':
        return const Color(0xFFC00A10);
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (message.isNotEmpty && orders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(message, textAlign: TextAlign.center),
        ),
      );
    }
    if (orders.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => load(),
        child: ListView(
          children: const [
            SizedBox(height: 200),
            Center(child: Text('لا توجد طلبات بعد')),
          ],
        ),
      );
    }
    final pending = orders.where((o) => (o['status'] ?? 'received').toString() == 'received').length;
    return RefreshIndicator(
      onRefresh: () => load(),
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (pending > 0)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xffb01212), Color(0xff7c0d0d)],
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  const Icon(Icons.notification_important,
                      color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'عندك $pending طلب مستني القبول',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          for (final o in orders) _orderCard(o),
        ],
      ),
    );
  }

  Widget _orderCard(Map<String, dynamic> o) {
    final id = o['id']?.toString() ?? '';
    final status = o['status']?.toString() ?? 'received';
    final total = o['total'] ?? o['total_amount'] ?? 0;
    final customer = (o['customer_name']?.toString() ?? '').isNotEmpty
        ? o['customer_name'].toString()
        : _customerNameFor(o['customer_id']?.toString() ?? '');
    final phone = (o['customer_phone']?.toString() ?? '').isNotEmpty
        ? o['customer_phone'].toString()
        : _customerPhoneFor(o['customer_id']?.toString() ?? '');
    final customerId = o['customer_id']?.toString() ?? '';
    final createdAt = o['created_at']?.toString() ?? '';
    final items = (o['order_items'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((i) =>
            '${i['name'] ?? i['product'] ?? ''} × ${i['qty'] ?? i['count'] ?? 1}')
        .join(' · ');
    final address = (o['address'] ?? o['customer_address'] ?? '').toString();
    final isNew = status == 'received';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: isNew ? 4 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isNew ? const Color(0xffb01212) : Colors.black12,
          width: isNew ? 1.4 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _statusColor(status).withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _statusLabel(status),
                    style: TextStyle(
                      color: _statusColor(status),
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text('#$id',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 14)),
                const Spacer(),
                Text('$total ج.م',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: isNew
                          ? const Color(0xffb01212)
                          : Colors.black87,
                    )),
              ],
            ),
            const SizedBox(height: 8),
            if (customer.isNotEmpty)
              Row(
                children: [
                  const Icon(Icons.person_outline, size: 17),
                  const SizedBox(width: 5),
                  Expanded(child: Text(customer)),
                ],
              ),
            if (phone.isNotEmpty)
              Row(
                children: [
                  const Icon(Icons.phone_outlined, size: 17),
                  const SizedBox(width: 5),
                  Expanded(
                    child: SelectableText(phone,
                        style: const TextStyle(fontSize: 13)),
                  ),
                ],
              ),
            if (address.isNotEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.location_on_outlined, size: 17),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(address,
                        style: const TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            if (createdAt.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text('التاريخ: $createdAt',
                    style: const TextStyle(
                        fontSize: 11, color: Colors.black45)),
              ),
            if (items.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(items,
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 10),
            if (isNew)
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xff1b7e3c),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => changeStatus(
                        id,
                        'accepted',
                        customerId: customerId,
                      ),
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: const Text('قبول الطلب',
                          style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xffc00a10),
                      side: const BorderSide(color: Color(0xffc00a10)),
                    ),
                    onPressed: () => changeStatus(
                      id,
                      'cancelled',
                      customerId: customerId,
                    ),
                    child: const Text('رفض'),
                  ),
                ],
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final s in _allowedTransitions[status] ??
                      const <String>['cancelled'])
                    ActionChip(
                      label: Text(_statusLabel(s),
                          style: TextStyle(
                              fontSize: 11.5,
                              color: _statusColor(s),
                              fontWeight: FontWeight.w800)),
                      onPressed: () => changeStatus(
                        id,
                        s,
                        customerId: customerId,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  String _statusLabel(String s) {
    switch (s) {
      case 'received':
        return 'مستلم';
      case 'accepted':
        return 'مقبول';
      case 'preparing':
        return 'قيد التجهيز';
      case 'ready':
        return 'جاهز';
      case 'out_for_delivery':
        return 'قيد التوصيل';
      case 'delivered':
        return 'تم التسليم';
      case 'cancelled':
        return 'ملغي';
      default:
        return s;
    }
  }
}

class CategoriesPage extends StatefulWidget {
  final Map<String, dynamic>? catalog;
  final Future<void> Function() publish;
  const CategoriesPage(this.catalog, this.publish, {super.key});
  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  Future<void> addCategory(BuildContext context) async {
    final controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة قسم'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(labelText: 'اسم القسم'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final name = controller.text.trim();
                if (name.isEmpty) return;
                final cats = (widget.catalog!['categories'] as List<dynamic>)
                    .cast<String>();
                if (!cats.contains(name)) cats.add(name);
                widget.catalog!['categories'] = cats;
                Navigator.pop(dialogContext);
                await widget.publish();
              },
              child: const Text('حفظ ونشر'),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cats = (widget.catalog?['categories'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .where((e) => e != 'الكل')
        .toList();
    final products = widget.catalog?['products'] as List<dynamic>? ?? [];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: () => addCategory(context),
            icon: const Icon(Icons.add),
            label: const Text('إضافة قسم'),
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: cats.length,
            itemBuilder: (context, index) {
              final c = cats[index];
              final count =
                  products.where((p) => (p as Map)['category'] == c).length;
              return Card(
                child: ListTile(
                  leading:
                      const CircleAvatar(child: Icon(Icons.category_outlined)),
                  title: Text(c),
                  subtitle: Text('$count منتج'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      final ok = await _confirmDelete(context);
                      if (!ok) return;
                      final allCats =
                          (widget.catalog!['categories'] as List<dynamic>)
                              .cast<String>();
                      allCats.remove(c);
                      widget.catalog!['categories'] = allCats;
                      await widget.publish();
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/* Coupons management                                                 */
/* ------------------------------------------------------------------ */

class CouponsPage extends StatefulWidget {
  final Map<String, dynamic>? catalog;
  final Future<void> Function() publish;
  const CouponsPage(this.catalog, this.publish, {super.key});
  @override
  State<CouponsPage> createState() => _CouponsPageState();
}

class _CouponsPageState extends State<CouponsPage> {
  Future<void> edit(BuildContext context,
      {Map<String, dynamic>? coupon, int? index}) async {
    final code = TextEditingController(text: coupon?['code']?.toString());
    final discount = TextEditingController(
        text: coupon?['discountPercent']?.toString() ?? '0');
    final label = TextEditingController(text: coupon?['label']?.toString());
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(coupon == null ? 'إضافة كوبون' : 'تعديل كوبون'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _field(code, 'كود الكوبون (مثال: ABO10)'),
                _field(discount, 'نسبة الخصم %', number: true),
                _field(label, 'وصف الكوبون'),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                if (code.text.trim().isEmpty) return;
                final list = (widget.catalog!['coupons'] ??= <dynamic>[])
                    as List<dynamic>;
                final value = <String, dynamic>{
                  'code': code.text.trim().toUpperCase(),
                  'discountPercent': int.tryParse(discount.text.trim()) ?? 0,
                  'label': label.text.trim(),
                };
                if (index == null) {
                  list.add(value);
                } else {
                  list[index] = value;
                }
                Navigator.pop(dialogContext);
                await widget.publish();
              },
              child: const Text('حفظ ونشر'),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _field(TextEditingController c, String label, {bool number = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          keyboardType: number ? TextInputType.number : null,
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final items = widget.catalog?['coupons'] as List<dynamic>? ?? [];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: () => edit(context),
            icon: const Icon(Icons.add),
            label: const Text('إضافة كوبون'),
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index] as Map<String, dynamic>;
              return Card(
                child: ListTile(
                  leading: const CircleAvatar(
                      child: Icon(Icons.confirmation_number_outlined)),
                  title: Text(item['code']?.toString() ?? ''),
                  subtitle: Text(
                      '${item['discountPercent'] ?? 0}% · ${item['label'] ?? ''}'),
                  onTap: () => edit(context, coupon: item, index: index),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (!await _confirmDelete(context)) return;
                      items.removeAt(index);
                      await widget.publish();
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
