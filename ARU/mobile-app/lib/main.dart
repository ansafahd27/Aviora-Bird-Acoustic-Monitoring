import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'providers/device_provider.dart';
import 'screens/home/home_dashboard_screen.dart';

void main() {
  runApp(const BirdMonitoringApp());
}

class BirdMonitoringApp extends StatelessWidget {
  const BirdMonitoringApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => DeviceProvider(),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Bird Acoustic Monitoring',
        theme: AppTheme.light,
        home: const HomeDashboardScreen(),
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
