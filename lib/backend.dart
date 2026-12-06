import 'package:supabase_flutter/supabase_flutter.dart';

class BasitAdminBackend {
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const _defaultBranchId =
      '11111111-1111-4111-8111-111111111111';
  static String _branchId = _defaultBranchId;

  static bool get isConfigured =>
      _url.startsWith('https://') && _anonKey.isNotEmpty;

  static Future<void> initialize() async {
    if (!isConfigured) return;
    await Supabase.initialize(
      url: _url,
      anonKey: _anonKey,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
      ),
    );
  }

  static SupabaseClient get client => Supabase.instance.client;
  static String get branchId => _branchId;
  static bool get hasStaffSession => client.auth.currentUser != null && _branchId.isNotEmpty;

  static Future<List<String>> signIn(String email, String password) async {
    if (!isConfigured) throw StateError('backend_not_configured');
    await client.auth.signInWithPassword(email: email, password: password);
    return _loadStaffRoles();
  }

  static Future<bool> restoreStaffSession() async {
    if (!isConfigured || client.auth.currentUser == null) return false;
    try {
      await _loadStaffRoles();
      return true;
    } on AuthException catch (error) {
      if (error.message == 'staff_role_required') {
        await signOut();
        return false;
      }
      rethrow;
    }
  }

  static Future<List<String>> _loadStaffRoles() async {
    final user = client.auth.currentUser;
    if (user == null) throw AuthException('authentication_required');
    final rows = await client
        .from('staff_members')
        .select('role, branch_id, is_active')
        .eq('user_id', user.id)
        .eq('is_active', true);
    final roles = rows
        .map((row) => (row as Map)['role']?.toString())
        .whereType<String>()
        .toList(growable: false);
    if (roles.isEmpty) throw AuthException('staff_role_required');
    final branchRows = rows as List<dynamic>;
    _branchId =
        (branchRows.first as Map)['branch_id']?.toString() ?? '';
    if (_branchId.isEmpty) throw AuthException('staff_branch_required');
    return roles;
  }

  static Future<void> signOut() async {
    _branchId = _defaultBranchId;
    if (isConfigured) await client.auth.signOut();
  }

  static Future<List<Map<String, dynamic>>> products() async {
    final rows = await client
        .from('products')
        .select('*, categories(name), inventory_balances(quantity_available)');
    return rows
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
  }

  static Future<void> upsertProduct(Map<String, dynamic> product) async {
    await client.from('products').upsert(product);
  }

  static Future<void> syncCatalog(Map<String, dynamic> catalog) async {
    if (!isConfigured) throw StateError('backend_not_configured');
    if (_branchId.isEmpty) throw StateError('staff_branch_not_resolved');

    final categoryIds = <String, String>{};
    final categoryNames = <String>{};
    final products =
        (catalog['products'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList(growable: false);

    for (final product in products) {
      final name = product['category']?.toString().trim();
      if (name != null && name.isNotEmpty) categoryNames.add(name);
    }
    for (final name in categoryNames) {
      final slug = name
          .toLowerCase()
          .replaceAll(RegExp(r'\s+'), '-')
          .replaceAll(RegExp(r'[^\w\u0600-\u06ff-]+'), '');
      final existing = await client
          .from('categories')
          .select('id')
          .eq('branch_id', _branchId)
          .eq('slug', slug)
          .limit(1);
      if (existing is List && existing.isNotEmpty) {
        final row = existing.first as Map;
        categoryIds[name] = row['id'].toString();
        continue;
      }
      final inserted = await client
          .from('categories')
          .insert({
            'branch_id': _branchId,
            'name': name,
            'slug': slug,
            'is_active': true,
          })
          .select('id')
          .single();
      categoryIds[name] = (inserted as Map)['id'].toString();
    }

    final activeSkus = <String>{};
    for (final product in products) {
      final catalogId = product['id']?.toString().trim();
      final name = product['name']?.toString().trim() ?? '';
      if (name.isEmpty) continue;
      final sku = catalogId == null || catalogId.isEmpty
          ? 'product-${DateTime.now().microsecondsSinceEpoch}'
          : catalogId;
      activeSkus.add(sku);
      final categoryName = product['category']?.toString().trim() ?? '';
      final unitText = product['unit']?.toString().toLowerCase() ?? 'piece';
      final unit = unitText.contains('كجم') || unitText.contains('كيلو')
          ? 'kg'
          : unitText.contains('عبوة') || unitText.contains('pack')
              ? 'pack'
              : 'piece';
      final values = <String, dynamic>{
        'branch_id': _branchId,
        'sku': sku,
        'name': name,
        'description': product['desc']?.toString() ?? '',
        'unit': unit,
        'sale_price': (product['price'] as num?)?.toDouble() ?? 0,
        'minimum_stock': 0,
        'is_available': product['available'] != false,
        'is_featured': product['popular'] == true,
      };
      if (categoryIds[categoryName] != null) {
        values['category_id'] = categoryIds[categoryName];
      }
      await client.from('products').upsert(values, onConflict: 'branch_id,sku');
    }

    final existingProducts = await client
        .from('products')
        .select('sku')
        .eq('branch_id', _branchId);
    for (final row in existingProducts as List<dynamic>) {
      final sku = (row as Map)['sku']?.toString();
      if (sku != null && !activeSkus.contains(sku)) {
        await client
            .from('products')
            .update({'is_available': false})
            .eq('branch_id', _branchId)
            .eq('sku', sku);
      }
    }

    final offers =
        (catalog['offers'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList(growable: false);
    for (final offer in offers) {
      final name = offer['name']?.toString().trim() ?? '';
      if (name.isEmpty) continue;
      final existing = await client
          .from('store_offers')
          .select('id')
          .eq('branch_id', _branchId)
          .eq('name', name)
          .limit(1);
      final values = <String, dynamic>{
        'branch_id': _branchId,
        'name': name,
        'description': offer['desc']?.toString() ?? '',
        'code': offer['code']?.toString() ?? '',
        'sale_price': (offer['price'] as num?)?.toDouble() ?? 0,
        'old_price': (offer['oldPrice'] as num?)?.toDouble() ?? 0,
        'image_path': offer['image']?.toString() ?? '',
        'is_active': true,
      };
      if (existing is List && existing.isNotEmpty) {
        await client
            .from('store_offers')
            .update(values)
            .eq('id', (existing.first as Map)['id']);
      } else {
        await client.from('store_offers').insert(values);
      }
    }

    final announcements =
        (catalog['announcements'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList(growable: false);
    for (final announcement in announcements) {
      final title = announcement['title']?.toString().trim() ?? '';
      if (title.isEmpty) continue;
      await client.from('announcements').insert({
        'branch_id': _branchId,
        'title': title,
        'body': announcement['body']?.toString() ?? '',
        'target_url': announcement['postUrl']?.toString(),
        'image_path': announcement['image']?.toString(),
        'published_at': DateTime.now().toUtc().toIso8601String(),
      });
    }
  }

  static Future<List<Map<String, dynamic>>> orders() async {
    final rows = await client
        .from('orders')
        .select('*, order_items(*), order_status_events(*)')
        .order('created_at', ascending: false);
    return rows
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
  }

  static Future<void> setOrderStatus(
    String orderId,
    String status,
    String note,
  ) async {
    await client.rpc(
      'set_order_status',
      params: {
        'p_order_id': orderId,
        'p_new_status': status,
        'p_note': note,
      },
    );
  }

  static Future<void> finalizeWeights(
    String orderId,
    List<Map<String, dynamic>> actuals,
  ) async {
    await client.rpc(
      'finalize_order_weights',
      params: {
        'p_order_id': orderId,
        'p_actuals': actuals,
      },
    );
  }

  // ------------------------------------------------------------------ messages
  static Future<List<Map<String, dynamic>>> supportMessages() async {
    final rows = await client
        .from('support_messages')
        .select()
        .order('created_at', ascending: false)
        .limit(200);
    return rows
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
  }

  static Future<void> replySupportMessage(String id, String reply) async {
    await client.from('support_messages').update({
      'reply': reply,
      'replied_by': client.auth.currentUser?.id,
      'replied_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', id);
  }

  static Future<void> markMessageRead(String id) async {
    await client.from('support_messages').update({
      'read_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', id);
  }
}
