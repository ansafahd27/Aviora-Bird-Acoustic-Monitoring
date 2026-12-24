import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:provider/provider.dart';
import '../../core/permissions/ble_permissions.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/base_station_provider.dart';
import '../../providers/device_provider.dart';
import '../../services/api/api_service.dart';
import '../../services/ble/aru_ble_nus_client.dart';
import '../../services/ble/aru_password_store.dart';
import '../../services/ble/ble_constants.dart';

class BleAddAruScreen extends StatefulWidget {
  const BleAddAruScreen({super.key});

  @override
  State<BleAddAruScreen> createState() => _BleAddAruScreenState();
}

class _BleAddAruScreenState extends State<BleAddAruScreen> {
  int _currentStep =
      0; // 0: Instructions, 1: Scan, 2: Password Auth, 3: Verify GATT, 4: Register

  // Step 2 & 3 State
  ScanResult? _selectedScanResult;
  final TextEditingController _passwordController = TextEditingController(
    text: AruPasswordStore.defaultPassword,
  );
  bool _obscurePassword = true;
  bool _isAuthenticating = false;
  String? _authError;
  AruBleNusClient? _activeNusClient;

  // Step 4 Verification State
  bool _isVerifying = false;
  String? _verificationResponse;
  String? _hardwareUid;

  // Step 5 Registration State
  final TextEditingController _displayNameController = TextEditingController();
  String? _selectedBaseStationId;
  bool _isRegistering = false;
  bool _holdConnectionOnExit = false;

