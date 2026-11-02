
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/connection_source.dart';
import '../../providers/device_provider.dart';
import '../../widgets/status_card.dart';
import '../bird_call_detection/bird_call_detection.dart';
import '../ble_config/ble_config_screen.dart';
import '../ble_scan/ble_scan_screen.dart';
import '../device_details/device_details_screen.dart';
import '../remote_control/remote_control_screen.dart';

class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({super.key});

  @override
  State<HomeDashboardScreen> createState() =>
      _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  int _selectedNavIndex = 0;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<DeviceProvider>().initialize();
      }
    });
  }

  Future<void> _refresh() async {
    final provider = context.read<DeviceProvider>();

    await provider.refreshDevices();
    await provider.refreshSelectedStatus();
  }

  void _openBirdCallReview() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const BirdCallDetectionScreen(),
      ),
    );
  }

  Future<void> _onNavTap(int index) async {
    final provider = context.read<DeviceProvider>();
    final device = provider.selectedDevice;

    if (index == 0) {
      setState(() => _selectedNavIndex = 0);
      return;
    }

    setState(() => _selectedNavIndex = index);

    Widget? targetScreen;

    switch (index) {
      case 1:
        targetScreen = const BleScanScreen();
        break;

      case 2:
        if (device == null) {
          _showMessage('Please connect or select a device first.');
        } else {
          targetScreen = DeviceDetailsScreen(deviceId: device.id);
        }
        break;

      case 3:
        if (device == null || !device.isBleConnected) {
          _showMessage('Please connect a BLE device first.');
        } else {
          targetScreen = const RemoteControlScreen();
        }
        break;

      case 4:
        if (provider.bleConnectedDevice == null) {
          _showMessage('Please connect via BLE first.');
        } else {
          targetScreen = const BleConfigScreen();
        }
        break;
    }

    if (targetScreen != null && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => targetScreen!,
        ),
      );
    }

    if (mounted) {
      setState(() => _selectedNavIndex = 0);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bird Acoustic Monitoring'),
        actions: [
          IconButton(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),

      body: Consumer<DeviceProvider>(
        builder: (context, provider, _) {
          if (provider.isLoading && provider.devices.isEmpty) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final device = provider.selectedDevice;
          final status = device?.status;

          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (provider.errorMessage != null)
                  Card(
                    color: Colors.red.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(provider.errorMessage!),
                    ),
                  ),

                _DeviceSelector(provider: provider),

                const SizedBox(height: 16),

                if (device == null || status == null)
                  const _EmptyState()
                else ...[
                  Row(
                    children: [
                      Text(
                        status.isOnline
                            ? 'Status: Online'
                            : 'Status: Offline',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: status.isOnline
                              ? Colors.green.shade800
                              : Colors.red,
                        ),
                      ),

                      const Spacer(),

                      ConnectionBadge(
                        label: device.connectionSource.label,
                        isActive:
                        device.connectionSource !=
                            ConnectionSource.none,
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    physics:
                    const NeverScrollableScrollPhysics(),
                    children: [
                      StatusCard(
                        title: 'Battery',
                        value: '${status.batteryPercent}%',
                        icon: Icons.battery_charging_full,
                      ),

                      StatusCard(
                        title: 'Storage',
                        value: '${status.storagePercent}%',
                        icon: Icons.sd_storage,
                      ),

                      StatusCard(
                        title: 'GPS',
                        value: status.gpsActive
                            ? 'Active'
                            : 'Inactive',
                        icon: Icons.gps_fixed,
                        color: status.gpsActive
                            ? Colors.green
                            : Colors.orange,
                      ),

                      StatusCard(
                        title: 'Recording',
                        value: status.isRecording
                            ? 'ON'
                            : 'OFF',
                        icon: Icons.mic,
                        color: status.isRecording
                            ? Colors.red
                            : Colors.grey,
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  Text(
                    'Last Sync: '
                        '${formatTimestamp(status.lastSync)}',
                  ),

                  Text(
                    'Last Heartbeat: '
                        '${formatTimestamp(status.lastHeartbeat)}',
                  ),

                  const SizedBox(height: 20),

                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => DeviceDetailsScreen(
                            deviceId: device.id,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.info_outline),
                    label: const Text('View Device Details'),
                  ),

                  const SizedBox(height: 8),

                  OutlinedButton.icon(
                    onPressed: device.isBleConnected
                        ? () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                          const RemoteControlScreen(),
                        ),
                      );
                    }
                        : null,
                    icon: const Icon(Icons.settings_remote),
                    label: const Text('Remote Control Panel'),
                  ),

                  const SizedBox(height: 8),

                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const BleScanScreen(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.bluetooth),
                    label: Text(
                      provider.bleConnectedDevice == null
                          ? 'Connect via BLE'
                          : 'BLE Configuration',
                    ),
                  ),

                  if (provider.bleConnectedDevice != null) ...[
                    const SizedBox(height: 8),

                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                            const BleConfigScreen(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.tune),
                      label: const Text(
                        'Open Local BLE Settings',
                      ),
                    ),
                  ],
                ],

                // NEW: Bird-call review is accessible even
                // when no ARU is connected.
                const SizedBox(height: 20),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.graphic_eq,
                              color: Theme.of(context)
                                  .colorScheme
                                  .primary,
                            ),

                            const SizedBox(width: 10),

                            Expanded(
                              child: Text(
                                'Bird-Call Review',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 8),

                        const Text(
                          'Explore a prototype that highlights '
                              'possible bird-call sections in a '
                              'sample recording.',
                        ),

                        const SizedBox(height: 12),

                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _openBirdCallReview,
                            icon: const Icon(
                              Icons.multitrack_audio,
                            ),
                            label: const Text(
                              'Open Bird-Call Review',
                            ),
                          ),
                        ),

                        const SizedBox(height: 8),

                        const Text(
                          'Demo uses simulated timestamps; '
                              'real audio detection is not connected.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),

      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedNavIndex,
        type: BottomNavigationBarType.fixed,
        onTap: _onNavTap,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home),
            label: 'Home',
          ),

          BottomNavigationBarItem(
            icon: Icon(Icons.bluetooth_searching),
            activeIcon: Icon(Icons.bluetooth_searching),
            label: 'BLE Scan',
          ),

          BottomNavigationBarItem(
            icon: Icon(Icons.info_outline),
            activeIcon: Icon(Icons.info),
            label: 'Details',
          ),

          BottomNavigationBarItem(
            icon: Icon(Icons.settings_remote_outlined),
            activeIcon: Icon(Icons.settings_remote),
            label: 'Remote',
          ),

          BottomNavigationBarItem(
            icon: Icon(Icons.tune_outlined),
            activeIcon: Icon(Icons.tune),
            label: 'BLE Config',
          ),
        ],
      ),
    );
  }
}

class _DeviceSelector extends StatelessWidget {
  const _DeviceSelector({
    required this.provider,
  });

  final DeviceProvider provider;

  @override
  Widget build(BuildContext context) {
    if (provider.devices.isEmpty) {
      return const SizedBox.shrink();
    }

    return DropdownButtonFormField<String>(
      initialValue: provider.selectedDevice?.id,
      decoration: const InputDecoration(
        labelText: 'Device',
      ),
      items: provider.devices
          .map(
            (device) => DropdownMenuItem(
          value: device.id,
          child: Text(device.name),
        ),
      )
          .toList(),
      onChanged: (value) {
        if (value != null) {
          provider.selectDevice(value);
        }
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.sensors,
              size: 48,
              color: Colors.green.shade700,
            ),

            const SizedBox(height: 12),

            const Text(
              'No devices connected yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 8),

            const Text(
              'Use Bluetooth to connect to a nearby ARU, '
                  'or wait for cloud devices once the backend '
                  'is linked.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}