import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'fcm.dart';

class BasitAdminBackend {
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const _defaultBranchId = '11111111-1111-4111-8111-111111111111';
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
    // FCM push notifications (app id filled after Firebase registration).
    unawaited(PushNotifications.initialize(
      role: 'admin',
      apiKey: 'AIzaSyAnhLvUAO9MoErZFHvYKuqTKNZ3A9BZ3cs',
      appId: '1:483919556951:android:PENDING_FIREBASE_REGISTRATION',
    ));
  }

  static SupabaseClient get client => Supabase.instance.client;
  static String get branchId => _branchId;
  static bool get hasStaffSession =>
      client.auth.currentUser != null && _branchId.isNotEmpty;

  static Future<List<String>> signIn(String email, String password) async {
    if (!isConfigured) throw StateError('backend_not_configured');
    await client.auth.signInWithPassword(email: email, password: password);
    return _loadStaffRoles();
  }

  static Future<bool> restoreStaffSession() async {
    if (!isConfigured || client.auth.currentUser == null) return false;
    try {
      await _loadStaffRoles().timeout(const Duration(seconds: 15));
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
        .eq('is_active', true)
        .timeout(const Duration(seconds: 15));
    final roles = rows
        .map((row) => (row as Map)['role']?.toString())
        .whereType<String>()
        .toList(growable: false);
    if (roles.isEmpty) throw AuthException('staff_role_required');
    final branchRows = rows as List<dynamic>;
    _branchId = (branchRows.first as Map)['branch_id']?.toString() ?? '';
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
    // Sections come from the panel's own list (what the admin adds or
    // deletes) and every product's section. Both directions are synced so a
    // saved change in الأقسام really lands on the server.
    final catalogCategories =
        (catalog['categories'] as List<dynamic>? ?? const <dynamic>[])
            .map((row) => row.toString().trim())
            .where((name) => name.isNotEmpty && name != 'الكل')
            .toList(growable: false);
    final desiredCategories = <String>{
      if (catalogCategories.isNotEmpty) ...catalogCategories else ...categoryNames,
    };
    desiredCategories.add('أخرى');
    final existingCategories = await client
        .from('categories')
        .select('id, name, slug, is_active')
        .eq('branch_id', _branchId);
    final categoryRows = <Map<String, dynamic>>[
      for (final row in existingCategories as List<dynamic>)
        Map<String, dynamic>.from(row as Map),
    ];
    final categoryIdByName = <String, String>{};
    final categoryIdBySlug = <String, String>{};
    for (final row in categoryRows) {
      final name = (row['name'] ?? '').toString().trim();
      final id = (row['id'] ?? '').toString();
      if (id.isEmpty) continue;
      categoryIdByName[name] = id;
      categoryIdBySlug[(row['slug'] ?? '').toString()] = id;
    }
    String slugFor(String name) => name
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '-')
        .replaceAll(RegExp(r'[^\w\u0600-\u06ff-]+'), '');

    Future<String?> ensureCategory(String name) async {
      final existingId = categoryIdByName[name] ?? categoryIdBySlug[slugFor(name)];
      if (existingId != null && existingId.isNotEmpty) {
        categoryIds[name] = existingId;
        final row = categoryRows.firstWhere(
          (item) => (item['id'] ?? '').toString() == existingId,
          orElse: () => const <String, dynamic>{},
        );
        if (row.isNotEmpty && row['is_active'] == false) {
          try {
            await client
                .from('categories')
                .update({'is_active': true}).eq('id', existingId);
          } catch (_) {}
        }
        return existingId;
      }
      try {
        final inserted = await client.from('categories').insert({
          'branch_id': _branchId,
          'name': name,
          'slug': slugFor(name),
          'is_active': true,
        }).select('id').maybeSingle();
        final id = (inserted?['id'] ?? '').toString();
        if (id.isEmpty) return null;
        categoryIdByName[name] = id;
        categoryIdBySlug[slugFor(name)] = id;
        categoryIds[name] = id;
        categoryRows.add({
          'id': id,
          'name': name,
          'slug': slugFor(name),
          'is_active': true,
        });
        return id;
      } catch (_) {
        return null;
      }
    }

    for (final name in desiredCategories) {
      await ensureCategory(name);
    }
    final fallbackCategoryId = await ensureCategory('أخرى');

    // A section deleted from the panel leaves the server too; its products
    // move to "أخرى" so nothing disappears from the store by accident.
    for (final row in categoryRows) {
      final name = (row['name'] ?? '').toString().trim();
      final id = (row['id'] ?? '').toString();
      if (name.isEmpty || id.isEmpty) continue;
      if (desiredCategories.contains(name)) continue;
      if (fallbackCategoryId != null &&
          fallbackCategoryId.isNotEmpty &&
          fallbackCategoryId != id) {
        try {
          await client
              .from('products')
              .update({'category_id': fallbackCategoryId}).eq(
                  'category_id', id);
        } catch (_) {}
      }
      try {
        await client
            .from('categories')
            .update({'is_active': false}).eq('id', id);
      } catch (_) {}
      try {
        await client.from('categories').delete().eq('id', id);
      } catch (_) {}
    }

    final activeSkus = <String>{};
    final productRows = <Map<String, dynamic>>[];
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
        'image': product['image']?.toString() ?? '',
      };
      if (categoryIds[categoryName] != null) {
        values['category_id'] = categoryIds[categoryName];
      }
      productRows.add(values);
    }
    if (productRows.isNotEmpty) {
      // One batched request instead of one request per product keeps
      // saves fast.
      await client
          .from('products')
          .upsert(productRows, onConflict: 'branch_id,sku');
    }

    // Products removed from the saved catalog are deleted for real, with a
    // fallback to hiding them when a database constraint blocks the delete.
    if (products.isNotEmpty) {
      final existingProducts = await client
          .from('products')
          .select('sku')
          .eq('branch_id', _branchId);
      final removed = [
        for (final row in existingProducts as List<dynamic>)
          if (!activeSkus.contains(((row as Map)['sku'] ?? '').toString()))
            ((row)['sku'] ?? '').toString(),
      ];
      if (removed.isNotEmpty) {
        // Hide first (a hard delete can be blocked by row permissions and
        // then silently remove nothing), then delete for real when allowed.
        // Blanking the name also keeps deleted rows out of the admin list.
        try {
          await client
              .from('products')
              .update({'is_available': false, 'name': ''})
              .eq('branch_id', _branchId)
              .inFilter('sku', removed);
        } catch (_) {}
        try {
          await client
              .from('products')
              .delete()
              .eq('branch_id', _branchId)
              .inFilter('sku', removed);
        } catch (_) {}
      }
    }

    final offers = (catalog['offers'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
    if (offers.isNotEmpty) {
      final existingOffers = await client
          .from('store_offers')
          .select('id, name')
          .eq('branch_id', _branchId);
      final idsByName = <String, String>{
        for (final row in existingOffers as List<dynamic>)
          ((row as Map)['name'] ?? '').toString(): (row['id']).toString(),
      };
      final upserts = <Map<String, dynamic>>[];
      for (final offer in offers) {
        final name = offer['name']?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        upserts.add({
          if (idsByName[name] != null) 'id': idsByName[name],
          'branch_id': _branchId,
          'name': name,
          'description': offer['desc']?.toString() ?? '',
          'code': offer['code']?.toString() ?? '',
          'sale_price': (offer['price'] as num?)?.toDouble() ?? 0,
          'old_price': (offer['oldPrice'] as num?)?.toDouble() ?? 0,
          'image_path': offer['image']?.toString() ?? '',
          'is_active': true,
        });
      }
      if (upserts.isNotEmpty) {
        await client.from('store_offers').upsert(upserts);
      }
      // Offers removed from the panel are deleted (or hidden if the role may
      // not delete) so the customer app stops showing them.
      final activeOfferNames = {for (final offer in upserts) offer['name']};
      final removedOfferIds = [
        for (final row in existingOffers as List<dynamic>)
          if (!activeOfferNames.contains(
              ((row as Map)['name'] ?? '').toString().trim()))
            (row['id']).toString(),
      ];
      if (removedOfferIds.isNotEmpty) {
        try {
          await client
              .from('store_offers')
              .update({'is_active': false}).inFilter('id', removedOfferIds);
        } catch (_) {}
        try {
          await client
              .from('store_offers')
              .delete()
              .inFilter('id', removedOfferIds);
        } catch (_) {}
      }
    }

    final announcements =
        (catalog['announcements'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList(growable: false);
    if (announcements.isNotEmpty) {
      final now = DateTime.now().toUtc().toIso8601String();
      final existingAnnouncementRows = await client
          .from('announcements')
          .select('id, title')
          .eq('branch_id', _branchId);
      final knownTitles = <String>{};
      for (final row in existingAnnouncementRows as List<dynamic>) {
        final map = Map<String, dynamic>.from(row as Map);
        final id = (map['id'] ?? '').toString();
        final title = (map['title'] ?? '').toString().trim();
        if (id.isEmpty || title.isEmpty) continue;
        knownTitles.add(title);
        final source = announcements.firstWhere(
          (a) => a['title']?.toString().trim() == title,
          orElse: () => const <String, dynamic>{},
        );
        if (source.isEmpty) {
          // Removed from the panel: push it into the far future so the store
          // RPC stops listing it, then try a real delete when allowed.
          try {
            await client.from('announcements').update({
              'published_at': '2100-01-01T00:00:00Z',
            }).eq('id', id);
          } catch (_) {}
          try {
            await client.from('announcements').delete().eq('id', id);
          } catch (_) {}
          continue;
        }
        await client.from('announcements').update({
          'body': source['body']?.toString() ?? '',
          'target_url': source['postUrl']?.toString(),
          'image_path': source['image']?.toString(),
          'published_at': now,
        }).eq('id', id);
      }
      final inserts = <Map<String, dynamic>>[];
      for (final announcement in announcements) {
        final title = announcement['title']?.toString().trim() ?? '';
        if (title.isEmpty || knownTitles.contains(title)) continue;
        inserts.add({
          'branch_id': _branchId,
          'title': title,
          'body': announcement['body']?.toString() ?? '',
          'target_url': announcement['postUrl']?.toString(),
          'image_path': announcement['image']?.toString(),
          'published_at': now,
        });
      }
      if (inserts.isNotEmpty) {
        await client.from('announcements').insert(inserts);
      }
    }

    // Coupons: update the row that already has the code, insert new ones and
    // hide the ones deleted from the panel. Using merge-upsert here fails on
    // projects where the staff role may not update branch_id, and delete can
    // be denied too, so every step has a safe fallback.
    final coupons = (catalog['coupons'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
    final existingCoupons = await client
        .from('coupons')
        .select('id, code, is_active')
        .eq('branch_id', _branchId)
        .order('created_at', ascending: true);
    final couponIdsByCode = <String, List<String>>{};
    for (final row in existingCoupons as List<dynamic>) {
      final code = ((row as Map)['code'] ?? '').toString().trim().toUpperCase();
      if (code.isEmpty) continue;
      couponIdsByCode.putIfAbsent(code, () => <String>[]).add(
          (row['id']).toString());
    }
    final duplicateCouponIds = <String>[];
    final activeCouponCodes = <String>{};
    for (final coupon in coupons) {
      final code = (coupon['code'] ?? '').toString().trim().toUpperCase();
      if (code.isEmpty) continue;
      activeCouponCodes.add(code);
      final discount = (coupon['discountPercent'] as num?)?.toDouble() ?? 0;
      final existingIds = couponIdsByCode[code];
      try {
        if (existingIds != null && existingIds.isNotEmpty) {
          await client.from('coupons').update({
            'code': code,
            'discount_percent': discount,
            'is_active': true,
          }).eq('id', existingIds.first);
          // Old duplicate rows for the same code must not stay active.
          if (existingIds.length > 1) {
            duplicateCouponIds.addAll(existingIds.skip(1));
          }
        } else {
          await client.from('coupons').insert({
            'branch_id': _branchId,
            'code': code,
            'discount_percent': discount,
            'is_active': true,
          });
        }
      } catch (_) {
        // Keep going: one bad coupon must not stop the rest from saving.
      }
    }
    final removedCouponIds = [
      for (final row in existingCoupons as List<dynamic>)
        if (!activeCouponCodes.contains(
            ((row as Map)['code'] ?? '').toString().trim().toUpperCase()))
          (row['id']).toString(),
      ...duplicateCouponIds,
    ];
    if (removedCouponIds.isNotEmpty) {
      try {
        await client
            .from('coupons')
            .update({'is_active': false}).inFilter('id', removedCouponIds);
      } catch (_) {}
      try {
        await client.from('coupons').delete().inFilter('id', removedCouponIds);
      } catch (_) {}
    }

    // Delivery settings: the fee goes to the active zone (the checkout reads
    // it from there) and the whole delivery panel is stored on
    // store_settings so the customer app sees exactly what was saved.
    final deliveryFee = (catalog['deliveryFee'] as num?)?.toDouble();
    if (deliveryFee != null) {
      try {
        final zones = await client
            .from('delivery_zones')
            .select('id')
            .eq('branch_id', _branchId)
            .eq('is_active', true)
            .limit(1);
        if (zones.isNotEmpty) {
          final zoneId = ((zones.first as Map)['id'] ?? '').toString();
          if (zoneId.isNotEmpty) {
            await client
                .from('delivery_zones')
                .update({'delivery_fee': deliveryFee}).eq('id', zoneId);
          }
        }
      } catch (_) {
        // Zone sync is best-effort; ordering still works with existing zones.
      }
    }
    try {
      final slots = (catalog['deliverySlots'] as List<dynamic>? ?? const [])
          .map((slot) => slot.toString().trim())
          .where((slot) => slot.isNotEmpty)
          .toList(growable: false);
      await client.from('store_settings').upsert({
        'branch_id': _branchId,
        'delivery_fee': deliveryFee,
        'free_delivery_above':
            (catalog['freeDeliveryAbove'] as num?)?.toDouble(),
        'delivery_time': catalog['deliveryTime']?.toString(),
        'delivery_slots': slots,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
      // Older projects without the delivery columns still get the fee above.
    }
  }

  /// Pushes a notification to the customer's app (system notification +
  /// in-app list). Best effort: silently ignored when the RPC is not
  /// deployed yet.
  static Future<void> notifyCustomer({
    required String customerId,
    required String title,
    required String body,
  }) async {
    try {
      await client.rpc(
        'notify_customer',
        params: {
          'p_customer_id': customerId,
          'p_title': title,
          'p_body': body,
        },
      );
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> jobApplications() async {
    final rows = await client
        .from('job_applications')
        .select()
        .eq('branch_id', _branchId)
        .order('created_at', ascending: false)
        .limit(100);
    return rows
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
  }

  /// Driver join requests (pending first, newest first).
  static Future<List<Map<String, dynamic>>> driverApplications() async {
    final rows = await client
        .from('driver_applications')
        .select()
        .eq('branch_id', _branchId)
        .order('status', ascending: true)
        .order('created_at', ascending: false)
        .limit(100);
    return rows
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
  }

  /// Approves or rejects a driver application. Approval activates the
  /// account as a delivery staff member; rejection deactivates it.
  static Future<void> reviewDriver(String applicationId, bool approve) async {
    await client.rpc(
      'driver_review',
      params: {
        'p_application_id': applicationId,
        'p_approve': approve,
      },
    );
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

  // ------------------------------------------------------------- chat (whatsapp style)
  /// Live conversation rows for this branch, oldest first.
  static Future<List<Map<String, dynamic>>> chatMessages(
      {int limit = 400}) async {
    final rows = await client
        .from('chat_messages')
        .select()
        .order('created_at', ascending: false)
        .limit(limit);
    final list = rows
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
    return list.reversed.toList(growable: false);
  }

  static Future<void> sendChatMessage({
    required String customerId,
    required String body,
  }) async {
    await client.from('chat_messages').insert({
      'branch_id': _branchId,
      'customer_id': customerId,
      'sender': 'admin',
      'body': body,
    });
    await notifyCustomer(
      customerId: customerId,
      title: 'رد جديد من خدمة عملاء أبو سته',
      body: body,
    );
  }

  static Future<void> markCustomerChatRead(String customerId) async {
    await client
        .from('chat_messages')
        .update({
          'read_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('customer_id', customerId)
        .eq('sender', 'customer')
        .isFilter('read_at', null);
  }
}
