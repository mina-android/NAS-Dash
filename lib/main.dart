import 'dart:ui';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workmanager/workmanager.dart';
import 'app_shell.dart';
import 'core/network/truenas_rpc_client.dart';
import 'core/services/background_alert_worker.dart';
import 'core/services/notification_service.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Setup global error handlers to prevent silent black screen crashes.
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}');
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('Uncaught Platform error: $error\n$stack');
    return true;
  };

  // Safe, theme-neutral fallback widget for render exceptions.
  ErrorWidget.builder = (FlutterErrorDetails errorDetails) {
    final brightness = PlatformDispatcher.instance.platformBrightness;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF4F5D75),
      brightness: brightness,
    );

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: colorScheme.surface,
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 48,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Something went wrong',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    errorDetails.exceptionAsString(),
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  };

  // Asynchronously initialize background services without blocking UI startup.
  _initBackgroundServices();

  runApp(
    const ProviderScope(
      child: NasDashApp(),
    ),
  );
}

Future<void> _initBackgroundServices() async {
  try {
    await NotificationService.instance.initialize();
  } catch (e) {
    debugPrint('Background NotificationService init error: $e');
  }

  try {
    await Workmanager().initialize(callbackDispatcher);
    await Workmanager().registerPeriodicTask(
      kAlertCheckPeriodicTask,
      'alertCheckPeriodicTask',
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(
        networkType: NetworkType.connected,
        requiresBatteryNotLow: true,
      ),
    );
  } catch (e) {
    debugPrint('Background Workmanager init error: $e');
  }
}

class NasDashApp extends ConsumerWidget {
  const NasDashApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Eagerly maintain encrypted JSON-RPC 2.0 WebSocket client for foreground alerts/telemetry.
    ref.watch(truenasRpcClientProvider);
    final themeSettings = ref.watch(themeSettingsProvider);

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        final lightScheme = themeSettings.useDynamicColors ? lightDynamic : null;
        final darkScheme = themeSettings.useDynamicColors ? darkDynamic : null;

        return MaterialApp(
          title: 'NAS Dash',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme(lightScheme),
          darkTheme: AppTheme.darkTheme(darkScheme),
          themeMode: themeSettings.themeMode,
          home: const AppShell(),
        );
      },
    );
  }
}
