import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/permissions/app_permissions.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/base_station.dart';
import '../../providers/base_station_provider.dart';
import '../../providers/device_provider.dart';
import '../../providers/session_provider.dart';

class BaseStationDetailScreen extends StatefulWidget {
  const BaseStationDetailScreen({super.key, required this.baseStation});

  final BaseStation baseStation;

  @override
  State<BaseStationDetailScreen> createState() =>
      _BaseStationDetailScreenState();
}

class _BaseStationDetailScreenState extends State<BaseStationDetailScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bsProvider = context.watch<BaseStationProvider>();
    final liveBs =
        bsProvider.getById(widget.baseStation.id) ?? widget.baseStation;

    final session = context.watch<SessionProvider>().session;
    final canManage = AppPermissions.canManageBaseStation(session);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(liveBs.name),
        actions: [
          if (canManage)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit Base Station',
              onPressed: () => _showEditBaseStationDialog(context, liveBs),
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.primary,
          isScrollable: true,
          tabs: const [
            Tab(text: 'Overview', icon: Icon(Icons.dashboard_outlined)),
            Tab(text: 'Assigned ARUs', icon: Icon(Icons.sensors)),
            Tab(text: 'Connection', icon: Icon(Icons.wifi)),
            Tab(text: 'Settings', icon: Icon(Icons.settings_outlined)),
            Tab(text: 'Diagnostics', icon: Icon(Icons.analytics_outlined)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildOverviewTab(liveBs),
          _buildAssignedArusTab(liveBs),
          _buildConnectionTab(liveBs),
          _buildSettingsTab(liveBs, canManage, session?.accountId ?? ''),
          _buildDiagnosticsTab(liveBs),
        ],
      ),
    );
  }

  // 1. Overview Tab
  Widget _buildOverviewTab(BaseStation bs) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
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
                      bs.name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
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
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: bs.isOnline
                            ? AppColors.success
                            : AppColors.danger,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildInfoRow('Permanent Base ID', bs.id),
              _buildInfoRow('Assigned Location', bs.location ?? 'Unspecified'),
              _buildInfoRow(
                'Last Heartbeat',
                bs.lastCommunication != null
                    ? Formatters.relative(bs.lastCommunication)
                    : 'Never connected',
              ),
              _buildInfoRow('Firmware Version', bs.firmwareVersion ?? 'v1.0'),
              _buildInfoRow(
                'Battery',
                bs.batteryPercent != null ? '${bs.batteryPercent}%' : 'No data',
              ),
              _buildInfoRow(
                'SD Card Free',
                bs.sdFreePercent == null
                    ? 'No data'
                    : bs.sdFreePercent! < 0
                    ? 'No SD'
                    : '${bs.sdFreePercent}% free',
              ),
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: _buildMetricTile(
                      label: 'Connected ARUs',
                      value: bs.connectedAruCount > 0 || bs.totalAruCount > 0
                          ? '${bs.connectedAruCount}'
                          : 'No data',
                      icon: Icons.sensors,
                      color: AppColors.primary,
                    ),
                  ),
                  Expanded(
                    child: _buildMetricTile(
                      label: 'Assigned Units',
                      value: bs.totalAruCount > 0
                          ? '${bs.totalAruCount}'
                          : 'No data',
                      icon: Icons.cell_tower,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // 2. Assigned ARUs Tab
  Widget _buildAssignedArusTab(BaseStation bs) {
    final devProvider = context.watch<DeviceProvider>();
    final assigned = devProvider.devices
        .where((d) => d.baseStationId == bs.id)
        .toList();

    if (assigned.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.sensors_off,
                size: 48,
                color: AppColors.textMuted,
              ),
              const SizedBox(height: AppSpacing.sm),
              const Text(
                'No ARUs assigned to this Base Station',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: AppSpacing.xs),
              const Text(
                'ARUs will appear here when registered or assigned to this gateway ID.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(AppSpacing.md),
      itemCount: assigned.length,
      itemBuilder: (context, index) {
        final aru = assigned[index];
        final batt = aru.status.batteryPercent != null
            ? '${aru.status.batteryPercent}%'
            : 'Not reported';
        return Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.border),
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: aru.isOnline
                  ? AppColors.successSoft
                  : AppColors.surfaceAlt,
              child: Icon(
                Icons.sensors,
                color: aru.isOnline ? AppColors.success : AppColors.textMuted,
              ),
            ),
            title: Text(
              aru.name,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            subtitle: Text(
              'ID: ${aru.id} · Battery: $batt',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: aru.isOnline
                    ? AppColors.successSoft
                    : AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                aru.isOnline ? 'ONLINE' : 'OFFLINE',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: aru.isOnline ? AppColors.success : AppColors.danger,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // 3. Connection Tab
  Widget _buildConnectionTab(BaseStation bs) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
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
              const Text(
                'Gateway Uplink & Telemetry Link',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: AppSpacing.sm),
              _buildInfoRow(
                'Uplink Status',
                bs.isOnline ? 'Connected' : 'Disconnected',
              ),
              _buildInfoRow('Permanent Hardware ID', bs.id),
              _buildInfoRow(
                'Last Uplink Heartbeat',
                bs.lastCommunication != null
                    ? '${bs.lastCommunication!.toLocal()}'
                    : 'Never connected',
              ),
              _buildInfoRow(
                'Signal Strength (RSSI)',
                bs.signalStrength != null
                    ? '${bs.signalStrength} dBm'
                    : 'Not reported',
              ),
              _buildInfoRow('Assigned Location', bs.location ?? 'Not reported'),
            ],
          ),
        ),
      ],
    );
  }

  // 4. Device Settings Tab (Restart & Reset Provisioning)
  Widget _buildSettingsTab(BaseStation bs, bool canManage, String userId) {
    if (!canManage) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              Icon(Icons.lock_outline, size: 48, color: AppColors.textMuted),
              SizedBox(height: AppSpacing.sm),
              Text(
                'Organization Administrative Action Only',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              SizedBox(height: AppSpacing.xs),
              Text(
                'Member accounts do not have permission to restart gateways or reset provisioning.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        // A. Restart Base Station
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
                children: const [
                  Icon(Icons.restart_alt, color: AppColors.primary),
                  SizedBox(width: 8),
                  Text(
                    'Restart Base Station',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Sends a hardware RESTART command to the Base Station gateway over Firebase RTDB. '
                'The command tracks real-time acknowledgment.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: () => _handleRestartCommand(bs, userId),
                icon: const Icon(Icons.restart_alt, color: Colors.white),
                label: const Text(
                  'Restart Base Station',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // B. Reset Provisioning
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.dangerSoft),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: const [
                  Icon(Icons.warning_amber_rounded, color: AppColors.danger),
                  SizedBox(width: 8),
                  Text(
                    'Reset Provisioning Configuration',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.danger,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Warning: The Base Station will disconnect from Firebase and erase its saved '
                'Wi-Fi/NVS provisioning configuration. It will restart in Setup AP mode. '
                'The permanent Base ID is preserved.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                onPressed: () => _handleResetProvisioningCommand(bs, userId),
                icon: const Icon(
                  Icons.phonelink_erase,
                  color: AppColors.danger,
                ),
                label: const Text(
                  'Reset Provisioning',
                  style: TextStyle(color: AppColors.danger),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppColors.danger),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // 5. Diagnostics Tab
  Widget _buildDiagnosticsTab(BaseStation bs) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.sensors_outlined,
              size: 48,
              color: AppColors.textMuted,
            ),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'Real-Time Diagnostics Unavailable',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              bs.isOnline
                  ? 'Base Station is reachable, but live bus telemetry and hardware diagnostic stream are not reported by the current firmware version.'
                  : 'Base Station is offline. Connect the gateway to view diagnostic telemetry.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Command Execution Dialogs
  Future<void> _handleRestartCommand(BaseStation bs, String userId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restart Base Station?'),
        content: Text(
          'Are you sure you want to send a restart command to ${bs.name} (${bs.id})?\n\n'
          'The gateway will reboot and momentarily disconnect from Firebase.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Restart'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    _executeTrackedCommand(
      bs: bs,
      commandType: 'RESTART',
      userId: userId,
      pendingTitle: 'Restarting Base Station...',
      successTitle: 'Restart Command Acknowledged',
      successMessage:
          'Base Station acknowledged the restart command. Reboot is in progress.',
    );
  }

  Future<void> _handleResetProvisioningCommand(
    BaseStation bs,
    String userId,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning, color: AppColors.danger),
            SizedBox(width: 8),
            Text('Reset Provisioning?'),
          ],
        ),
        content: Text(
          'CRITICAL ACTION:\n\n'
          'Resetting provisioning will erase all stored network credentials on ${bs.name} (${bs.id}).\n\n'
          'The unit will disconnect from Firebase immediately and restart its Setup AP for reconfiguration.\n\n'
          'Do you wish to proceed?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm Reset'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    _executeTrackedCommand(
      bs: bs,
      commandType: 'RESET_PROVISIONING',
      userId: userId,
      pendingTitle: 'Resetting Provisioning...',
      successTitle: 'Reset Accepted – Awaiting Reconfiguration',
      successMessage:
          'The Base Station acknowledged the reset command, erased saved credentials, and restarted its Setup AP.',
    );
  }

  void _executeTrackedCommand({
    required BaseStation bs,
    required String commandType,
    required String userId,
    required String pendingTitle,
    required String successTitle,
    required String successMessage,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        String currentStatus = 'PENDING';
        StreamSubscription<String>? sub;

        return StatefulBuilder(
          builder: (context, setDialogState) {
            sub ??= context
                .read<BaseStationProvider>()
                .sendCommand(
                  baseId: bs.id,
                  command: commandType,
                  requestedBy: userId,
                )
                .listen(
                  (status) {
                    setDialogState(() {
                      currentStatus = status.toUpperCase();
                    });
                  },
                  onError: (err) {
                    setDialogState(() {
                      currentStatus = 'ERROR: $err';
                    });
                  },
                );

            final isDone =
                currentStatus == 'ACCEPTED' ||
                currentStatus == 'EXECUTED' ||
                currentStatus == 'COMPLETED' ||
                currentStatus == 'ACK';

            final isFailed =
                currentStatus == 'FAILED' || currentStatus.startsWith('ERROR');

            return AlertDialog(
              title: Text(isDone ? successTitle : pendingTitle),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isDone && !isFailed) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(
                      'Command dispatched to Firebase RTDB.\nAwaiting hardware acknowledgment from ${bs.name}...',
                      style: const TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Status: $currentStatus',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                        fontSize: 12,
                      ),
                    ),
                  ] else if (isDone) ...[
                    const Icon(
                      Icons.check_circle,
                      color: AppColors.success,
                      size: 36,
                    ),
                    const SizedBox(height: 12),
                    Text(successMessage, style: const TextStyle(fontSize: 13)),
                  ] else ...[
                    const Icon(Icons.error, color: AppColors.danger, size: 36),
                    const SizedBox(height: 12),
                    Text(
                      'Operation failed: $currentStatus',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.danger,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                if (isDone || isFailed)
                  FilledButton(
                    onPressed: () {
                      sub?.cancel();
                      Navigator.pop(dialogCtx);
                    },
                    child: const Text('Close'),
                  )
                else
                  TextButton(
                    onPressed: () {
                      sub?.cancel();
                      Navigator.pop(dialogCtx);
                    },
                    child: const Text('Run in background'),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricTile({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Column(
      children: [
        Icon(icon, color: color, size: 24),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
        ),
      ],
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
                              'Any assigned ARUs will lose their gateway routing.',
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
                              Navigator.pop(context);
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
