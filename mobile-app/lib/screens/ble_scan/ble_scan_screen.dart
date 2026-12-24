import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/permissions/ble_permissions.dart';
import '../../models/aru_device.dart';
import '../../providers/device_provider.dart';
import '../../services/ble/aru_password_store.dart';
import '../../services/ble/ble_constants.dart';
import '../../services/ble/ble_service.dart';

enum ScanStep { instructions, scanning, pairing, success }

class BleScanScreen extends StatefulWidget {
  const BleScanScreen({super.key});

  @override
  State<BleScanScreen> createState() => _BleScanScreenState();
}

class _BleScanScreenState extends State<BleScanScreen> {
  ScanStep _currentStep = ScanStep.instructions;
  final _passwordController = TextEditingController(
    text: AruPasswordStore.defaultPassword,
  );
  final bool _obscurePassword = true;
  String? _customName;
  AruDevice? _verifiedDevice;
  String? _stepError;
  int _scanSecondsRemaining = 20;
  Timer? _countdownTimer;
  bool _filterAvioraOnly = false;
  bool _hideUnnamed = true;

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _passwordController.dispose();
    super.dispose();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() => _scanSecondsRemaining = 20);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_scanSecondsRemaining > 1) {
        setState(() => _scanSecondsRemaining--);
      } else {
        timer.cancel();
      }
    });
  }

  Future<void> _initiateScan() async {
    setState(() => _stepError = null);

    final permissionsGranted = await BlePermissions.request();
    if (!mounted) return;

    if (!permissionsGranted) {
      setState(() {
        _stepError =
            'Bluetooth or Location permissions not granted, or Bluetooth is OFF.\n'
            'Please enable Bluetooth and grant permissions, then try again.';
      });
      return;
    }

    setState(() => _currentStep = ScanStep.scanning);
    _startCountdown();

    try {
      await context.read<DeviceProvider>().startBleScan();
    } catch (e) {
      if (!mounted) return;
      setState(() => _stepError = 'Failed to start scan: $e');
    }
  }

  Future<void> _connectAndVerify(BleScanResult result) async {
    _countdownTimer?.cancel();
    final provider = context.read<DeviceProvider>();
    final registeredDeviceIds = provider.devices
        .map((device) => device.id)
        .toSet();
    String? knownDeviceId;
    for (final device in provider.devices) {
      if (device.bleRemoteId == result.remoteId) {
        knownDeviceId = device.id;
        break;
      }
    }
    await provider.stopBleScan();

    final savedPassword = await AruPasswordStore.read(result.remoteId);
    final password = await _promptForPassword(
      deviceName: result.name.isNotEmpty ? result.name : result.remoteId,
      initialPassword: (savedPassword != null && savedPassword.isNotEmpty)
          ? savedPassword
          : AruPasswordStore.defaultPassword,
    );
    if (password == null || !mounted) return;
    _passwordController.text = password;

    setState(() {
      _currentStep = ScanStep.pairing;
      _stepError = null;
    });

    try {
      final verified = await provider.connectBle(
        result.remoteId,
        password: _passwordController.text.trim(),
      );
      if (!mounted) return;
      if (knownDeviceId != null || registeredDeviceIds.contains(verified.id)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Reconnected to ${verified.name}')),
        );
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _verifiedDevice = verified;
        _currentStep = ScanStep.success;
      });
    } catch (e) {
      if (!mounted) return;
      if (e.toString().toLowerCase().contains('authentication failed')) {
        await AruPasswordStore.clear(
          deviceId: knownDeviceId,
          remoteId: result.remoteId,
        );
        _passwordController.clear();
      }
      setState(() {
        _currentStep = ScanStep.scanning;
        _stepError =
            e.toString().toLowerCase().contains('authentication failed')
            ? 'The saved ARU password was rejected. Enter the current device password and try again.'
            : 'Connection / Verification Error:\n$e\n\n'
                  'Ensure the ARU is nearby, the red LED is blinking, '
                  'and the button was held for 3 s during startup.';
      });
    }
  }

  Future<String?> _promptForPassword({
    required String deviceName,
    required String initialPassword,
  }) async {
    final controller = TextEditingController(text: initialPassword);
    bool obscure = true;
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Connect to $deviceName'),
          content: TextField(
            controller: controller,
            obscureText: obscure,
            decoration: InputDecoration(
              labelText: 'Device Password',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(obscure ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setDialogState(() => obscure = !obscure),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Connect'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveAndFinish() async {
    final device = _verifiedDevice;
    if (device == null) return;
    try {
      final name = _customName?.trim();
      await context.read<DeviceProvider>().registerDeviceWithCustomName(
        device.id,
        name?.isNotEmpty == true ? name! : device.name,
        bleRemoteId: device.bleRemoteId,
        hardwareUid: device.hardwareUid,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not register ARU: $error')),
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _currentStep == ScanStep.success ? 'Register ARU' : 'Connect ARU',
        ),
        actions: [
          if (_currentStep == ScanStep.scanning)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Rescan',
              onPressed: _initiateScan,
            ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_stepError != null) ...[
                _ErrorBanner(message: _stepError!),
                const SizedBox(height: 10),
              ],
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: _buildCurrentStepView(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentStepView() {
    switch (_currentStep) {
      case ScanStep.instructions:
        return _buildInstructionsView();
      case ScanStep.scanning:
        return _buildScanningView();
      case ScanStep.pairing:
        return _buildPairingView();
      case ScanStep.success:
        return _buildSuccessView();
    }
  }

  // ---------------------------------------------------------------------------
  // Instructions
  // ---------------------------------------------------------------------------

  Widget _buildInstructionsView() {
    return SingleChildScrollView(
      key: const ValueKey('instructions'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.primaryContainer.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.bluetooth_searching,
                  size: 56,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  'Pair New ARU Device',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  'Follow the physical steps below before scanning.',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: Colors.grey.shade700),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const _InstructionItem(
            stepNumber: '1',
            icon: Icons.power_settings_new,
            title: 'Power ON the ARU',
            description:
                'Ensure the ARU is turned on and the battery is charged.',
          ),
          const _InstructionItem(
            stepNumber: '2',
            icon: Icons.touch_app,
            title: 'Hold Button (3 s) at Boot / Wake',
            description:
                'Hold the physical ARU button (GPIO19) for 3 seconds during boot/wake to enter BLE service mode.',
          ),
          _InstructionItem(
            stepNumber: '3',
            icon: Icons.lens,
            iconColor: Colors.blueAccent,
            title: 'Red LED Blinking',
            description:
                'Red LED blinking indicates the ARU is advertising as ${BleConstants.nusDeviceName}.',
          ),
          const _InstructionItem(
            stepNumber: '4',
            icon: Icons.check_circle_outline,
            iconColor: Colors.green,
            title: 'Green LED turns ON',
            description:
                'Solid green LED confirms active BLE connection & service mode.',
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _initiateScan,
            icon: const Icon(Icons.search),
            label: const Text('I Have Followed the Steps — Start Scan'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Scanning
  // ---------------------------------------------------------------------------

  Widget _buildScanningView() {
    return Consumer<DeviceProvider>(
      key: const ValueKey('scanning'),
      builder: (context, provider, _) {
        final rawResults = provider.scanResults;
        final isScanning = provider.isScanning;

        // Apply filters: optional Aviora-only, and optional hide unnamed advertising packets
        final results = rawResults.where((item) {
          if (_filterAvioraOnly && !item.isAvioraAru) return false;
          if (_hideUnnamed &&
              !item.isAvioraAru &&
              item.name == 'Unnamed BLE Device') {
            return false;
          }
          return true;
        }).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Status bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: isScanning ? Colors.blue.shade50 : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isScanning
                      ? Colors.blue.shade200
                      : Colors.grey.shade300,
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: isScanning
                        ? const CircularProgressIndicator(strokeWidth: 2.5)
                        : const Icon(Icons.timer, size: 18, color: Colors.grey),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isScanning
                          ? 'Scanning… $_scanSecondsRemaining s left'
                          : 'Scan finished.',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: isScanning
                            ? Colors.blue.shade900
                            : Colors.grey.shade800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _initiateScan,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Rescan'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Filter toggles
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilterChip(
                    selected: _filterAvioraOnly,
                    label: const Text('Aviora ARU Only'),
                    avatar: Icon(
                      Icons.sensors,
                      size: 16,
                      color: _filterAvioraOnly
                          ? Colors.white
                          : Colors.green.shade800,
                    ),
                    onSelected: (val) {
                      setState(() => _filterAvioraOnly = val);
                    },
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    selected: _hideUnnamed,
                    label: const Text('Hide Unnamed Devices'),
                    onSelected: (val) {
                      setState(() => _hideUnnamed = val);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Empty state
            if (results.isEmpty)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.radar,
                          size: 64,
                          color: Colors.grey.shade400,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          isScanning
                              ? 'Looking for nearby Bluetooth devices…'
                              : 'No matching devices found.',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isScanning
                              ? 'Make sure the ARU red LED is blinking, then wait.'
                              : (_filterAvioraOnly || _hideUnnamed)
                              ? 'Try disabling filters above or tap Rescan.'
                              : 'Hold SW1 for 5 s to restart BLE advertising, then tap Rescan.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Text(
                      'DISCOVERED DEVICES',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        letterSpacing: 1.1,
                        color: Colors.grey.shade600,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${results.length}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  itemCount: results.length,
                  separatorBuilder: (context, i) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final item = results[index];
                    return _ScanResultTile(
                      item: item,
                      onConnect: () => _connectAndVerify(item),
                    );
                  },
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Pairing
  // ---------------------------------------------------------------------------

  Widget _buildPairingView() {
    return Center(
      key: const ValueKey('pairing'),
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 52,
              height: 52,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 24),
            Text(
              'Connecting & Verifying ARU…',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              'Reading the verification characteristic. '
              'Check if the ARU green LED turns ON.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.grey.shade600,
                height: 1.4,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Success
  // ---------------------------------------------------------------------------

  Widget _buildSuccessView() {
    return SingleChildScrollView(
      key: const ValueKey('success'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.green.shade100,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check, size: 48, color: Colors.green.shade800),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'ARU Verified & Connected!',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: Colors.green.shade900,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'GATT test passed: "${BleConstants.expectedTestResponse}"\n'
            'The green LED on the ARU should now be lit.',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: Colors.grey.shade700),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Device Identification',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Colors.grey.shade600,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Hardware UID: ${_verifiedDevice?.hardwareUid ?? "Unavailable"}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  if (_verifiedDevice?.bleRemoteId != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'BLE MAC: ${_verifiedDevice!.bleRemoteId}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Builder(
            builder: (context) {
              final existing = context.read<DeviceProvider>().devices.where(
                (d) => d.id == _verifiedDevice?.id,
              );
              final isAlreadyRegistered = existing.isNotEmpty;
              final existingName = isAlreadyRegistered
                  ? existing.first.name
                  : _verifiedDevice?.name;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isAlreadyRegistered)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.green.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.check_circle,
                            color: Colors.green.shade700,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Reconnected to "$existingName" (${_verifiedDevice?.id})',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Colors.green.shade900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    TextFormField(
                      initialValue: _verifiedDevice?.name,
                      decoration: const InputDecoration(
                        labelText: 'Assign Display Name',
                        hintText: 'e.g. Field Unit #1 — North Station',
                        helperText:
                            'Customize how this ARU appears on the dashboard.',
                        prefixIcon: Icon(Icons.edit_outlined),
                      ),
                      onChanged: (val) => _customName = val,
                    ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _saveAndFinish,
                    icon: const Icon(Icons.check_circle),
                    label: Text(
                      isAlreadyRegistered
                          ? 'Done'
                          : 'Finish & Add to Dashboard',
                    ),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Reusable widgets
// ---------------------------------------------------------------------------

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.red.shade50,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.red.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: Colors.red.shade700, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: Colors.red.shade900,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A single BLE scan result card — handles overflow in both title and subtitle.
class _ScanResultTile extends StatelessWidget {
  const _ScanResultTile({required this.item, required this.onConnect});

  final BleScanResult item;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: item.isAvioraAru ? 2 : 1,
      shape: item.isAvioraAru
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: Colors.green.shade300, width: 1.5),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            // Leading icon
            CircleAvatar(
              radius: 20,
              backgroundColor: item.isAvioraAru
                  ? Colors.green.shade100
                  : Colors.blue.shade50,
              child: Icon(
                item.isAvioraAru ? Icons.sensors : Icons.bluetooth,
                size: 20,
                color: item.isAvioraAru
                    ? Colors.green.shade800
                    : Colors.blue.shade700,
              ),
            ),
            const SizedBox(width: 12),

            // Name + subtitle — Flexible prevents overflow
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Name row
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.name,
                          style: TextStyle(
                            fontWeight: item.isAvioraAru
                                ? FontWeight.bold
                                : FontWeight.w500,
                            fontSize: 14,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (item.isAvioraAru) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.green.shade100,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Aviora Unit',
                            style: TextStyle(
                              color: Colors.green.shade900,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  // RSSI + MAC — wrapped in a Row with Flexible so it won't overflow
                  DefaultTextStyle(
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.signal_cellular_alt,
                          size: 12,
                          color: Colors.grey,
                        ),
                        const SizedBox(width: 3),
                        Text('${item.rssi} dBm'),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            item.remoteId,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),

            // Connect button — fixed width so it never pushes other elements
            SizedBox(
              width: 84,
              child: FilledButton(
                onPressed: onConnect,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  textStyle: const TextStyle(fontSize: 13),
                  backgroundColor: item.isAvioraAru
                      ? null
                      : Colors.grey.shade700,
                ),
                child: const Text('Connect'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InstructionItem extends StatelessWidget {
  const _InstructionItem({
    required this.stepNumber,
    required this.icon,
    this.iconColor,
    required this.title,
    required this.description,
  });

  final String stepNumber;
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: Theme.of(context).colorScheme.primary,
            child: Text(
              stepNumber,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      icon,
                      size: 16,
                      color: iconColor ?? Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
