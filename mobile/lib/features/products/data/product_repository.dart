import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../models/product_model.dart';

final productRepositoryProvider = Provider<ProductRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return ProductRepository(apiClient);
});

class ProductRepository {
  final ApiClient _apiClient;

  ProductRepository(this._apiClient);

  Future<List<ProductModel>> getProducts({String? search}) async {
    final queryParams = <String, dynamic>{};
    if (search != null && search.trim().isNotEmpty) {
      queryParams['search'] = search.trim();
    }

    final dynamic response;
    try {
      response = await _apiClient.get(
        '/api/products',
        queryParameters: queryParams,
      );
    } on ApiException catch (e) {
      // Offline or server unreachable: fall back to the last catalog we saved,
      // so invoices and quotations can still be filled in on poor networks.
      if (e.isNetworkError) {
        final cached = await _readCache();
        if (cached != null) return _filterLocally(cached, search);
      }
      rethrow;
    }

    if (response['success'] == true && response['data'] is List) {
      final raw = response['data'] as List;
      if (queryParams.isEmpty) await _writeCache(raw);
      return raw
          .map((item) => ProductModel.fromJson(item as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  static const _cacheKey = 'products_catalog_cache_v1';

  Future<void> _writeCache(List raw) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode(raw));
    } catch (_) {
      // Caching is best effort.
    }
  }

  Future<List<ProductModel>?> _readCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_cacheKey);
      if (stored == null) return null;
      return (jsonDecode(stored) as List)
          .map((item) => ProductModel.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  List<ProductModel> _filterLocally(List<ProductModel> products, String? search) {
    final q = search?.trim().toLowerCase() ?? '';
    if (q.isEmpty) return products;
    return products
        .where((p) =>
            p.name.toLowerCase().contains(q) ||
            (p.itemCode?.toLowerCase().contains(q) ?? false))
        .toList();
  }

  Future<ProductModel> createProduct({
    required String name,
    required double unitPrice,
    String? itemCode,
    String taxType = 'D-Non VAT',
  }) async {
    final body = {
      'name': name.trim(),
      'unit_price': unitPrice,
      'item_code': ?itemCode,
      'tax_type': taxType,
    };

    final response = await _apiClient.post('/api/products', data: body);
    if (response['success'] == true && response['data'] != null) {
      return ProductModel.fromJson(response['data'] as Map<String, dynamic>);
    }
    throw Exception('Failed to save product');
  }
}
