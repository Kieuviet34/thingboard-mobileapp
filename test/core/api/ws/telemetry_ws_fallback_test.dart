import 'dart:async';
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:thingsboard_democloud_app/core/api/ws/telemetry_ws_service.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../helpers/fake_ws_channel.dart';

/// Mimics a refused /api/ws upgrade: ready fails with [errorMessage], and
/// sink.close() never completes because the socket never opened.
class _RefusedUpgradeChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  _RefusedUpgradeChannel([this.errorMessage = '401']) : sink = _HangingSink();

  final String errorMessage;

  @override
  final WebSocketSink sink;

  @override
  Future<void> get ready =>
      Future<void>.error(WebSocketChannelException(errorMessage));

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

  test(
    '502 or timeout on /api/ws does not leak JWT to legacy query endpoint; 404 does fall back',
    () async {
      final opened502 = <Uri>[];
      final service502 = TbWebSocketService(
        wsUriProvider: () => Uri.parse('wss://tb.example.com/api/ws'),
        tokenProvider: () async => 'secret-jwt',
        channelFactory: (uri) {
          opened502.add(uri);
          return _RefusedUpgradeChannel('HTTP status code: 502');
        },
        baseReconnectDelay: const Duration(hours: 1),
      );
      addTearDown(service502.dispose);

      await service502.connect();
      await Future<void>.delayed(Duration.zero);

      expect(opened502, hasLength(1));
      expect(opened502.single.path, '/api/ws');
      expect(opened502.single.queryParameters, isEmpty);

      // Explicit 404 falls back to legacy endpoint.
      final opened404 = <Uri>[];
      final legacy = FakeWebSocketChannel();
      final service404 = TbWebSocketService(
        wsUriProvider: () => Uri.parse('wss://tb.example.com/api/ws'),
        tokenProvider: () async => 'jwt-404',
        channelFactory: (uri) {
          opened404.add(uri);
          return uri.path == '/api/ws'
              ? _RefusedUpgradeChannel('HTTP status code: 404')
              : legacy;
        },
        heartbeatInterval: const Duration(hours: 1),
      );
      addTearDown(service404.dispose);

      await service404.connect();
      expect(service404.currentState, WsConnectionState.authenticated);
      expect(opened404.map((u) => u.path), [
        '/api/ws',
        '/api/ws/plugins/telemetry',
      ]);
    },
  );

  test(
    'cmdId 0 authCmd rejection (errorCode 3) invokes onAuthFailure, stops loop, and waits for ack before authenticated',
    () async {
      final channels = <FakeWebSocketChannel>[];
      TbFailure? authFailure;
      final service = TbWebSocketService(
        wsUriProvider: () => Uri.parse('wss://tb.example.com/api/ws'),
        tokenProvider: () async => 'expired-jwt',
        channelFactory: (_) {
          final ch = FakeWebSocketChannel(autoAckAuth: false);
          channels.add(ch);
          return ch;
        },
        baseReconnectDelay: const Duration(milliseconds: 10),
        onAuthFailure: (f) => authFailure = f,
      );
      addTearDown(service.dispose);

      await service.connect();
      // Must NOT be marked authenticated before server ack.
      expect(service.currentState, WsConnectionState.connecting);

      // Server rejects authCmd (cmdId: 0, errorCode: 3).
      channels.single.pushServerJson({
        'cmdId': 0,
        'errorCode': 3,
        'errorMsg': 'Token has expired',
      });
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(authFailure, isNotNull);
      expect(authFailure!.type, TbFailureType.tokenExpired);
      expect(service.currentState, WsConnectionState.disconnected);
      expect(channels, hasLength(1));
    },
  );

  test(
    'pauses heartbeats in background, resumes on foreground, closes idle sockets, and enforces retry ceiling',
    () {
      fakeAsync((async) {
        final channels = <FakeWebSocketChannel>[];
        final service = TbWebSocketService(
          wsUriProvider: () => Uri.parse('wss://tb.example.com/api/ws'),
          tokenProvider: () async => 'jwt-live',
          channelFactory: (_) {
            final ch = FakeWebSocketChannel();
            channels.add(ch);
            return ch;
          },
          heartbeatInterval: const Duration(seconds: 30),
          baseReconnectDelay: const Duration(milliseconds: 100),
          maxReconnectAttempts: 2,
          random: math.Random(0),
        );

        final sub = service
            .subscribe(
              type: WsCommandType.alarmCount,
              payload: const {'query': <String, dynamic>{}},
            )
            .listen((_) {});
        async.flushMicrotasks();
        expect(service.currentState, WsConnectionState.authenticated);
        expect(channels, hasLength(1));

        // Background pause disconnects socket and stops heartbeats.
        unawaited(service.handleAppLifecycleState(AppLifecycleState.paused));
        async.flushMicrotasks();
        expect(service.currentState, WsConnectionState.disconnected);
        final framesBeforeBg = channels.first.sentMessages.length;
        async.elapse(const Duration(seconds: 90));
        expect(channels.first.sentMessages.length, framesBeforeBg);

        // Foreground resume reconnects and replays active subscription.
        unawaited(service.handleAppLifecycleState(AppLifecycleState.resumed));
        async.flushMicrotasks();
        expect(channels, hasLength(2));
        expect(service.currentState, WsConnectionState.authenticated);

        // Cancelling last subscription closes the idle socket.
        unawaited(sub.cancel());
        async.flushMicrotasks();
        expect(service.currentState, WsConnectionState.disconnected);

        // Retry ceiling stops reconnect attempts after maxReconnectAttempts.
        final failingChannels = <Uri>[];
        final capped = TbWebSocketService(
          wsUriProvider: () => Uri.parse('wss://tb.example.com/api/ws'),
          tokenProvider: () async => 'jwt-live',
          channelFactory: (uri) {
            failingChannels.add(uri);
            return _RefusedUpgradeChannel('HTTP status code: 503');
          },
          baseReconnectDelay: const Duration(milliseconds: 100),
          maxReconnectAttempts: 2,
          random: math.Random(0),
        );
        unawaited(capped.connect());
        async.elapse(const Duration(seconds: 10));
        // 1 initial attempt + 2 retries = 3 total, then disconnected.
        expect(failingChannels, hasLength(3));
        expect(capped.currentState, WsConnectionState.disconnected);

        unawaited(service.dispose());
        unawaited(capped.dispose());
        async.flushMicrotasks();
      });
    },
  );
}
