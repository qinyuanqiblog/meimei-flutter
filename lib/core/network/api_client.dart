import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../device/client_platform.dart';
import '../device/device_id.dart';
import 'dio_adapter_stub.dart'
    if (dart.library.html) 'dio_adapter_web.dart' as dio_adapter;

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({
    required DeviceId deviceId,
    Dio? dio,
    String? token,
  })  : _deviceId = deviceId,
        _token = token,
        dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: AppConfig.apiBase,
                connectTimeout: AppConfig.connectTimeout,
                receiveTimeout: AppConfig.receiveTimeout,
                headers: const {'Accept': 'application/json'},
              ),
            ) {
    dio_adapter.configureDioAdapter(this.dio);
    this.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          // Align with meimei-client: X-Device-Id + X-Client (h5|android|ios).
          // APP-Version / X-Timestamp only with auth; Nest CORS allows X-Client.
          options.headers['X-Device-Id'] = _deviceId.value;
          options.headers['X-Client'] = getClientPlatform();
          final token = _token;
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
            options.headers['APP-Version'] = AppConfig.appVersion;
            options.headers['X-Timestamp'] =
                DateTime.now().millisecondsSinceEpoch.toString();
          }
          handler.next(options);
        },
      ),
    );
  }

  final Dio dio;
  final DeviceId _deviceId;
  String? _token;

  void setToken(String? token) => _token = token;

  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? query,
    required T Function(dynamic data) parse,
    bool silent = false,
  }) async {
    try {
      final res = await dio.get<dynamic>(path, queryParameters: query);
      return parse(_unwrap(res.data));
    } on DioException catch (e) {
      if (silent) rethrow;
      throw _mapDio(e);
    }
  }

  Future<T?> getOrNull<T>(
    String path, {
    Map<String, dynamic>? query,
    required T Function(dynamic data) parse,
  }) async {
    try {
      final res = await dio.get<dynamic>(path, queryParameters: query);
      return parse(_unwrap(res.data));
    } catch (_) {
      return null;
    }
  }

  Future<T> post<T>(
    String path, {
    Object? data,
    required T Function(dynamic data) parse,
    bool silent = false,
  }) async {
    try {
      final res = await dio.post<dynamic>(path, data: data);
      return parse(_unwrap(res.data));
    } on DioException catch (e) {
      if (silent) rethrow;
      throw _mapDio(e);
    }
  }

  Future<T?> postOrNull<T>(
    String path, {
    Object? data,
    required T Function(dynamic data) parse,
  }) async {
    try {
      final res = await dio.post<dynamic>(path, data: data);
      return parse(_unwrap(res.data));
    } catch (_) {
      return null;
    }
  }

  dynamic _unwrap(dynamic body) {
    if (body is! Map) return body;
    final map = Map<String, dynamic>.from(body);
    if (map.containsKey('success')) {
      if (map['success'] != true) {
        throw ApiException('网络异常');
      }
      return map['data'];
    }
    if (map.containsKey('code')) {
      final code = map['code'];
      if (code != 1 && code != '1') {
        throw ApiException('网络异常');
      }
      return map['data'];
    }
    return map;
  }

  ApiException _mapDio(DioException e) {
    // Never surface host, Dio type, or raw exception text to the UI.
    return ApiException('网络异常', statusCode: e.response?.statusCode);
  }
}
