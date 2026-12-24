import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/permissions/ble_permissions.dart';
import '../../providers/device_provider.dart';
import '../ble_config/ble_config_screen.dart';

class BleScanScreen extends StatefulWidget {
  const BleScanScreen({super.key});

  @override
  State<BleScanScreen> createState() => _BleScanScreenState();
}

class _BleScanScreenState extends State<BleScanScreen> {
  bool _permissionsGranted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepareScan());
  }

  Future<void> _prepareScan() async {
    final granted = await BlePermissions.request();
    if (!mounted) return;

    setState(() => _permissionsGranted = granted);
    if (granted) {
      await context.read<DeviceProvider>().startBleScan();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('BLE Device Scan')),
      body: Consumer<DeviceProvider>(
        builder: (context, provider, _) {
          if (!_permissionsGranted) {
            return _MessageState(
              icon: Icons.bluetooth_disabled,
              title: 'Bluetooth permission required',
              message:
                  'Grant Bluetooth and location permissions to discover nearby ARU devices.',
              actionLabel: 'Try Again',
              onAction: _prepareScan,
            );
          }

          if (provider.isScanning) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Scanning for ARU devices...'),
                ],
              ),
            );
          }

          if (provider.scanResults.isEmpty) {
            return _MessageState(
              icon: Icons.search_off,
              title: 'No ARU devices found',
              message:
                  'Make sure your recording unit is powered on and advertising with a name starting with "ARU".',
              actionLabel: 'Scan Again',
              onAction: () => provider.startBleScan(),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: provider.scanResults.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final result = provider.scanResults[index];
              final isConnected =
                  provider.bleConnectedDevice?.bleRemoteId == result.remoteId;

              return Card(
                child: ListTile(
                  leading: Icon(
                    isConnected ? Icons.bluetooth_connected : Icons.bluetooth,
                    color: isConnected ? Colors.green : null,
                  ),
                  title: Text(result.name),
                  subtitle: Text('Signal: ${result.rssi} dBm'),
                  trailing: provider.isLoading && !isConnected
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : FilledButton(
                          onPressed: isConnected
                              ? () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const BleConfigScreen(),
                                    ),
                                  );
                                }
                              : () => provider.connectBle(result.remoteId),
                          child: Text(isConnected ? 'Configure' : 'Connect'),
                        ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _MessageState extends StatelessWidget {
  const _MessageState({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 56, color: Colors.grey.shade600),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}
