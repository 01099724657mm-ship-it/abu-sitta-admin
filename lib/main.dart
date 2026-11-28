import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const catalogUrl =
    'https://raw.githubusercontent.com/01099724657mm-ship-it/abu-sitta-data/main/app-data.json';
const ordersUrl =
    'https://raw.githubusercontent.com/01099724657mm-ship-it/abu-sitta-data/main/orders.json';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(AdminApp(prefs));
}

class AdminApp extends StatelessWidget {
  final SharedPreferences prefs;
  const AdminApp(this.prefs, {super.key});

  ThemeData theme() => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFC49A58),
          brightness: Brightness.light,
        ),
        fontFamily: 'Roboto',
      );

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'أدمن أبو سته',
        debugShowCheckedModeBanner: false,
        theme: theme(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: LoginPage(prefs),
        ),
      );
}

class LoginPage extends StatefulWidget {
  final SharedPreferences prefs;
  const LoginPage(this.prefs, {super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final pin = TextEditingController();
  bool loading = false;
  String error = '';

  Future<void> login() async {
    setState(() => loading = true);
    final saved = widget.prefs.getString('adminPin') ?? '2026';
    if (pin.text.trim() == saved) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => Dashboard(widget.prefs)),
      );
    } else {
      setState(() => error = 'الرمز غير صحيح');
    }
    setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 390),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(26),
                      ),
                      child: const Icon(Icons.storefront_rounded,
                          color: Colors.white, size: 46),
                    ),
                    const SizedBox(height: 18),
                    const Text('لوحة إدارة أبو سته',
                        style: TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 8),
                    Text('الرمز الابتدائي: 2026',
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.outline)),
                    const SizedBox(height: 24),
                    TextField(
                      controller: pin,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'رمز الإدارة',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.lock_outline),
                      ),
                      onSubmitted: (_) => login(),
                    ),
                    if (error.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(error,
                            style:
                                const TextStyle(color: Colors.redAccent)),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: loading ? null : login,
                      style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52)),
                      child: loading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Text('دخول'),
                    ),
                  ],
                ),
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
  int index = 0;
  Map<String, dynamic>? data;
  List<dynamic> orders = [];
  bool loading = true;
  String status = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final res = await http
          .get(Uri.parse('$catalogUrl?t=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        data = jsonDecode(utf8.decode(res.bodyBytes))
            as Map<String, dynamic>;
      }
    } catch (_) {}
    try {
      final res = await http
          .get(Uri.parse('$ordersUrl?t=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        orders = decoded is List ? decoded : decoded['orders'] ?? [];
      }
    } catch (_) {}
    if (mounted) setState(() => loading = false);
  }

  Future<void> saveCatalog(String sha) async {
    if (data == null) return;
    final token = widget.prefs.getString('githubToken') ?? '';
    if (token.isEmpty) {
      setStatus('أدخل توكن GitHub من الإعدادات أولاً');
      setState(() => index = 3);
      return;
    }
    setState(() => loading = true);
    try {
      final repo = widget.prefs.getString('githubRepo') ??
          '01099724657mm-ship-it/abu-sitta-data';
      data!['version'] =
          ((data!['version'] as num?)?.toInt() ?? 0) + 1;
      data!['updatedAt'] = DateTime.now().toUtc().toIso8601String();
      final content =
          base64Encode(utf8.encode(const JsonEncoder.withIndent('  ')
              .convert(data)));
      var shaValue = sha;
      if (shaValue.isEmpty) {
        final get = await http.get(
          Uri.parse('https://api.github.com/repos/$repo/contents/app-data.json'),
          headers: {'Authorization': 'Bearer $token',
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28'},
        );
        if (get.statusCode == 200) {
          shaValue = (jsonDecode(get.body) as Map<String, dynamic>)['sha'];
        }
      }

      class OverviewPage extends StatelessWidget {
        final Map<String, dynamic>? data;
        final List<dynamic> orders;
        final bool loading;
        final String status;
        final VoidCallback onRefresh;
        const OverviewPage(this.data, this.orders, this.loading, this.status,
            this.onRefresh,
            {super.key});

        @override
        Widget build(BuildContext context) {
          final products = data?['products'] as List<dynamic>? ?? [];
          final offers = data?['offers'] as List<dynamic>? ?? [];
          final pending =
              orders.where((o) => (o['status'] ?? '') != 'delivered').length;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (status.isNotEmpty)
                Card(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(status,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              Row(
                children: [
                  Expanded(child: _stat(context, 'المنتجات', '$pending'.isEmpty ? '0' : '${products.length}', Icons.inventory_2)),
                  const SizedBox(width: 10),
                  Expanded(child: _stat(context, 'العروض', '${offers.length}', Icons.local_offer)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _stat(context, 'الطلبات', '${orders.length}', Icons.receipt_long)),
                  const SizedBox(width: 10),
                  Expanded(child: _stat(context, 'قيد التنفيذ', '$pending', Icons.delivery_dining)),
                ],
              ),
              const SizedBox(height: 14),
              Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.storefront)),
                  title: Text(data?['appName'] ?? 'أبو سته'),
                  subtitle: Text(data?['location'] ??
                      'الميدوب، خلف مستشفى الشاملة، أسيوط'),
                  trailing: IconButton(
                      onPressed: onRefresh, icon: const Icon(Icons.refresh)),
                ),
              ),
            ],
          );
        }

        Widget _stat(
                BuildContext context, String label, String value, IconData icon) =>
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Icon(icon, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 8),
                    Text(value,
                        style: const TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w900)),
                    Text(label),
                  ],
                ),
              ),
            );
      }

      class ProductsPage extends StatelessWidget {
        final Map<String, dynamic>? data;
        final bool loading;
        final Future<void> Function(String) onPublish;
        final void Function(String) setStatus;
        const ProductsPage(this.data, this.loading, this.onPublish, this.setStatus,
            {super.key});

        Future<void> editProduct(BuildContext context,
            {Map<String, dynamic>? product, int? index}) async {
          final name = TextEditingController(text: product?['name'] ?? '');
          final desc = TextEditingController(text: product?['desc'] ?? '');
          final category =
              TextEditingController(text: product?['category'] ?? 'دواجن');
          final unit = TextEditingController(text: product?['unit'] ?? 'كيلو');
          final price =
              TextEditingController(text: product?['price']?.toString() ?? '0');
          final image = TextEditingController(text: product?['image'] ?? '');
          var popular = product?['popular'] == true;
          await showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            builder: (_) => Directionality(
              textDirection: TextDirection.rtl,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
                child: StatefulBuilder(
                  builder: (context, setSheetState) => SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(product == null ? 'إضافة منتج' : 'تعديل المنتج',
                            style: const TextStyle(
                                fontSize: 20, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 12),
                        _field(name, 'اسم المنتج'),
                        _field(desc, 'الوصف'),
                        _field(category, 'القسم'),
                        _field(unit, 'الوحدة'),
                        _field(price, 'السعر', number: true),
                        _field(image, 'رابط الصورة'),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('الأكثر طلباً'),
                          value: popular,
                          onChanged: (v) => setSheetState(() => popular = v),
                        ),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: () {
                            if (name.text.trim().isEmpty) return;
                            final list = data!['products'] as List<dynamic>;
                            final item = <String, dynamic>{
                              'id': product?['id'] ??
                                  'p${DateTime.now().millisecondsSinceEpoch}',
                              'name': name.text.trim(),
                              'desc': desc.text.trim(),
                              'category': category.text.trim(),
                              'unit': unit.text.trim(),
                              'price': int.tryParse(price.text.trim()) ?? 0,
                              'image': image.text.trim(),
                              'popular': popular,
                              'available': true,
                            };
                            if (index == null) {
                              list.add(item);
                            } else {
                              list[index!] = item;
                            }
                            Navigator.pop(context);
                            onPublish('');
                          },
                          style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52)),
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

        Widget _field(TextEditingController c, String label,
                {bool number = false}) =>
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                controller: c,
                keyboardType: number ? TextInputType.number : null,
                decoration: InputDecoration(
                  labelText: label,
                  border: const OutlineInputBorder(),
                ),
              ),
            );

        @override
        Widget build(BuildContext context) {
          final list = data?['products'] as List<dynamic>? ?? [];
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: FilledButton.icon(
                  onPressed: () => editProduct(context),
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة منتج'),
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48)),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final p = list[i] as Map<String, dynamic>;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: const CircleAvatar(
                            child: Icon(Icons.set_meal_outlined)),
                        title: Text(p['name'] ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w900)),
                        subtitle: Text(
                            '${p['category']} · ${p['unit']} · ${p['price']} ج.م'),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) {
                            if (v == 'edit') {
                              editProduct(context, product: p, index: i);
                            }
                            if (v == 'delete') {
                              list.removeAt(i);
                              onPublish('');
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('تعديل')),
                            PopupMenuItem(value: 'delete', child: Text('حذف')),
                          ],
                        ),
                        onTap: () => editProduct(context, product: p, index: i),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        }
      }
      final put = await http.put(
        Uri.parse('https://api.github.com/repos/$repo/contents/app-data.json'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'message': 'Update Abu Sitta catalog',
          'content': content,
          'sha': shaValue,
        }),
      );
      if (put.statusCode == 200 || put.statusCode == 201) {
        setStatus('تم النشر للتطبيق الرسمي');
      } else {
        setStatus('فشل النشر: ${put.statusCode} ${put.body}');
      }
    } catch (e) {
      setStatus('فشل النشر: $e');
    }
    if (mounted) setState(() => loading = false);
  }

  void setStatus(String s) => setState(() => status = s);

  @override
  Widget build(BuildContext context) {
    final pages = [
      OverviewPage(data, orders, loading, status, () => load()),
      ProductsPage(data, loading, saveCatalog, setStatus),
      OrdersPage(orders, setStatus),
      SettingsPage(widget.prefs, data, saveCatalog, setStatus),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('أدمن أبو سته',
            style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: loading ? null : load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : pages[index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard),
              label: 'الرئيسية'),
          NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2),
              label: 'المنتجات'),
          NavigationDestination(
              icon: Icon(Icons.delivery_dining_outlined),
              selectedIcon: Icon(Icons.delivery_dining),
              label: 'الطلبات'),
          NavigationDestination(
              icon: Icon(Icons.tune_rounded),
              selectedIcon: Icon(Icons.tune),
              label: 'الإعدادات'),
        ],
      ),
    );
  }
}

