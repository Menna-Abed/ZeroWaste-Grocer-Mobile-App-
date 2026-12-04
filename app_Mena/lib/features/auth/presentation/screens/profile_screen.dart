import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/offline/offline_queue_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../admin/presentation/admin_providers.dart';
import '../../../alerts/presentation/alerts_providers.dart';
import '../../../analytics/presentation/analytics_providers.dart';
import '../../../catalog/presentation/catalog_providers.dart';
import '../../../dashboard/presentation/dashboard_providers.dart';
import '../../../messaging/presentation/messaging_providers.dart';
import '../../../notifications/presentation/notifications_providers.dart';
import '../../../reorder/presentation/reorder_providers.dart';
import '../../domain/models/app_user.dart';
import '../auth_providers.dart';
import '../widgets/user_avatar.dart';

/// Dedicated User Profile page allowing every user (Manager, Clerk, Auditor,
/// Admin) to view and update their independent profile, avatar, and session.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _emailCtrl;
  String? _avatarUrl;
  bool _isSaving = false;
  bool _isLoggingOut = false;

  @override
  void initState() {
    super.initState();
    final user = ref.read(currentUserProvider);
    _nameCtrl = TextEditingController(text: user?.name ?? '');
    _usernameCtrl = TextEditingController(
      text: user?.username ??
          (user?.email != null && user!.email!.contains('@')
              ? user.email!.split('@').first
              : ''),
    );
    _emailCtrl = TextEditingController(text: user?.email ?? '');
    _avatarUrl = user?.avatarUrl;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _usernameCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  String _roleLabel(UserRole role) {
    switch (role) {
      case UserRole.storeManager:
        return 'Store Manager';
      case UserRole.inventoryClerk:
        return 'Inventory Clerk';
      case UserRole.inventoryAuditor:
        return 'Inventory Auditor';
      case UserRole.systemAdmin:
        return 'Enterprise Admin';
    }
  }

  String _mimeForFilename(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/png';
  }

  Future<void> _openAvatarEditor() async {
    String? candidate = _avatarUrl;
    Uint8List? pickedBytes;
    String? pickedFilename;
    bool isUploading = false;
    String? sheetError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              20 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: ctx.dividerColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Update Profile Picture',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: UserAvatar(
                      name: _nameCtrl.text.trim().isEmpty
                          ? 'User'
                          : _nameCtrl.text.trim(),
                      avatarUrl: candidate,
                      radius: 36,
                    ),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: isUploading
                        ? null
                        : () async {
                            try {
                              final file = await FilePicker.pickFile(
                                dialogTitle: 'Select Profile Picture',
                                type: FileType.image,
                              );
                              if (file == null) {
                                return;
                              }
                              final bytes = await file.readAsBytes();
                              if (bytes.isEmpty) {
                                setSheetState(() {
                                  sheetError =
                                      'Unable to read selected image file.';
                                });
                                return;
                              }
                              final mime = _mimeForFilename(file.name);
                              setSheetState(() {
                                pickedBytes = bytes;
                                pickedFilename = file.name;
                                candidate =
                                    'data:$mime;base64,${base64Encode(bytes)}';
                                sheetError = null;
                              });
                            } catch (e) {
                              setSheetState(() {
                                sheetError = 'File selection failed: $e';
                              });
                            }
                          },
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.upload_file_rounded, size: 18),
                    label: Text(
                      pickedFilename == null
                          ? 'Upload'
                          : 'Selected: $pickedFilename',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Or Choose Avatar Style',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: ctx.textSecondaryColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      for (final preset in kAvatarPresets)
                        ChoiceChip(
                          avatar: Icon(preset.icon, size: 16, color: preset.color),
                          label: Text(preset.label),
                          selected: pickedBytes == null && candidate == preset.token,
                          showCheckmark: false,
                          onSelected: isUploading
                              ? null
                              : (_) {
                                  setSheetState(() {
                                    pickedBytes = null;
                                    pickedFilename = null;
                                    candidate = preset.token;
                                    sheetError = null;
                                  });
                                },
                        ),
                    ],
                  ),
                  if (sheetError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      sheetError!,
                      style: TextStyle(color: ctx.criticalColor, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TextButton(
                        onPressed: isUploading
                            ? null
                            : () {
                                setState(() => _avatarUrl = '');
                                Navigator.of(sheetCtx).pop();
                              },
                        child: const Text('Reset to Initials'),
                      ),
                      ElevatedButton(
                        onPressed: isUploading
                            ? null
                            : () async {
                                if (pickedBytes != null &&
                                    pickedFilename != null) {
                                  setSheetState(() {
                                    isUploading = true;
                                    sheetError = null;
                                  });
                                  final messenger =
                                      ScaffoldMessenger.of(context);
                                  try {
                                    final user = ref.read(currentUserProvider);
                                    final updated = await ref
                                        .read(authRepositoryProvider)
                                        .uploadAvatar(
                                          bytes: pickedBytes!,
                                          filename: pickedFilename!,
                                          contentType: _mimeForFilename(
                                            pickedFilename!,
                                          ),
                                          currentToken: user?.token,
                                        );
                                    ref
                                        .read(currentUserProvider.notifier)
                                        .state = updated;
                                    if (!mounted) return;
                                    setState(
                                      () => _avatarUrl = updated.avatarUrl,
                                    );
                                    if (sheetCtx.mounted) {
                                      Navigator.of(sheetCtx).pop();
                                    }
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Profile picture uploaded',
                                        ),
                                        backgroundColor: AppColors.safe,
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  } catch (e) {
                                    setSheetState(() {
                                      isUploading = false;
                                      sheetError = 'Upload failed: $e';
                                    });
                                  }
                                } else {
                                  setState(() => _avatarUrl = candidate ?? '');
                                  Navigator.of(sheetCtx).pop();
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.forestGreen,
                          foregroundColor: Colors.white,
                        ),
                        child: isUploading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Apply Photo'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    setState(() => _isSaving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final updated = await ref.read(authRepositoryProvider).updateProfile(
            fullName: _nameCtrl.text.trim(),
            username: _usernameCtrl.text.trim(),
            email: user.role == UserRole.systemAdmin
                ? _emailCtrl.text.trim().toLowerCase()
                : null,
            avatarUrl: _avatarUrl,
            currentToken: user.token,
          );
      ref.read(currentUserProvider.notifier).state = updated;
      ref.invalidate(chatThreadsProvider);
      ref.invalidate(adminBranchesProvider);

      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Profile updated successfully'),
            backgroundColor: AppColors.safe,
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to update profile: $e'),
          backgroundColor: AppColors.critical,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _openChangePasswordDialog() async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => _ChangePasswordDialog(
        onSubmit: ({
          required String currentPassword,
          required String newPassword,
        }) =>
            ref.read(authRepositoryProvider).changePassword(
                  currentPassword: currentPassword,
                  newPassword: newPassword,
                ),
      ),
    );
    if (updated == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Password updated successfully'),
            backgroundColor: AppColors.safe,
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  Future<void> _handleLogout() async {
    setState(() => _isLoggingOut = true);
    await OfflineQueueService.clearAllBoxes();
    await ref.read(authRepositoryProvider).logout();
    ref.read(currentUserProvider.notifier).state = null;
    ref.read(activeStoreIdProvider.notifier).state = 1;
    if (mounted) {
      context.go('/login');
    }
    ref.invalidate(storesProvider);
    ref.invalidate(notificationsStateProvider);
    ref.invalidate(recommendationsProvider);
    ref.invalidate(approvedOrdersProvider);
    ref.invalidate(recommendationOverrideReasonsProvider);
    ref.invalidate(alertsProvider);
    ref.invalidate(productsProvider);
    ref.invalidate(analyticsMetricsProvider);
    ref.invalidate(analyticsSalesSeriesProvider);
    ref.invalidate(analyticsCategoryWasteProvider);
    ref.invalidate(dashboardMetricsProvider);
    ref.invalidate(chatThreadsProvider);
    ref.invalidate(adminBranchesProvider);
    ref.invalidate(adminGlobalAnalyticsProvider);
    ref.invalidate(masterCatalogProvider);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final storesAsync = ref.watch(authorizedStoresProvider);
    final stores = storesAsync.valueOrNull ?? const <Store>[];

    if (user == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final branchSummary = user.role == UserRole.systemAdmin
        ? 'All Branches (Global Access)'
        : (stores.isNotEmpty
            ? stores.map((s) => s.name).join(', ')
            : 'Branch #${user.storeId ?? "Unassigned"}');

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'My Profile',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: RefreshIndicator(
        color: context.primaryBrand,
        onRefresh: () async {
          ref.invalidate(storesProvider);
          await ref.read(storesProvider.future);
        },
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Avatar & Identity Card
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: context.cardBorderColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Stack(
                          alignment: Alignment.bottomRight,
                          children: [
                            UserAvatar(
                              name: _nameCtrl.text.trim().isEmpty
                                  ? user.name
                                  : _nameCtrl.text.trim(),
                              avatarUrl: _avatarUrl,
                              radius: 42,
                            ),
                            Material(
                              color: AppColors.forestGreen,
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: _openAvatarEditor,
                                child: const Padding(
                                  padding: EdgeInsets.all(7),
                                  child: Icon(
                                    Icons.camera_alt_rounded,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _nameCtrl.text.trim().isEmpty
                              ? user.name
                              : _nameCtrl.text.trim(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: context.primaryBrand.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _roleLabel(user.role),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: context.primaryBrand,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextButton.icon(
                          onPressed: _openAvatarEditor,
                          icon: const Icon(Icons.photo_camera_outlined, size: 17),
                          label: const Text('Change Profile Picture'),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                // Account Details Form Card
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: context.cardBorderColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Account Details',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _nameCtrl,
                            enabled: !_isSaving,
                            decoration: const InputDecoration(
                              labelText: 'Full Name',
                              prefixIcon: Icon(Icons.person_outline_rounded),
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) =>
                                v == null || v.trim().isEmpty
                                    ? 'Full Name is required'
                                    : null,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _usernameCtrl,
                            enabled: !_isSaving,
                            decoration: const InputDecoration(
                              labelText: 'Username',
                              prefixIcon: Icon(Icons.alternate_email_rounded),
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              final trimmed = v?.trim() ?? '';
                              if (trimmed.isEmpty) return 'Username is required';
                              if (trimmed.contains(' ')) {
                                return 'Username cannot contain spaces';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _emailCtrl,
                            enabled: !_isSaving,
                            readOnly: user.role != UserRole.systemAdmin,
                            showCursor: user.role == UserRole.systemAdmin,
                            enableInteractiveSelection:
                                user.role == UserRole.systemAdmin,
                            keyboardType: TextInputType.emailAddress,
                            decoration: InputDecoration(
                              labelText: 'Email',
                              helperText: user.role == UserRole.systemAdmin
                                  ? null
                                  : 'Email address cannot be changed.',
                              prefixIcon: const Icon(Icons.email_outlined),
                              suffixIcon: user.role == UserRole.systemAdmin
                                  ? null
                                  : Icon(
                                      Icons.lock_outline_rounded,
                                      size: 18,
                                      color: context.textSecondaryColor,
                                    ),
                              border: const OutlineInputBorder(),
                            ),
                            validator: user.role == UserRole.systemAdmin
                                ? (v) {
                                    final trimmed = v?.trim() ?? '';
                                    if (trimmed.isEmpty ||
                                        !trimmed.contains('@')) {
                                      return 'Enter a valid email address';
                                    }
                                    return null;
                                  }
                                : null,
                          ),
                          const SizedBox(height: 14),
                          _buildReadOnlyTile(
                            context,
                            icon: Icons.badge_outlined,
                            label: 'Account ID',
                            value: user.id,
                          ),
                          const SizedBox(height: 8),
                          _buildReadOnlyTile(
                            context,
                            icon: Icons.storefront_outlined,
                            label: 'Assigned Branch',
                            value: branchSummary,
                          ),
                          const SizedBox(height: 18),
                          ElevatedButton.icon(
                            onPressed: _isSaving ? null : _saveProfile,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.forestGreen,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              elevation: 0,
                            ),
                            icon: _isSaving
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.save_outlined, size: 18),
                            label: const Text(
                              'Save Profile',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (user.role == UserRole.systemAdmin) ...[
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed:
                                  _isSaving ? null : _openChangePasswordDialog,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: context.primaryBrand,
                                side: BorderSide(color: context.primaryBrand),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon:
                                  const Icon(Icons.lock_reset_rounded, size: 18),
                              label: const Text(
                                'Change Password',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                // Session / Log Out Card
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: context.cardBorderColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: OutlinedButton.icon(
                      onPressed: _isLoggingOut ? null : _handleLogout,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.criticalColor,
                        side: BorderSide(color: context.criticalColor),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text(
                        'Log Out',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildReadOnlyTile(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.isDarkMode
            ? AppColors.darkSurfaceVariant
            : AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.cardBorderColor),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: context.textSecondaryColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: context.textSecondaryColor,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.onSubmit});

  final Future<void> Function({
    required String currentPassword,
    required String newPassword,
  }) onSubmit;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isSaving = false;
  String? _errorText;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _errorText = null;
    });
    try {
      await widget.onSubmit(
        currentPassword: _currentCtrl.text,
        newPassword: _newCtrl.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on DioException catch (e) {
      final data = e.response?.data;
      final detail = data is Map ? data['detail']?.toString() : null;
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorText = detail ?? e.message ?? 'Failed to update password.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorText = e.toString();
      });
    }
  }

  Widget _buildField({
    required TextEditingController controller,
    required String label,
    required bool obscureText,
    required VoidCallback onToggle,
    required String? Function(String?) validator,
  }) {
    return TextFormField(
      controller: controller,
      enabled: !_isSaving,
      obscureText: obscureText,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.lock_outline_rounded),
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(
          icon: Icon(
            obscureText
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            size: 18,
          ),
          onPressed: onToggle,
        ),
      ),
      validator: validator,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Icon(Icons.lock_reset_rounded, color: context.primaryBrand),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Change Password',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Verify your current password before setting a new administrator password.',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.textSecondaryColor,
                  ),
                ),
                const SizedBox(height: 14),
                _buildField(
                  controller: _currentCtrl,
                  label: 'Current Password',
                  obscureText: _obscureCurrent,
                  onToggle: () =>
                      setState(() => _obscureCurrent = !_obscureCurrent),
                  validator: (v) => v == null || v.isEmpty
                      ? 'Current password is required'
                      : null,
                ),
                const SizedBox(height: 12),
                _buildField(
                  controller: _newCtrl,
                  label: 'New Password',
                  obscureText: _obscureNew,
                  onToggle: () => setState(() => _obscureNew = !_obscureNew),
                  validator: (v) {
                    final trimmed = v?.trim() ?? '';
                    if (trimmed.isEmpty) return 'New password is required';
                    if (trimmed.length < 4) return 'Min 4 characters';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                _buildField(
                  controller: _confirmCtrl,
                  label: 'Confirm New Password',
                  obscureText: _obscureConfirm,
                  onToggle: () =>
                      setState(() => _obscureConfirm = !_obscureConfirm),
                  validator: (v) {
                    if (v == null || v.isEmpty) {
                      return 'Please confirm your new password';
                    }
                    if (v != _newCtrl.text) return 'Passwords do not match';
                    return null;
                  },
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _errorText!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.criticalColor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.forestGreen,
            foregroundColor: Colors.white,
          ),
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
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
