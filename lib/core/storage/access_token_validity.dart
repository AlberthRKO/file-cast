import 'dart:convert';

/// Unverified JWT dates are used only to schedule refreshes.
/// The server is responsible for validating the signature and authorization.
class AccessTokenValidity {
  const AccessTokenValidity._();

  static DateTime? expiration(String? token) => _claims(token)?.expiresAt;

  static DateTime? effectiveExpiration(String? token, String? savedExpiry) {
    final jwtExpiry = expiration(token);
    final stored = DateTime.tryParse(savedExpiry ?? '')?.toUtc();
    if (jwtExpiry == null) return stored;
    if (stored == null || jwtExpiry.isBefore(stored)) return jwtExpiry;
    return stored;
  }

  static bool shouldRefresh(String? token, String? savedExpiry, DateTime now) {
    final claims = _claims(token);
    final stored = DateTime.tryParse(savedExpiry ?? '')?.toUtc();
    var expiration = stored;
    var margin = Duration.zero;
    if (claims != null) {
      if (expiration == null || claims.expiresAt.isBefore(expiration)) {
        expiration = claims.expiresAt;
      }
      final issuedAt = claims.issuedAt;
      if (issuedAt != null && issuedAt.isBefore(claims.expiresAt)) {
        const maximum = Duration(minutes: 3);
        final proportional = claims.expiresAt.difference(issuedAt) ~/ 10;
        margin = proportional > maximum ? maximum : proportional;
      }
    }
    return expiration != null && expiration.difference(now.toUtc()) <= margin;
  }

  static ({DateTime expiresAt, DateTime? issuedAt})? _claims(String? token) {
    final parts = token?.split('.');
    if (parts == null || parts.length != 3) return null;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      if (payload is! Map<String, dynamic>) return null;
      final expiration = _numericDate(payload['exp']);
      return expiration == null
          ? null
          : (expiresAt: expiration, issuedAt: _numericDate(payload['iat']));
    } on FormatException {
      return null;
    }
  }

  static DateTime? _numericDate(Object? value) {
    const maxEpochSeconds = 100000000 * Duration.secondsPerDay;
    if (value is! num ||
        !value.isFinite ||
        value <= 0 ||
        value > maxEpochSeconds) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(
      (value * Duration.millisecondsPerSecond).floor(),
      isUtc: true,
    );
  }
}
