import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/activity_event.dart';
import '../../providers/base_station_provider.dart';
import '../../providers/device_provider.dart';
import '../ble_add_aru/ble_add_aru_screen.dart';
import '../duty_cycle/duty_cycle_screen.dart';
import '../recordings/recordings_screen.dart';
import '../devices/devices_screen.dart';

class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({super.key, this.onNavigateToTab});

  final ValueChanged<int>? onNavigateToTab;

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<DeviceProvider>().refreshDevices();
        context.read<BaseStationProvider>().loadBaseStations();
      }
    });
  }

  Future<void> _refresh() async {
    await context.read<DeviceProvider>().refreshDevices();
    if (mounted) {
      await context.read<BaseStationProvider>().loadBaseStations();
    }
  }

  @override
  Widget build(BuildContext context) {
    final devProvider = context.watch<DeviceProvider>();
    final bsProvider = context.watch<BaseStationProvider>();

    final devices = devProvider.devices;
    final baseStations = bsProvider.baseStations;

    final totalBaseStations = baseStations.length;
    final totalArus = devices.length;
    final onlineArus = devices.where((d) => d.isOnline).length;
    final offlineArus = totalArus - onlineArus;

    final recentActivities = <ActivityEvent>[];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(
                Icons.nature_people,
                color: AppColors.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            const Text(
              'Aviora Monitoring',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh Telemetry',
            onPressed: _refresh,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            // A. Overview Metric Cards Grid
            _buildOverviewGrid(
              totalBaseStations: totalBaseStations,
              totalArus: totalArus,
              onlineArus: onlineArus,
              offlineArus: offlineArus,
            ),
            const SizedBox(height: AppSpacing.lg),

            // C. Quick Actions
            _buildQuickActions(),
            const SizedBox(height: AppSpacing.lg),

            // B. Device Activity (Recently Active ARUs)
            _buildDeviceActivitySection(devices),
            const SizedBox(height: AppSpacing.lg),

            // D. Recent Activity Feed
            _buildRecentActivitySection(recentActivities),
          ],
        ),
      ),
    );
  }

  // --- A. Overview Cards Grid ---
  Widget _buildOverviewGrid({
    required int totalBaseStations,
    required int totalArus,
    required int onlineArus,
    required int offlineArus,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'System Overview',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'Base Stations',
                value: '$totalBaseStations',
                subtitle: 'Gateways active',
                icon: Icons.cell_tower,
                accentColor: AppColors.accent,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _buildMetricCard(
                title: 'Total ARUs',
                value: '$totalArus',
                subtitle: 'Deployed nodes',
                icon: Icons.sensors,
                accentColor: AppColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'Online ARUs',
                value: '$onlineArus',
                subtitle: 'Telemetry active',
                icon: Icons.check_circle_outline,
                accentColor: AppColors.success,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _buildMetricCard(
                title: 'Offline ARUs',
                value: '$offlineArus',
                subtitle: 'Requires inspection',
                icon: Icons.error_outline,
                accentColor: AppColors.danger,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              CircleAvatar(
                radius: 14,
                backgroundColor: accentColor.withValues(alpha: 0.12),
                child: Icon(icon, size: 16, color: accentColor),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  // --- C. Quick Actions ---
  Widget _buildQuickActions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Quick Actions',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: _buildQuickActionButton(
                label: 'Add ARU',
                icon: Icons.add_circle_outline,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const BleAddAruScreen()),
                  );
                },
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: _buildQuickActionButton(
                label: 'Base Station',
                icon: Icons.cell_tower,
                onTap: () {
                  if (widget.onNavigateToTab != null) {
                    widget.onNavigateToTab!(1); // Go to Devices
                  }
                },
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: _buildQuickActionButton(
                label: 'Recordings',
                icon: Icons.folder_open,
                onTap: () {
                  if (widget.onNavigateToTab != null) {
                    widget.onNavigateToTab!(2); // Go to Recordings
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const RecordingsScreen(),
                      ),
                    );
                  }
                },
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: _buildQuickActionButton(
                label: 'Schedules',
                icon: Icons.schedule,
                onTap: () {
                  final dev =
                      context.read<DeviceProvider>().selectedDevice ??
                      (context.read<DeviceProvider>().devices.isNotEmpty
                          ? context.read<DeviceProvider>().devices.first
                          : null);
                  if (dev != null) {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DutyCycleScreen(aruId: dev.id),
                      ),
                    );
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildQuickActionButton({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Icon(icon, color: AppColors.primary, size: 22),
            const SizedBox(height: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  // --- B. Device Activity ---
  Widget _buildDeviceActivitySection(List dynamicDevices) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Active Monitoring Nodes',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            TextButton(
              onPressed: () {
                if (widget.onNavigateToTab != null) {
                  widget.onNavigateToTab!(1);
                }
              },
              child: const Text('View All'),
            ),
          ],
        ),
        ...dynamicDevices.take(3).map((dev) {
          final isOnline = dev.isOnline;
          return Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.xs),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.border),
            ),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: isOnline
                    ? AppColors.successSoft
                    : AppColors.surfaceAlt,
                child: Icon(
                  Icons.sensors,
                  color: isOnline ? AppColors.success : AppColors.textMuted,
                  size: 20,
                ),
              ),
              title: Text(
                dev.name,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              subtitle: Text(
                '${dev.id} · Gateway: ${dev.baseStationName ?? (dev.baseStationId != null ? "Base ${dev.baseStationId}" : "Unassigned")} · ${dev.status.lastHeartbeat != null || dev.status.lastSync != null ? Formatters.relative(dev.status.lastHeartbeat ?? dev.status.lastSync) : "Never connected"}',
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isOnline
                      ? AppColors.successSoft
                      : AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  isOnline ? 'ONLINE' : 'OFFLINE',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isOnline ? AppColors.success : AppColors.danger,
                  ),
                ),
              ),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AruDetailTabsScreen(device: dev),
                  ),
                );
              },
            ),
          );
        }),
      ],
    );
  }

  // --- D. Recent Activity ---
  Widget _buildRecentActivitySection(List<ActivityEvent> events) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Recent Activity & Events',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        ...events.take(4).map((event) {
          return Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.xs),
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CircleAvatar(
                  radius: 14,
                  backgroundColor: AppColors.primarySoft,
                  child: Icon(
                    Icons.notifications_none,
                    size: 16,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        event.message,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${event.deviceName ?? event.deviceId} · ${Formatters.relative(event.timestamp)}',
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}
