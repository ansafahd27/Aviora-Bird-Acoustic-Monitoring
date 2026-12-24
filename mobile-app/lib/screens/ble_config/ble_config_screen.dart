import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_config.dart';
import '../../models/recording_schedule.dart';
import '../../providers/device_provider.dart';

class BleConfigScreen extends StatefulWidget {
  const BleConfigScreen({super.key});

  @override
  State<BleConfigScreen> createState() => _BleConfigScreenState();
}

class _BleConfigScreenState extends State<BleConfigScreen> {
  final _ssidController = TextEditingController();
  final _passwordController = TextEditingController();

  RecordingSchedule? _schedule;

  bool _loading = true;
  bool _savingWifi = false;

  String? _wifiFeedback;

  @override
  void initState() {
    super.initState();
    _loadSchedule();
  }

  Future<void> _loadSchedule() async {
    try {
      final schedule = await context.read<DeviceProvider>().loadSchedule();

      if (!mounted) return;

      setState(() {
        _schedule = schedule;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() => _loading = false);

      _showMessage('Could not load schedule: $error');
    }
  }

  @override
  void dispose() {
    _ssidController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _saveWifi() async {
    final provider = context.read<DeviceProvider>();

    if (provider.bleConnectedDevice == null) {
      _showMessage('Connect to an ARU using BLE Scan first.');
      return;
    }

    final ssid = _ssidController.text.trim();
    final password = _passwordController.text;

    if (ssid.isEmpty) {
      _showMessage('Please enter a Wi-Fi network name.');
      return;
    }

    if (password.isEmpty) {
      _showMessage('Please enter a Wi-Fi password.');
      return;
    }

    setState(() {
      _savingWifi = true;
      _wifiFeedback = null;
    });

    try {
      await provider.saveWifiCredentials(ssid: ssid, password: password);
      await provider.saveLastBleConfiguration({'type': 'wifi', 'ssid': ssid});

      if (!mounted) return;

      setState(() {
        _wifiFeedback = AppConfig.useMockBle
            ? 'Mock Wi-Fi configuration accepted for "$ssid". '
                  'No credentials were sent to physical hardware.'
            : 'Wi-Fi configuration request completed for "$ssid". '
                  'Device connection has not been verified.';
      });

      // Clear the password after processing.
      _passwordController.clear();

      _showMessage(
        AppConfig.useMockBle
            ? 'Mock Wi-Fi configuration accepted.'
            : 'Wi-Fi configuration request completed.',
      );
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _wifiFeedback = 'Wi-Fi configuration failed: $error';
      });

      _showMessage('Unable to save Wi-Fi configuration.');
    } finally {
      if (mounted) {
        setState(() => _savingWifi = false);
      }
    }
  }

  Future<void> _saveSchedule() async {
    if (_schedule == null) return;

    try {
      final deviceProvider = context.read<DeviceProvider>();
      await deviceProvider.saveSchedule(_schedule!);
      await deviceProvider.saveLastBleConfiguration({
        'type': 'schedule',
        ..._schedule!.toJson(),
      });

      if (!mounted) return;

      _showMessage(
        AppConfig.useMockBle
            ? 'Mock recording schedule saved.'
            : 'Recording schedule request completed.',
      );
    } catch (error) {
      _showMessage('Could not save schedule: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DeviceProvider>();

    final isConnected = provider.bleConnectedDevice != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Local BLE Configuration')),

      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Wi-Fi Setup',
                  style: Theme.of(context).textTheme.titleMedium,
                ),

                const SizedBox(height: 8),

                TextField(
                  controller: _ssidController,
                  decoration: const InputDecoration(labelText: 'Wi-Fi SSID'),
                ),

                const SizedBox(height: 8),

                TextField(
                  controller: _passwordController,
                  decoration: const InputDecoration(
                    labelText: 'Wi-Fi Password',
                  ),
                  obscureText: true,
                ),

                const SizedBox(height: 12),

                FilledButton.icon(
                  onPressed: isConnected && !_savingWifi ? _saveWifi : null,
                  icon: const Icon(Icons.wifi),
                  label: Text(
                    _savingWifi ? 'Sending...' : 'Send Wi-Fi to Device',
                  ),
                ),

                if (_savingWifi) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                ],

                if (_wifiFeedback != null) ...[
                  const SizedBox(height: 12),

                  Card(
                    color: AppConfig.useMockBle
                        ? Colors.green.shade50
                        : Colors.blue.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        _wifiFeedback!,
                        style: const TextStyle(color: Colors.black87),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 24),

                Text(
                  'Recording Schedule',
                  style: Theme.of(context).textTheme.titleMedium,
                ),

                const SizedBox(height: 8),

                if (_schedule != null) ...[
                  SwitchListTile(
                    title: const Text('Scheduled recording'),
                    value: _schedule!.enabled,
                    onChanged: (value) {
                      setState(() {
                        _schedule = _schedule!.copyWithEnabled(value);
                      });
                    },
                  ),

                  ListTile(
                    title: const Text('Start time'),
                    subtitle: Text(
                      _formatTime(_schedule!.startHour, _schedule!.startMinute),
                    ),
                    trailing: const Icon(Icons.schedule),
                    onTap: () => _pickTime(isStart: true),
                  ),

                  ListTile(
                    title: const Text('End time'),
                    subtitle: Text(
                      _formatTime(_schedule!.endHour, _schedule!.endMinute),
                    ),
                    trailing: const Icon(Icons.schedule),
                    onTap: () => _pickTime(isStart: false),
                  ),

                  const SizedBox(height: 8),

                  FilledButton(
                    onPressed: isConnected ? _saveSchedule : null,
                    child: const Text('Save Schedule'),
                  ),
                ],

                const SizedBox(height: 24),

                OutlinedButton.icon(
                  onPressed: isConnected
                      ? () async {
                          await provider.disconnectBle();

                          if (!mounted) return;

                          _showMessage('BLE device disconnected.');
                        }
                      : null,
                  icon: const Icon(Icons.bluetooth_disabled),
                  label: const Text('Disconnect BLE'),
                ),
              ],
            ),
    );
  }

  String _formatTime(int hour, int minute) {
    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  Future<void> _pickTime({required bool isStart}) async {
    if (_schedule == null) return;

    final initial = TimeOfDay(
      hour: isStart ? _schedule!.startHour : _schedule!.endHour,
      minute: isStart ? _schedule!.startMinute : _schedule!.endMinute,
    );

    final picked = await showTimePicker(context: context, initialTime: initial);

    if (picked == null || !mounted) return;

    setState(() {
      _schedule = isStart
          ? RecordingSchedule(
              startHour: picked.hour,
              startMinute: picked.minute,
              endHour: _schedule!.endHour,
              endMinute: _schedule!.endMinute,
              enabled: _schedule!.enabled,
            )
          : RecordingSchedule(
              startHour: _schedule!.startHour,
              startMinute: _schedule!.startMinute,
              endHour: picked.hour,
              endMinute: picked.minute,
              enabled: _schedule!.enabled,
            );
    });
  }
}

extension on RecordingSchedule {
  RecordingSchedule copyWithEnabled(bool enabled) {
    return RecordingSchedule(
      startHour: startHour,
      startMinute: startMinute,
      endHour: endHour,
      endMinute: endMinute,
      enabled: enabled,
    );
  }
}
