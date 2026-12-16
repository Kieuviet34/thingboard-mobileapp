import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme_utils.dart';
import 'package:thingsboard_democloud_app/constants/app_constants.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_app_preferences.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/server_config_repository.dart';
import 'package:thingsboard_democloud_app/core/api/ws/telemetry_ws_service.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Boundary provider for secure credential storage (`flutter_secure_storage`).
final tbStorageProvider = Provider<TbStorage>((ref) {
  return FlutterSecureStorageImpl();
});

/// Boundary provider for non-secret host/UI preferences (`shared_preferences`).
final tbAppPreferencesProvider = Provider<TbAppPreferences>((ref) {
  return SharedPreferencesImpl();
});

/// Optional [HttpClientAdapter] override for deterministic Dio boundary tests.
final tbHttpClientAdapterProvider = Provider<HttpClientAdapter?>((ref) => null);

/// Optional WebSocket channel factory override for boundary tests.
final wsChannelFactoryProvider = Provider<WebSocketChannel Function(Uri)>((
  ref,
) {
  return WebSocketChannel.connect;
});

/// Shared [TbApiClient] singleton managing `Dio`, single-flight refresh, and `CancelToken`s.
final tbApiClientProvider = Provider<TbApiClient>((ref) {
  final storage = ref.watch(tbStorageProvider);
  final adapter = ref.watch(tbHttpClientAdapterProvider);
  return TbApiClient(
    baseUrl: ThingsboardAppConstants.thingsBoardApiEndpoint,
    storage: storage,
    httpClientAdapter: adapter,
    onSessionInvalidated: () {
      Future<void>.microtask(
        () => ref.read(authProvider.notifier).handleSessionInvalidated(),
      );
    },
  );
});

/// Shared [Dio] HTTP client pointing to the active ThingsBoard endpoint.
final dioClientProvider = Provider<Dio>((ref) {
  return ref.watch(tbApiClientProvider).dio;
});