class OverviewPage extends StatelessWidget {
  final Map<String, dynamic>? data;
  final List<dynamic> orders;
  final bool loading;
  final String status;
  final VoidCallback onRefresh;
  const OverviewPage(this.data, this.orders, this.loading, this.status,
      this.onRefresh,
      {super.key});

  @override
  Widget build(BuildContext context) {
    final products = data?['products'] as List<dynamic>? ?? [];
    final offers = data?['offers'] as List<dynamic>? ?? [];
    final pending =
        orders.where((o) => o is Map && o['status'] != 'delivered').length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (status.isNotEmpty)
          Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(status,
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        Row(
          children: [
            Expanded(
                child: _stat(context, 'المنتجات', '${products.length}',
                    Icons.inventory_2)),
            const SizedBox(width: 10),
            Expanded(
                child: _stat(context, 'العروض', '${offers.length}',
                    Icons.local_offer)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
                child: _stat(context, 'الطلبات', '${orders.length}',
                    Icons.receipt_long)),
            const SizedBox(width: 10),
            Expanded(
                child: _stat(context, 'قيد التنفيذ', '$pending',
                    Icons.delivery_dining)),
          ],
        ),
        const SizedBox(height: 14),
        Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.storefront)),
            title: Text(data?['appName'] ?? 'أبو سته'),
            subtitle: Text(data?['location'] ??
                'الميدوب، خلف مستشفى الشاملة، أسيوط'),
            trailing: IconButton(
                onPressed: onRefresh, icon: const Icon(Icons.refresh)),
          ),
        ),
      ],
    );
  }

  Widget _stat(
          BuildContext context, String label, String value, IconData icon) =>
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 8),
              Text(value,
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.w900)),
              Text(label),
            ],
          ),
        ),
      );
}

