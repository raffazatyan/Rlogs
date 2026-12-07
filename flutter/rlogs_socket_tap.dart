// Rlogs socket tap — mirrors socket.io traffic to the Rlogs macOS app.
//
// Goes over the Dart VM service (dart:developer postEvent) that Rlogs is
// already attached to, so no host/port setup. Does nothing in release builds
// (no VM service there). Rlogs shows the events as WS ↓ / WS ↑ / WS rows.
//
// Hook it into the socket.io client:
//   socket.onAny((event, data) => RlogsSocketTap.incoming(url, event, data));
//   socket.onConnect((_) => RlogsSocketTap.state(url, 'connect', {'id': socket.id}));
//   socket.onDisconnect((reason) => RlogsSocketTap.state(url, 'disconnect', reason));
//   socket.onConnectError((e) => RlogsSocketTap.error(url, 'connect_error', e));
//   // and wherever you emit:
//   RlogsSocketTap.outgoing(url, event, data);
import 'dart:convert';
import 'dart:developer' as developer;

abstract final class RlogsSocketTap {
  static const _kind = 'rlogs.socket';
  // Pure-Dart package, no kReleaseMode: the same flag it reads.
  // ignore: do_not_use_environment
  static const _enabled = !bool.fromEnvironment('dart.vm.product');

  /// An event the server sent.
  static void incoming(String url, String event, Object? data) =>
      _post('in', url, event, data);

  /// An event the app sent.
  static void outgoing(String url, String event, Object? data) =>
      _post('out', url, event, data);

  /// connect / disconnect / reconnect.
  static void state(String url, String event, [Object? data]) =>
      _post('state', url, event, data);

  /// connect_error / error.
  static void error(String url, String event, Object? data) =>
      _post('error', url, event, data);

  static void _post(String dir, String url, String event, Object? data) {
    if (!_enabled) {
      return;
    }
    try {
      developer.postEvent(_kind, {
        'dir': dir,
        'url': url,
        'event': event,
        'data': _encode(data),
      });
    } catch (_) {
      // Never let logging break the socket.
    }
  }

  static String? _encode(Object? data) {
    if (data == null || data is String) {
      return data as String?;
    }
    try {
      return jsonEncode(data);
    } catch (_) {
      return data.toString();
    }
  }
}
