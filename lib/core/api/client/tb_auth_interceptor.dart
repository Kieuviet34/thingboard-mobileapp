import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_error_mapper.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';

/// Coordinates single-flight JWT refreshes and monotonic session generations
/// shared across proactive expiry checks and reactive HTTP 401 retries.
class TbAuthSessionCoordinator {
  TbAuthSessionCoordinator({
    required TbStorage storage,
    required Dio dio,
    this.onSessionInvalidated,
    this.proactiveSkew = const Duration(seconds: 60),
  }) : _storage = storage,
       _dio = dio,
       _refreshDio = Dio(dio.options)
         ..httpClientAdapter = dio.httpClientAdapter;

  final TbStorage _storage;
  final Dio _dio;
  final Dio _refreshDio;
  final VoidCallback? onSessionInvalidated;
  final Duration proactiveSkew;

  int _sessionGeneration = 0;
  Completer<String?>? _refreshCompleter;
  int? _refreshGeneration;

  String? _cachedAccessToken;
  DateTime? _cachedTokenExpiresAt;
  int? _cachedTokenGeneration;
  Future<String?>? _inFlightTokenRead;

  int get sessionGeneration => _sessionGeneration;
  Dio get dio => _dio;

  /// True only for explicit auth rejections (401/403 or mapped auth failures),
  /// not transient network/5xx errors.
  static bool isAuthRejection(Object error) {
    final failure = TbErrorMapper.fromException(error);
    return failure.isAuthFailure ||
        failure.statusCode == 401 ||
        failure.statusCode == 403;
  }

  /// Syncs baseUrl and adapter onto the bare refresh [Dio] client.
  void syncClientConfig() {
    _refreshDio.options = _dio.options;
    _refreshDio.httpClientAdapter = _dio.httpClientAdapter;
  }

  /// Increments generation to invalidate any in-flight responses or refreshes
  /// belonging to a prior session, host, or [SessionMode].
  int bumpSessionGeneration() {
    _sessionGeneration++;
    clearTokenCache();
    return _sessionGeneration;
  }

  /// Drops any in-memory cached access token so the next request re-reads
  /// secure storage (called after external token writes such as login or
  /// password rotation).
  void clearTokenCache() {
    _cachedAccessToken = null;
    _cachedTokenExpiresAt = null;
    _cachedTokenGeneration = null;
    _inFlightTokenRead = null;
  }

  void _rememberAccessToken(String token, int gen) {
    if (gen != _sessionGeneration) return;
    _cachedAccessToken = token;
    _cachedTokenExpiresAt = _decodeExpiresAt(token);
    _cachedTokenGeneration = gen;
  }

  Future<String?> _readAccessTokenCoalesced(int gen) {
    final cached = _cachedAccessToken;
    if (cached != null && cached.isNotEmpty && _cachedTokenGeneration == gen) {
      return Future<String?>.value(cached);
    }
    final inFlight = _inFlightTokenRead;
    if (inFlight != null && _cachedTokenGeneration == gen) {
      return inFlight;
    }

    _cachedTokenGeneration = gen;
    final future = _storage.read(TbStorageKeys.accessToken).then((token) {
      if (gen == _sessionGeneration && token != null && token.isNotEmpty) {
        _rememberAccessToken(token, gen);
      } else if (gen == _sessionGeneration) {
        clearTokenCache();
      }
      return token;
    });
    _inFlightTokenRead = future;
    future.whenComplete(() {
      if (identical(_inFlightTokenRead, future)) {
        _inFlightTokenRead = null;
      }
    });
    return future;
  }

  /// Returns a valid access token, triggering a single-flight refresh if it
  /// is expired or within [proactiveSkew] of expiration.
  Future<String?> getAccessTokenForRequest() async {
    final gen = _sessionGeneration;
    final token = await _readAccessTokenCoalesced(gen);
    if (gen != _sessionGeneration) return null;
    if (token == null || token.isEmpty) return null;

    if (_isCachedTokenExpiringSoon(token, gen)) {
      return refreshAccessToken(
        expectedGeneration: gen,
        failedAccessToken: token,
      );
    }
    return token;
  }

