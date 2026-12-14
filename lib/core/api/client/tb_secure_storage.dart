import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Storage boundary strictly for sensitive credentials (JWT access/refresh tokens, API key).
abstract interface class TbStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<void> deleteAll();
}

/// Keys used in [TbStorage]. Never store non-secret preferences here.
abstract final class TbStorageKeys {
  static const accessToken = 'tb_jwt_access_token';
  static const refreshToken = 'tb_jwt_refresh_token';
  static const apiKey = 'tb_api_key';
  static const mapTileApiKey = 'tb_map_tile_api_key';
}

/// Clears only auth credentials, preserving app secrets like [TbStorageKeys.mapTileApiKey].
extension TbStorageAuthX on TbStorage {
  Future<void> clearAuthCredentials() async {
    await delete(TbStorageKeys.accessToken);
    await delete(TbStorageKeys.refreshToken);
    await delete(TbStorageKeys.apiKey);
  }
}

/// Production [TbStorage] backed by `flutter_secure_storage` with a
/// write-through in-memory cache so hot-path token reads avoid repeated
/// Keystore/Keychain platform-channel round-trips.
final class FlutterSecureStorageImpl implements TbStorage {
  FlutterSecureStorageImpl({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  final Map<String, String?> _cache = {};
  final Map<String, Future<String?>> _inFlightReads = {};

  @override
  Future<String?> read(String key) {
    if (_cache.containsKey(key)) {
      return Future<String?>.value(_cache[key]);
    }
    final existing = _inFlightReads[key];
    if (existing != null) return existing;

    late final Future<String?> future;
    future = _storage
        .read(key: key)
        .then(
          (value) {
            // Only cache if no write/delete invalidated this in-flight read.
            if (identical(_inFlightReads[key], future)) {
              _cache[key] = value;
              _inFlightReads.remove(key);
            }
            return value;
          },
          onError: (Object error, StackTrace stackTrace) {
            if (identical(_inFlightReads[key], future)) {
              _inFlightReads.remove(key);
            }
            Error.throwWithStackTrace(error, stackTrace);
          },
        );
    _inFlightReads[key] = future;
    return future;
  }

  @override
  Future<void> write(String key, String value) async {
    _cache[key] = value;
    _inFlightReads.remove(key);
    await _storage.write(key: key, value: value);
  }

  @override
  Future<void> delete(String key) async {
    _cache.remove(key);
    _inFlightReads.remove(key);
    await _storage.delete(key: key);
  }

  @override
  Future<void> deleteAll() async {
    _cache.clear();
    _inFlightReads.clear();
    await _storage.deleteAll();
  }
}
