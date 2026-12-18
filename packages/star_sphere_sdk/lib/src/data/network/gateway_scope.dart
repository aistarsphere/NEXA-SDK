/// Which requests may carry the user's bearer token: only requests to the
/// configured gateway (same scheme, host and port, under its base path) by a
/// path relative to it.
abstract final class GatewayScope {
  /// Whether [path] is relative to the gateway base: no scheme, no
  /// authority, no `.`/`..` segment (raw or percent-encoded), no encoded
  /// slash, backslash, fragment or control character. Anything else could
  /// send the token to another host or another endpoint.
  static bool isSafePath(String path) {
    if (path.isEmpty || path.startsWith('//')) return false;
    if (path.contains(r'\') || path.contains('#')) return false;
    if (path.codeUnits.any((c) => c <= 0x20 || c == 0x7f)) return false;
    final Uri uri;
    try {
      uri = Uri.parse(path);
    } on FormatException {
      return false;
    }
    if (uri.hasScheme || uri.hasAuthority) return false;
    try {
      // The raw text: Uri.parse already removed dot segments from uri.path.
      final rawPath = path.split('?').first;
      for (final s in rawPath.split('/')) {
        final decoded = Uri.decodeComponent(s);
        if (decoded == '..' ||
            decoded == '.' ||
            decoded.contains('/') ||
            decoded.contains(r'\')) {
          return false;
        }
      }
    } on Object {
      return false; // malformed percent-encoding
    }
    return true;
  }

  /// Whether the resolved request [uri] is on [gateway]: same scheme, host
  /// and port, and inside the gateway's base path.
  static bool isOnGateway(Uri uri, Uri gateway) {
    if (uri.scheme.toLowerCase() != gateway.scheme.toLowerCase()) return false;
    if (uri.host.toLowerCase() != gateway.host.toLowerCase()) return false;
    if (uri.port != gateway.port) return false;
    if (uri.userInfo.isNotEmpty) return false;
    var base = gateway.path;
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base.isEmpty || uri.path == base || uri.path.startsWith('$base/');
  }

  /// Percent-encodes one path segment taken from data (an id).
  static String segment(String value) => Uri.encodeComponent(value);
}
