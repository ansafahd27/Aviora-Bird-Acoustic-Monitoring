import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_theme.dart';
import '../services/base_provisioning_service.dart';

class ProvisioningStepIndicator extends StatelessWidget {
  const ProvisioningStepIndicator({super.key, required this.currentStage});

  final ProvisioningStage currentStage;

  @override
  Widget build(BuildContext context) {
    final steps = [
      _StepInfo(
        title: 'Base AP Connected',
        subtitle: 'Phone connected to Aviora Base Station AP',
        activeStages: [
          ProvisioningStage.connectingAp,
          ProvisioningStage.verifyingBase,
          ProvisioningStage.submittingConfig,
          ProvisioningStage.baseSavingConfig,
          ProvisioningStage.connectingWifi,
          ProvisioningStage.firebaseAuthenticating,
          ProvisioningStage.registeringCloud,
          ProvisioningStage.waitingForInternet,
          ProvisioningStage.provisioned,
        ],
        isCurrent:
            currentStage == ProvisioningStage.connectingAp ||
            currentStage == ProvisioningStage.verifyingBase,
      ),
      _StepInfo(
        title: 'Configuration Transmitted',
        subtitle: 'Wi-Fi credentials & organization config sent to Base',
        activeStages: [
          ProvisioningStage.submittingConfig,
          ProvisioningStage.baseSavingConfig,
          ProvisioningStage.connectingWifi,
          ProvisioningStage.firebaseAuthenticating,
          ProvisioningStage.registeringCloud,
          ProvisioningStage.waitingForInternet,
          ProvisioningStage.provisioned,
        ],
        isCurrent: currentStage == ProvisioningStage.submittingConfig,
      ),
      _StepInfo(
        title: 'Configuration Saved',
        subtitle: 'Base Station saved settings into ESP32 NVS memory',
        activeStages: [
          ProvisioningStage.baseSavingConfig,
          ProvisioningStage.connectingWifi,
          ProvisioningStage.firebaseAuthenticating,
          ProvisioningStage.registeringCloud,
          ProvisioningStage.waitingForInternet,
          ProvisioningStage.provisioned,
        ],
        isCurrent: currentStage == ProvisioningStage.baseSavingConfig,
      ),
      _StepInfo(
        title: 'Connecting to Wi-Fi',
        subtitle: 'Base AP closed; connecting to organization network',
        activeStages: [
          ProvisioningStage.connectingWifi,
          ProvisioningStage.firebaseAuthenticating,
          ProvisioningStage.registeringCloud,
          ProvisioningStage.waitingForInternet,
          ProvisioningStage.provisioned,
        ],
        isCurrent: currentStage == ProvisioningStage.connectingWifi,
      ),
      _StepInfo(
        title: 'Firebase Authentication',
        subtitle: 'Base performing Anonymous Authentication with Firebase',
        activeStages: [
          ProvisioningStage.firebaseAuthenticating,
          ProvisioningStage.registeringCloud,
          ProvisioningStage.waitingForInternet,
          ProvisioningStage.provisioned,
        ],
        isCurrent: currentStage == ProvisioningStage.firebaseAuthenticating,
      ),
      _StepInfo(
        title: 'Organization Registration',
        subtitle: 'Enrolling Base Station into organization cloud registry',
        activeStages: [
          ProvisioningStage.registeringCloud,
          ProvisioningStage.provisioned,
          ProvisioningStage.waitingForInternet,
        ],
        isCurrent: currentStage == ProvisioningStage.registeringCloud,
      ),
      _StepInfo(
        title: 'Provisioning Completed',
        subtitle: 'Base Station successfully active and registered',
        activeStages: [ProvisioningStage.provisioned],
        isCurrent: currentStage == ProvisioningStage.provisioned,
      ),
    ];

    return Column(
      children: List.generate(steps.length, (index) {
        final step = steps[index];
        final isPassed =
            step.activeStages.contains(currentStage) &&
            !step.isCurrent &&
            currentStage != ProvisioningStage.error;
        final isCurrent = step.isCurrent;
        final isError = currentStage == ProvisioningStage.error && isCurrent;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isPassed
                        ? AppColors.success
                        : (isError
                              ? AppColors.danger
                              : (isCurrent
                                    ? AppColors.primary
                                    : AppColors.surfaceAlt)),
                    border: Border.all(
                      color: isPassed
                          ? AppColors.success
                          : (isCurrent ? AppColors.primary : AppColors.border),
                    ),
                  ),
                  child: Center(
                    child: isPassed
                        ? const Icon(Icons.check, size: 16, color: Colors.white)
                        : (isCurrent
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  '${index + 1}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.textMuted,
                                  ),
                                )),
                  ),
                ),
                if (index < steps.length - 1)
                  Container(
                    width: 2,
                    height: 36,
                    color: isPassed ? AppColors.success : AppColors.border,
                  ),
              ],
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      step.title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: isCurrent || isPassed
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: isCurrent
                            ? AppColors.primary
                            : (isPassed
                                  ? AppColors.textPrimary
                                  : AppColors.textMuted),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      step.subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _StepInfo {
  const _StepInfo({
    required this.title,
    required this.subtitle,
    required this.activeStages,
    required this.isCurrent,
  });

  final String title;
  final String subtitle;
  final List<ProvisioningStage> activeStages;
  final bool isCurrent;
}