class ProductsPage extends StatelessWidget {
  final Map<String, dynamic>? data;
  final bool loading;
  final Future<void> Function(String) onPublish;
  final void Function(String) setStatus;
  const ProductsPage(this.data, this.loading, this.onPublish, this.setStatus,
      {super.key});

  Future<void> editProduct(BuildContext context,
      {Map<String, dynamic>? product, int? index}) async {
    final name = TextEditingController(text: product?['name'] ?? '');
    final desc = TextEditingController(text: product?['desc'] ?? '');
    final category = TextEditingController(text: product?['category'] ?? 'دواجن');
    final unit = TextEditingController(text: product?['unit'] ?? 'كيلو');
    final price =
        TextEditingController(text: product?['price']?.toString() ?? '0');
    final image = TextEditingController(text: product?['image'] ?? '');
    var popular = product?['popular'] == true;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
          child: StatefulBuilder(
            builder: (sheetContext, setSheetState) => SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(product == null ? 'إضافة منتج' : 'تعديل المنتج',
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 12),
                  _field(name, 'اسم المنتج'),
                  _field(desc, 'الوصف'),
                  _field(category, 'القسم'),
                  _field(unit, 'الوحدة'),
                  _field(price, 'السعر', number: true),
                  _field(image, 'رابط الصورة'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('الأكثر طلباً'),
                    value: popular,
                    onChanged: (v) => setSheetState(() => popular = v),
                  ),
                  FilledButton(
                    onPressed: () {
                      if (name.text.trim().isEmpty) return;
                      final list =
                          data!['products'] as List<dynamic>;
                      final item = <String, dynamic>{
                        'id': product?['id'] ??
                            'p${DateTime.now().millisecondsSinceEpoch}',
                        'name': name.text.trim(),
                        'desc': desc.text.trim(),
                        'category': category.text.trim(),
                        'unit': unit.text.trim(),
                        'price': int.tryParse(price.text.trim()) ?? 0,
                        'image': image.text.trim(),
                        'popular': popular,
                        'available': true,
                      };
                      if (index == null) {
                        list.add(item);
                      } else {
                        list[index!] = item;
                      }
                      Navigator.pop(sheetContext);
                      onPublish('');
                    },
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52)),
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

  Widget _field(TextEditingController c, String label, {bool number = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          keyboardType: number ? TextInputType.number : null,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final list = data?['products'] as List<dynamic>? ?? [];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: FilledButton.icon(
            onPressed: () => editProduct(context),
            icon: const Icon(Icons.add),
            label: const Text('إضافة منتج'),
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48)),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final p = list[i] as Map<String, dynamic>;
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: const CircleAvatar(
                      child: Icon(Icons.set_meal_outlined)),
                  title: Text(p['name'] ?? '',
                      style: const TextStyle(fontWeight: FontWeight.w900)),
                  subtitle: Text(
                      '${p['category']} · ${p['unit']} · ${p['price']} ج.م'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'edit') {
                        editProduct(context, product: p, index: i);
                      }
                      if (v == 'delete') {
                        list.removeAt(i);
                        onPublish('');
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('تعديل')),
                      PopupMenuItem(value: 'delete', child: Text('حذف')),
                    ],
                  ),
                  onTap: () => editProduct(context, product: p, index: i),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class OrdersPage extends StatelessWidget {
  final List<dynamic> orders;
  final void Function(String) setStatus;
  const OrdersPage(this.orders, this.setStatus, {super.key});

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'لا توجد طلبات منسقة بعد.\nسيتم جلب الطلبات عند تفعيل مزامنة الدليفري.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: orders.length,
      itemBuilder: (_, i) {
        final o = orders[i] as Map<String, dynamic>;
        final status = (o['status'] ?? 'جديد').toString();
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: status == 'delivered'
                  ? Colors.green
                  : Theme.of(context).colorScheme.primaryContainer,
              child: const Icon(Icons.delivery_dining),
            ),
            title: Text('طلب ${o['id'] ?? ''}'),
            subtitle: Text(
                '${o['customerName'] ?? ''} · ${o['phone'] ?? ''}\n${o['address'] ?? ''}\n${o['total'] ?? 0} ج.م'),
            isThreeLine: true,
            trailing: PopupMenuButton<String>(
              onSelected: (v) => setStatus('تم تحديث حالة الطلب إلى: $v'),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'قيد التحضير',
                    child: Text('قيد التحضير')),
                PopupMenuItem(value: 'مع المندوب',
                    child: Text('مع المندوب')),
                PopupMenuItem(value: 'تم التوصيل',
                    child: Text('تم التوصيل')),
              ],
            ),
          ),
        );
      },
    );
  }
}

