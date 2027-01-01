import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/constants/app_constants.dart';
import 'core/startup/start_up.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_mode_provider.dart';
import 'core/theme/vistar_theme_sync.dart';
import 'core/routes/app_router.dart';
import 'core/telemetry/telemetry.dart';
import 'core/widgets/vistar/vistar_loaders.dart';
import 'data/repositories/local_storage_repository.dart';

void main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  binding.deferFirstFrame();

  // Usage analytics: off unless the build carries ET_APP_ID + ET_WRITE_KEY
  // (lib/core/telemetry/telemetry.dart). Never blocks or breaks start-up.
  await Telemetry.init();

  // Await shared preferences to prevent provider lookup errors
  final sharedPrefs = await SharedPreferences.getInstance();

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(
        AsyncValue.data(sharedPrefs),
      ),
    ],
  );
  await restoreSession(container);

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const ProductionMonitoringApp(),
    ),
  );
  // Building the first screen is what asks for its fonts.
  binding.addPostFrameCallback(
    (_) => showWhen(binding, GoogleFonts.pendingFonts()),
  );
}

class ProductionMonitoringApp extends ConsumerWidget {
  const ProductionMonitoringApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    // Light unless the user explicitly chose dark.
    final brightness = themeMode == ThemeMode.dark
        ? Brightness.dark
        : Brightness.light;

    return VistarThemeSync(
      brightness: brightness,
      child: MaterialApp.router(
        title: 'Vistar Pulse',
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: brightness == Brightness.dark
            ? ThemeMode.dark
            : ThemeMode.light,
        // Token-driven widgets switch instantly; animating only the
        // Material half would show a 200ms mix of both palettes.
        themeAnimationDuration: Duration.zero,
        routerConfig: router,
        debugShowCheckedModeBanner: false,
        builder: (context, child) {
          final page = VistarRouteLoaderOverlay(
            child: child ?? const SizedBox.shrink(),
          );
          // Nobody should take a test for the real thing, or the other way
          // round.
          return AppConstants.isProduction
              ? page
              : Banner(
                  message: 'TEST',
                  location: BannerLocation.topEnd,
                  child: page,
                );
        },
      ),
    );
  }
}
