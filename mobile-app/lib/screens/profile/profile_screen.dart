import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/permissions/app_permissions.dart';
import '../../core/theme/app_theme.dart';
import '../../models/organization_model.dart';
import '../../providers/session_provider.dart';
import '../../services/api/firebase_service.dart';
import 'change_password_screen.dart';
import 'edit_profile_screen.dart';
import 'member_management_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  OrganizationModel? _orgData;

  @override
  void initState() {
    super.initState();
    _fetchOrgDetails();
  }

  Future<void> _fetchOrgDetails() async {
    final session = context.read<SessionProvider>().session;
    if (session != null && session.organizationId.isNotEmpty) {
      try {
        final org = await FirebaseService.instance.getOrganization(
          session.organizationId,
        );
        if (mounted) {
          setState(() {
            _orgData = org;
          });
        }
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessionProvider = context.watch<SessionProvider>();
    final session = sessionProvider.session;
    final isOrg = session?.isOrganization ?? false;
    final canManageMembers = AppPermissions.canManageMembers(session);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Profile & Settings'), elevation: 0),
      body: RefreshIndicator(
        onRefresh: _fetchOrgDetails,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            // User / Organization Card
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: AppColors.primarySoft,
                    child: Icon(
                      isOrg ? Icons.business : Icons.person,
                      size: 36,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session?.displayName.isNotEmpty == true
                              ? session!.displayName
                              : 'Aviora User',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          session?.email.isNotEmpty == true
                              ? session!.email
                              : 'contact@aviora.app',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isOrg
                                ? AppColors.accentSoft
                                : AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                          ),
                          child: Text(
                            isOrg ? 'Organization Account' : 'Member Account',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isOrg
                                  ? AppColors.accent
                                  : AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit profile',
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const EditProfileScreen(),
                        ),
                      );
                      _fetchOrgDetails();
                    },
                    icon: const Icon(Icons.edit_outlined),
                    color: AppColors.primary,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),

            // Account Management
            _buildSectionHeader('Account Settings'),
            _buildSettingsTile(
              icon: Icons.edit_outlined,
              title: isOrg ? 'Edit Organization Profile' : 'Edit Personal Name',
              subtitle: isOrg
                  ? 'Update organization details & contacts'
                  : 'Update display name',
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const EditProfileScreen()),
                );
                _fetchOrgDetails();
              },
            ),
            _buildSettingsTile(
              icon: Icons.lock_reset,
              title: 'Change Password',
              subtitle: isOrg
                  ? 'Update organization login credentials'
                  : 'Update your account password',
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const ChangePasswordScreen(),
                  ),
                );
              },
            ),
            if (canManageMembers)
              _buildSettingsTile(
                icon: Icons.group_outlined,
                title: 'Member Management',
                subtitle: 'Add, edit, deactivate & reset member passwords',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const MemberManagementScreen(),
                    ),
                  );
                },
              ),
            const SizedBox(height: AppSpacing.md),

            // Account Details Section
            _buildSectionHeader(
              isOrg ? 'Organization Information' : 'Member Information',
            ),
            if (isOrg) ...[
              _buildSettingsTile(
                icon: Icons.business,
                title: 'Organization Name',
                subtitle: _orgData?.details.name.isNotEmpty == true
                    ? _orgData!.details.name
                    : (session?.displayName ?? '—'),
                onTap: () {},
              ),
              _buildSettingsTile(
                icon: Icons.badge_outlined,
                title: 'Organization ID',
                subtitle: session?.organizationId ?? 'N/A',
                onTap: () {},
              ),
              _buildSettingsTile(
                icon: Icons.person_pin_outlined,
                title: 'Contact Person',
                subtitle: _orgData?.details.contactPerson.isNotEmpty == true
                    ? _orgData!.details.contactPerson
                    : 'Not reported',
                onTap: () {},
              ),
              _buildSettingsTile(
                icon: Icons.email_outlined,
                title: 'Contact Email',
                subtitle: _orgData?.details.contactEmail.isNotEmpty == true
                    ? _orgData!.details.contactEmail
                    : (session?.email ?? 'Not reported'),
                onTap: () {},
              ),
              _buildSettingsTile(
                icon: Icons.phone_outlined,
                title: 'Contact Number',
                subtitle: _orgData?.details.contactPhone.isNotEmpty == true
                    ? _orgData!.details.contactPhone
                    : 'Not reported',
                onTap: () {},
              ),
              _buildSettingsTile(
                icon: Icons.verified_user_outlined,
                title: 'Organization Status',
                subtitle: _orgData != null
                    ? (_orgData!.isActive ? 'Active' : 'Suspended')
                    : 'Active',
                onTap: () {},
              ),
              if (_orgData?.details.createdAt != null)
                _buildSettingsTile(
                  icon: Icons.calendar_today_outlined,
                  title: 'Registration Date',
                  subtitle: DateTime.fromMillisecondsSinceEpoch(
                    _orgData!.details.createdAt!,
                  ).toLocal().toString().split(' ')[0],
                  onTap: () {},
                ),
            ] else ...[
              _buildSettingsTile(
                icon: Icons.person_outline,
                title: 'Member Name',
                subtitle: session?.displayName ?? '—',
                onTap: () {},
              ),
              _buildSettingsTile(
                icon: Icons.badge_outlined,
                title: 'Member ID',
                subtitle: session?.accountId ?? '—',
                onTap: () {},
              ),
              _buildSettingsTile(
                icon: Icons.alternate_email,
                title: 'Email',
                subtitle: session?.email ?? '—',
                onTap: () {},
              ),
              _buildSettingsTile(
                icon: Icons.domain,
                title: 'Organization ID',
                subtitle: session?.organizationId ?? '—',
                onTap: () {},
              ),
              _buildSettingsTile(
                icon: Icons.check_circle_outline,
                title: 'Account Status',
                subtitle: 'Active',
                onTap: () {},
              ),
            ],
            const SizedBox(height: AppSpacing.md),

            _buildSectionHeader('App Settings'),
            _buildSettingsTile(
              icon: Icons.bluetooth_outlined,
              title: 'BLE Scanning Preferences',
              subtitle: 'Timeout 20s · Real Hardware BLE (ARU001)',
              onTap: () {
                showModalBottomSheet(
                  context: context,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(AppRadius.lg),
                    ),
                  ),
                  builder: (ctx) => Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.bluetooth, color: AppColors.primary),
                            SizedBox(width: 8),
                            Text(
                              'BLE Configuration',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Target Device: Aviora-ARU\n'
                          'Scan Timeout: 20 seconds\n'
                          'Service UUID: 6E400001-B5A3-F393-E0A9-E50E24DCCA9E\n'
                          'RX: 6E400002-B5A3-F393-E0A9-E50E24DCCA9E\n'
                          'TX: 6E400003-B5A3-F393-E0A9-E50E24DCCA9E\n'
                          'MTU: 185+ requested\n'
                          'Hardware Trigger: Press & hold ARU button for 3s during wake/boot to advertise BLE mode.',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Close'),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            _buildSettingsTile(
              icon: Icons.cloud_outlined,
              title: 'Firebase RTDB Sync',
              subtitle: 'Connected · Aviora Database (Realtime)',
              onTap: () {
                showModalBottomSheet(
                  context: context,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(AppRadius.lg),
                    ),
                  ),
                  builder: (ctx) => Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.cloud_done, color: AppColors.success),
                            SizedBox(width: 8),
                            Text(
                              'Database Sync Status',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Organization Node: /aviora/organizations/${session?.organizationId ?? "N/A"}\n'
                          'Uplink: Realtime synchronized listeners\n'
                          'Device Registries: Active\n'
                          'Security Model: Session organization-scoped access',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Close'),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: AppSpacing.md),

            _buildSectionHeader('About Aviora'),
            _buildSettingsTile(
              icon: Icons.info_outline,
              title: 'Platform Version',
              subtitle: 'Aviora AAM Mobile v1.0.0',
              onTap: () {},
            ),
            _buildSettingsTile(
              icon: Icons.description_outlined,
              title: 'Firmware Compatibility Spec',
              subtitle: 'ARU001 NUS GATT: 6E400001 (v1.2.0)',
              onTap: () {},
            ),
            const SizedBox(height: AppSpacing.lg),

            // Logout Button
            OutlinedButton.icon(
              onPressed: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Log Out'),
                    content: const Text(
                      'Are you sure you want to log out of your Aviora session?',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.danger,
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Log Out'),
                      ),
                    ],
                  ),
                );

                if (confirm == true) {
                  await sessionProvider.logout();
                }
              },
              icon: const Icon(Icons.logout, color: AppColors.danger),
              label: const Text(
                'Log Out',
                style: TextStyle(color: AppColors.danger),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppColors.danger),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
          color: AppColors.textMuted,
        ),
      ),
    );
  }

  static Widget _buildSettingsTile({
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: ListTile(
        leading: Icon(icon, color: AppColors.primary),
        title: Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        trailing: onTap == null
            ? null
            : const Icon(
                Icons.chevron_right,
                size: 20,
                color: AppColors.textMuted,
              ),
        onTap: onTap,
      ),
    );
  }
}
