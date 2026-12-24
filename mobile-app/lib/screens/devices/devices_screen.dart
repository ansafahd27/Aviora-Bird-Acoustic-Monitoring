import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/permissions/app_permissions.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/aru_configuration.dart';
import '../../models/aru_device.dart';
import '../../models/base_station.dart';
import '../../providers/base_station_provider.dart';
import '../../providers/device_provider.dart';
import '../../providers/session_provider.dart';
import '../../services/ble/aru_ble_nus_client.dart';
import '../../features/base_provisioning/screens/base_discovery_screen.dart';
import '../audio_playback/audio_playback_control_screen.dart';
import '../ble_add_aru/ble_add_aru_screen.dart';
import '../ble_config/local_ble_config_screen.dart';
import '../ble_scan/ble_scan_screen.dart';
import '../aru_configuration/aru_configuration_screen.dart';
import '../recordings/aru_sd_card_browser_screen.dart';
import '../../widgets/aru_ble_playback_test_card.dart';
import 'base_station_detail_screen.dart';
import 'change_aru_password_dialog.dart';
import 'device_map_tab.dart';

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<DeviceProvider>().refreshDevices();
        context.read<BaseStationProvider>().loadBaseStations();
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Device Management'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: _tabController.index == 1
                ? 'Provision & Add Base'
                : 'Provision & Add ARU',
            onPressed: () {
              if (_tabController.index == 1) {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const BaseDiscoveryScreen(),
                  ),
                );
              } else {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const BleAddAruScreen()),
                );
              }
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.primary,
          tabs: const [
            Tab(text: 'ARU Nodes', icon: Icon(Icons.sensors)),
            Tab(text: 'Base Stations', icon: Icon(Icons.cell_tower)),
            Tab(text: 'Map', icon: Icon(Icons.map_outlined)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildArusTab(),
          _buildBaseStationsTab(),
          const DeviceMapTab(),
        ],
      ),
    );
  }

  Widget _buildArusTab() {
    final provider = context.watch<DeviceProvider>();
    final devices = provider.devices;

    if (provider.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (devices.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.sensors_off, size: 48, color: AppColors.textMuted),
            const SizedBox(height: AppSpacing.sm),
            const Text('No ARU devices registered'),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const BleAddAruScreen()),
                );
              },
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text(
                'Add ARU',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        await provider.refreshDevices();
        for (final device in provider.devices) {
          await provider.refreshDeviceStatus(device.id);
        }
      },
      child: ListView.builder(
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: devices.length,
        itemBuilder: (context, index) {
          final device = devices[index];
          final isOnline = device.isOnline;
          final identityLabel = device.isCloudConnected
              ? 'Assigned ARU ID: ${device.id}'
              : 'Unregistered BLE device: ${device.bleRemoteId ?? 'connected'}';

          return Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.border),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              leading: CircleAvatar(
                backgroundColor: isOnline
                    ? AppColors.successSoft
                    : AppColors.surfaceAlt,
                child: Icon(
                  Icons.sensors,
                  color: isOnline ? AppColors.success : AppColors.textMuted,
                ),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    device.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  if (device.isBleConnected || device.isDemo)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (device.isBleConnected)
                            _buildDeviceBadge(
                              icon: Icons.bluetooth_connected,
                              label: 'BLE',
                              color: AppColors.primary,
                              background: AppColors.primarySoft,
                            ),
                          if (device.isDemo)
                            _buildDeviceBadge(
                              label: 'DEMO',
                              color: AppColors.demo,
                              background: AppColors.demoSoft,
                            ),
                        ],
                      ),
                    ),
                ],
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  Text(
                    '$identityLabel · Gateway: ${device.baseStationName ?? (device.baseStationId != null ? "Base ${device.baseStationId}" : "Unassigned")}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.battery_std,
                        size: 14,
                        color: (device.status.batteryPercent ?? 100) < 20
                            ? AppColors.danger
                            : AppColors.success,
                      ),
                      Text(
                        device.status.batteryPercent != null
                            ? ' ${device.status.batteryPercent}%  ·  '
                            : ' Not reported  ·  ',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const Icon(
                        Icons.sd_storage,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                      Text(
                        device.status.storagePercent != null
                            ? ' ${device.status.storagePercent}% SD  ·  '
                            : ' No data available  ·  ',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Icon(
                        Icons.cloud_queue,
                        size: 13,
                        color: device.isOnline
                            ? AppColors.success
                            : AppColors.textMuted,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          device.status.lastSeen != null
                              ? 'Firebase: ${Formatters.relative(device.status.lastSeen)}'
                              : 'No Firebase report',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.edit_outlined,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                    tooltip: 'Edit ARU',
                    onPressed: () => showEditAruDialog(context, device),
                  ),
                  const Icon(Icons.chevron_right, color: AppColors.textMuted),
                ],
              ),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AruDetailTabsScreen(device: device),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _buildDeviceBadge({
    required String label,
    required Color color,
    required Color background,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBaseStationsTab() {
    final provider = context.watch<BaseStationProvider>();
    final baseStations = provider.baseStations;
    final session = context.watch<SessionProvider>().session;
    final canManage = AppPermissions.canManageBaseStation(session);

    if (provider.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (baseStations.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.cell_tower, size: 48, color: AppColors.textMuted),
            const SizedBox(height: AppSpacing.sm),
            const Text('No Base Stations registered in this organization'),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const BaseDiscoveryScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text(
                'Add Base Station',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(AppSpacing.md),
      itemCount: baseStations.length,
      itemBuilder: (context, index) {
        final bs = baseStations[index];
        final sdFreePercent = bs.sdFreePercent;

        return Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.border),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => BaseStationDetailScreen(baseStation: bs),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: bs.isOnline
                            ? AppColors.successSoft
                            : AppColors.surfaceAlt,
                        child: Icon(
                          Icons.cell_tower,
                          color: bs.isOnline
                              ? AppColors.success
                              : AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              bs.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              'ID: ${bs.id} · ${bs.location ?? "Gateway Unit"}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: bs.isOnline
                              ? AppColors.successSoft
                              : AppColors.dangerSoft,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Text(
                          bs.isOnline ? 'ONLINE' : 'OFFLINE',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: bs.isOnline
                                ? AppColors.success
                                : AppColors.danger,
                          ),
                        ),
                      ),
                      if (canManage)
                        IconButton(
                          icon: const Icon(
                            Icons.edit_outlined,
                            size: 20,
                            color: AppColors.textSecondary,
                          ),
                          tooltip: 'Edit Base Station',
                          onPressed: () =>
                              _showEditBaseStationDialog(context, bs),
                        ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.chevron_right,
                        color: AppColors.textMuted,
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Connected ARUs: ${bs.connectedAruCount} / ${bs.totalAruCount}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Last Heartbeat: ${bs.lastCommunication != null ? Formatters.relative(bs.lastCommunication) : "Never connected"}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Battery: ${bs.batteryPercent != null ? '${bs.batteryPercent}%' : '--'}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                      Text(
                        'SD Free: ${sdFreePercent == null
                            ? '--'
                            : sdFreePercent < 0
                            ? 'No SD'
                            : '$sdFreePercent% free'}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static void showEditAruDialog(BuildContext context, AruDevice device) {
    final nameController = TextEditingController(text: device.name);
    String? selectedBaseId = device.baseStationId;
    final formKey = GlobalKey<FormState>();
    bool isSaving = false;
    bool cloudCleanupPending = context
        .read<DeviceProvider>()
        .isAruCloudCleanupPending(device.id);

    final bases = context.read<BaseStationProvider>().baseStations;
    final session = context.read<SessionProvider>().session;
    final canDelete = AppPermissions.canManageBaseStation(session);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.sensors, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text('Edit ${device.id}')),
            ],
          ),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Assigned ARU ID: ${device.isCloudConnected ? device.id : 'Not assigned'}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Factory hardware UID: ${device.hardwareUid ?? 'Not available'}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextFormField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Device Name *',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Name required'
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const Text(
                    'Assigned Gateway / Base Station',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  DropdownButtonFormField<String?>(
                    initialValue:
                        (selectedBaseId != null &&
                            bases.any((b) => b.id == selectedBaseId))
                        ? selectedBaseId
                        : null,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Unassigned (Standalone BLE only)'),
                      ),
                      ...bases.map(
                        (b) => DropdownMenuItem<String?>(
                          value: b.id,
                          child: Text('${b.name} (${b.id})'),
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      setDialogState(() => selectedBaseId = val);
                    },
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Changing the ARU name or Base Station requires an authenticated BLE connection. Base Station radio details must be synced to Firebase.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (canDelete)
              TextButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        final confirm = await showDialog<bool>(
                          context: ctx,
                          builder: (c) => AlertDialog(
                            title: const Text('Unregister ARU?'),
                            content: Text(
                              cloudCleanupPending
                                  ? 'The ARU identity was reset, but Firebase cleanup is still pending. Retry cloud cleanup for ${device.name} (${device.id})?'
                                  : 'Are you sure you want to reset the identity and unregister ${device.name} (${device.id})?\n\n'
                                        'An authenticated BLE connection is required. Audio settings and the BLE password will be retained.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c, false),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.danger,
                                ),
                                onPressed: () => Navigator.pop(c, true),
                                child: Text(
                                  cloudCleanupPending
                                      ? 'Retry Cleanup'
                                      : 'Unregister',
                                ),
                              ),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          if (!context.mounted) return;
                          final devProvider = context.read<DeviceProvider>();
                          setDialogState(() => isSaving = true);
                          try {
                            await devProvider.unregisterAru(device.id);
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Unregistered ${device.id}'),
                                ),
                              );
                            }
                          } catch (e) {
                            setDialogState(() {
                              isSaving = false;
                              cloudCleanupPending =
                                  e is AruCloudCleanupPendingException;
                            });
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    e is AruCloudCleanupPendingException
                                        ? 'ARU reset succeeded, but cloud cleanup is pending. Tap Retry Cleanup to try again. ($e)'
                                        : 'Failed: $e',
                                  ),
                                ),
                              );
                            }
                          }
                        }
                      },
                child: Text(
                  cloudCleanupPending ? 'Retry Cleanup' : 'Unregister',
                  style: TextStyle(color: AppColors.danger),
                ),
              ),
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() => isSaving = true);
                      try {
                        final selectedBase = selectedBaseId == null
                            ? null
                            : context.read<BaseStationProvider>().getById(
                                selectedBaseId!,
                              );
                        await context.read<DeviceProvider>().updateAruDetails(
                          deviceId: device.id,
                          newName: nameController.text.trim(),
                          baseId: selectedBaseId,
                          baseStation: selectedBase,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('ARU updated successfully'),
                            ),
                          );
                        }
                      } catch (e) {
                        setDialogState(() => isSaving = false);
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text('Failed to update: $e')),
                          );
                        }
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditBaseStationDialog(BuildContext context, BaseStation bs) {
    final nameController = TextEditingController(text: bs.name);
    final locationController = TextEditingController(text: bs.location ?? '');
    final formKey = GlobalKey<FormState>();
    bool isSaving = false;

    final session = context.read<SessionProvider>().session;
    final canDelete = AppPermissions.canManageBaseStation(session);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.cell_tower, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text('Edit ${bs.id}')),
            ],
          ),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Permanent Base Station ID: ${bs.id}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextFormField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Display Name *',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Name required'
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextFormField(
                    controller: locationController,
                    decoration: const InputDecoration(
                      labelText: 'Location / Deployment Site',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (canDelete)
              TextButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        final confirm = await showDialog<bool>(
                          context: ctx,
                          builder: (c) => AlertDialog(
                            title: const Text('Delete Base Station?'),
                            content: Text(
                              'Are you sure you want to delete ${bs.name} (${bs.id})?\n\n'
                              'Any assigned ARUs will lose their gateway routing. The Base Station will be given 35 seconds to reset before its Firebase record is removed.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c, false),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.danger,
                                ),
                                onPressed: () => Navigator.pop(c, true),
                                child: const Text('Delete'),
                              ),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          if (!context.mounted) return;
                          final bsProvider = context
                              .read<BaseStationProvider>();
                          setDialogState(() => isSaving = true);
                          try {
                            await bsProvider.deleteBaseStation(bs.id);
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Deleted Base Station ${bs.id}',
                                  ),
                                ),
                              );
                            }
                          } catch (e) {
                            setDialogState(() => isSaving = false);
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(content: Text('Failed: $e')),
                              );
                            }
                          }
                        }
                      },
                child: const Text(
                  'Delete',
                  style: TextStyle(color: AppColors.danger),
                ),
              ),
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() => isSaving = true);
                      try {
                        await context
                            .read<BaseStationProvider>()
                            .updateBaseStation(
                              baseId: bs.id,
                              displayName: nameController.text.trim(),
                              location: locationController.text.trim().isEmpty
                                  ? null
                                  : locationController.text.trim(),
                            );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Base Station updated successfully',
                              ),
                            ),
                          );
                        }
                      } catch (e) {
                        setDialogState(() => isSaving = false);
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text('Failed to update: $e')),
                          );
                        }
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 4-Tab Dedicated ARU Detail Screen:
/// 1. Overview
/// 2. Configuration
/// 3. Audio Control
/// 4. Operating Windows
class AruDetailTabsScreen extends StatefulWidget {
  const AruDetailTabsScreen({super.key, required this.device});

