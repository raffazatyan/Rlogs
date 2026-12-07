// Rlogs Dio interceptor — streams every request/response to the Rlogs macOS app.
//
// Usage (debug/profile only):
//   if (!kReleaseMode) dio.interceptors.add(RlogsInterceptor(project: 'my_app'));
//
// Host resolution:
//   iOS simulator      -> 127.0.0.1 (default)
//   Android emulator   -> 10.0.2.2 (auto)
//   Physical device    -> pass your Mac's LAN IP:
//       flutter run --dart-define=RLOGS_HOST=192.168.1.23
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

class RlogsInterceptor extends Interceptor {
  RlogsInterceptor({required this.project, String? host, this.port = 9876})
      : _host = host ?? _defaultHost();

  final String project;
  final int port;
  final String _host;

  static const _hostFromEnv = String.fromEnvironment('RLOGS_HOST');
  static const _startKey = '__rlogs_start';
  static final _client = HttpClient()..connectionTimeout = const Duration(seconds: 1);

  static String _defaultHost() {
    if (_hostFromEnv.isNotEmpty) return _hostFromEnv;
    if (!kIsWeb && Platform.isAndroid) return '10.0.2.2';
    return '127.0.0.1';
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[_startKey] = DateTime.now().millisecondsSinceEpoch;
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    _send(response.requestOptions, response, null);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _send(err.requestOptions, err.response, '${err.type.name}: ${err.message ?? err.error}');
    handler.next(err);
  }

  void _send(RequestOptions o, Response? r, String? error) {
    if (kReleaseMode) return;
    final start = o.extra[_startKey] as int?;
    final entry = <String, dynamic>{
      'project': project,
      'device': _device(),
      'method': o.method,
      'url': o.uri.toString(),
      'statusCode': r?.statusCode,
      'durationMs': start == null ? null : DateTime.now().millisecondsSinceEpoch - start,
      'requestHeaders': o.headers.map((k, v) => MapEntry(k, '$v')),
      'requestBody': _stringify(o.data),
      'responseHeaders': r?.headers.map.map((k, v) => MapEntry(k, v.join(', '))),
      'responseBody': _stringify(r?.data),
      'error': error,
    };
    _post(entry); // fire-and-forget, never blocks the app
  }

  Future<void> _post(Map<String, dynamic> entry) async {
    try {
      final req = await _client.post(_host, port, '/log');
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(entry)));
      final res = await req.close();
      await res.drain<void>();
    } catch (_) {
      // Rlogs app not running — ignore.
    }
  }

  static String? _stringify(dynamic data) {
    if (data == null) return null;
    if (data is String) return data;
    if (data is FormData) {
      return jsonEncode({
        'fields': {for (final f in data.fields) f.key: f.value},
        'files': [for (final f in data.files) '${f.key}: ${f.value.filename}'],
      });
    }
    if (data is List<int>) return '<${data.length} bytes>';
    try {
      return jsonEncode(data);
    } catch (_) {
      return data.toString();
    }
  }

  static String _device() {
    if (kIsWeb) return 'web';
    return '${Platform.operatingSystem} ${Platform.operatingSystemVersion}'.split('(').first.trim();
  }
}
