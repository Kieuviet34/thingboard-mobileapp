import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';

class _ControlledFlutterSecureStorage extends FlutterSecureStorage {
  _ControlledFlutterSecureStorage({Map<String, String>? initial})
    : _store = Map<String, String>.from(initial ?? const {});

  final Map<String, String> _store;
  final Map<String, Completer<void>> readGates = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    final snapshot = _store[key];
    final gate = readGates.remove(key);
    if (gate != null) {
      await gate.future;
    }
    return snapshot;
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _store.remove(key);
  }

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _store.clear();
  }
}

void main() {
  group('FlutterSecureStorageImpl cache races & credential clearing', () {
    test(
      'in-flight read resolving after delete does not poison cache with deleted value',
      () async {
        final backing = _ControlledFlutterSecureStorage(
          initial: {TbStorageKeys.accessToken: 'stale-token'},
        );
        final storage = FlutterSecureStorageImpl(storage: backing);

        final gate = Completer<void>();
        backing.readGates[TbStorageKeys.accessToken] = gate;

        final inFlightRead = storage.read(TbStorageKeys.accessToken);
        await storage.delete(TbStorageKeys.accessToken);

        gate.complete();
        expect(await inFlightRead, 'stale-token');

        // Subsequent read must reflect the deletion, not the stale in-flight value.
        expect(await storage.read(TbStorageKeys.accessToken), isNull);
      },
    );

    test(
      'in-flight read resolving after write does not overwrite cache with stale value',
      () async {
        final backing = _ControlledFlutterSecureStorage(
          initial: {TbStorageKeys.accessToken: 'old-token'},
        );
        final storage = FlutterSecureStorageImpl(storage: backing);

        final gate = Completer<void>();
        backing.readGates[TbStorageKeys.accessToken] = gate;

        final inFlightRead = storage.read(TbStorageKeys.accessToken);
        await storage.write(TbStorageKeys.accessToken, 'new-token');

        gate.complete();
        expect(await inFlightRead, 'old-token');

        expect(await storage.read(TbStorageKeys.accessToken), 'new-token');
      },
    );

    test(
      'clearAuthCredentials removes auth keys while preserving mapTileApiKey',
      () async {
        final backing = _ControlledFlutterSecureStorage(
          initial: {
            TbStorageKeys.accessToken: 'jwt',
            TbStorageKeys.refreshToken: 'refresh',
            TbStorageKeys.apiKey: 'api-key',
            TbStorageKeys.mapTileApiKey: 'mapbox-secret',
          },
        );
        final storage = FlutterSecureStorageImpl(storage: backing);

        await storage.clearAuthCredentials();

        expect(await storage.read(TbStorageKeys.accessToken), isNull);
        expect(await storage.read(TbStorageKeys.refreshToken), isNull);
        expect(await storage.read(TbStorageKeys.apiKey), isNull);
        expect(
          await storage.read(TbStorageKeys.mapTileApiKey),
          'mapbox-secret',
        );
      },
    );
  });
}
