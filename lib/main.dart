import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme_utils.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_network_inspector.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/perf/frame_probe.dart';
import 'package:toastification/toastification.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  startFrameProbe();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);
  runApp(const ProviderScope(child: ThingsboardDemoCloudApp()));
}

class ThingsboardDemoCloudApp extends ConsumerStatefulWidget {
  const ThingsboardDemoCloudApp({super.key});

  @override
  ConsumerState<ThingsboardDemoCloudApp> createState() =>
      _ThingsboardDemoCloudAppState();
}

class _ThingsboardDemoCloudAppState
    extends ConsumerState<ThingsboardDemoCloudApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    unawaited(
      ref.read(telemetryWsServiceProvider).handleAppLifecycleState(state),
    );
  }

  @override
  Widget build(BuildContext context) {
    TbNetworkLog.registerSink((entry) {
      if (context.mounted) {
        ref.read(tbNetworkLogProvider.notifier).record(entry);
      }
    });
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final appLanguage = ref.watch(appLanguageProvider);

    return ToastificationWrapper(
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        title: 'ThingsBoard PE',
        locale: appLanguage.locale,
        supportedLocales: TbStrings.supportedLocales,
        localizationsDelegates: const [
          TbStrings.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        themeMode: themeMode,
        theme: tbLightTheme(),
        darkTheme: tbDarkTheme(),
        routerConfig: router,
      ),
    );
  }
}
