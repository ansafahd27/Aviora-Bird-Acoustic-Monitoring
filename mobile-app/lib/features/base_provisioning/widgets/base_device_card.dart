import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_theme.dart';
import '../models/base_info_model.dart';

class BaseDeviceCard extends StatelessWidget {
  const BaseDeviceCard({super.key, required this.baseInfo, this.onTap});

  final BaseInfoModel baseInfo;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.all(AppSpacing.md),
        leading: CircleAvatar(
          backgroundColor: AppColors.primarySoft,
          child: const Icon(Icons.cell_tower, color: AppColors.primary),
        ),
        title: Text(
          baseInfo.deviceName.isNotEmpty
              ? baseInfo.deviceName
              : baseInfo.baseId,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(
              'Permanent ID: ${baseInfo.baseId} · Firmware: ${baseInfo.firmwareVersion}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Mode: ${baseInfo.networkMode} · State: ${baseInfo.provisioningState}',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
        ),
        trailing: onTap != null
            ? const Icon(Icons.chevron_right, color: AppColors.textMuted)
            : null,
        onTap: onTap,
      ),
    );
  }
}
