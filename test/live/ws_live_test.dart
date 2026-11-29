import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/api/ws/telemetry_ws_service.dart';

/// Opt-in check against a real ThingsBoard server. Skipped unless TB_TOKEN is set.
/// Run: TB_TOKEN=`<jwt>` flutter test test/live/ws_live_test.dart --no-pub
void main() {
  final token = Platform.environment['TB_TOKEN'] ?? '';
  final host =
      Platform.environment['TB_HOST'] ?? 'https://thingsboard.democloud.xyz';

  test(
    'live: service reaches authenticated on the real server',
    () async {
      final service = TbWebSocketService(
        wsUriProvider: () => TbWebSocketService.buildWsUri(host),
        tokenProvider: () async => token,
        heartbeatInterval: const Duration(seconds: 25),
      );
      final states = <WsConnectionState>[];
      final sub = service.connectionStateStream.listen(states.add);
      unawaited(service.connect());
      final reached = await service.connectionStateStream
          .firstWhere((s) => s == WsConnectionState.authenticated)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => WsConnectionState.disconnected,
          );
      // ignore: avoid_print
      print('LIVE_WS_STATES=${states.map((s) => s.name).join(',')}');
      await sub.cancel();
      await service.dispose();
      expect(reached, WsConnectionState.authenticated);
    },
    skip: token.isEmpty ? 'set TB_TOKEN to run the live check' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
