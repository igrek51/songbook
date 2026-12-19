import 'package:dio/dio.dart';

/// Structured error returned by Songbook API v2 or transport failures.
class ApiException implements Exception {
  const ApiException({
    required this.message,
    this.statusCode,
    this.code = 'unknown_error',
    this.errorType,
    this.cause,
  });

  final String message;
  final int? statusCode;
  final String code;
  final String? errorType;
  final Object? cause;

  bool get isResyncRequired =>
      statusCode == 410 || code == 'resync_required';

  bool get isRateLimited =>
      statusCode == 429 || code == 'rate_limited';

  bool get isNotFound =>
      statusCode == 404 || code == 'not_found';

  bool get isUnauthorized =>
      statusCode == 401 || code == 'unauthorized';

  bool get isForbidden =>
      statusCode == 403 || code == 'forbidden';

  bool get isNetworkError => code == 'network_error';

  factory ApiException.fromDioException(DioException error) {
    final response = error.response;
    final statusCode = response?.statusCode;
    final data = response?.data;

    if (data is Map) {
      final serverMessage =
          _extractNonEmptyString(data['error']) ??
          _extractNonEmptyString(data['detail']) ??
          _extractNonEmptyString(data['message']);
      final serverType = data['type']?.toString();
      final serverCode = data['code']?.toString();
      return ApiException(
        message:
            serverMessage ??
            (statusCode != null
                ? 'Server returned HTTP $statusCode'
                : (error.message ?? 'API request failed')),
        statusCode: statusCode,
        code: serverCode ?? _defaultCodeForStatus(statusCode),
        errorType: serverType,
        cause: error,
      );
    }

    final isTransportFailure =
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError;

    return ApiException(
      message: isTransportFailure
          ? 'Network unavailable (${error.type.name})'
          : (statusCode != null
                ? 'Server returned HTTP $statusCode'
                : (error.message ?? 'API request failed')),
      statusCode: statusCode,
      code: isTransportFailure
          ? 'network_error'
          : _defaultCodeForStatus(statusCode),
      cause: error,
    );
  }

  static String? _extractNonEmptyString(Object? value) {
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }

  static String _defaultCodeForStatus(int? statusCode) {
    return switch (statusCode) {
      400 => 'validation_error',
      401 => 'unauthorized',
      403 => 'forbidden',
      404 => 'not_found',
      409 => 'conflict',
      410 => 'resync_required',
      429 => 'rate_limited',
      int s when s >= 500 => 'internal_error',
      _ => 'unknown_error',
    };
  }

  @override
  String toString() =>
      'ApiException(status=$statusCode, code=$code, message=$message)';
}
