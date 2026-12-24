import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../providers/session_provider.dart';
import '../models/base_config_model.dart';
import '../models/base_info_model.dart';
import '../providers/base_provisioning_provider.dart';
import 'base_provisioning_status_screen.dart';

/// Screen 5: Base Configuration Form
/// Inputs:
/// - Organization ID & Name (read-only from active session context)
/// - Base Display Name
/// - Deployment Location (name, latitude, longitude)
/// - Organization Wi-Fi SSID & Password
class BaseConfigurationScreen extends StatefulWidget {
  const BaseConfigurationScreen({
    super.key,
    required this.baseId,
    this.baseInfo,
  });

  final String baseId;
  final BaseInfoModel? baseInfo;

  @override
  State<BaseConfigurationScreen> createState() =>
      _BaseConfigurationScreenState();
}

class _BaseConfigurationScreenState extends State<BaseConfigurationScreen> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _baseNameController;
  final _wifiSsidController = TextEditingController();
  final _wifiPasswordController = TextEditingController();
  final _locationNameController = TextEditingController();
  final _latController = TextEditingController();
  final _lngController = TextEditingController();

  bool _obscureWifiPassword = true;
  bool _isFetchingLocation = false;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _baseNameController = TextEditingController(
      text:
          widget.baseInfo?.deviceName.isNotEmpty == true &&
              widget.baseInfo?.deviceName != 'Aviora Base'
          ? widget.baseInfo!.deviceName
          : widget.baseId,
    );
  }

  @override
  void dispose() {
    _baseNameController.dispose();
    _wifiSsidController.dispose();
    _wifiPasswordController.dispose();
    _locationNameController.dispose();
    _latController.dispose();
    _lngController.dispose();
    super.dispose();
  }

  Future<void> _fetchCurrentLocation() async {
    setState(() => _isFetchingLocation = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('Enable location services on the phone first.');
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError(
          permission == LocationPermission.deniedForever
              ? 'Location permission is permanently denied. Enable it in phone settings.'
              : 'Location permission is required to fetch the Base location.',
        );
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      _latController.text = position.latitude.toStringAsFixed(6);
      _lngController.text = position.longitude.toStringAsFixed(6);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('Bad state: ', '')),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isFetchingLocation = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final session = context.read<SessionProvider>().session;
    final orgId = session?.organizationId.trim() ?? '';
    if (orgId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Your organization session is missing. Please sign in again.',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    if (widget.baseId.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('The Base did not report an assigned Base ID.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final deviceUid = widget.baseInfo?.deviceUid ?? '';
    setState(() => _isSubmitting = true);
    try {
      if (deviceUid.trim().isEmpty) {
        throw StateError(
          'Could not read the Base hardware UID. Reconnect to its AP and retry.',
        );
      }

      final reservation = context
          .read<BaseProvisioningProvider>()
          .baseReservation;
      if (reservation == null) {
        throw StateError(
          'The backend Base reservation has expired. Start again.',
        );
      }
      final reservedBaseId = (reservation['baseId'] ?? '').toString();
      final reservationId = (reservation['reservationId'] ?? '').toString();
      if (reservedBaseId != widget.baseId.trim().toUpperCase() ||
          reservationId.isEmpty) {
        throw const FormatException(
          'Backend returned an invalid Base reservation.',
        );
      }

      final provisioning = reservation['provisioning'] is Map
          ? Map<String, dynamic>.from(reservation['provisioning'] as Map)
          : reservation;
      final authorization =
          (provisioning['provisioningAuthorization'] ??
                  reservation['provisioningAuthorization'] ??
                  provisioning['oneTimeAuthorization'] ??
                  reservation['oneTimeAuthorization'] ??
                  provisioning['provisioningToken'] ??
                  reservation['provisioningToken'] ??
                  provisioning['authorization'] ??
                  reservation['authorization'])
              ?.toString() ??
          '';
      final networkConfig = provisioning['networkConfig'] is Map
          ? Map<String, dynamic>.from(provisioning['networkConfig'] as Map)
          : <String, dynamic>{};
      final syncWord =
          (provisioning['syncWord'] ??
                  networkConfig['syncWord'] ??
                  reservation['syncWord'] ??
                  (reservation['networkConfig'] is Map
                      ? (reservation['networkConfig'] as Map)['syncWord']
                      : null))
              as num?;
      final loraAddress =
          ((reservation['loraAddress'] ?? provisioning['loraAddress']) as num?)
              ?.toInt();
      final deviceCredential =
          (provisioning['deviceSecret'] ?? provisioning['deviceCredential'])
              ?.toString() ??
          '';
      final networkId =
          (provisioning['networkId'] ?? reservation['networkId'])?.toString() ??
          '';
      final reservedDeviceUid = deviceUid.trim();
      networkConfig['syncWord'] ??= syncWord?.toInt();
      const requiredRadioSettings = [
        'frequency',
        'bandwidth',
        'spreadingFactor',
        'codingRate',
        'configVersion',
      ];

      if (reservedBaseId != widget.baseId.trim().toUpperCase() ||
          authorization.isEmpty ||
          deviceCredential.isEmpty ||
          reservedDeviceUid.isEmpty ||
          networkId.isEmpty ||
          syncWord == null ||
          syncWord < 0 ||
          syncWord > 255 ||
          loraAddress == null ||
          requiredRadioSettings.any((key) => !networkConfig.containsKey(key))) {
        throw const FormatException(
          'Backend returned incomplete Base provisioning reservation data.',
        );
      }

      if (!mounted) return;
      final config = BaseConfigModel(
        baseId: reservedBaseId,
        organizationId: orgId,
        baseName: _baseNameController.text.trim(),
        wifiSSID: _wifiSsidController.text.trim(),
        wifiPassword: _wifiPasswordController.text,
        hardwareUid: reservedDeviceUid,
        deviceUid: reservedDeviceUid,
        deviceCredential: deviceCredential,
        networkId: networkId,
        syncWord: syncWord.toInt(),
        radioSettings: networkConfig,
        provisioningAuthorization: authorization,
        loraAddress: loraAddress,
        reservationId: reservationId,
        locationName: _locationNameController.text.trim(),
        latitude: double.tryParse(_latController.text.trim()),
        longitude: double.tryParse(_lngController.text.trim()),
      );

      context.read<BaseProvisioningProvider>().submitConfiguration(config);

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => BaseProvisioningStatusScreen(config: config),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not submit Base configuration: $error'),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionProvider>().session;
    final orgId = session?.organizationId ?? '';
    final orgName = session?.displayName ?? 'Aviora Research Organization';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text('Configure ${widget.baseId}')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Organization Context (Read-only)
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
                    const Row(
                      children: [
                        Icon(
                          Icons.business,
                          size: 18,
                          color: AppColors.primary,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Organization Assignment (Locked)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Org ID: $orgId',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Org Name: $orgName',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // Base Information Card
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
                      'Base Station Details',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      controller: _baseNameController,
                      decoration: const InputDecoration(
                        labelText: 'Base Display Name *',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.label_outline),
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Please provide a display name'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      controller: _locationNameController,
                      decoration: const InputDecoration(
                        labelText: 'Deployment Location / Zone',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.place_outlined),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _latController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Latitude',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: TextFormField(
                            controller: _lngController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Longitude',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _isFetchingLocation
                            ? null
                            : _fetchCurrentLocation,
                        icon: _isFetchingLocation
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.my_location),
                        label: Text(
                          _isFetchingLocation
                              ? 'Fetching current location...'
                              : 'Fetch Current Location',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // Organization Wi-Fi Credentials Card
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
                      'Organization Wi-Fi Network',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'The Base Station will connect to this network for Firebase sync.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      controller: _wifiSsidController,
                      decoration: const InputDecoration(
                        labelText: 'Wi-Fi Network Name (SSID) *',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.wifi),
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Please enter the Wi-Fi SSID'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      controller: _wifiPasswordController,
                      obscureText: _obscureWifiPassword,
                      decoration: InputDecoration(
                        labelText: 'Wi-Fi Password *',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureWifiPassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(
                            () => _obscureWifiPassword = !_obscureWifiPassword,
                          ),
                        ),
                      ),
                      validator: (v) => v == null || v.isEmpty
                          ? 'Please enter the Wi-Fi password'
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _isSubmitting ? null : _submit,
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send, color: Colors.white),
                  label: Text(
                    _isSubmitting
                        ? 'Submitting configuration…'
                        : 'Submit Configuration & Provision',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
