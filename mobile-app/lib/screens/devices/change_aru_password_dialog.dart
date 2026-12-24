import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/permissions/app_permissions.dart';
import '../../core/theme/app_theme.dart';
import '../../models/aru_device.dart';
import '../../providers/device_provider.dart';
import '../../providers/session_provider.dart';
import '../../services/ble/aru_password_store.dart';

/// Modal dialog for changing the ARU BLE security password over Nordic UART Service (NUS).
/// Enforces Organization Administrator permission and verifies that the new password is >= 8 characters.
class ChangeAruPasswordDialog extends StatefulWidget {
  const ChangeAruPasswordDialog({super.key, required this.device});

  final AruDevice device;

  static Future<void> show(BuildContext context, AruDevice device) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ChangeAruPasswordDialog(device: device),
    );
  }

  @override
  State<ChangeAruPasswordDialog> createState() =>
      _ChangeAruPasswordDialogState();
}

class _ChangeAruPasswordDialogState extends State<ChangeAruPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _currentPasswordController = TextEditingController(
    text: AruPasswordStore.defaultPassword,
  );
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final saved =
          await AruPasswordStore.read(widget.device.id) ??
          await AruPasswordStore.read(widget.device.bleRemoteId ?? '');
      if (mounted && saved != null && saved.isNotEmpty) {
        _currentPasswordController.text = saved;
      }
    });
  }

  Future<void> _submitChangePassword() async {
    if (!_formKey.currentState!.validate()) return;

    final session = context.read<SessionProvider>().session;
    if (!AppPermissions.canManageBleSecurity(session)) {
      setState(() {
        _errorMessage =
            'Permission denied. Only Organization Administrators can change BLE security passwords.';
      });
      return;
    }

    final devProvider = context.read<DeviceProvider>();
    final nusClient = devProvider.nusClient;

    if (nusClient == null) {
      setState(() {
        _errorMessage =
            'ARU is not connected via BLE. Please connect to ${widget.device.name} first.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final success = await nusClient.changePassword(
        currentPassword: _currentPasswordController.text.trim(),
        newPassword: _newPasswordController.text.trim(),
      );

      if (success && mounted) {
        await devProvider.saveBlePassword(
          deviceId: widget.device.id,
          remoteId: widget.device.bleRemoteId,
          password: _newPasswordController.text.trim(),
        );
        if (!mounted) return;
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'BLE password for ${widget.device.name} updated successfully!',
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorMessage = 'Failed to update BLE password: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.security, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Change BLE Password',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Target ARU: ${widget.device.name} (${widget.device.id})',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: const Text(
                  'Password is stored in ARU secure hardware flash (NVS). Aviora cloud never stores cleartext BLE credentials.',
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(8),
                  margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.danger,
                    ),
                  ),
                ),
              ],
              TextFormField(
                controller: _currentPasswordController,
                obscureText: _obscureCurrent,
                decoration: InputDecoration(
                  labelText: 'Current BLE Password *',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureCurrent ? Icons.visibility : Icons.visibility_off,
                    ),
                    onPressed: () =>
                        setState(() => _obscureCurrent = !_obscureCurrent),
                  ),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Current password required';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _newPasswordController,
                obscureText: _obscureNew,
                decoration: InputDecoration(
                  labelText: 'New BLE Password *',
                  border: const OutlineInputBorder(),
                  helperText: 'Minimum 8 characters',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureNew ? Icons.visibility : Icons.visibility_off,
                    ),
                    onPressed: () => setState(() => _obscureNew = !_obscureNew),
                  ),
                ),
                validator: (val) {
                  if (val == null || val.trim().length < 8) {
                    return 'Password must be at least 8 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _confirmPasswordController,
                obscureText: _obscureConfirm,
                decoration: InputDecoration(
                  labelText: 'Confirm New Password *',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureConfirm ? Icons.visibility : Icons.visibility_off,
                    ),
                    onPressed: () =>
                        setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                ),
                validator: (val) {
                  if (val != _newPasswordController.text) {
                    return 'Passwords do not match';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _submitChangePassword,
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Update Password'),
        ),
      ],
    );
  }
}
