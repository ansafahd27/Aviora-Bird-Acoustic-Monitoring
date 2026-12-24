import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../providers/session_provider.dart';
import '../../services/api/api_service.dart';
import '../../services/api/firebase_service.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _contactPersonController = TextEditingController();
  final _contactEmailController = TextEditingController();
  final _contactPhoneController = TextEditingController();
  final _notesController = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadProfileData();
  }

  Future<void> _loadProfileData() async {
    final session = context.read<SessionProvider>().session;
    if (session == null) return;

    if (session.isOrganization) {
      try {
        final org = await FirebaseService.instance.getOrganization(
          session.organizationId,
        );
        if (org != null && mounted) {
          _nameController.text = org.details.name;
          _contactPersonController.text = org.details.contactPerson;
          _contactEmailController.text = org.details.contactEmail;
          _contactPhoneController.text = org.details.contactPhone;
          _notesController.text = org.details.notes;
        }
      } catch (e) {
        _errorMessage = 'Failed to load details: $e';
      }
    } else {
      // Member profile
      _nameController.text = session.displayName;
      _contactEmailController.text = session.email;
    }

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _contactPersonController.dispose();
    _contactEmailController.dispose();
    _contactPhoneController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _saveChanges() async {
    if (!_formKey.currentState!.validate()) return;

    final session = context.read<SessionProvider>().session;
    if (session == null) return;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      if (session.isOrganization) {
        await FirebaseService.instance.updateOrganizationDetails(
          orgId: session.organizationId,
          name: _nameController.text,
          contactPerson: _contactPersonController.text,
          contactEmail: _contactEmailController.text,
          contactPhone: _contactPhoneController.text,
          notes: _notesController.text,
        );
        if (mounted) {
          await context.read<SessionProvider>().updateDisplayName(
            _nameController.text,
          );
        }
      } else {
        await ApiService().updateMember(
          organizationId: session.organizationId,
          memberId: session.accountId,
          displayName: _nameController.text,
          username: _contactEmailController.text,
        );
        if (mounted) {
          await context.read<SessionProvider>().updateProfile(
            displayName: _nameController.text.trim(),
            email: _contactEmailController.text.trim().toLowerCase(),
          );
        }
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile updated successfully!'),
          backgroundColor: AppColors.success,
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      setState(() => _errorMessage = 'Update failed: $e');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionProvider>().session;
    final isOrg = session?.isOrganization ?? false;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          isOrg ? 'Edit Organization Profile' : 'Edit Member Profile',
        ),
        elevation: 0,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_errorMessage != null) ...[
                      Text(
                        _errorMessage!,
                        style: const TextStyle(color: AppColors.danger),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        side: const BorderSide(color: AppColors.border),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              controller: _nameController,
                              decoration: InputDecoration(
                                labelText: isOrg
                                    ? 'Organization Name'
                                    : 'Full Name',
                                prefixIcon: Icon(
                                  isOrg ? Icons.business : Icons.person_outline,
                                ),
                              ),
                              validator: (v) => v == null || v.trim().isEmpty
                                  ? 'Required'
                                  : null,
                            ),
                            if (!isOrg) ...[
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _contactEmailController,
                                keyboardType: TextInputType.emailAddress,
                                decoration: const InputDecoration(
                                  labelText: 'Username',
                                  prefixIcon: Icon(Icons.alternate_email),
                                ),
                                validator: (v) {
                                  final email = v?.trim() ?? '';
                                  if (email.isEmpty || !email.contains('@')) {
                                    return 'Enter a valid email';
                                  }
                                  return null;
                                },
                              ),
                            ],
                            if (isOrg) ...[
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _contactPersonController,
                                decoration: const InputDecoration(
                                  labelText: 'Contact Person',
                                  prefixIcon: Icon(Icons.person_pin_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _contactEmailController,
                                decoration: const InputDecoration(
                                  labelText: 'Contact Email',
                                  prefixIcon: Icon(Icons.alternate_email),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _contactPhoneController,
                                decoration: const InputDecoration(
                                  labelText: 'Contact Number / Phone',
                                  prefixIcon: Icon(Icons.phone_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _notesController,
                                maxLines: 3,
                                decoration: const InputDecoration(
                                  labelText: 'Notes / Description',
                                  prefixIcon: Icon(Icons.note_alt_outlined),
                                ),
                              ),
                            ],
                            const SizedBox(height: 20),
                            FilledButton(
                              onPressed: _isSaving ? null : _saveChanges,
                              child: _isSaving
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Save Profile Changes'),
                            ),
                          ],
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
