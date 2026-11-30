import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:thingsboard_democloud_app/core/api/ws/telemetry_ws_service.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../helpers/fake_ws_channel.dart';

/// Mimics a refused /api/ws upgrade (HTTP 401): ready fails, and sink.close()
/// never completes because the socket never opened.
class _RefusedUpgradeChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  _RefusedUpgradeChannel() : sink = _HangingSink();

  @override
  final WebSocketSink sink;

  @override
  Future<void> get ready =>
      Future<void>.error(WebSocketChannelException('401'));

  @override
  Stream<dynamic> get stream => const Stream<dynamic>.empty();

  @override
  String? get protocol => null;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;
}

class _HangingSink implements WebSocketSink {
  final Completer<void> _never = Completer<void>();

  @override
  void add(dynamic data) {}

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) async {}

  @override
  Future<void> close([int? closeCode, String? closeReason]) => _never.future;

  @override
  Future<void> get done => _never.future;
}

void main() {
  test(
    'falls back to the legacy telemetry endpoint when /api/ws is refused, even if sink.close never completes',
    () async {
      final opened = <Uri>[];
      final legacy = FakeWebSocketChannel();
      final service = TbWebSocketService(
        wsUriProvider: () => Uri.parse('wss://tb.example.com/api/ws'),
        tokenProvider: () async => 'jwt-123',
        channelFactory: (uri) {
          opened.add(uri);
          return uri.path == '/api/ws' ? _RefusedUpgradeChannel() : legacy;
        },
        heartbeatInterval: const Duration(hours: 1),
      );
      addTearDown(service.dispose);

      unawaited(service.connect());
      final state = await service.connectionStateStream
          .firstWhere((s) => s == WsConnectionState.authenticated)
          .timeout(const Duration(seconds: 5));

      expect(state, WsConnectionState.authenticated);
      expect(opened.map((u) => u.path), [
        '/api/ws',
        '/api/ws/plugins/telemetry',
      ]);
      expect(opened.last.queryParameters['token'], 'jwt-123');
      // The legacy endpoint must not receive the authCmd frame.
      expect(legacy.sentMessages.any((m) => m.contains('authCmd')), isFalse);
    },
  );
}
