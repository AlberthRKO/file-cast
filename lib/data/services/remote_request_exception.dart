final class RemoteRequestException implements Exception {
  const RemoteRequestException({
    required this.message,
    this.statusCode,
    this.isTransportFailure = false,
  });

  final String message;
  final int? statusCode;
  final bool isTransportFailure;

  static String? readCode(Object? response) {
    if (response is! Map) return null;
    final errors = response['errors'];
    if (errors is! List) return null;
    for (final error in errors) {
      if (error is Map && error['code'] is String) {
        return error['code'] as String;
      }
    }
    return null;
  }

  bool get allowsOfflineFallback {
    final status = statusCode;
    return isTransportFailure ||
        status == 408 ||
        status == 429 ||
        (status != null && status >= 500);
  }

  @override
  String toString() => message;
}
