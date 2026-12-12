import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Lightweight Pusher/Laravel Reverb WebSocket listener for sub-second Cloud -> Desktop sync.
/// Completely non-blocking: if offline or Reverb restarts, reconnects smoothly with backoff
/// while local reception operations continue unaffected.
class ReverbWakeupClient {
  ReverbWakeupClient({
    required this.dio,
    required this.cloudUrl,
    required this.deviceToken,
    required this.machineId,
    required this.reverbConfig,
    required this.onSyncWakeup,
  });

  final Dio dio;
  final String cloudUrl;
  final String deviceToken;
  final String machineId;
  final Map<String, dynamic> reverbConfig;
  final void Function(int latestSeq) onSyncWakeup;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  bool _disposed = false;
  int _backoffSeconds = 2;

  void start() {
    _disposed = false;
    _connect();
  }

  void stop() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    _sub?.cancel();
    _channel?.sink.close();
    _channel = null;
  }

  void _connect() {
    if (_disposed) return;

    final host = (reverbConfig['host'] as String?) ?? '';
    final key = (reverbConfig['key'] as String?) ?? '';
    final port = reverbConfig['port'];
    final scheme = (reverbConfig['scheme'] as String?) == 'https' ? 'wss' : 'ws';
    final channelName = (reverbConfig['channel'] as String?) ?? '';

    if (host.isEmpty || key.isEmpty || channelName.isEmpty) return;

    final portPart = (port != null && port.toString().isNotEmpty) ? ':$port' : '';
    final uri = Uri.parse('$scheme://$host$portPart/app/$key?protocol=7&client=flutter&version=1.0');

    try {
      _channel = WebSocketChannel.connect(uri);
      _sub = _channel!.stream.listen(
        (raw) => _handleMessage(raw.toString(), channelName),
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        try {
          _channel?.sink.add(jsonEncode({'event': 'pusher:ping', 'data': {}}));
        } catch (_) {}
      });
    } catch (_) {
      _scheduleReconnect();
    }
  }

  Future<void> _handleMessage(String raw, String channelName) async {
    try {
      final msg = jsonDecode(raw) as Map<String, dynamic>;
      final eventName = (msg['event'] as String?) ?? '';

      if (eventName == 'pusher:connection_established') {
        _backoffSeconds = 2;
        final data = jsonDecode(msg['data'].toString()) as Map<String, dynamic>;
        final socketId = data['socket_id']?.toString() ?? '';
        if (socketId.isNotEmpty) {
          await _subscribePrivate(socketId, channelName);
        }
        return;
      }

      if (eventName == 'sync.changed' || eventName.endsWith('SyncDataChanged')) {
        final data = msg['data'] is String
            ? jsonDecode(msg['data'] as String) as Map<String, dynamic>
            : (msg['data'] as Map?)?.cast<String, dynamic>() ?? {};
        final latestSeq = (data['latest_seq'] as num?)?.toInt() ?? 0;
        onSyncWakeup(latestSeq);
      }
    } catch (_) {
      // Ignore malformed frames silently
    }
  }

  Future<void> _subscribePrivate(String socketId, String channelName) async {
    try {
      final authRes = await dio.post<Map<String, dynamic>>(
        '$cloudUrl/api/v2/sync/reverb-auth',
        data: {'socket_id': socketId, 'channel_name': channelName},
        options: Options(headers: {
          'Authorization': 'Bearer $deviceToken',
          'X-Machine-Id': machineId,
        }),
      );
      final auth = authRes.data?['auth']?.toString();
      if (auth != null && auth.isNotEmpty) {
        _channel?.sink.add(jsonEncode({
          'event': 'pusher:subscribe',
          'data': {'channel': channelName, 'auth': auth},
        }));
      }
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _pingTimer?.cancel();
    _sub?.cancel();
    _channel = null;

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: _backoffSeconds), _connect);
    _backoffSeconds = (_backoffSeconds * 2).clamp(2, 30);
  }
}
