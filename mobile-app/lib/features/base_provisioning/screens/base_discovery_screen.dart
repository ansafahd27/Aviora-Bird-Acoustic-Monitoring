import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../providers/session_provider.dart';
import '../../../services/api/api_service.dart';
import '../providers/base_provisioning_provider.dart';
import 'base_connection_screen.dart';

/// Screen 2: Add New Base Station
/// Allows entering Base ID manually or discovering Base AP (e.g. Aviora-BASE001).
/// (No QR-code functionality required)
class BaseDiscoveryScreen extends StatefulWidget {
  const BaseDiscoveryScreen({super.key});

  @override
  State<BaseDiscoveryScreen> createState() => _BaseDiscoveryScreenState();
}

class _BaseDiscoveryScreenState extends State<BaseDiscoveryScreen> {
  bool _isReserving = false;

  Future<void> _openConnectionScreen() async {
    final provider = context.read<BaseProvisioningProvider>();
    final organizationId =
        context.read<SessionProvider>().session?.organizationId ?? '';
    if (organizationId.isEmpty) return;

    provider.reset();
    setState(() => _isReserving = true);
    final api = ApiService();
    String? reservedBaseId;
    String? reservationId;
    try {
      final response = await api.reserveBase(organizationId: organizationId);
      final reservation = response['reservation'] is Map
          ? Map<String, dynamic>.from(response['reservation'] as Map)
          : response;
      reservedBaseId = reservation['baseId']?.toString().trim().toUpperCase();
      reservationId = reservation['reservationId']?.toString();
      final loraAddress = (reservation['loraAddress'] as num?)?.toInt();
      final status = reservation['status']?.toString().toUpperCase();
      if (reservedBaseId == null ||
          reservedBaseId.isEmpty ||
          reservationId == null ||
          reservationId.isEmpty) {
        throw const FormatException(
          'Backend returned incomplete Base reservation data.',
        );
      }
      if (loraAddress == null ||
          loraAddress < 1 ||
          loraAddress > 255 ||
          status != 'RESERVED') {
        throw const FormatException(
          'Backend returned an invalid Base reservation status or address.',
        );
      }

      final provisioningResponse = await api.fetchBaseProvisioning(
        organizationId: organizationId,
        baseId: reservedBaseId,
        reservationId: reservationId,
      );
      final provisioning = provisioningResponse['provisioning'] is Map
          ? Map<String, dynamic>.from(
              provisioningResponse['provisioning'] as Map,
            )
          : provisioningResponse;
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
      if (syncWord != null) {
        networkConfig['syncWord'] ??= syncWord.toInt();
      }
      final deviceCredential =
          (provisioning['deviceSecret'] ??
                  provisioning['deviceCredential'] ??
                  reservation['deviceSecret'] ??
                  reservation['deviceCredential'])
              ?.toString() ??
          '';
      final networkId =
          (provisioning['networkId'] ?? reservation['networkId'])?.toString() ??
          '';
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
      const requiredRadioSettings = [
        'frequency',
        'bandwidth',
        'spreadingFactor',
        'codingRate',
        'configVersion',
      ];
      if (deviceCredential.isEmpty ||
          networkId.isEmpty ||
          syncWord == null ||
          syncWord < 0 ||
          syncWord > 255 ||
          authorization.isEmpty ||
          requiredRadioSettings.any((key) => !networkConfig.containsKey(key))) {
        throw const FormatException(
          'Backend returned incomplete Base provisioning configuration.',
        );
      }

      provider.setBaseReservation({
        ...reservation,
        ...provisioning,
        'baseId': reservedBaseId,
        'reservationId': reservationId,
        'loraAddress': loraAddress,
        'status': status,
        'networkId': networkId,
        'syncWord': syncWord.toInt(),
        'networkConfig': networkConfig,
        'deviceCredential': deviceCredential,
        'provisioningAuthorization': authorization,
      });
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => BaseConnectionScreen(baseId: reservedBaseId),
        ),
      );
    } catch (error) {
      if (reservedBaseId != null &&
          reservationId != null &&
          reservationId.isNotEmpty) {
        try {
          await api.failBaseProvisioning(
            organizationId: organizationId,
            baseId: reservedBaseId,
            reservationId: reservationId,
          );
        } catch (failureError) {
          debugPrint(
            'Could not mark Base reservation retryable: $failureError',
          );
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not prepare Base provisioning: $error'),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isReserving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Add Base Station')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Instructions Card
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: AppColors.primarySoft,
                    child: const Icon(
                      Icons.cell_tower,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Base Station Provisioning',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Configure and enroll an ESP32 Base Station into your organization without a computer.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.infoSoft,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.wifi_find, color: AppColors.info),
                  SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'The app will first reserve a Base ID and device credential '
                      'with the backend. Then connect to the assigned Base setup '
                      'Wi-Fi in Android or iOS Wi-Fi Settings.',
                      style: TextStyle(color: AppColors.info),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _isReserving ? null : _openConnectionScreen,
                icon: _isReserving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_download_outlined),
                label: Text(
                  _isReserving ? 'Reserving Base…' : 'Reserve Base & Continue',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
