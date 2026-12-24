import '../../models/connection_source.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/aru_device.dart';
import '../../providers/device_provider.dart';
import '../../widgets/status_card.dart';
import '../ble_config/local_ble_config_screen.dart';
import '../ble_scan/ble_scan_screen.dart';

class DeviceDetailsScreen extends StatefulWidget {
  const DeviceDetailsScreen({super.key, required this.deviceId});

  final String deviceId;

  @override
  State<DeviceDetailsScreen> createState() => _DeviceDetailsScreenState();
}

class _DeviceDetailsScreenState extends State<DeviceDetailsScreen> {
  bool _isFetchingGps = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Device Details')),
      body: Consumer<DeviceProvider>(
        builder: (context, provider, _) {
          AruDevice? device;
          for (final entry in provider.devices) {
            if (entry.id == widget.deviceId) {
              device = entry;
              break;
            }
          }
          device ??= provider.selectedDevice;

          if (device == null) {
            return const Center(child: Text('Device not found'));
          }
          final status = device.status;

          final ble = device.localBleStatus;
          final loraAddress = ble?.loraAddress ?? device.loraAddress;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 25,
                        child: Icon(
                          device.isBleConnected
                              ? Icons.bluetooth_connected
                              : Icons.sensors,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              device.name,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              device.isCloudConnected
                                  ? 'Assigned ARU ID · ${device.id}'
                                  : 'ARU ID not assigned',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              device.isBleConnected
                                  ? 'Connected over Bluetooth'
                                  : 'Not connected over Bluetooth',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _DetailSection(
                title: 'Device information',
                children: [
                  _DetailRow(
                    label: 'Hardware UID',
                    value: ble?.hardwareUid ?? device.hardwareUid ?? '—',
                  ),
                  _DetailRow(
                    label: 'LoRa address',
                    value: loraAddress != null
                        ? '0x${loraAddress.toRadixString(16).toUpperCase().padLeft(4, '0')} ($loraAddress)'
                        : 'Not assigned',
                  ),
                  _DetailRow(
                    label: 'Base Station',
                    value:
                        device.baseStationName ??
                        device.baseStationId ??
                        'Unassigned',
                  ),
                  _DetailRow(
                    label: 'LoRa setup',
                    value: device.assignmentStatus ?? 'Not confirmed',
                  ),
                  _DetailRow(
                    label: 'Connection',
                    value: device.connectionSource.label,
                  ),
                  _DetailRow(
                    label: 'Firmware',
                    value:
                        ble?.firmwareVersion ?? status.firmwareVersion ?? '—',
                  ),
                  if (device.serialNumber != null)
                    _DetailRow(
                      label: 'Serial number',
                      value: device.serialNumber!,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _DetailSection(
                title: 'Current status',
                children: [
                  _DetailRow(
                    label: 'Battery',
                    value: status.batteryPercent != null
                        ? '${status.batteryPercent}%'
                        : 'Not reported',
                  ),
                  _DetailRow(
                    label: 'Storage used',
                    value: status.storagePercent != null
                        ? '${status.storagePercent}%'
                        : 'No data available',
                  ),
                  _DetailRow(
                    label: 'GPS',
                    value: (ble?.gpsActive ?? status.gpsActive)
                        ? 'Active'
                        : 'Inactive',
                  ),
                  _DetailRow(
                    label: 'Recording',
                    value: (ble?.recordingState ?? status.isRecording)
                        ? 'Active'
                        : 'Stopped',
                  ),
                  if ((ble?.latitude ?? status.latitude) != null &&
                      (ble?.longitude ?? status.longitude) != null)
                    _DetailRow(
                      label: 'Location',
                      value:
                          '${(ble?.latitude ?? status.latitude)!.toStringAsFixed(5)}, ${(ble?.longitude ?? status.longitude)!.toStringAsFixed(5)}',
                    ),
                  _DetailRow(
                    label: 'Last sync',
                    value: status.lastSync != null
                        ? formatTimestamp(status.lastSync)
                        : 'Never synced',
                  ),
                  _DetailRow(
                    label: 'Last heartbeat',
                    value: status.lastHeartbeat != null
                        ? formatTimestamp(status.lastHeartbeat)
                        : 'Never connected',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: () {
                      if (device!.isBleConnected) {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                LocalBleConfigScreen(device: device!),
                          ),
                        );
                      } else {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const BleScanScreen(),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.bluetooth),
                    label: Text(
                      device.isBleConnected
                          ? 'Local BLE settings'
                          : 'Connect over BLE',
                    ),
                  ),
                  if (device.isBleConnected)
                    OutlinedButton.icon(
                      onPressed: _isFetchingGps
                          ? null
                          : () => _fetchGps(context),
                      icon: _isFetchingGps
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.my_location),
                      label: Text(
                        _isFetchingGps ? 'Fetching location' : 'Fetch location',
                      ),
                    ),
                  IconButton.filledTonal(
                    onPressed: () async {
                      await provider.refreshDeviceStatus(device!.id);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Status refreshed')),
                        );
                      }
                    },
                    icon: const Icon(Icons.refresh),
                    tooltip: 'Refresh status',
                  ),
                ],
              ),
              if (device.lastConfiguration != null) ...[
                const SizedBox(height: 12),
                _DetailSection(
                  title: 'Last saved configuration',
                  children: [
                    if (device.lastConfigurationAt != null)
                      _DetailRow(
                        label: 'Applied',
                        value: formatTimestamp(device.lastConfigurationAt),
                      ),
                    ...device.lastConfiguration!.entries.map(
                      (entry) => _DetailRow(
                        label: entry.key,
                        value: entry.value.toString(),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _fetchGps(BuildContext context) async {
    setState(() => _isFetchingGps = true);
    try {
      await context.read<DeviceProvider>().fetchBleLocation(widget.deviceId);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('ARU location refreshed')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not fetch location: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _isFetchingGps = false);
    }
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
            width: 116,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}