/// Shared `wss://<host>/api/ws` WebSocket service kept alive across screens.
final telemetryWsServiceProvider = Provider<TbWebSocketService>((ref) {
  final client = ref.watch(tbApiClientProvider);
  final channelFactory = ref.watch(wsChannelFactoryProvider);

  final service = TbWebSocketService(
    wsUriProvider: () => TbWebSocketService.buildWsUri(client.baseUrl),
    tokenProvider: () => client.coordinator.getAccessTokenForRequest(),
    channelFactory: channelFactory,
    onAuthFailure: (_) {
      Future<void>.microtask(
        () => ref.read(authProvider.notifier).handleSessionInvalidated(),
      );
    },
  );

  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

/// Live connection state stream for [TbWebSocketService].
final wsConnectionStateProvider = StreamProvider<WsConnectionState>((
  ref,
) async* {
  final service = ref.watch(telemetryWsServiceProvider);
  yield service.currentState;
  yield* service.connectionStateStream;
});

/// Debounced boolean live-stream indicator preventing UI badge flicker across
/// dashboards during brief `< 2.5s` WebSocket reconnects or server rejections.
///
/// - Initial `authenticated` -> immediately `true`; `disconnected` -> immediately `false`.
/// - Brief `reconnecting`/`connecting` from an active stream holds `true` for 2.5s
///   before dropping to `false`.
/// - After dropping to `false` due to a failed connection loop, requires `authenticated`
///   to remain stable for 1.2s before flipping back to `true`.
class WsStableLiveNotifier extends AutoDisposeNotifier<bool> {
  Timer? _offlineGraceTimer;
  Timer? _onlineConfirmTimer;
  bool _droppedFromReconnect = false;

  @override
  bool build() {
    ref.onDispose(_cancelTimers);

    ref.listen<AsyncValue<WsConnectionState>>(
      wsConnectionStateProvider,
      (_, next) => _handleWsState(next.valueOrNull),
    );

    final initial = ref.read(wsConnectionStateProvider).valueOrNull;
    return initial == WsConnectionState.authenticated;
  }

  void _cancelTimers() {
    _offlineGraceTimer?.cancel();
    _offlineGraceTimer = null;
    _onlineConfirmTimer?.cancel();
    _onlineConfirmTimer = null;
  }

  void _handleWsState(WsConnectionState? wsState) {
    if (wsState == null) return;

    switch (wsState) {
      case WsConnectionState.authenticated:
        _offlineGraceTimer?.cancel();
        _offlineGraceTimer = null;
        if (state) return;
        if (!_droppedFromReconnect) {
          state = true;
          return;
        }
        _onlineConfirmTimer ??= Timer(const Duration(milliseconds: 1200), () {
          _onlineConfirmTimer = null;
          final latest = ref.read(wsConnectionStateProvider).valueOrNull;
          if (latest == WsConnectionState.authenticated) {
            _droppedFromReconnect = false;
            state = true;
          }
        });
      case WsConnectionState.disconnected:
        _cancelTimers();
        _droppedFromReconnect = false;
        if (state) state = false;
      case WsConnectionState.connecting:
      case WsConnectionState.reconnecting:
        _onlineConfirmTimer?.cancel();
        _onlineConfirmTimer = null;
        if (!state) {
          if (wsState == WsConnectionState.reconnecting) {
            _droppedFromReconnect = true;
          }
          return;
        }
        _offlineGraceTimer ??= Timer(const Duration(milliseconds: 2500), () {
          _offlineGraceTimer = null;
          final latest = ref.read(wsConnectionStateProvider).valueOrNull;
          if (latest != WsConnectionState.authenticated) {
            _droppedFromReconnect = true;
            state = false;
          }
        });
    }
  }
}

final wsStableLiveProvider =
    NotifierProvider.autoDispose<WsStableLiveNotifier, bool>(
      WsStableLiveNotifier.new,
    );

final serverConfigRepositoryProvider = Provider<ServerConfigRepository>((ref) {
  return RestServerConfigRepository(client: ref.watch(tbApiClientProvider));
});

/// Manages active ThingsBoard base URL, [SessionMode] (`live` vs `demo`), and server capabilities.
class ServerConfigController extends Notifier<ServerConfigState> {
  bool _initialized = false;

  @override
  ServerConfigState build() {
    return ServerConfigState(
      baseUrl: ThingsboardAppConstants.thingsBoardApiEndpoint,
    );
  }

  /// Loads persisted host/mode/theme/language preferences once on startup and probes public capabilities.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    final client = ref.read(tbApiClientProvider);
    final startGen = client.sessionGeneration;
    final prefs = ref.read(tbAppPreferencesProvider);
    final (baseUrl, mode, themeMode, savedLang, savedAdminDebugMode) = await (
      prefs.getServerBaseUrl(),
      prefs.getSessionMode(),
      prefs.getThemeMode(),
      prefs.getAppLanguage(),
      prefs.getAdminDebugMode(),
    ).wait;

    ref.read(themeModeProvider.notifier).setThemeMode(themeMode);
    if (savedLang != null && savedLang.isNotEmpty) {
      ref
          .read(appLanguageProvider.notifier)
          .setLanguage(AppLanguage.fromStorage(savedLang));
    }
    if (savedAdminDebugMode != null) {
      ref.read(adminDebugModeProvider.notifier).hydrate(savedAdminDebugMode);
    }

    // Do not overwrite session mode if login/demo/server switch already ran.
    if (startGen != client.sessionGeneration) return;

    final normalizedBaseUrl =
        normalizeServerUrl(baseUrl) ??
        ThingsboardAppConstants.thingsBoardApiEndpoint;
    if (client.baseUrl != normalizedBaseUrl) {
      client.switchBaseUrl(normalizedBaseUrl);
    }

    state = state.copyWith(
      baseUrl: normalizedBaseUrl,
      mode: mode,
      themeMode: themeMode,
      sessionGeneration: client.sessionGeneration,
    );

    if (mode == SessionMode.live) {
      await fetchPublicCapabilities();
    }
  }

  /// Fetches password policy, OAuth2 clients, and optional PE mobile metadata (graceful 404).
  Future<void> fetchPublicCapabilities() async {
    final client = ref.read(tbApiClientProvider);
    final gen = client.sessionGeneration;
    final repo = ref.read(serverConfigRepositoryProvider);
    final platform = resolveMobilePlatformName();
    const pkgName = 'org.thingsboard.pe.app';

    try {
      final results = await Future.wait([
        repo.fetchPasswordPolicy().catchError((_) => null),
        repo
            .fetchOAuth2Clients(pkgName: pkgName, platform: platform)
            .catchError((_) => const <OAuth2ClientModel>[]),
        repo
            .fetchMobileInfo(pkgName: pkgName, platform: platform)
            .catchError((_) => null),
      ]);

      if (gen != client.sessionGeneration) return;

      final policy = results[0] as UserPasswordPolicy?;
      final oauthClients = results[1] as List<OAuth2ClientModel>;
      final mobileInfo = results[2] as LoginMobileInfo?;

      state = state.copyWith(
        passwordPolicy: policy,
        oauthClients: oauthClients.isNotEmpty
            ? oauthClients
            : (mobileInfo?.oAuth2Clients ?? const <OAuth2ClientModel>[]),
        mobileInfo: mobileInfo,
        clearMobileInfo: mobileInfo == null,
      );
    } catch (_) {
      // Capability probing is strictly best-effort on login screen.
    }
  }

  /// Probes authenticated `/api/system/info` to cache server version.
  Future<void> probeServerVersion() async {
    final client = ref.read(tbApiClientProvider);
    final gen = client.sessionGeneration;
    final repo = ref.read(serverConfigRepositoryProvider);
    try {
      final version = await repo.fetchSystemVersion();
      if (gen != client.sessionGeneration) return;
      state = state.copyWith(
        serverVersion: version,
        clearServerVersion: version == null,
      );
    } catch (_) {
      // Optional capability check; ignore errors.
    }
  }

  /// Syncs [ServerConfigState.sessionGeneration] with [TbApiClient.sessionGeneration]
  /// (bumping if needed) so all session-scoped repositories and providers rebuild.
  void bumpSessionGeneration([int? generation]) {
    final target =
        generation ?? ref.read(tbApiClientProvider).sessionGeneration;
    final next = target > state.sessionGeneration
        ? target
        : state.sessionGeneration + 1;
    state = state.copyWith(sessionGeneration: next, clearServerVersion: true);
  }

  /// Atomically switches target host URL, clearing tokens, WS, and cached host state.
  Future<void> switchServerUrl(String newUrl) async {
    final normalized = normalizeServerUrl(newUrl);
    if (normalized == null) {
      throw const TbFailure(
        type: TbFailureType.validation,
        message: 'Server URL must use https://',
      );
    }
    final client = ref.read(tbApiClientProvider);
    final prefs = ref.read(tbAppPreferencesProvider);
    final storage = ref.read(tbStorageProvider);
    final ws = ref.read(telemetryWsServiceProvider);

    final newGen = client.resetSessionScope('Server URL switched');
    client.switchBaseUrl(normalized);
    await ws.resetSession();
    await storage.clearAuthCredentials();
    await prefs.setServerBaseUrl(normalized);
    await prefs.setSessionMode(SessionMode.live);

    state = state.copyWith(
      baseUrl: normalized,
      mode: SessionMode.live,
      oauthClients: const [],
      clearMobileInfo: true,
      clearServerVersion: true,
      sessionGeneration: client.sessionGeneration,
    );

    if (newGen <= client.sessionGeneration) {
      await ref.read(authProvider.notifier).handleSessionInvalidated();
      await fetchPublicCapabilities();
    }
  }

  /// Atomically switches between [SessionMode.live] and [SessionMode.demo].
  Future<void> setSessionMode(
    SessionMode mode, {
    bool invalidateAuth = true,
  }) async {
    final client = ref.read(tbApiClientProvider);
    final prefs = ref.read(tbAppPreferencesProvider);
    final storage = ref.read(tbStorageProvider);
    final ws = ref.read(telemetryWsServiceProvider);

    final gen = client.resetSessionScope('SessionMode changed to ${mode.name}');
    await ws.resetSession();
    if (mode == SessionMode.demo) {
      await storage.clearAuthCredentials();
    }
    await prefs.setSessionMode(mode);

    state = state.copyWith(
      mode: mode,
      clearServerVersion: true,
      sessionGeneration: gen,
    );

    if (invalidateAuth) {
      await ref.read(authProvider.notifier).handleSessionInvalidated();
    }
  }

  static const Set<String> _debugLocalHosts = {
    'localhost',
    '127.0.0.1',
    '10.0.2.2',
  };

  /// Validates and normalizes a ThingsBoard server URL.
  ///
  /// Requires `https://` in release builds; in debug/profile builds, cleartext
  /// `http://` is permitted only for loopback/emulator hosts (`localhost`,
  /// `127.0.0.1`, `10.0.2.2`). Returns `null` when invalid or disallowed.
  static String? normalizeServerUrl(
    String raw, {
    bool allowDebugLocalHttp = !kReleaseMode,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return ThingsboardAppConstants.thingsBoardApiEndpoint;
    }
    final candidate = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'http') {
      if (!allowDebugLocalHttp ||
          !_debugLocalHosts.contains(uri.host.toLowerCase())) {
        return null;
      }
    } else if (scheme != 'https') {
      return null;
    }
    return candidate.endsWith('/') ? candidate : '$candidate/';
  }
}

final serverConfigProvider =
    NotifierProvider<ServerConfigController, ServerConfigState>(
      ServerConfigController.new,
    );

/// Controls device-debug mode enabling `/dashboard` API routes for Admin users.
/// Defaults to `kDebugMode` so debug/test builds allow admin inspection while
/// release builds disable `/dashboard` routes unless explicitly enabled by an admin.
class AdminDebugModeNotifier extends Notifier<bool> {
  @override
  bool build() => kDebugMode;

  void hydrate(bool enabled) {
    state = enabled;
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await ref.read(tbAppPreferencesProvider).setAdminDebugMode(enabled);
  }
}

final adminDebugModeProvider = NotifierProvider<AdminDebugModeNotifier, bool>(
  AdminDebugModeNotifier.new,
);

/// True only when the authenticated user has admin authority (`SYS_ADMIN` or
/// `TENANT_ADMIN`) AND device debug mode ([adminDebugModeProvider]) is active.
final canAccessAdminDebugDashboardsProvider = Provider<bool>((ref) {
  final auth = ref.watch(authProvider).valueOrNull;
  final debugEnabled = ref.watch(adminDebugModeProvider);
  if (!debugEnabled) return false;
  return auth is AuthAuthenticated && auth.session.authority.isAdmin;
});
