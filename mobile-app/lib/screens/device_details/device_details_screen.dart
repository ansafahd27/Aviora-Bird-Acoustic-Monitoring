import '../../models/connection_source.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/aru_device.dart';
import '../../providers/device_provider.dart';
import '../../widgets/status_card.dart';

class DeviceDetailsScreen extends StatelessWidget {
  const DeviceDetailsScreen({super.key, required this.deviceId});

  final String deviceId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Device Details')),
      body: Consumer<DeviceProvider>(
        builder: (context, provider, _) {
          AruDevice? device;
          for (final entry in provider.devices) {
            if (entry.id == deviceId) {
              device = entry;
              break;
            }
          }
          device ??= provider.selectedDevice;

          if (device == null) {
            return const Center(child: Text('Device not found'));
          }
          final status = device.status;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ListTile(
                leading: const Icon(Icons.devices),
                title: Text(device.name),
                subtitle: Text('Serial: ${device.serialNumber ?? '—'}'),
              ),
              const Divider(),
              _DetailRow(label: 'Device ID', value: device.id),
              _DetailRow(
                label: 'Connection',
                value: device.connectionSource.label,
              ),
              _DetailRow(
                label: 'Firmware',
                value: status.firmwareVersion ?? '—',
              ),
              _DetailRow(
                label: 'Battery',
                value: '${status.batteryPercent}%',
              ),
              _DetailRow(
                label: 'Storage used',
                value: '${status.storagePercent}%',
              ),
              _DetailRow(
                label: 'GPS',
                value: status.gpsActive ? 'Active' : 'Inactive',
              ),
              if (status.latitude != null && status.longitude != null)
                _DetailRow(
                  label: 'Location',
                  value:
                      '${status.latitude!.toStringAsFixed(5)}, ${status.longitude!.toStringAsFixed(5)}',
                ),
              _DetailRow(
                label: 'Recording',
                value: status.isRecording ? 'Active' : 'Stopped',
              ),
              _DetailRow(
                label: 'Last sync',
                value: formatTimestamp(status.lastSync),
              ),
              _DetailRow(
                label: 'Last heartbeat',
                value: formatTimestamp(status.lastHeartbeat),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () async {
                  await provider.refreshSelectedStatus();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Status refreshed')),
                    );
                  }
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh Status'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}