  final AruDevice device;

  @override
  State<AruDetailTabsScreen> createState() => _AruDetailTabsScreenState();
}

class _AruDetailTabsScreenState extends State<AruDetailTabsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<DeviceProvider>().refreshDeviceStatus(widget.device.id);
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final devices = context.watch<DeviceProvider>().devices;
    final dev = devices.cast<AruDevice?>().firstWhere(
      (device) => device?.id == widget.device.id,
      orElse: () => widget.device,
    )!;

    final session = context.watch<SessionProvider>().session;
    final canDelete = AppPermissions.canManageBaseStation(session);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(dev.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit ARU Details',
            onPressed: () =>
                _DevicesScreenState.showEditAruDialog(context, dev),
          ),
          if (canDelete)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: AppColors.danger),
              tooltip: 'Unregister ARU',
              onPressed: () async {
                final deviceProvider = context.read<DeviceProvider>();
                final cleanupPending = deviceProvider.isAruCloudCleanupPending(
                  dev.id,
                );
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Unregister ARU?'),
                    content: Text(
                      cleanupPending
                          ? 'The ARU identity was reset, but Firebase cleanup is still pending. Retry cloud cleanup for ${dev.name} (${dev.id})?'
                          : 'Are you sure you want to reset the identity and unregister ${dev.name} (${dev.id})?\n\n'
                                'An authenticated BLE connection is required. Audio settings and the BLE password will be retained.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.danger,
                        ),
                        onPressed: () => Navigator.pop(c, true),
                        child: Text(
                          cleanupPending ? 'Retry Cleanup' : 'Unregister',
                        ),
                      ),
                    ],
                  ),
                );
                if (confirm == true && context.mounted) {
                  try {
                    await deviceProvider.unregisterAru(dev.id);
                    if (context.mounted) {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Unregistered ${dev.id}')),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            e is AruCloudCleanupPendingException
                                ? 'ARU reset succeeded, but cloud cleanup is pending. Tap Unregister to retry. ($e)'
                                : 'Failed: $e',
                          ),
                        ),
                      );
                    }
                  }
                }
              },
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.primary,
          isScrollable: false,
          tabs: const [
            Tab(text: 'Overview', icon: Icon(Icons.dashboard_outlined)),
            Tab(text: 'Configuration', icon: Icon(Icons.settings_outlined)),
            Tab(text: 'Audio', icon: Icon(Icons.volume_up_outlined)),
            Tab(text: 'ARU Info', icon: Icon(Icons.info_outline)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildOverviewTab(dev),
          AruConfigurationScreen(device: dev, embedded: true),
          AudioPlaybackControlScreen(aruId: dev.id, embedded: true),
          _buildAruInfoTab(dev),
        ],
      ),
    );
  }

  Widget _buildAruInfoTab(AruDevice dev) {
    final ble = dev.localBleStatus;
    final status = dev.status;
    final fbConfig = dev.lastConfiguration != null
        ? AruConfiguration.fromJson(dev.lastConfiguration)
        : null;
    final hasLiveBleStatus = dev.isBleConnected && ble != null;
    final sourceLabel = hasLiveBleStatus
        ? 'Live BLE'
        : 'Firebase / last synced';
    final deviceProvider = context.watch<DeviceProvider>();
    final nusClient = deviceProvider.nusClient;
    final canRunPlaybackTest =
        deviceProvider.isBleConnected &&
        deviceProvider.bleConnectedDevice?.id == dev.id &&
        nusClient?.authState == AruNusAuthState.authenticated;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Identity and assignment',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Icon(
                      dev.isCloudConnected
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_off_outlined,
                      size: 18,
                      color: dev.isCloudConnected
                          ? AppColors.success
                          : AppColors.textMuted,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    _buildInfoStatus(
                      dev.isBleConnected ? 'BLE connected' : 'BLE disconnected',
                      dev.isBleConnected
                          ? AppColors.success
                          : AppColors.textSecondary,
                      dev.isBleConnected
                          ? AppColors.successSoft
                          : AppColors.surfaceAlt,
                    ),
                    _buildInfoStatus(
                      dev.isCloudConnected
                          ? (dev.isOnline ? 'Cloud online' : 'Cloud offline')
                          : 'Not cloud registered',
                      dev.isCloudConnected && dev.isOnline
                          ? AppColors.success
                          : AppColors.textSecondary,
                      dev.isCloudConnected && dev.isOnline
                          ? AppColors.successSoft
                          : AppColors.surfaceAlt,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                _infoRow(
                  'Assigned ARU ID',
                  dev.isCloudConnected ? dev.id : 'Not assigned',
                ),
                _infoRow('Name', dev.name),
                _infoRow(
                  'Hardware UID',
                  ble?.hardwareUid ?? dev.hardwareUid ?? '—',
                ),
                _infoRow('Serial number', dev.serialNumber ?? '—'),
                _infoRow(
                  'LoRa Address',
                  (ble?.loraAddress ?? dev.loraAddress) != null
                      ? '${ble?.loraAddress ?? dev.loraAddress}'
                      : '—',
                ),
                _infoRow('Network ID', dev.networkId ?? '—'),
                _infoRow(
                  'Base Station',
                  dev.baseStationName ??
                      (dev.baseStationId == null
                          ? 'Unassigned'
                          : 'Base ${dev.baseStationId}'),
                ),
                _infoRow('Assignment status', dev.assignmentStatus ?? '—'),
                _infoRow(
                  'Registered',
                  dev.registeredAt == null
                      ? '—'
                      : Formatters.dateTime(dev.registeredAt!),
                ),
                if (dev.firmwareVersion != null)
                  _infoRow('Firmware', dev.firmwareVersion!),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Device status',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      sourceLabel,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                _infoRow(
                  'Data source',
                  hasLiveBleStatus
                      ? 'Live BLE telemetry'
                      : 'Cloud or last synced values',
                ),
                _infoRow(
                  'Config version',
                  'v${ble?.configVersion ?? status.configVersion ?? fbConfig?.configVersion ?? '--'}',
                ),
                _infoRow(
                  'Battery',
                  '${ble?.batteryPercent ?? status.batteryPercent ?? '--'}%'
                      '${ble?.batteryVoltage != null ? ' (${ble!.batteryVoltage!.toStringAsFixed(2)} V)' : (status.batteryVoltageMv != null ? ' (${(status.batteryVoltageMv! / 1000).toStringAsFixed(2)} V)' : '')}',
                ),
                _infoRow(
                  'SD free',
                  '${ble?.sdFreePercent ?? status.storagePercent ?? '--'}%',
                ),
                _infoRow(
                  'Recording',
                  ble != null
                      ? '${ble.recordSec ?? '--'}s @ ${ble.sampleRateHz ?? '--'} Hz (${ble.recordingState == true ? 'Active' : 'Idle'})'
                      : (fbConfig != null
                            ? '${fbConfig.recordingDurationSeconds}s @ ${fbConfig.sampleRateHz} Hz (${status.isRecording ? 'Active' : 'Idle'})'
                            : (status.isRecording ? 'Active' : 'Idle')),
                ),
                _infoRow(
                  'Playback configuration',
                  ble != null
                      ? '${ble.playEnabled == true ? 'Enabled' : 'Disabled'} · ${ble.playSec ?? '--'}s, ${ble.playRep ?? '--'}x, volume ${ble.playVol ?? '--'}%'
                      : (fbConfig != null
                            ? '${fbConfig.playbackEnabled ? 'Enabled' : 'Disabled'} · ${fbConfig.playbackDurationSeconds}s, ${fbConfig.playbackRepetitions}x, volume ${fbConfig.playbackVolume}%'
                            : '—'),
                ),
                if (fbConfig != null)
                  _infoRow(
                    'Digital filter',
                    fbConfig.filterEnabled
                        ? 'On (${fbConfig.highPassHz}–${fbConfig.lowPassHz} Hz, ${fbConfig.gainMultiplier}×)'
                        : 'Off',
                  ),
                _infoRow('Playback file', ble?.playbackFile ?? '—'),
                _infoRow(
                  'GPS',
                  (ble?.gpsActive ?? status.gpsActive) ? 'Active' : 'Inactive',
                ),
                if (ble?.rtcDateTime != null)
                  _infoRow('RTC time', Formatters.dateTime(ble!.rtcDateTime!)),
                if (ble?.hardwareErrors != null)
                  _infoRow('Hardware errors', '${ble!.hardwareErrors}'),
                _infoRow(
                  'Last cloud update',
                  dev.status.lastSeen == null
                      ? 'No status reported'
                      : Formatters.relative(dev.status.lastSeen),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AruBlePlaybackTestCard(
          isConnectedAndAuthenticated: canRunPlaybackTest,
          onRunTest: () =>
              context.read<DeviceProvider>().testBleSpeaker(dev.id),
        ),
        const SizedBox(height: AppSpacing.md),
        _buildConfigurationCommandHistory(dev),
      ],
    );
  }

  Widget _buildInfoStatus(String label, Color color, Color background) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildConfigurationCommandHistory(AruDevice device) {
    final commands = [...device.configurationCommands]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Recent configuration commands',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            if (commands.isEmpty)
              const Text(
                'No configuration commands recorded yet.',
                style: TextStyle(color: AppColors.textSecondary),
              )
            else
              for (final command in commands.take(10)) ...[
                _configurationCommandTile(command),
                if (command != commands.take(10).last)
                  const Divider(height: 16),
              ],
          ],
        ),
      ),
    );
  }

  Widget _configurationCommandTile(AruConfigurationCommand command) {
    final status = command.status.toLowerCase();
    final statusColor = switch (status) {
      'pending' => AppColors.warning,
      'processing' || 'delivered' => AppColors.info,
      'applied' => AppColors.success,
      'failed' => AppColors.danger,
      _ => AppColors.textSecondary,
    };
    final transportLabel = command.transport.toLowerCase() == 'ble'
        ? 'BLE'
        : 'Firebase';
    final timestamp = command.updatedAt > 0
        ? Formatters.dateTime(
            DateTime.fromMillisecondsSinceEpoch(command.updatedAt),
          )
        : 'Time unavailable';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              command.transport.toLowerCase() == 'ble'
                  ? Icons.bluetooth
                  : Icons.cloud_upload_outlined,
              size: 18,
              color: AppColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$transportLabel configuration',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              _configurationCommandStatusLabel(status),
              style: TextStyle(color: statusColor, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          timestamp,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 4),
        Text(
          _configurationCommandSummary(command),
          style: const TextStyle(fontSize: 12),
        ),
        if (command.baseStationId != null)
          Text(
            'Base Station: ${command.baseStationId}',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        if (command.configVersion != null)
          Text(
            'Firmware config version: ${command.configVersion}',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        if (command.message?.isNotEmpty == true)
          Text(
            command.message!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
      ],
    );
  }

  String _configurationCommandStatusLabel(String status) => switch (status) {
    'pending' => 'Pending',
    'processing' => 'Processing',
    'delivered' => 'Delivered',
    'applied' => 'Applied',
    'failed' => 'Failed',
    _ => status.isEmpty ? 'Unknown' : status,
  };

  String _configurationCommandSummary(AruConfigurationCommand command) {
    Map? section(String key) {
      final value = command.configuration[key];
      return value is Map ? value : null;
    }

    final recording = section('recording');
    final playback = section('playback');
    final summary = <String>[];
    if (recording != null) {
      final duration = recording['durationSeconds'];
      final sampleRate = recording['sampleRateHz'];
      if (duration != null || sampleRate != null) {
        summary.add('Recording ${duration ?? '—'}s @ ${sampleRate ?? '—'} Hz');
      }
    }
    if (playback != null) {
      summary.add(
        'Playback ${playback['enabled'] == true ? 'on' : 'off'}'
        '${playback['durationSeconds'] == null ? '' : ' · ${playback['durationSeconds']}s'}',
      );
    }
    final version = command.configuration['configVersion'];
    if (version != null) summary.add('Config v$version');
    return summary.isEmpty ? 'Configuration command' : summary.join(' · ');
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleBleConnection(BuildContext context, AruDevice dev) async {
    if (dev.isBleConnected) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Disconnect BLE?'),
          content: Text(
            'Disconnect local Bluetooth session with ${dev.name}?\n\n'
            'The device will stay registered in your organization and continue normal cloud/LoRa operation.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Disconnect'),
            ),
          ],
        ),
      );

      if (confirm == true && context.mounted) {
        try {
          await context.read<DeviceProvider>().disconnectBle();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Disconnected BLE from ${dev.name}'),
                backgroundColor: AppColors.accent,
              ),
            );
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('Disconnect failed: $e')));
          }
        }
      }
    } else {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const BleScanScreen()));
    }
  }

  Widget _buildOverviewTab(AruDevice dev) {
    final session = context.watch<SessionProvider>().session;
    final batteryPercent = dev.isBleConnected
        ? dev.localBleStatus?.batteryPercent ?? dev.status.batteryPercent
        : dev.status.batteryPercent;
    final storagePercent =
        dev.isBleConnected && dev.localBleStatus?.sdFreePercent != null
        ? 100 - dev.localBleStatus!.sdFreePercent!
        : dev.status.storagePercent;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        // Device Identification Card
        Container(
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
                  Expanded(
                    child: Text(
                      dev.name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      // BLE Status Chip / Interactive Toggle
                      InkWell(
                        onTap: () => _toggleBleConnection(context, dev),
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: dev.isBleConnected
                                ? AppColors.successSoft
                                : AppColors.surfaceAlt,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            border: Border.all(
                              color: dev.isBleConnected
                                  ? AppColors.success
                                  : AppColors.border,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                dev.isBleConnected
                                    ? Icons.bluetooth_connected
                                    : Icons.bluetooth_disabled,
                                size: 13,
                                color: dev.isBleConnected
                                    ? AppColors.success
                                    : AppColors.textMuted,
                              ),
                              const SizedBox(width: 4),
                              if (dev.isBleConnected) ...[
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: AppColors.success,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4),
                              ],
                              Text(
                                dev.isBleConnected
                                    ? 'BLE CONNECTED'
                                    : 'BLE DISCONNECTED',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: dev.isBleConnected
                                      ? AppColors.success
                                      : AppColors.danger,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Cloud Online Chip
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: dev.isOnline
                              ? AppColors.successSoft
                              : AppColors.dangerSoft,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Text(
                          dev.isOnline ? 'CLOUD ONLINE' : 'CLOUD OFFLINE',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: dev.isOnline
                                ? AppColors.success
                                : AppColors.danger,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Assigned ARU ID: ${dev.isCloudConnected ? dev.id : 'Not assigned'}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
              Text(
                'Assigned Base Station: ${dev.baseStationName ?? (dev.baseStationId != null ? "Base ${dev.baseStationId}" : "Unassigned")}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              // Firebase Last Status Timing
              Row(
                children: [
                  const Icon(
                    Icons.cloud_sync,
                    size: 14,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Last Firebase Status: ',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    dev.status.lastSeen != null
                        ? '${Formatters.dateTime(dev.status.lastSeen)} (${Formatters.relative(dev.status.lastSeen)})'
                        : 'No status reported yet',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: dev.status.lastSeen != null
                          ? AppColors.textPrimary
                          : AppColors.textMuted,
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: _buildTelemetryBlock(
                      'Battery',
                      batteryPercent != null
                          ? '$batteryPercent%'
                          : 'Not reported',
                      (batteryPercent ?? 100) < 20
                          ? AppColors.danger
                          : AppColors.success,
                      Icons.battery_charging_full,
                    ),
                  ),
                  Expanded(
                    child: _buildTelemetryBlock(
                      'MicroSD',
                      storagePercent != null
                          ? '$storagePercent% used'
                          : 'No data available',
                      AppColors.accent,
                      Icons.sd_storage,
                    ),
                  ),
                  Expanded(
                    child: _buildTelemetryBlock(
                      'Firmware',
                      dev.firmwareVersion ??
                          (dev.isBleConnected
                              ? dev.localBleStatus?.firmwareVersion
                              : null) ??
                          dev.status.firmwareVersion ??
                          dev.localBleStatus?.firmwareVersion ??
                          '—',
                      AppColors.primary,
                      Icons.memory,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // BLE Connection Manager Card
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(
              color: dev.isBleConnected ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Row(
            children: [
              Icon(
                dev.isBleConnected
                    ? Icons.bluetooth_connected
                    : Icons.bluetooth_disabled,
                color: dev.isBleConnected
                    ? AppColors.primary
                    : AppColors.textMuted,
                size: 26,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dev.isBleConnected
                          ? 'Bluetooth Low Energy'
                          : 'BLE Disconnected',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dev.isBleConnected
                          ? 'Local session active · SD card & config available'
                          : 'Connect via BLE for direct SD & local hardware config',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  backgroundColor: dev.isBleConnected
                      ? AppColors.dangerSoft
                      : AppColors.primary,
                  foregroundColor: dev.isBleConnected
                      ? AppColors.danger
                      : Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
                onPressed: () => _toggleBleConnection(context, dev),
                child: Text(
                  dev.isBleConnected ? 'Disconnect' : 'Connect',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: dev.isBleConnected ? AppColors.danger : Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // SD Card Management Section - visible only when BLE connected
        if (dev.isBleConnected) ...[
          Container(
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
                    Row(
                      children: [
                        Icon(
                          Icons.sd_storage,
                          color: dev.status.storagePercent != null
                              ? AppColors.accent
                              : AppColors.textMuted,
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'SD Card Storage',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AruSdCardBrowserScreen(device: dev),
                          ),
                        );
                      },
                      icon: const Icon(Icons.folder_open, size: 16),
                      label: const Text('Open Browser'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: dev.status.storagePercent != null
                      ? (dev.status.storagePercent! / 100).clamp(0.0, 1.0)
                      : 0.0,
                  minHeight: 8,
                  backgroundColor: AppColors.surfaceAlt,
                  color: (dev.status.storagePercent ?? 0) > 90
                      ? AppColors.danger
                      : AppColors.accent,
                  borderRadius: BorderRadius.circular(4),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      dev.status.storagePercent != null
                          ? '${dev.status.storagePercent}% Used'
                          : 'No storage report yet',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Text(
                      'BLE Connected · Real ESP32 responses',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        // Quick Shortcuts inside ARU Detail
        const Text(
          'Quick Operations',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        // Show BLE Local Config, SD Card, and BLE Security only when BLE is connected
        if (dev.isBleConnected) ...[
          _buildQuickOpTile(
            icon: Icons.settings_bluetooth,
            title: 'Local BLE Configuration',
            subtitle:
                'Status, RTC sync, record seconds, playback & duty windows',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => LocalBleConfigScreen(device: dev),
                ),
              );
            },
          ),
          if (AppPermissions.canManageBleSecurity(session))
            _buildQuickOpTile(
              icon: Icons.lock_reset,
              title: 'BLE Security · Change Password',
              subtitle: 'Update local hardware flash BLE passkey',
              onTap: () => ChangeAruPasswordDialog.show(context, dev),
            ),
          _buildQuickOpTile(
            icon: Icons.folder_open,
            title: 'Browse SD Card Recordings',
            subtitle: 'View WAV files directly on ARU microSD',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AruSdCardBrowserScreen(device: dev),
                ),
              );
            },
          ),
        ],

        // Firebase Cloud Operations & Status
        _buildQuickOpTile(
          icon: Icons.schedule,
          title: 'Duty Cycle Operating Hours (Cloud)',
          subtitle: 'Configure daily active survey windows via Firebase',
          onTap: () => _tabController.animateTo(3),
        ),
        _buildQuickOpTile(
          icon: Icons.music_note,
          title: 'Bird Call Playback Library',
          subtitle: 'Manage audio playback profiles and call library',
          onTap: () => _tabController.animateTo(2),
        ),
        _buildQuickOpTile(
          icon: Icons.settings_suggest,
          title: 'Recording Parameters (Cloud)',
          subtitle:
              'Sample rate, duration, interval & format synced via Firebase',
          onTap: () => _tabController.animateTo(1),
        ),
      ],
    );
  }

  Widget _buildTelemetryBlock(
    String label,
    String value,
    Color color,
    IconData icon,
  ) {
    return Column(
      children: [
        Icon(icon, color: color, size: 24),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
        ),
      ],
    );
  }

  Widget _buildQuickOpTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: ListTile(
        leading: Icon(icon, color: AppColors.primary),
        title: Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        trailing: const Icon(
          Icons.chevron_right,
          size: 20,
          color: AppColors.textMuted,
        ),
        onTap: onTap,
      ),
    );
  }
}
