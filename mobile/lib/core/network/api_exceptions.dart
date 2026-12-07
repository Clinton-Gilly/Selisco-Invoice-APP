class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final dynamic data;

  ApiException({
    required this.message,
    this.statusCode,
    this.data,
  });

  @override
  String toString() => message;

  /// True when the request never reached the server (no internet, DNS, timeout).
  bool get isNetworkError => statusCode == null;
}
