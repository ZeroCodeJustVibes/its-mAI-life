// its mAI life: a small WebDAV client on top of dart:io.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:convert';
import 'dart:io';

class WebDavException implements Exception {
  const WebDavException(this.status, this.message);

  final int status;
  final String message;

  bool get unauthorized => status == 401 || status == 403;

  @override
  String toString() => 'WebDAV $status: $message';
}

class WebDavEntry {
  const WebDavEntry({
    required this.name,
    required this.href,
    this.size = 0,
    this.modified,
    this.isFolder = false,
  });

  final String name;
  final String href;
  final int size;
  final DateTime? modified;
  final bool isFolder;
}

/// Enough WebDAV for syncing backup files: list, get, put, delete, mkcol.
class WebDavClient {
  WebDavClient({
    required String url,
    required this.user,
    required this.password,
    HttpClient? http,
    this.timeout = const Duration(seconds: 20),
  })  : base = Uri.parse(url.endsWith('/') ? url : '$url/'),
        _http = http ?? HttpClient();

  final Uri base;
  final String user;
  final String password;
  final Duration timeout;
  final HttpClient _http;

  void close() => _http.close(force: true);

  Uri _at(String name) => base.resolve(Uri.encodeComponent(name));

  Future<HttpClientResponse> _send(
    String method,
    Uri uri, {
    List<int>? body,
    Map<String, String> headers = const {},
  }) async {
    final request = await _http.openUrl(method, uri).timeout(timeout);
    if (user.isNotEmpty || password.isNotEmpty) {
      final token = base64.encode(utf8.encode('$user:$password'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Basic $token');
    }
    headers.forEach(request.headers.set);
    if (body != null) {
      request.contentLength = body.length;
      request.add(body);
    }
    return request.close().timeout(timeout);
  }

  Future<String> _text(HttpClientResponse r) =>
      r.transform(utf8.decoder).join().timeout(timeout);

  Never _fail(HttpClientResponse r, String what) =>
      throw WebDavException(r.statusCode, '$what failed (${r.reasonPhrase})');

  /// Creates the folder if it does not exist yet.
  Future<void> ensureFolder() async {
    final r = await _send('MKCOL', base);
    await r.drain<void>();
    // 201 created, 405 already there; some servers answer 301/302 for an
    // existing collection.
    if (r.statusCode == 201 ||
        r.statusCode == 405 ||
        r.statusCode == 301 ||
        r.statusCode == 302) {
      return;
    }
    if (r.statusCode == 401 || r.statusCode == 403) _fail(r, 'Login');
    if (r.statusCode >= 400) _fail(r, 'Creating the folder');
  }

  Future<List<WebDavEntry>> list() async {
    const body = '<?xml version="1.0" encoding="utf-8"?>'
        '<d:propfind xmlns:d="DAV:"><d:prop>'
        '<d:getlastmodified/><d:getcontentlength/><d:resourcetype/>'
        '</d:prop></d:propfind>';
    final r = await _send(
      'PROPFIND',
      base,
      body: utf8.encode(body),
      headers: {'Depth': '1', 'Content-Type': 'application/xml'},
    );
    final text = await _text(r);
    if (r.statusCode != 207) _fail(r, 'Listing');
    return parseMultistatus(text, base);
  }

  Future<String> getText(String name) async {
    final r = await _send('GET', _at(name));
    final text = await _text(r);
    if (r.statusCode != 200) _fail(r, 'Download');
    return text;
  }

  Future<void> putText(String name, String text) async {
    final r = await _send(
      'PUT',
      _at(name),
      body: utf8.encode(text),
      headers: {'Content-Type': 'application/json'},
    );
    await r.drain<void>();
    if (r.statusCode >= 300) _fail(r, 'Upload');
  }

  Future<void> delete(String name) async {
    final r = await _send('DELETE', _at(name));
    await r.drain<void>();
    if (r.statusCode >= 300 && r.statusCode != 404) _fail(r, 'Delete');
  }

  /// Parses a PROPFIND answer without an XML package: the elements we need
  /// are simple and namespace prefixes vary between servers.
  static List<WebDavEntry> parseMultistatus(String xml, Uri base) {
    final entries = <WebDavEntry>[];
    final responses = RegExp(
      r'<(?:\w+:)?response\b[^>]*>(.*?)</(?:\w+:)?response>',
      dotAll: true,
    );
    String? tag(String block, String name) => RegExp(
          '<(?:\\w+:)?$name\\b[^>]*>(.*?)</(?:\\w+:)?$name>',
          dotAll: true,
        ).firstMatch(block)?.group(1)?.trim();
    for (final m in responses.allMatches(xml)) {
      final block = m.group(1)!;
      final href = tag(block, 'href');
      if (href == null) continue;
      final path = Uri.decodeFull(_unescape(href));
      final resolved = base.resolve(path);
      if (resolved.path == base.path ||
          '${resolved.path}/' == base.path) {
        continue;
      }
      final folder = RegExp(r'<(?:\w+:)?collection\b').hasMatch(block);
      final segments =
          resolved.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segments.isEmpty) continue;
      final modified = tag(block, 'getlastmodified');
      entries.add(WebDavEntry(
        name: segments.last,
        href: path,
        size: int.tryParse(tag(block, 'getcontentlength') ?? '') ?? 0,
        modified: modified == null ? null : _httpDate(modified),
        isFolder: folder,
      ));
    }
    return entries;
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'");

  static DateTime? _httpDate(String s) {
    try {
      return HttpDate.parse(s);
    } catch (_) {
      return DateTime.tryParse(s);
    }
  }
}