  /// Performs a single-flight `POST /api/auth/token` exchange.
  ///
  /// Uses a dedicated bare [_refreshDio] (no [TbAuthInterceptor]) so refresh
  /// calls never deadlock with request/error interceptors.
  Future<String?> refreshAccessToken({
    int? expectedGeneration,
    String? failedAccessToken,
  }) {
    final gen = expectedGeneration ?? _sessionGeneration;
    if (gen != _sessionGeneration) {
      return Future<String?>.error(
        DioException(
          requestOptions: RequestOptions(path: '/api/auth/token'),
          type: DioExceptionType.cancel,
        ),
      );
    }

    final existing = _refreshCompleter;
    if (existing != null && _refreshGeneration == gen) {
      return existing.future;
    }

    final completer = Completer<String?>();
    _refreshCompleter = completer;
    _refreshGeneration = gen;

    unawaited(_runRefresh(completer, gen, failedAccessToken));
    return completer.future;
  }

  Future<void> _runRefresh(
    Completer<String?> completer,
    int gen,
    String? failedAccessToken,
  ) async {
    try {
      // Drop stale in-memory token before checking storage for a rotated pair.
      if (gen == _sessionGeneration &&
          failedAccessToken != null &&
          _cachedAccessToken == failedAccessToken) {
        clearTokenCache();
      }

      // If another request already rotated the stored token, reuse it.
      if (failedAccessToken != null) {
        final currentToken = await _storage.read(TbStorageKeys.accessToken);
        if (gen != _sessionGeneration) {
          throw DioException(
            requestOptions: RequestOptions(path: '/api/auth/token'),
            type: DioExceptionType.cancel,
          );
        }
        if (currentToken != null &&
            currentToken.isNotEmpty &&
            currentToken != failedAccessToken &&
            !_isExpiringSoon(currentToken)) {
          _rememberAccessToken(currentToken, gen);
          completer.complete(currentToken);
          return;
        }
      }

      final refreshToken = await _storage.read(TbStorageKeys.refreshToken);
      if (gen != _sessionGeneration) {
        throw DioException(
          requestOptions: RequestOptions(path: '/api/auth/token'),
          type: DioExceptionType.cancel,
        );
      }
      if (refreshToken == null || refreshToken.isEmpty) {
        throw const TbFailure(
          type: TbFailureType.tokenExpired,
          message: 'Session expired. Please sign in again.',
        );
      }

      syncClientConfig();
      final response = await _refreshDio.post<dynamic>(
        '/api/auth/token',
        data: <String, dynamic>{'refreshToken': refreshToken},
      );

      if (gen != _sessionGeneration) {
        throw DioException(
          requestOptions: response.requestOptions,
          type: DioExceptionType.cancel,
        );
      }

      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const TbFailure(
          type: TbFailureType.tokenExpired,
          message: 'Malformed token refresh response.',
        );
      }

      final parsed = LoginResponse.fromJson(data);
      if (parsed.token.isEmpty) {
        throw const TbFailure(
          type: TbFailureType.tokenExpired,
          message: 'Empty token in refresh response.',
        );
      }

      await _storage.write(TbStorageKeys.accessToken, parsed.token);
      if (gen != _sessionGeneration) {
        if (await _storage.read(TbStorageKeys.accessToken) == parsed.token) {
          await _storage.delete(TbStorageKeys.accessToken);
        }
        throw DioException(
          requestOptions: response.requestOptions,
          type: DioExceptionType.cancel,
        );
      }

      if (parsed.refreshToken != null && parsed.refreshToken!.isNotEmpty) {
        await _storage.write(TbStorageKeys.refreshToken, parsed.refreshToken!);
        if (gen != _sessionGeneration) {
          if (await _storage.read(TbStorageKeys.accessToken) == parsed.token) {
            await _storage.delete(TbStorageKeys.accessToken);
          }
          if (await _storage.read(TbStorageKeys.refreshToken) ==
              parsed.refreshToken) {
            await _storage.delete(TbStorageKeys.refreshToken);
          }
          throw DioException(
            requestOptions: response.requestOptions,
            type: DioExceptionType.cancel,
          );
        }
      }

      _rememberAccessToken(parsed.token, gen);
      completer.complete(parsed.token);
    } catch (error, stackTrace) {
      final isCancelled =
          gen != _sessionGeneration ||
          (error is DioException && error.type == DioExceptionType.cancel) ||
          (error is TbFailure && error.isCancelled);

      if (!isCancelled &&
          gen == _sessionGeneration &&
          isAuthRejection(error)) {
        bumpSessionGeneration();
        await _storage.delete(TbStorageKeys.accessToken);
        await _storage.delete(TbStorageKeys.refreshToken);
        onSessionInvalidated?.call();
      }

      completer.completeError(error, stackTrace);
    } finally {
      if (identical(_refreshCompleter, completer)) {
        _refreshCompleter = null;
        _refreshGeneration = null;
      }
    }
  }

  DateTime? _decodeExpiresAt(String token) {
    final decoded = JwtDecoder.tryDecode(token);
    if (decoded == null) return null;
    final exp = (decoded['exp'] as num?)?.toInt();
    if (exp == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(exp * 1000);
  }

  bool _isCachedTokenExpiringSoon(String token, int gen) {
    if (_cachedAccessToken == token && _cachedTokenGeneration == gen) {
      final expiresAt = _cachedTokenExpiresAt;
      if (expiresAt == null) return false;
      return !expiresAt.isAfter(DateTime.now().add(proactiveSkew));
    }
    return _isExpiringSoon(token);
  }

  bool _isExpiringSoon(String token) {
    final expiresAt = _decodeExpiresAt(token);
    if (expiresAt == null) return false;
    return !expiresAt.isAfter(DateTime.now().add(proactiveSkew));
  }
}

