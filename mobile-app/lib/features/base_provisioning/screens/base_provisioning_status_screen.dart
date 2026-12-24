import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../providers/base_station_provider.dart';
import '../models/base_config_model.dart';
import '../providers/base_provisioning_provider.dart';
import '../services/base_provisioning_service.dart';
import '../widgets/provisioning_step_indicator.dart';

/// Screen 6: Provisioning Status Screen
/// Displays progression through:
/// 1. Base AP connected
/// 2. Configuration transmitted
/// 3. Configuration saved
/// 4. Connecting to organization Wi-Fi
/// 5. Firebase authentication
/// 6. Device enrollment & Organization registration
/// 7. Provisioning completed
class BaseProvisioningStatusScreen extends StatefulWidget {
  const BaseProvisioningStatusScreen({super.key, required this.config});

  final BaseConfigModel config;

  @override
  State<BaseProvisioningStatusScreen> createState() =>
      _BaseProvisioningStatusScreenState();
}

class _BaseProvisioningStatusScreenState
    extends State<BaseProvisioningStatusScreen> {
  bool _baseListRefreshStarted = false;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<BaseProvisioningProvider>();
    final stage = provider.currentStage;
    final isDone = stage == ProvisioningStage.provisioned;
    final isError = stage == ProvisioningStage.error;
    final isWaitingForInternet = stage == ProvisioningStage.waitingForInternet;
    if (isDone && !_baseListRefreshStarted) {
      _baseListRefreshStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<BaseStationProvider>().loadBaseStations();
        }
      });
    }

    return PopScope(
      canPop: isDone || isError || isWaitingForInternet,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text('Provisioning ${widget.config.baseId}'),
          automaticallyImplyLeading: isDone || isError || isWaitingForInternet,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Card
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: isDone
                      ? AppColors.successSoft
                      : (isError ? AppColors.dangerSoft : AppColors.surface),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(
                    color: isDone
                        ? AppColors.success
                        : (isError ? AppColors.danger : AppColors.border),
                  ),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: isDone
                          ? AppColors.success
                          : (isError
                                ? AppColors.danger
                                : AppColors.primarySoft),
                      child: Icon(
                        isDone
                            ? Icons.check
                            : (isError ? Icons.close : Icons.cell_tower),
                        color: isDone || isError
                            ? Colors.white
                            : AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isDone
                                ? 'Provisioning Complete!'
                                : (isError
                                      ? 'Provisioning Error'
                                      : (isWaitingForInternet
                                            ? 'Reconnect to Internet to Finish'
                                            : 'Provisioning in Progress...')),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: isDone
                                  ? AppColors.success
                                  : (isError
                                        ? AppColors.danger
                                        : AppColors.textPrimary),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isDone
                                ? '${widget.config.baseName} is now registered & online in Firebase. '
                                      'Switch your phone back to its normal Wi-Fi or mobile network; '
                                      'the Base will continue connecting to the configured Wi-Fi.'
                                : (isError
                                      ? (provider.errorMessage ??
                                            'An error occurred during provisioning.')
                                      : (isWaitingForInternet
                                            ? 'The Base received the configuration. Reconnect your phone to normal Wi-Fi or mobile data, then verify provisioning with the backend.'
                                            : 'Please wait while ${widget.config.baseId} connects to Wi-Fi and Firebase.')),
                            style: TextStyle(
                              fontSize: 12,
                              color: isError
                                  ? AppColors.danger
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              const Text(
                'Provisioning Stages',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: AppSpacing.md),

              // Multi-stage progression indicator
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.border),
                ),
                child: ProvisioningStepIndicator(currentStage: stage),
              ),
              const SizedBox(height: AppSpacing.lg),

              if (isDone) ...[
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  margin: const EdgeInsets.only(bottom: AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.infoSoft,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: const Text(
                    'The Base setup AP may now be offline. Reconnect your phone to '
                    'the internet before refreshing the Base Stations list.',
                    style: TextStyle(color: AppColors.info),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () {
                      context.read<BaseStationProvider>().loadBaseStations();
                      Navigator.of(context).popUntil((route) => route.isFirst);
                    },
                    icon: const Icon(
                      Icons.dashboard_outlined,
                      color: Colors.white,
                    ),
                    label: const Text(
                      'Go to Base Stations Dashboard',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ] else if (isWaitingForInternet) ...[
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  margin: const EdgeInsets.only(bottom: AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.infoSoft,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: const Text(
                    'The setup AP normally disconnects when the Base joins the '
                    'configured Wi-Fi. Reconnect the phone to internet before '
                    'checking Firebase.',
                    style: TextStyle(color: AppColors.info),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () =>
                        provider.retryCloudRegistration(widget.config),
                    icon: const Icon(Icons.cloud_sync, color: Colors.white),
                    label: const Text(
                      'Verify Backend Provisioning',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ] else if (isError) ...[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () {
                      provider.submitConfiguration(widget.config);
                    },
                    icon: const Icon(Icons.refresh, color: Colors.white),
                    label: const Text(
                      'Retry Provisioning',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
