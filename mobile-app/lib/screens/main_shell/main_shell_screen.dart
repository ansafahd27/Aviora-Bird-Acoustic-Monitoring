import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../providers/base_station_provider.dart';
import '../../providers/device_provider.dart';
import '../../providers/member_provider.dart';
import '../../providers/session_provider.dart';
import '../devices/devices_screen.dart';
import '../home/home_dashboard_screen.dart';
import '../profile/profile_screen.dart';
import '../recordings/recordings_screen.dart';

class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key});

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  int _currentIndex = 0;
  String? _syncedOrgId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = context.watch<SessionProvider>().session;
    if (session != null && session.organizationId != _syncedOrgId) {
      _syncedOrgId = session.organizationId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<DeviceProvider>().setOrganization(_syncedOrgId!);
        context.read<BaseStationProvider>().setOrganization(_syncedOrgId!);
        context.read<MemberProvider>().setOrganization(_syncedOrgId!);
      });
    }
  }

  void _onTabTapped(int index) {
    setState(() {
      _currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeDashboardScreen(onNavigateToTab: _onTabTapped),
      const DevicesScreen(),
      const RecordingsScreen(),
      const ProfileScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: _onTabTapped,
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.primarySoft,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard, color: AppColors.primary),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.devices_outlined),
            selectedIcon: Icon(Icons.devices, color: AppColors.primary),
            label: 'Devices',
          ),
          NavigationDestination(
            icon: Icon(Icons.audio_file_outlined),
            selectedIcon: Icon(Icons.audio_file, color: AppColors.primary),
            label: 'Recordings',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: AppColors.primary),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
