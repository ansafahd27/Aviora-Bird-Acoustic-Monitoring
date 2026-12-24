import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'features/base_provisioning/providers/base_provisioning_provider.dart';
import 'providers/audio_playback_provider.dart';
import 'providers/base_station_provider.dart';
import 'providers/device_provider.dart';
import 'providers/duty_cycle_provider.dart';
import 'providers/member_provider.dart';
import 'providers/recordings_provider.dart';
import 'providers/session_provider.dart';
import 'screens/auth/login_screen.dart';
import 'screens/main_shell/main_shell_screen.dart';
import 'services/api/firebase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await FirebaseService.instance.initialize();
  } catch (e) {
    debugPrint('Firebase initialization warning: $e');
  }
  runApp(const BirdMonitoringApp());
}

class BirdMonitoringApp extends StatelessWidget {
  const BirdMonitoringApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => SessionProvider()..initialize()),
        ChangeNotifierProvider(create: (_) => DeviceProvider()),
        ChangeNotifierProvider(create: (_) => BaseStationProvider()),
        ChangeNotifierProvider(create: (_) => MemberProvider()),
        ChangeNotifierProvider(create: (_) => DutyCycleProvider()),
        ChangeNotifierProvider(create: (_) => AudioPlaybackProvider()),
        ChangeNotifierProvider(create: (_) => RecordingsProvider()),
        ChangeNotifierProvider(create: (_) => BaseProvisioningProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Aviora - Acoustic Monitoring',
        theme: AppTheme.light,
        home: const _AuthGate(),
        builder: (context, child) {
          if (!AppConfig.useMockBle) return child!;
          return Banner(
            message: 'MOCK BLE',
            location: BannerLocation.topEnd,
            color: Colors.orange.shade800,
            child: child!,
          );
        },
      ),
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    final sessionProvider = context.watch<SessionProvider>();

    if (sessionProvider.isInitializing) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (!sessionProvider.isAuthenticated) {
      return const LoginScreen();
    }

    return const MainShellScreen();
  }
}
