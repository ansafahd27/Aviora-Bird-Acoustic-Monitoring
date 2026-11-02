
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_config.dart';
import '../../providers/device_provider.dart';

class RemoteControlScreen extends StatefulWidget {
  const RemoteControlScreen({super.key});

  @override
  State<RemoteControlScreen> createState() =>
      _RemoteControlScreenState();
}

class _RemoteControlScreenState
    extends State<RemoteControlScreen> {
  bool _busy = false;

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message)),
      );
  }

  Future<void> _confirm({
    required String title,
    required String message,
    required Future<void> Function() onConfirm,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);

    try {
      await onConfirm();

      if (!mounted) return;

      if (title == 'Sync') {
        _showMessage(
          AppConfig.useMockBle
              ? 'Mock sync completed. Last Sync updated.'
              : 'Sync request completed.',
        );
      } else if (title == 'Reboot') {
        _showMessage(
          AppConfig.useMockBle
              ? 'Mock reboot completed. BLE disconnected. Reconnect using BLE Scan.'
              : 'Reboot command completed.',
        );
      }
    } catch (error) {
      _showMessage(
        '$title failed: $error',
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DeviceProvider>();

    final device = provider.selectedDevice;

    final isConnected =
        device?.isBleConnected == true;

    final isRecording =
        device?.status.isRecording ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Remote Control'),
      ),

      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_busy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 16),
          ],

          Card(
            child: SwitchListTile(
              title: const Text('Recording'),
              subtitle: Text(
                isRecording
                    ? 'Device is recording'
                    : 'Recording paused',
              ),
              value: isRecording,
              onChanged: isConnected && !_busy
                  ? (value) async {
                setState(() => _busy = true);

                try {
                  await provider.setRecording(value);

                  _showMessage(
                    AppConfig.useMockBle
                        ? 'Mock recording ${value ? "started" : "stopped"}.'
                        : 'Recording command completed.',
                  );
                } catch (error) {
                  _showMessage(
                    'Recording command failed: $error',
                  );
                } finally {
                  if (mounted) {
                    setState(() => _busy = false);
                  }
                }
              }
                  : null,
            ),
          ),

          const SizedBox(height: 8),

          _ControlTile(
            icon: Icons.sync,
            title: 'Force Sync',
            subtitle: 'Refresh device status and sync information',
            onTap: isConnected && !_busy
                ? () => _confirm(
              title: 'Sync',
              message:
              'Trigger a sync on ${device!.name}?',
              onConfirm: provider.syncDevice,
            )
                : null,
          ),

          _ControlTile(
            icon: Icons.restart_alt,
            title: 'Reboot Device',
            subtitle:
            'Restart the ARU and disconnect the current BLE session',
            onTap: isConnected && !_busy
                ? () => _confirm(
              title: 'Reboot',
              message:
              'Reboot ${device!.name}?',
              onConfirm: provider.rebootDevice,
            )
                : null,
          ),

          const SizedBox(height: 16),

          if (!isConnected)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'No BLE device connected. '
                      'Open BLE Scan to connect to an ARU.',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ControlTile extends StatelessWidget {
  const _ControlTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
        enabled: onTap != null,
      ),
    );
  }
}