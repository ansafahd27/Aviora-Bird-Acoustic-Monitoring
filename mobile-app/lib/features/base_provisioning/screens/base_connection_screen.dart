import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../providers/base_provisioning_provider.dart';
import '../services/base_wifi_service.dart';
import '../widgets/base_device_card.dart';
import 'base_configuration_screen.dart';

/// Screen 3 & Screen 4: Connect to Base Station AP and retrieve Base Information.
/// Gateway: 192.168.4.1
/// Verifies identity over HTTP GET /api/info before allowing configuration.
class BaseConnectionScreen extends StatefulWidget {
  const BaseConnectionScreen({super.key, this.baseId});

  final String? baseId;

  @override
  State<BaseConnectionScreen> createState() => _BaseConnectionScreenState();
}

class _BaseConnectionScreenState extends State<BaseConnectionScreen> {
  final _passwordController = TextEditingController(text: 'aviorabase2026');
  bool _obscurePassword = true;
  bool _isChecking = false;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _verifyConnection() async {
    setState(() => _isChecking = true);
    final provider = context.read<BaseProvisioningProvider>();
    provider.setApPassword(_passwordController.text.trim());

    final ok = await provider.verifyBaseConnection();
    if (!mounted) return;
    setState(() => _isChecking = false);

    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Connected to Base Station! Identity verified.'),
          backgroundColor: AppColors.success,
        ),
      );
    } else {
      // Show connection tip dialog
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Wi-Fi Connection Check'),
          content: Text(
            'Could not reach the Base Station at 192.168.4.1.\n\n'
            'Please ensure:\n'
            '1. Your phone is connected to the Base Station setup Wi-Fi.\n'
            '2. If Android prompted "This network has no internet", tap "Keep Wi-Fi connection".\n'
            '3. Keep Mobile Data enabled so the app can reach the backend while connected to the Base AP.',
          ),
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  void _proceedToConfiguration() {
    final provider = context.read<BaseProvisioningProvider>();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BaseConfigurationScreen(
          baseId: provider.selectedBaseId ?? widget.baseId ?? '',
          baseInfo: provider.baseInfo,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<BaseProvisioningProvider>();
    final ssid = provider.baseInfo == null
        ? 'Base Station setup Wi-Fi'
        : BaseWifiService.getSsidForBaseId(provider.baseInfo!.deviceUid);
    final isConnectedAndVerified = provider.baseInfo != null;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text('Connect: $ssid')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Wi-Fi Connection Card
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
                    children: [
                      CircleAvatar(
                        backgroundColor: isConnectedAndVerified
                            ? AppColors.successSoft
                            : AppColors.primarySoft,
                        child: Icon(
                          isConnectedAndVerified
                              ? Icons.wifi_password
                              : Icons.wifi,
                          color: isConnectedAndVerified
                              ? AppColors.success
                              : AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              provider.baseInfo?.deviceName ?? ssid,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'AP: $ssid · Gateway: 192.168.4.1',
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
                  const Divider(height: 24),
                  const Text(
                    'Step 1: Connect your phone to this Wi-Fi AP in phone Settings.\n'
                    'Step 2: Enter the AP Password below to verify identity.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Base Station AP Password',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _isChecking ? null : _verifyConnection,
                      icon: _isChecking
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.check_circle_outline,
                              color: Colors.white,
                            ),
                      label: Text(
                        _isChecking
                            ? 'Verifying Base at 192.168.4.1...'
                            : (isConnectedAndVerified
                                  ? 'Re-verify Base Connection'
                                  : 'Verify Base Connection'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            // Screen 4: Verified Base Information Card
            if (provider.baseInfo != null) ...[
              const Text(
                'Verified Base Station Info',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: AppSpacing.sm),
              BaseDeviceCard(baseInfo: provider.baseInfo!),
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _proceedToConfiguration,
                  icon: const Icon(Icons.arrow_forward, color: Colors.white),
                  label: const Text(
                    'Proceed to Configuration',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ] else if (provider.errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: AppColors.danger),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        provider.errorMessage!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
