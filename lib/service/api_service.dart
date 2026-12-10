import 'package:dio/dio.dart';
import 'package:get_storage/get_storage.dart';

/// Thrown for any failed API call. [message] is the server's error message
/// when available, otherwise a generic network/parse error description.
class ApiException implements Exception {
  final String message;
  final int? statusCode;
  ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class ApiService {
  ApiService._internal() {
    _dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
        headers: {'Content-Type': 'application/json'},
      ),
    );

    // JWT Interceptor
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final token = _box.read<String>(_tokenKey);

          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }

          handler.next(options);
        },
      ),
    );

    // Log every request & response
    _dio.interceptors.add(
      LogInterceptor(
        request: true,
        requestHeader: true,
        requestBody: true,
        responseHeader: false,
        responseBody: true,
        error: true,
        logPrint: (object) => print(object),
      ),
    );
  }

  static final ApiService instance = ApiService._internal();
  factory ApiService() => instance;

  late final Dio _dio;
  final GetStorage _box = GetStorage();
  static const _tokenKey = 'auth_token';
  static const _serverIpKey = 'server_ip';

  static const String productionUrl = 'https://billing-backend-hd2t.onrender.com/api';
  static const String _defaultBaseUrl = productionUrl;

  String get baseUrl {
    final customIp = _box.read<String>(_serverIpKey);
    if (customIp != null && customIp.trim().isNotEmpty) {
      String formatted = customIp.trim();
      if (formatted == productionUrl || formatted == 'cloud') {
        return productionUrl;
      }
      if (!formatted.startsWith('http://') && !formatted.startsWith('https://')) {
        formatted = 'http://$formatted';
      }
      if (!formatted.startsWith('https://') && !formatted.contains(':', formatted.indexOf('//') + 2)) {
        formatted = '$formatted:3000';
      }
      if (!formatted.endsWith('/api')) {
        formatted = '$formatted/api';
      }
      return formatted;
    }
    return _defaultBaseUrl;
  }

  void saveServerIp(String ip) {
    if (ip.trim().isEmpty) {
      _box.remove(_serverIpKey);
    } else {
      _box.write(_serverIpKey, ip.trim());
    }
    _dio.options.baseUrl = baseUrl;
  }

  String getServerIp() => _box.read<String>(_serverIpKey) ?? '';

  // ── Token management ──────────────────────────────────────────────────
  String? get token => _box.read<String>(_tokenKey);
  bool get isLoggedIn => token != null && token!.isNotEmpty;

  void saveToken(String token) => _box.write(_tokenKey, token);
  void clearToken() => _box.remove(_tokenKey);

  Future<dynamic> _request(
    Future<Response> Function() call, {
    bool fullResponse = false,
  }) async {
    try {
      final res = await call();
      final body = res.data;

      print("✅ SUCCESS");
      print(body);

      if (fullResponse) return body;

      if (body is Map && body['success'] == true) {
        return body['data'];
      }

      return body is Map && body.containsKey('data') ? body['data'] : body;
    } on DioException catch (e) {
      print("❌ API ERROR");
      print("Type        : ${e.type}");
      print("Status Code : ${e.response?.statusCode}");
      print("Response    : ${e.response?.data}");
      print("Request Data: ${e.requestOptions.data}");

      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        throw ApiException('Server response timed out. Please check your connection and try again.');
      }

      final serverMessage = e.response?.data is Map
          ? e.response?.data['message']
          : null;

      throw ApiException(
        serverMessage ?? e.message ?? 'Network error',
        statusCode: e.response?.statusCode,
      );
    } catch (e) {
      print("❌ Unexpected Error: $e");
      throw ApiException('Unexpected error: $e');
    }
  }
  // ── Auth ─────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> register({
    required String name,
    required String email,
    required String password,
    String? role,
  }) async {
    final data = await _request(
      () => _dio.post(
        '/auth/register',
        data: {
          'name': name,
          'email': email,
          'password': password,
          if (role != null) 'role': role,
        },
      ),
    );
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final data = await _request(
      () => _dio.post(
        '/auth/login',
        data: {'email': email, 'password': password},
      ),
    );
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> getProfile() async {
    final data = await _request(() => _dio.get('/auth/me'));
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> updateTenantProfile({
    required String name,
    String? phone,
    String? address,
    String? receiptFooter,
  }) async {
    final data = await _request(
      () => _dio.put(
        '/auth/tenant',
        data: {
          'name': name,
          if (phone != null) 'phone': phone,
          if (address != null) 'address': address,
          if (receiptFooter != null) 'receiptFooter': receiptFooter,
        },
      ),
    );
    return Map<String, dynamic>.from(data);
  }

  static const _actionPasswordKey = 'separate_action_password_v1';

  /// Checks whether the separate Edit & Delete password has been configured.
  Future<bool> hasActionPassword() async {
    try {
      final data = await _request(() => _dio.get('/auth/action-password/status'));
      if (data is Map && data['isSet'] is bool) {
        return data['isSet'] as bool;
      }
      return false;
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        final local = _box.read<String>(_actionPasswordKey);
        return local != null && local.isNotEmpty;
      }
      rethrow;
    }
  }

  /// Sets or updates the separate Edit & Delete password (never the login password).
  /// Requires the user's [loginPassword] to authorize the change.
  Future<void> setActionPassword({
    required String loginPassword,
    required String newPassword,
    String? fallbackEmail,
  }) async {
    if (newPassword.trim().length < 4) {
      throw ApiException('Edit & Delete password must be at least 4 characters');
    }
    try {
      await _request(
        () => _dio.put(
          '/auth/action-password',
          data: {
            'loginPassword': loginPassword,
            'newPassword': newPassword,
          },
        ),
        fullResponse: true,
      );
      // Clear stale local fallback when server persists it cleanly
      _box.remove(_actionPasswordKey);
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        String? email = fallbackEmail?.trim();
        if (email == null || email.isEmpty) {
          try {
            final profile = await getProfile();
            email = profile['email']?.toString().trim();
          } catch (_) {}
        }
        if (email == null || email.isEmpty) {
          throw ApiException('Unable to identify logged-in account to authorize password change.');
        }
        try {
          await _request(
            () => _dio.post(
              '/auth/login',
              data: {'email': email, 'password': loginPassword},
            ),
            fullResponse: true,
          );
        } on ApiException catch (loginErr) {
          if (loginErr.statusCode == 401 || loginErr.statusCode == 400) {
            throw ApiException('Invalid account login password.', statusCode: 401);
          }
          rethrow;
        }
        await _box.write(_actionPasswordKey, newPassword);
        return;
      }
      rethrow;
    }
  }

  /// Verifies the separate Edit & Delete password (NOT the login password).
  /// Throws ApiException(statusCode: 412) if no separate password has been set yet.
  Future<bool> verifyActionPassword(String password) async {
    try {
      await _request(
        () => _dio.post('/auth/verify-password', data: {'password': password}),
        fullResponse: true,
      );
      return true;
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        final local = _box.read<String>(_actionPasswordKey);
        if (local == null || local.isEmpty) {
          throw ApiException(
            'Edit & Delete password is not set yet. Please set one first.',
            statusCode: 412,
          );
        }
        if (password != local) {
          throw ApiException('Incorrect Edit & Delete password', statusCode: 401);
        }
        return true;
      }
      rethrow;
    }
  }

  // ── Products ─────────────────────────────────────────────────────────
  Future<List<dynamic>> getProducts({String? search, String? category}) async {
    final data = await _request(
      () => _dio.get(
        '/products',
        queryParameters: {
          if (search != null && search.isNotEmpty) 'search': search,
          if (category != null) 'category': category,
        },
      ),
    );
    return List<dynamic>.from(data);
  }

  Future<List<String>> getCategories() async {
    final data = await _request(() => _dio.get('/products/categories'));
    return List<String>.from(data);
  }

  Future<Map<String, dynamic>> createProduct(
    Map<String, dynamic> payload,
  ) async {
    final data = await _request(() => _dio.post('/products', data: payload));
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> updateProduct(
    String id,
    Map<String, dynamic> payload,
  ) async {
    final data = await _request(() => _dio.put('/products/$id', data: payload));
    return Map<String, dynamic>.from(data);
  }

  Future<void> deleteProduct(String id) async {
    await _request(() => _dio.delete('/products/$id'));
  }

  // ── Tables ───────────────────────────────────────────────────────────
  Future<List<dynamic>> getTables({String? search, String? status}) async {
    final data = await _request(
      () => _dio.get(
        '/tables',
        queryParameters: {
          if (search != null && search.isNotEmpty) 'search': search,
          if (status != null) 'status': status,
        },
      ),
    );
    return List<dynamic>.from(data);
  }

  Future<Map<String, dynamic>> getTableSummary() async {
    final data = await _request(() => _dio.get('/tables/summary'));
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> createTable(String tableId, int seats) async {
    final data = await _request(
      () => _dio.post('/tables', data: {'tableId': tableId, 'seats': seats}),
    );
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> updateTable(
    String id,
    Map<String, dynamic> payload,
  ) async {
    final data = await _request(() => _dio.put('/tables/$id', data: payload));
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> updateTableStatus(
    String id,
    String status,
  ) async {
    final data = await _request(
      () => _dio.patch('/tables/$id/status', data: {'status': status}),
    );
    return Map<String, dynamic>.from(data);
  }

  Future<void> deleteTable(String id) async {
    await _request(() => _dio.delete('/tables/$id'));
  }

  // ── Bills ────────────────────────────────────────────────────────────
  /// Direct/counter or delivery bill built straight from products — no table involved.
  Future<Map<String, dynamic>> createDirectBill({
    required List<Map<String, dynamic>>
    items, // [{productId, qty}] or [{name, qty, rate}]
    String? customerName,
    String? source, // 'direct' or 'delivery'
    String? deliveryPhone,
    String? deliveryAddress,
    String? deliveryPartner,
    double deliveryCharge = 0,
    String? deliveryStatus,
    String? paymentMethod,
    String? status,
    double taxRate = 0,
    double discount = 0,
  }) async {
    final data = await _request(
      () => _dio.post(
        '/bills',
        data: {
          'items': items,
          if (customerName != null) 'customerName': customerName,
          if (source != null) 'source': source,
          if (deliveryPhone != null && deliveryPhone.isNotEmpty)
            'deliveryPhone': deliveryPhone,
          if (deliveryAddress != null && deliveryAddress.isNotEmpty)
            'deliveryAddress': deliveryAddress,
          if (deliveryPartner != null && deliveryPartner.isNotEmpty)
            'deliveryPartner': deliveryPartner,
          if (deliveryCharge > 0) 'deliveryCharge': deliveryCharge,
          if (deliveryStatus != null) 'deliveryStatus': deliveryStatus,
          if (paymentMethod != null) 'paymentMethod': paymentMethod,
          if (status != null) 'status': status,
          'taxRate': taxRate,
          'discount': discount,
        },
      ),
    );
    return Map<String, dynamic>.from(data);
  }

  /// Update delivery status (preparing -> out_for_delivery -> delivered).
  Future<Map<String, dynamic>> updateDeliveryStatus(
    String id,
    String deliveryStatus, {
    String? deliveryPartner,
  }) async {
    final data = await _request(
      () => _dio.patch(
        '/bills/$id/delivery-status',
        data: {
          'deliveryStatus': deliveryStatus,
          if (deliveryPartner != null) 'deliveryPartner': deliveryPartner,
        },
      ),
    );
    return Map<String, dynamic>.from(data);
  }

  /// Bill generated from a restaurant table's current order.
  Future<Map<String, dynamic>> generateTableBill(
    String tableId, {
    double taxRate = 0,
    double discount = 0,
  }) async {
    final data = await _request(
      () => _dio.post(
        '/bills/generate/$tableId',
        data: {'taxRate': taxRate, 'discount': discount},
      ),
    );
    return Map<String, dynamic>.from(data);
  }

  /// Returns the raw bill list plus server-computed totalRevenue/count.
  Future<Map<String, dynamic>> getBills({
    String? status,
    String? source,
    String? deliveryStatus,
    String? tableId,
    DateTime? from,
    DateTime? to,
    int? limit,
  }) async {
    final body = await _request(
      () => _dio.get(
        '/bills',
        queryParameters: {
          if (status != null) 'status': status,
          if (source != null) 'source': source,
          if (deliveryStatus != null) 'deliveryStatus': deliveryStatus,
          if (tableId != null) 'tableId': tableId,
          if (from != null) 'from': from.toIso8601String(),
          if (to != null) 'to': to.toIso8601String(),
          if (limit != null) 'limit': limit,
        },
      ),
      fullResponse: true,
    );
    return Map<String, dynamic>.from(body);
  }

  Future<void> deleteBill(String id) async {
    await _request(() => _dio.delete('/bills/$id'));
  }

  Future<Map<String, dynamic>> markBillPaid(
    String id, {
    String paymentMethod = 'cash',
  }) async {
    final data = await _request(
      () => _dio.patch('/bills/$id/pay', data: {'paymentMethod': paymentMethod}),
    );
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> getBillById(String id) async {
    final data = await _request(() => _dio.get('/bills/$id'));
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> payBill(String id, String paymentMethod) async {
    final data = await _request(
      () =>
          _dio.patch('/bills/$id/pay', data: {'paymentMethod': paymentMethod}),
    );
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> cancelBill(String id) async {
    final data = await _request(() => _dio.patch('/bills/$id/cancel'));
    return Map<String, dynamic>.from(data);
  }

  // ── Expenses & Counter Cash Out ─────────────────────────────────────
  Future<List<dynamic>> getExpenses({
    String? type,
    DateTime? from,
    DateTime? to,
  }) async {
    final data = await _request(
      () => _dio.get(
        '/expenses',
        queryParameters: {
          if (type != null) 'type': type,
          if (from != null) 'from': from.toIso8601String(),
          if (to != null) 'to': to.toIso8601String(),
        },
      ),
    );
    return data is List ? data : [];
  }

  Future<Map<String, dynamic>> createExpense({
    required String type,
    required String title,
    required double amount,
    String? categoryOrPerson,
    String? paymentMethod,
    String? note,
  }) async {
    final data = await _request(
      () => _dio.post(
        '/expenses',
        data: {
          'type': type,
          'title': title,
          'amount': amount,
          if (categoryOrPerson != null) 'categoryOrPerson': categoryOrPerson,
          if (paymentMethod != null) 'paymentMethod': paymentMethod,
          if (note != null) 'note': note,
        },
      ),
    );
    return Map<String, dynamic>.from(data);
  }

  Future<void> deleteExpense(String id) async {
    await _request(() => _dio.delete('/expenses/$id'));
  }

  // ── Employee & Attendance Management ────────────────────────────────
  Future<List<dynamic>> getEmployees({String? search, String? dateKey}) async {
    final data = await _request(
      () => _dio.get(
        '/employees',
        queryParameters: {
          if (search != null && search.isNotEmpty) 'search': search,
          if (dateKey != null && dateKey.isNotEmpty) 'dateKey': dateKey,
        },
      ),
    );
    return data is List ? data : [];
  }

  Future<Map<String, dynamic>> createEmployee({
    required String name,
    required String role,
    String? phone,
    String? email,
    double? salary,
    String? salaryType,
  }) async {
    final data = await _request(
      () => _dio.post(
        '/employees',
        data: {
          'name': name,
          'role': role,
          'phone': phone ?? '',
          'email': email ?? '',
          'salary': salary ?? 0.0,
          'salaryType': salaryType ?? 'monthly',
        },
      ),
    );
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> updateEmployee(
    String id,
    Map<String, dynamic> body,
  ) async {
    final data = await _request(() => _dio.put('/employees/$id', data: body));
    return Map<String, dynamic>.from(data);
  }

  Future<void> deleteEmployee(String id) async {
    await _request(() => _dio.delete('/employees/$id'));
  }

  Future<Map<String, dynamic>> markAttendance({
    required String employeeId,
    required String dateKey,
    required String status,
    String? checkIn,
    String? checkOut,
    String? note,
  }) async {
    final data = await _request(
      () => _dio.post(
        '/employees/attendance',
        data: {
          'employeeId': employeeId,
          'dateKey': dateKey,
          'status': status,
          'checkIn': checkIn ?? '',
          'checkOut': checkOut ?? '',
          'note': note ?? '',
        },
      ),
    );
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> paySalary({
    required String employeeId,
    required String monthKey,
    required String status,
  }) async {
    final data = await _request(
      () => _dio.patch(
        '/employees/$employeeId/pay-salary',
        data: {
          'monthKey': monthKey,
          'status': status,
        },
      ),
    );
    return Map<String, dynamic>.from(data);
  }
}