  int? _asInt(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<BaseStationProvider>().loadBaseStations();
    });
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _displayNameController.dispose();
    if (!_holdConnectionOnExit) {
      _activeNusClient?.dispose();
    }
    super.dispose();
  }

  void _nextStep() {
    setState(() {
      _currentStep++;
    });
  }

  void _prevStep() {
    if (_currentStep > 0) {
      setState(() {
        _currentStep--;
      });
    }
  }

  // --- Step 2: Scan ---
  Future<void> _startScanning() async {
    final granted = await BlePermissions.request();
    if (!granted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Bluetooth & Location permissions required.'),
          ),
        );
      }
      return;
    }

    try {
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 12),
        androidScanMode: AndroidScanMode.lowLatency,
      );
    } catch (e) {
      debugPrint('Scan error: $e');
    }
  }

  // --- Step 3: Password Authentication via NUS ---
  Future<void> _authenticateDevice() async {
    if (_selectedScanResult == null) {
      setState(() {
        _authError = 'Select a real ARU from the BLE scan before continuing.';
      });
      return;
    }

    setState(() {
      _isAuthenticating = true;
      _authError = null;
    });

    try {
      final device = _selectedScanResult!.device;
      await device.connect(timeout: const Duration(seconds: 10));

      // Request a large MTU for firmware JSON responses.
      try {
        await device.requestMtu(BleConstants.preferredMtu);
      } catch (_) {}

      // Discover NUS Services
      final services = await device.discoverServices();
      BluetoothCharacteristic? rxChar;
      BluetoothCharacteristic? txChar;

      for (final s in services) {
        final sUuid = s.uuid.toString().toUpperCase();
        if (sUuid == BleConstants.nusServiceUuid.toUpperCase()) {
          for (final c in s.characteristics) {
            final cUuid = c.uuid.toString().toUpperCase();
            if (cUuid == BleConstants.nusRxCharacteristicUuid.toUpperCase()) {
              rxChar = c;
            } else if (cUuid ==
                BleConstants.nusTxCharacteristicUuid.toUpperCase()) {
              txChar = c;
            }
          }
        }
      }

      if (rxChar != null && txChar != null) {
        await txChar.setNotifyValue(true);
        _activeNusClient?.dispose();
        _activeNusClient = AruBleNusClient(
          device: device,
          rxChar: rxChar,
          txChar: txChar,
        );

        final authResult = await _activeNusClient!.authenticate(
          _passwordController.text.trim(),
        );

        if (authResult == AruNusAuthState.authenticated) {
          setState(() {
            _isAuthenticating = false;
            _currentStep = 3;
          });
          _verifyAruGatt();
        } else {
          setState(() {
            _isAuthenticating = false;
            _authError =
                'Authentication failed. Please verify the device password.';
          });
        }
      } else {
        // Fallback for v1.0 firmware without NUS
        setState(() {
          _isAuthenticating = false;
          _currentStep = 3;
        });
        _verifyAruGatt();
      }
    } catch (e) {
      setState(() {
        _isAuthenticating = false;
        _authError = 'Connection/Auth error: $e';
      });
    }
  }

  // --- Step 4: Verify NUS / GATT & Query Factory Hardware UID ---
  Future<void> _verifyAruGatt() async {
    if (_selectedScanResult == null) {
      setState(() {
        _verificationResponse =
            'No ARU selected. Scan and connect to a real device before provisioning.';
      });
      return;
    }

    setState(() {
      _isVerifying = true;
      _verificationResponse = null;
    });

    try {
      if (_activeNusClient != null) {
        final info = await _activeNusClient!.getInfo();
        final hardwareUid =
            (info['hardwareUid'] ?? info['hardwareUID'] ?? info['hardware_uid'])
                ?.toString()
                .trim() ??
            '';
        if (hardwareUid.isEmpty) {
          throw StateError('ARU GET_INFO did not return hardwareUid.');
        }
        if (!mounted) return;
        _hardwareUid = hardwareUid;
        _verificationResponse = 'NUS verified. Hardware UID: $hardwareUid';
      } else {
        throw StateError(
          'This ARU does not expose the NUS provisioning service.',
        );
      }

      setState(() {
        _isVerifying = false;
        _displayNameController.clear();
      });

      final baseStations = context.read<BaseStationProvider>().baseStations;
      if (baseStations.isNotEmpty && _selectedBaseStationId == null) {
        _selectedBaseStationId = baseStations.first.id;
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isVerifying = false;
        _verificationResponse =
            'Could not read the factory hardware UID. Reconnect and try again.';
      });
    }
  }

  // --- Step 5: Register ARU ---
  Future<void> _completeRegistration() async {
    setState(() => _isRegistering = true);
    final devProvider = context.read<DeviceProvider>();
    final baseStationProvider = context.read<BaseStationProvider>();

    String? reservationId;
    String? reservedAruId;
    var provisioningStep = 'requesting reservation';
    final api = ApiService();
    try {
      final hardwareUid = _hardwareUid?.trim() ?? '';
      final displayName = _displayNameController.text.trim();
      final organizationId = devProvider.currentOrgId?.trim() ?? '';
      final baseId = _selectedBaseStationId?.trim();
      final baseStation = baseId == null
          ? null
          : baseStationProvider.getById(baseId);
      if (hardwareUid.isEmpty) {
        throw StateError(
          'Read the ARU hardware UID from GET_INFO before provisioning.',
        );
      }
      if (displayName.isEmpty) {
        throw StateError('Enter the researcher-visible ARU name.');
      }
      if (baseId == null || baseId.isEmpty || baseStation == null) {
        throw StateError(
          'Select an assigned Base Station before provisioning.',
        );
      }
      if (organizationId.isEmpty) {
        throw StateError('No organization is selected for this session.');
      }
      if (_activeNusClient == null) {
        throw StateError('NUS is required to provision the ARU identity.');
      }

      final reservationResponse = await api.reserveAru(
        organizationId: organizationId,
        baseId: baseId,
        deviceUid: hardwareUid,
      );
      provisioningStep = 'validating reservation';
      final reservation = Map<String, dynamic>.from(reservationResponse);
      final provisioningData = reservationResponse['provisioning'];
      if (provisioningData is Map) {
        reservation.addAll(Map<String, dynamic>.from(provisioningData));
      }
      final reservationData = reservationResponse['reservation'];
      if (reservationData is Map) {
        reservation.addAll(Map<String, dynamic>.from(reservationData));
      }
      reservationId = reservation['reservationId']?.toString();
      reservedAruId = reservation['aruId']?.toString().toUpperCase();
      final networkConfig = reservation['networkConfig'] is Map
          ? Map<String, dynamic>.from(reservation['networkConfig'] as Map)
          : <String, dynamic>{};
      final loraAddress = _asInt(
        reservation['loraAddress'] ?? reservation['aruAddress'],
      );
      final networkId = reservation['networkId']?.toString() ?? '';
      final syncWord = _asInt(
        reservation['syncWord'] ?? networkConfig['syncWord'],
      );
      final authorization =
          (reservation['provisioningAuthorization'] ??
                  reservation['oneTimeAuthorization'] ??
                  reservation['provisioningToken'] ??
                  reservation['authorization'])
              ?.toString() ??
          '';
      final baseUid =
          (reservation['baseUid'] ?? baseStation.hardwareUid)
              ?.toString()
              .trim() ??
          '';
      final baseAddress =
          _asInt(reservation['baseAddress']) ?? baseStation.loraAddress;
      final reservationStatus = reservation['status']?.toString().toUpperCase();

      final invalidFields = <String>[];
      if (reservedAruId == null || reservedAruId.isEmpty) {
        invalidFields.add('aruId');
      }
      if (reservationId == null || reservationId.isEmpty) {
        invalidFields.add('reservationId');
      }
      if (loraAddress == null || loraAddress < 256 || loraAddress > 32767) {
        invalidFields.add('loraAddress (expected 256–32767)');
      }
      if (networkId.isEmpty) invalidFields.add('networkId');
      if (syncWord == null || syncWord < 0 || syncWord > 255) {
        invalidFields.add('syncWord (expected 0–255)');
      }
      if (authorization.isEmpty) {
        invalidFields.add('provisioningAuthorization');
      }
      if (baseUid.isEmpty) invalidFields.add('baseUid');
      if (baseAddress == null || baseAddress < 1 || baseAddress > 255) {
        invalidFields.add('baseAddress (expected 1–255)');
      }
      if (reservationStatus != null && reservationStatus != 'RESERVED') {
        invalidFields.add('status (expected RESERVED)');
      }
      if (invalidFields.isNotEmpty) {
        throw FormatException(
          'Backend ARU reservation has invalid fields: '
          '${invalidFields.join(', ')}.',
        );
      }
      final validAruId = reservedAruId!;
      final validReservationId = reservationId!;
      final validLoraAddress = loraAddress!;
      final validSyncWord = syncWord!;
      final validBaseAddress = baseAddress!;
      final validBaseId = baseId;

      provisioningStep = 'binding reservation';
      await api.bindAruReservation(
        organizationId: organizationId,
        aruId: validAruId,
        reservationId: validReservationId,
        deviceUid: hardwareUid,
      );

      provisioningStep = 'writing ARU identity over BLE';
      final identitySaved = await _activeNusClient!.setIdentity(
        requestId: 'PROV_${DateTime.now().millisecondsSinceEpoch}',
        hardwareUid: '',
        organizationId: organizationId,
        aruId: validAruId,
        displayName: displayName,
        baseId: validBaseId,
      );
      if (!identitySaved) {
        throw StateError('ARU rejected its reserved provisioning identity.');
      }
      await _activeNusClient!.setName(displayName);
      provisioningStep = 'writing network assignment over BLE';
      await _activeNusClient!.setAssignment(
        requestId: 'ASSIGN_${DateTime.now().millisecondsSinceEpoch}',
        networkId: networkId,
        aruAddress: validLoraAddress,
        baseUid: baseUid,
        baseId: validBaseId,
        baseAddress: validBaseAddress,
        organizationId: organizationId,
        aruId: validAruId,
        syncWord: validSyncWord,
        provisioningAuthorization: authorization,
      );
      provisioningStep = 'setting Base Station over BLE';
      final baseSaved = await _activeNusClient!.setBaseStation(validBaseId);
      if (!baseSaved) {
        throw StateError(
          'ARU did not acknowledge the Base Station assignment.',
        );
      }
      final aruStatus = await _activeNusClient!.getStatus();
      if (aruStatus.baseId != validBaseId) {
        throw StateError(
          'ARU status did not confirm Base Station $validBaseId.',
        );
      }
      provisioningStep = 'verifying ARU configuration over BLE';
      final info = await _activeNusClient!.getInfo();
      final reportedAddress = _asInt(info['aruAddress'] ?? info['loraAddress']);
      if (reportedAddress != validLoraAddress ||
          info['networkId']?.toString() != networkId ||
          info['baseId']?.toString() != validBaseId ||
          (info['organizationId'] ?? info['orgId'])?.toString() !=
              organizationId ||
          info['aruId']?.toString() != validAruId ||
          _asInt(info['baseAddress']) != validBaseAddress ||
          _asInt(info['syncWord']) != validSyncWord) {
        throw StateError(
          'ARU did not confirm the reserved network, address, Base, and sync word.',
        );
      }
      provisioningStep = 'saving ARU name to organization record';
      await devProvider.persistAruDisplayName(
        deviceId: validAruId,
        displayName: displayName,
      );
      provisioningStep = 'confirming provisioning with backend';
      await api.confirmAruProvisioning(
        organizationId: organizationId,
        aruId: validAruId,
        reservationId: validReservationId,
        deviceUid: hardwareUid,
      );

      // Hand off the active BLE connection to the app's persistent DeviceProvider/BleService
      if (_selectedScanResult != null) {
        _holdConnectionOnExit = true;
        await devProvider.adoptConnectedBleDevice(
          _selectedScanResult!.device,
          nusClient: _activeNusClient,
          knownDeviceId: validAruId,
          displayName: displayName,
        );
      }

      await devProvider.refreshDevices();

      await Future.delayed(const Duration(milliseconds: 500));

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Successfully registered $displayName! BLE connection held active.',
            ),
            backgroundColor: AppColors.success,
          ),
        );
        Navigator.of(context).pop();
      }
    } catch (error) {
      debugPrint('ARU provisioning failed while $provisioningStep: $error');
      if (reservationId != null &&
          reservationId.isNotEmpty &&
          reservedAruId != null &&
          reservedAruId.isNotEmpty) {
        try {
          await api.failAruProvisioning(
            organizationId: devProvider.currentOrgId ?? '',
            aruId: reservedAruId,
            reservationId: reservationId,
          );
        } catch (failureError) {
          debugPrint('Could not mark ARU reservation retryable: $failureError');
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Provisioning failed: $error')));
      }
    } finally {
      if (mounted) setState(() => _isRegistering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Add & Provision ARU'), elevation: 0),
      body: Column(
        children: [
          _buildProgressIndicator(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: _buildStepContent(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressIndicator() {
    const steps = [
      'Instructions',
      'Scan',
      'Authenticate',
      'Verify',
      'Register',
    ];
    return Container(
      color: AppColors.surface,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      child: Row(
        children: List.generate(steps.length, (i) {
          final isDone = i < _currentStep;
          final isCurrent = i == _currentStep;
          return Expanded(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 2,
                        color: i == 0
                            ? Colors.transparent
                            : (isDone || isCurrent
                                  ? AppColors.primary
                                  : AppColors.border),
                      ),
                    ),
                    CircleAvatar(
                      radius: 12,
                      backgroundColor: isDone
                          ? AppColors.primary
                          : (isCurrent ? AppColors.accent : AppColors.border),
                      child: isDone
                          ? const Icon(
                              Icons.check,
                              size: 14,
                              color: Colors.white,
                            )
                          : Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                color: isCurrent
                                    ? Colors.white
                                    : AppColors.textSecondary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                    ),
                    Expanded(
                      child: Container(
                        height: 2,
                        color: i == steps.length - 1
                            ? Colors.transparent
                            : (isDone ? AppColors.primary : AppColors.border),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  steps[i],
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                    color: isCurrent
                        ? AppColors.textPrimary
                        : AppColors.textMuted,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _buildStepContent() {
    switch (_currentStep) {
      case 0:
        return _buildStep0Instructions();
      case 1:
        return _buildStep1Scan();
      case 2:
        return _buildStep2Auth();
      case 3:
        return _buildStep3Verify();
      case 4:
        return _buildStep4Register();
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildStep0Instructions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Step 1: Prepare the ARU for Pairing',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: AppSpacing.sm),
        const Text(
          'Follow the hardware steps below to initiate Bluetooth advertising on the ARU:',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: AppSpacing.md),
        _buildInstructionCard(
          number: '1',
          title: 'Power ON the ARU',
          description:
              'Ensure battery or DC power is securely attached and the power switch is ON.',
        ),
        _buildInstructionCard(
          number: '2',
          title: 'Locate Physical SW1 Push Button',
          description:
              'Locate button SW1 on the side/front panel of the ARU enclosure.',
        ),
        _buildInstructionCard(
          number: '3',
          title: 'Press & Hold for > 5 Seconds',
          description:
              'Hold SW1 firmly until the Red LED status begins blinking.',
        ),
        _buildInstructionCard(
          number: '4',
          title: 'Release & Observe LED Status',
          description:
              'Blue Blinking: Ready to connect.\nGreen ON: BLE connection active.\nBoth OFF: Inactive mode.',
        ),
        const SizedBox(height: AppSpacing.lg),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () {
              _nextStep();
              _startScanning();
            },
            icon: const Icon(Icons.bluetooth_searching, color: Colors.white),
            label: const Text(
              'I Have Done This · Scan for ARUs',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInstructionCard({
    required String number,
    required String title,
    required String description,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: AppColors.primarySoft,
            child: Text(
              number,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.primary,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep1Scan() {
    return StreamBuilder<List<ScanResult>>(
      stream: FlutterBluePlus.scanResults,
      builder: (context, snapshot) {
        final results = snapshot.data ?? [];
        final aruResults = results.where((r) {
          final advName = r.advertisementData.advName;
          final platName = r.device.platformName;
          final name = (advName.isNotEmpty ? advName : platName).toUpperCase();
          final hasService = r.advertisementData.serviceUuids.any((u) {
            final str = u.str.toUpperCase();
            return str == BleConstants.nusServiceUuid.toUpperCase() ||
                str == BleConstants.aruServiceUuid.toUpperCase();
          });
          return hasService ||
              name.contains('AVIORA') ||
              name.contains('ARU') ||
              name.isNotEmpty;
        }).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Step 2: Nearby ARU Devices',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                StreamBuilder<bool>(
                  stream: FlutterBluePlus.isScanning,
                  builder: (context, scanSnap) {
                    final scanning = scanSnap.data ?? false;
                    return scanning
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : IconButton(
                            icon: const Icon(Icons.refresh),
                            onPressed: _startScanning,
                          );
                  },
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Select your ARU device (e.g. ${BleConstants.nusDeviceName}) from the list below:',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (aruResults.isEmpty)
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.bluetooth_searching,
                      size: 40,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    const Text('Scanning for advertising ARUs...'),
                    const SizedBox(height: AppSpacing.sm),
                    const Text(
                      'No ARU is advertising yet. Wake the device and scan again.',
                      style: TextStyle(color: AppColors.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else
              ...aruResults.map((r) {
                final advName = r.advertisementData.advName;
                final platName = r.device.platformName;
                final name = advName.isNotEmpty
                    ? advName
                    : (platName.isNotEmpty ? platName : 'Aviora ARU Device');
                return Container(
                  margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: ListTile(
                    leading: const Icon(
                      Icons.sensors,
                      color: AppColors.primary,
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      'ID: ${r.device.remoteId.str} · RSSI: ${r.rssi} dBm',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      _selectedScanResult = r;
                      _nextStep();
                    },
                  ),
                );
              }),
          ],
        );
      },
    );
  }

  Widget _buildStep2Auth() {
    final devName =
        _selectedScanResult?.advertisementData.advName.isNotEmpty == true
        ? _selectedScanResult!.advertisementData.advName
        : 'Selected ARU';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Step 3: Device Authentication',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Authenticate with $devName before device provisioning.',
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: AppSpacing.md),

        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: AppColors.demoSoft,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.demo.withValues(alpha: 0.3)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Icon(Icons.shield_outlined, size: 20, color: AppColors.demo),
              SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Security: Passwords are device credentials, not user accounts. Challenge-response authentication protects credentials from cleartext BLE interception.',
                  style: TextStyle(fontSize: 11, color: AppColors.demo),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        TextField(
          controller: _passwordController,
          obscureText: _obscurePassword,
          decoration: InputDecoration(
            labelText: 'ARU Device Password',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePassword ? Icons.visibility : Icons.visibility_off,
              ),
              onPressed: () {
                setState(() => _obscurePassword = !_obscurePassword);
              },
            ),
          ),
        ),
        if (_authError != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            _authError!,
            style: const TextStyle(color: AppColors.danger, fontSize: 12),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),

        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _isAuthenticating ? null : _authenticateDevice,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: _isAuthenticating
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : const Text(
                    'Connect & Authenticate',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: TextButton(
            onPressed: _prevStep,
            child: const Text('Back to Scanning'),
          ),
        ),
      ],
    );
  }

  Widget _buildStep3Verify() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Step 4: Verify BLE Service & Factory Hardware UID',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: AppSpacing.xs),
        const Text(
          'Connecting to Nordic UART Service (NUS) and reading the physical hardware UID...',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: AppSpacing.md),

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
                  Icon(Icons.check_circle, color: AppColors.success, size: 20),
                  SizedBox(width: AppSpacing.sm),
                  Text(
                    'BLE Service Connected & Authenticated',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const Divider(height: 24),
              const Text(
                'NUS Service UUID:',
                style: TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
              const Text(
                BleConstants.nusServiceUuid,
                style: TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Factory hardware UID:',
                style: TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
              Text(
                _hardwareUid ?? 'Querying...',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Device Response:',
                style: TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Text(
                  _verificationResponse ?? 'Reading...',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _isVerifying ? null : _nextStep,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: const Text(
              'Proceed to Device Registration',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStep4Register() {
    final baseStations = context.watch<BaseStationProvider>().baseStations;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Step 5: Register ARU in System',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: AppSpacing.xs),
        const Text(
          'Assign an operator display name and link to a Base Station gateway.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: AppSpacing.md),

        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.badge_outlined),
          title: Text('ARU ID'),
          subtitle: Text(
            'Assigned by the backend when provisioning starts and saved permanently on the ARU.',
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        if (_hardwareUid != null)
          InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Factory hardware UID',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.memory_outlined),
            ),
            child: Text(_hardwareUid!),
          ),
        const SizedBox(height: AppSpacing.md),

        TextField(
          controller: _displayNameController,
          decoration: const InputDecoration(
            labelText: 'Custom ARU Display Name',
            hintText: 'e.g. North Ridge · Canopy A',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.label_outline),
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        const Text(
          'Assign to Base Station (One ARU belongs to One Base Station):',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.xs),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.border),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              value: _selectedBaseStationId,
              hint: const Text('Select Base Station Gateway'),
              items: baseStations.map((bs) {
                return DropdownMenuItem<String>(
                  value: bs.id,
                  child: Text('${bs.name} (${bs.id})'),
                );
              }).toList(),
              onChanged: (val) {
                setState(() => _selectedBaseStationId = val);
              },
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _isRegistering ? null : _completeRegistration,
            icon: const Icon(Icons.check, color: Colors.white),
            label: _isRegistering
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : const Text(
                    'Complete Registration & Save',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}
