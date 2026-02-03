import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:alarm/alarm.dart';
import 'package:permission_handler/permission_handler.dart';
import 'services/reminder_service.dart';
import 'services/notification_service.dart';
import 'services/background_service.dart';
import 'services/settings_service.dart';
import 'services/xtts_service.dart';
import 'screens/reminder_overlay_screen.dart';
import 'screens/reminder_overlay_widget.dart';
import 'screens/splash_screen.dart';
import 'services/localization_service.dart';
import 'theme/app_theme.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

// Overlay Entry Point
@pragma("vm:entry-point")
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ReminderOverlayWidget(),
    ),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: ".env");
  
  // Initialize Stripe
  Stripe.publishableKey = dotenv.env['STRIPE_PUBLISHABLE_KEY'] ?? '';

  await ReminderService().init();
  
  if (!kIsWeb) {
    await NotificationService().init();
  }
  
  // Background service is only supported on mobile
  if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS)) {
    await initializeBackgroundService();
  }
  
  await SettingsService().init(); // Init settings
  await XTTSService().init(); // Initialize XTTS voice service
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  @override
  void initState() {
    super.initState();
    // Check permissions on startup
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!kIsWeb) {
        ReminderService().requestPermissions();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: SettingsService().themeMode,
      builder: (context, themeMode, _) {
        return ValueListenableBuilder<double>(
          valueListenable: SettingsService().textScale,
          builder: (context, textScale, _) {
            return ValueListenableBuilder<Locale>(
              valueListenable: SettingsService().locale,
              builder: (context, locale, _) {
                return MaterialApp(
                  navigatorKey: navigatorKey,
                  title: 'ChatBot AI',
                  debugShowCheckedModeBanner: false,
                  themeMode: themeMode,
                  locale: locale,
                  localizationsDelegates: [
                    AppLocalizationsDelegate(locale),
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  supportedLocales: const [
                    Locale('en'),
                    Locale('es'),
                    Locale('fr'),
                    Locale('hi'),
                    Locale('de'),
                    Locale('ta'),
                  ],
                  theme: AppTheme.lightTheme,
                  darkTheme: AppTheme.darkTheme,
                  builder: (context, child) {
                    return MediaQuery(
                      data: MediaQuery.of(context).copyWith(textScaleFactor: textScale),
                      child: child!,
                    );
                  },
                  home: const SplashScreen(),
                );
              },
            );
          },
        );
      },
    );
  }
}