class SettingsPage extends StatelessWidget {
  final SharedPreferences prefs;
  final Map<String, dynamic>? data;
  final Future<void> Function(String) onPublish;
  final void Function(String) setStatus;
  const SettingsPage(this.prefs, this.data, this.onPublish, this.setStatus,
      {super.key});

  Future<void> editField(BuildContext context, String key, String label,
      {bool number = false}) async {
    final c =
        TextEditingController(text: data?[key]?.toString() ?? '');
    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(label),
        content: TextField(
          controller: c,
          keyboardType: number ? TextInputType.number : null,
          maxLines: number ? 1 : 3,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              data![key] = number
                  ? int.tryParse(c.text.trim()) ?? 0
                  : c.text.trim();
              Navigator.pop(context);
              onPublish('');
            },
            child: const Text('حفظ ونشر'),
          ),
        ],
      ),
    );
  }

  Future<void> editPin(BuildContext context) async {
    final c = TextEditingController();
    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('تغيير رمز الأدمن'),
        content: TextField(
            controller: c,
            obscureText: true,
            keyboardType: TextInputType.number),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              if (c.text.trim().length >= 4) {
                await prefs.setString('adminPin', c.text.trim());
                if (context.mounted) Navigator.pop(context);
                setStatus('تم تغيير رمز الأدمن');
              }
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  Future<void> editGitHub(BuildContext context) async {
    final repo = TextEditingController(
        text: prefs.getString('githubRepo') ??
            '01099724657mm-ship-it/abu-sitta-data');
    final token =
        TextEditingController(text: prefs.getString('githubToken') ?? '');
    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('ربط GitHub للنشر'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: repo,
                  decoration:
                      const InputDecoration(labelText: 'المستودع owner/repo')),
              const SizedBox(height: 12),
              TextField(
                controller: token,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'GitHub Token',
                  hintText: 'يُحفظ على الهاتف فقط',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              await prefs.setString('githubRepo', repo.text.trim());
              await prefs.setString('githubToken', token.text.trim());
              if (context.mounted) Navigator.pop(context);
              setStatus('تم حفظ إعدادات GitHub');
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.phone),
                  title: const Text('رقم المحل'),
                  subtitle: Text(data?['phone'] ?? ''),
                  trailing: const Icon(Icons.edit),
                  onTap: () => editField(context, 'phone', 'رقم المحل'),
                ),
                ListTile(
                  leading: const Icon(Icons.location_on_outlined),
                  title: const Text('العنوان'),
                  subtitle: Text(data?['location'] ?? ''),
                  trailing: const Icon(Icons.edit),
                  onTap: () =>
                      editField(context, 'location', 'عنوان المحل'),
                ),
                ListTile(
                  leading: const Icon(Icons.delivery_dining),
                  title: const Text('سعر التوصيل'),
                  subtitle: Text('${data?['deliveryFee'] ?? 0} ج.م'),
                  trailing: const Icon(Icons.edit),
                  onTap: () => editField(
                      context, 'deliveryFee', 'سعر التوصيل',
                      number: true),
                ),
                ListTile(
                  leading: const Icon(Icons.facebook),
                  title: const Text('رابط صفحة فيسبوك'),
                  subtitle: Text(data?['facebookUrl'] ?? ''),
                  trailing: const Icon(Icons.edit),
                  onTap: () =>
                      editField(context, 'facebookUrl', 'رابط فيسبوك'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.key),
                  title: const Text('ربط GitHub للنشر'),
                  subtitle: const Text('مفتاح التوكن يُحفظ داخل الهاتف فقط'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => editGitHub(context),
                ),
                ListTile(
                  leading: const Icon(Icons.lock_reset),
                  title: const Text('تغيير رمز الأدمن'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => editPin(context),
                ),
              ],
            ),
          ),
        ],
      );
}
