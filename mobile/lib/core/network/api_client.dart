import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../constants/api_constants.dart';
import 'api_exceptions.dart';

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient();
});

class ApiClient {
  late final Dio _dio;

  ApiClient({String? baseUrl}) {
    _dio = Dio(
      BaseOptions(
        baseUrl: baseUrl ?? ApiConstants.baseUrl,
        // Generous timeouts: slow mobile data (3G/H+) plus a serverless cold start
        // can easily exceed 15 seconds.
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    _dio.interceptors.add(
      LogInterceptor(
        requestBody: true,
        responseBody: true,
        error: true,
      ),
    );
  }

  /// GET requests are safe to repeat, so transient network failures
  /// (dropped mobile data, DNS hiccups, timeouts) are retried with backoff
  /// before surfacing an error to the user.
  static const List<Duration> _retryDelays = [
    Duration(seconds: 1),
    Duration(seconds: 3),
  ];

  Future<dynamic> get(String path, {Map<String, dynamic>? queryParameters}) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final response = await _dio.get(path, queryParameters: queryParameters);
        return _handleResponse(response);
      } on DioException catch (e) {
        if (attempt < _retryDelays.length && _isTransient(e)) {
          await Future.delayed(_retryDelays[attempt]);
          continue;
        }
        throw _handleDioError(e);
      }
    }
  }

  bool _isTransient(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return true;
      case DioExceptionType.unknown:
        return e.response == null;
      default:
        final code = e.response?.statusCode;
        return code == 502 || code == 503 || code == 504;
    }
  }

  Future<dynamic> post(String path, {dynamic data}) async {
    try {
      final response = await _dio.post(path, data: data);
      return _handleResponse(response);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<dynamic> patch(String path, {dynamic data}) async {
    try {
      final response = await _dio.patch(path, data: data);
      return _handleResponse(response);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<dynamic> delete(String path) async {
    try {
      final response = await _dio.delete(path);
      return _handleResponse(response);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  dynamic _handleResponse(Response response) {
    if (response.statusCode != null && response.statusCode! >= 200 && response.statusCode! < 300) {
      return response.data;
    }
    throw ApiException(
      message: response.statusMessage ?? 'Unknown error occurred',
      statusCode: response.statusCode,
      data: response.data,
    );
  }

  ApiException _handleDioError(DioException error) {
    String message = 'Network connection failed';
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      message = 'The connection timed out. Please check your internet connection and try again.';
    } else if (error.type == DioExceptionType.connectionError ||
        (error.type == DioExceptionType.unknown && error.response == null)) {
      message = 'No internet connection. Please check your mobile data or Wi-Fi and try again.';
    } else if (error.response != null) {
      final respData = error.response?.data;
      if (respData is Map && respData['error'] != null) {
        message = respData['error'].toString();
      } else {
        message = error.response?.statusMessage ?? 'Server returned error (${error.response?.statusCode})';
      }
    }
    return ApiException(
      message: message,
      statusCode: error.response?.statusCode,
      data: error.response?.data,
    );
  }
}