/// Attaches `X-Authorization: Bearer <jwt>` and handles single-flight 401 refresh.
class TbAuthInterceptor extends Interceptor {
  TbAuthInterceptor({required this.coordinator});

  final TbAuthSessionCoordinator coordinator;

  static const _extraSkipAuth = 'tb_skip_auth';
  static const _extraSessionGen = 'tb_session_gen';
  static const _extraUsedToken = 'tb_used_token';
  static const _extraRetried = 'tb_retried';

  bool _isAuthExcluded(RequestOptions options) {
    if (options.extra[_extraSkipAuth] == true) return true;
    final path = options.path;
    return path.startsWith('/api/auth/login') ||
        path.startsWith('/api/auth/token') ||
        path.startsWith('/api/noauth/');
  }

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    // Replayed requests already hold a fresh token; do not re-enter proactive refresh.
    if (options.extra[_extraRetried] == true) {
      final expectedGen = options.extra[_extraSessionGen] as int?;
      if (expectedGen != null && expectedGen != coordinator.sessionGeneration) {
        handler.reject(
          DioException(requestOptions: options, type: DioExceptionType.cancel),
        );
        return;
      }
      handler.next(options);
      return;
    }

    final gen = coordinator.sessionGeneration;
    options.extra[_extraSessionGen] = gen;

    if (_isAuthExcluded(options)) {
      handler.next(options);
      return;
    }

    try {
      final token = await coordinator.getAccessTokenForRequest();
      if (gen != coordinator.sessionGeneration) {
        handler.reject(
          DioException(requestOptions: options, type: DioExceptionType.cancel),
        );
        return;
      }
      if (token != null && token.isNotEmpty) {
        options.headers['X-Authorization'] = 'Bearer $token';
        options.extra[_extraUsedToken] = token;
      }
      handler.next(options);
    } on DioException catch (e) {
      handler.reject(e);
    } catch (e) {
      handler.reject(DioException(requestOptions: options, error: e));
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    if (_isAuthExcluded(options) || options.extra[_extraRetried] == true) {
      handler.next(err);
      return;
    }

    final failure = TbErrorMapper.fromException(err);
    final shouldRefresh =
        err.response?.statusCode == 401 &&
        failure.type == TbFailureType.tokenExpired;

    if (!shouldRefresh) {
      handler.next(err);
      return;
    }

    final gen =
        (options.extra[_extraSessionGen] as int?) ??
        coordinator.sessionGeneration;
    if (gen != coordinator.sessionGeneration) {
      handler.reject(
        DioException(requestOptions: options, type: DioExceptionType.cancel),
      );
      return;
    }

    final usedToken = options.extra[_extraUsedToken] as String?;

    try {
      final freshToken = await coordinator.refreshAccessToken(
        expectedGeneration: gen,
        failedAccessToken: usedToken,
      );
      if (gen != coordinator.sessionGeneration ||
          freshToken == null ||
          freshToken.isEmpty) {
        handler.reject(
          DioException(requestOptions: options, type: DioExceptionType.cancel),
        );
        return;
      }

      options.headers['X-Authorization'] = 'Bearer $freshToken';
      options.extra[_extraUsedToken] = freshToken;
      options.extra[_extraRetried] = true;
      final replayed = await coordinator.dio.fetch<dynamic>(options);
      if (gen != coordinator.sessionGeneration) {
        handler.reject(
          DioException(requestOptions: options, type: DioExceptionType.cancel),
        );
        return;
      }
      handler.resolve(replayed);
    } on DioException catch (e) {
      handler.reject(e);
    } catch (e) {
      handler.reject(DioException(requestOptions: options, error: e));
    }
  }
}
