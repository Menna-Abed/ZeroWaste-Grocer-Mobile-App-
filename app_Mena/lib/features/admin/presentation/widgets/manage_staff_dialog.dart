import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../messaging/presentation/messaging_providers.dart';
import '../../domain/models/admin_models.dart';
import '../admin_providers.dart';

/// Modal allowing Enterprise Admin to create, edit, reassign, and delete
/// branch operational staff accounts (Store Manager, Inventory Clerk, Inventory Auditor).
class ManageStaffDialog extends ConsumerStatefulWidget {
  const ManageStaffDialog({
    super.key,
    required this.branch,
  });

  final AdminBranchSummary branch;

  @override
  ConsumerState<ManageStaffDialog> createState() => _ManageStaffDialogState();
}

class _ManageStaffDialogState extends ConsumerState<ManageStaffDialog> {
  String? _updatingUserId;

  void _invalidateStaffProviders({int? secondaryStoreId}) {
    ref.invalidate(branchStaffProvider(widget.branch.id));
    if (secondaryStoreId != null && secondaryStoreId != widget.branch.id) {
      ref.invalidate(branchStaffProvider(secondaryStoreId));
    }
    ref.invalidate(allStaffUsersProvider(null));
    ref.invalidate(adminBranchesProvider);
    ref.invalidate(chatThreadsProvider);
  }

  Future<void> _updateStaff(
    StaffMember member, {
    String? newRole,
    int? newStoreId,
  }) async {
    setState(() => _updatingUserId = member.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final updated = await ref
          .read(adminRepositoryProvider)
          .updateUserAssignment(
            member.id,
            role: newRole,
            storeId: newStoreId,
          );
      _invalidateStaffProviders(secondaryStoreId: newStoreId ?? member.storeId);

      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Updated ${updated.fullName}: ${updated.roleLabel}'
            '${updated.storeName != null ? " (${updated.storeName})" : ""}',
          ),
          backgroundColor: AppColors.safe,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to update staff member: $e'),
          backgroundColor: AppColors.critical,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _updatingUserId = null);
      }
    }
  }

  Future<void> _openCreateCustomUserDialog() async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final branches =
        ref.read(adminBranchesProvider).valueOrNull ?? [widget.branch];
    String selectedRole = 'clerk';
    int selectedStoreId = branches.any((b) => b.id == widget.branch.id)
        ? widget.branch.id
        : (branches.isNotEmpty ? branches.first.id : widget.branch.id);
    bool isCreating = false;
    bool obscurePassword = true;
    String? formError;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Row(
              children: [
                Icon(Icons.person_add_alt_1_rounded, color: AppColors.forestGreen),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Add Custom Staff User',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 400,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: nameCtrl,
                        enabled: !isCreating,
                        decoration: const InputDecoration(
                          labelText: 'Full Name',
                          hintText: 'e.g., Maya Lin',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: usernameCtrl,
                        enabled: !isCreating,
                        decoration: const InputDecoration(
                          labelText: 'Username (Optional)',
                          hintText: 'Auto-derived from email if blank',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: emailCtrl,
                        enabled: !isCreating,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email Address',
                          hintText: 'maya.lin@zerowaste.com',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final trimmed = v?.trim() ?? '';
                          if (trimmed.isEmpty || !trimmed.contains('@')) {
                            return 'Enter a valid email';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: passwordCtrl,
                        enabled: !isCreating,
                        obscureText: obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          hintText: 'Minimum 4 characters',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscurePassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 18,
                            ),
                            onPressed: () => setDialogState(
                              () => obscurePassword = !obscurePassword,
                            ),
                          ),
                        ),
                        validator: (v) => (v == null || v.trim().length < 4)
                            ? 'Min 4 characters'
                            : null,
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: selectedRole,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Role',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'manager', child: Text('Store Manager')),
                          DropdownMenuItem(value: 'clerk', child: Text('Inventory Clerk')),
                          DropdownMenuItem(value: 'auditor', child: Text('Inventory Auditor')),
                        ],
                        onChanged: isCreating
                            ? null
                            : (val) {
                                if (val != null) {
                                  setDialogState(() => selectedRole = val);
                                }
                              },
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<int>(
                        initialValue: selectedStoreId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Assigned Branch',
                          border: OutlineInputBorder(),
                        ),
                        items: branches
                            .map(
                              (b) => DropdownMenuItem<int>(
                                value: b.id,
                                child: Text(
                                  b.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: isCreating
                            ? null
                            : (val) {
                                if (val != null) {
                                  setDialogState(() => selectedStoreId = val);
                                }
                              },
                      ),
                      if (formError != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          formError!,
                          style: TextStyle(color: ctx.criticalColor, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isCreating ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isCreating
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDialogState(() {
                          isCreating = true;
                          formError = null;
                        });
                        final messenger = ScaffoldMessenger.of(context);
                        final targetStoreId = selectedStoreId;
                        try {
                          final created = await ref
                              .read(adminRepositoryProvider)
                              .createStaffUser(
                                fullName: nameCtrl.text.trim(),
                                username: usernameCtrl.text.trim().isEmpty
                                    ? null
                                    : usernameCtrl.text.trim(),
                                email: emailCtrl.text.trim().toLowerCase(),
                                password: passwordCtrl.text.trim(),
                                role: selectedRole,
                                storeId: targetStoreId,
                              );
                          _invalidateStaffProviders(
                            secondaryStoreId: targetStoreId,
                          );
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                          if (!mounted) return;
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                'Created ${created.fullName} (${created.roleLabel})',
                              ),
                              backgroundColor: AppColors.safe,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        } catch (e) {
                          setDialogState(() {
                            isCreating = false;
                            formError = e.toString();
                          });
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.forestGreen,
                  foregroundColor: Colors.white,
                ),
                child: isCreating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Create User'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openEditStaffDialog(StaffMember member) async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: member.fullName);
    final usernameCtrl = TextEditingController(text: member.username);
    final emailCtrl = TextEditingController(text: member.email);
    final passwordCtrl = TextEditingController();
    final branches =
        ref.read(adminBranchesProvider).valueOrNull ?? [widget.branch];
    String selectedRole = const {'manager', 'auditor', 'clerk'}
            .contains(member.role.toLowerCase())
        ? member.role.toLowerCase()
        : 'clerk';
    int selectedStoreId =
        (member.storeId != null && branches.any((b) => b.id == member.storeId))
            ? member.storeId!
            : (branches.any((b) => b.id == widget.branch.id)
                ? widget.branch.id
                : branches.first.id);
    bool isSaving = false;
    bool obscurePassword = true;
    String? formError;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Row(
              children: [
                Icon(Icons.edit_note_rounded, color: AppColors.forestGreen),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Edit Staff Account',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 400,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: nameCtrl,
                        enabled: !isSaving,
                        decoration: const InputDecoration(
                          labelText: 'Full Name',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: usernameCtrl,
                        enabled: !isSaving,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: emailCtrl,
                        enabled: !isSaving,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email Address',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final trimmed = v?.trim() ?? '';
                          if (trimmed.isEmpty || !trimmed.contains('@')) {
                            return 'Enter a valid email';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: passwordCtrl,
                        enabled: !isSaving,
                        obscureText: obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'New Password',
                          hintText: 'Leave blank to keep current',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscurePassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 18,
                            ),
                            onPressed: () => setDialogState(
                              () => obscurePassword = !obscurePassword,
                            ),
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return null;
                          if (v.trim().length < 4) return 'Min 4 characters';
                          return null;
                        },
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: selectedRole,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Role',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'manager', child: Text('Store Manager')),
                          DropdownMenuItem(value: 'clerk', child: Text('Inventory Clerk')),
                          DropdownMenuItem(value: 'auditor', child: Text('Inventory Auditor')),
                        ],
                        onChanged: isSaving
                            ? null
                            : (val) {
                                if (val != null) {
                                  setDialogState(() => selectedRole = val);
                                }
                              },
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<int>(
                        initialValue: selectedStoreId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Assigned Branch',
                          border: OutlineInputBorder(),
                        ),
                        items: branches
                            .map(
                              (b) => DropdownMenuItem<int>(
                                value: b.id,
                                child: Text(
                                  b.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: isSaving
                            ? null
                            : (val) {
                                if (val != null) {
                                  setDialogState(() => selectedStoreId = val);
                                }
                              },
                      ),
                      if (formError != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          formError!,
                          style: TextStyle(color: ctx.criticalColor, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDialogState(() {
                          isSaving = true;
                          formError = null;
                        });
                        final messenger = ScaffoldMessenger.of(context);
                        final targetStoreId = selectedStoreId;
                        final newPass = passwordCtrl.text.trim();
                        try {
                          final updated = await ref
                              .read(adminRepositoryProvider)
                              .updateUserAssignment(
                                member.id,
                                fullName: nameCtrl.text.trim(),
                                username: usernameCtrl.text.trim(),
                                email: emailCtrl.text.trim().toLowerCase(),
                                password: newPass.isEmpty ? null : newPass,
                                role: selectedRole,
                                storeId: targetStoreId,
                              );

                          final current = ref.read(currentUserProvider);
                          if (current != null && current.id == updated.id) {
                            ref.read(currentUserProvider.notifier).state =
                                current.copyWith(
                              name: updated.fullName,
                              email: updated.email,
                              username: updated.username,
                            );
                          }

                          _invalidateStaffProviders(
                            secondaryStoreId: targetStoreId,
                          );
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                          if (!mounted) return;
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                'Saved profile for ${updated.fullName} (${updated.email})',
                              ),
                              backgroundColor: AppColors.safe,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        } catch (e) {
                          setDialogState(() {
                            isSaving = false;
                            formError = e.toString();
                          });
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.forestGreen,
                  foregroundColor: Colors.white,
                ),
                child: isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Save Changes'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmDeleteStaff(StaffMember member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Staff Account?'),
        content: Text(
          'Deactivate ${member.fullName} (${member.email}) and remove them from branch access & group chats?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.critical,
              foregroundColor: Colors.white,
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _updatingUserId = member.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(adminRepositoryProvider).deleteStaffUser(member.id);
      _invalidateStaffProviders(secondaryStoreId: member.storeId);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Removed ${member.fullName}'),
          backgroundColor: AppColors.safe,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to remove user: $e'),
          backgroundColor: AppColors.critical,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _updatingUserId = null);
      }
    }
  }

  String _initialsFor(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();
    return parts.isEmpty ? 'U' : parts;
  }

  @override
  Widget build(BuildContext context) {
    final staffAsync = ref.watch(branchStaffProvider(widget.branch.id));
    final branchesAsync = ref.watch(adminBranchesProvider);
    final branches = branchesAsync.valueOrNull ?? const <AdminBranchSummary>[];
    final currentUser = ref.watch(currentUserProvider);

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.manage_accounts_rounded, color: context.primaryBrand),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Manage Staff',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      widget.branch.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.normal,
                        color: context.textSecondaryColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _openCreateCustomUserDialog,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(0, 34),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.person_add_rounded, size: 16),
              label: const Text(
                'Add User',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        height: 390,
        child: staffAsync.when(
          data: (staff) {
            if (staff.isEmpty) {
              return Center(
                child: Text(
                  'No staff accounts currently assigned to ${widget.branch.name}.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.textSecondaryColor),
                ),
              );
            }

            return ListView.separated(
              itemCount: staff.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, idx) {
                final member = staff[idx];
                final isBusy = _updatingUserId == member.id;
                final isSelf = currentUser != null && currentUser.id == member.id;
                final isAdmin = member.role.toLowerCase() == 'admin';
                final currentBranchValue =
                    branches.any((b) => b.id == member.storeId)
                        ? member.storeId
                        : widget.branch.id;

                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.surfaceColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.cardBorderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 17,
                            backgroundColor:
                                context.primaryBrand.withValues(alpha: 0.14),
                            child: Text(
                              _initialsFor(member.fullName),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: context.primaryBrand,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        member.fullName,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (isSelf) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: context.primaryBrand
                                              .withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          'You',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: context.primaryBrand,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  '@${member.username} · ${member.email}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: context.textSecondaryColor,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          if (isBusy)
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else ...[
                            IconButton(
                              tooltip: 'Edit Staff Account',
                              icon: const Icon(
                                Icons.edit_outlined,
                                size: 18,
                              ),
                              color: context.primaryBrand,
                              onPressed: () => _openEditStaffDialog(member),
                            ),
                            if (!isSelf)
                              IconButton(
                                tooltip: 'Remove Staff Member',
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                ),
                                color: context.criticalColor,
                                onPressed: () => _confirmDeleteStaff(member),
                              ),
                          ],
                        ],
                      ),
                      if (!isAdmin) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('role-${member.id}-${member.role}'),
                                initialValue: const {'manager', 'auditor', 'clerk'}
                                        .contains(member.role)
                                    ? member.role
                                    : 'clerk',
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Role',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'manager',
                                    child: Text('Manager'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'auditor',
                                    child: Text('Auditor'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'clerk',
                                    child: Text('Clerk'),
                                  ),
                                ],
                                onChanged: isBusy
                                    ? null
                                    : (val) {
                                        if (val != null && val != member.role) {
                                          _updateStaff(member, newRole: val);
                                        }
                                      },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<int>(
                                key: ValueKey(
                                  'store-${member.id}-$currentBranchValue',
                                ),
                                initialValue: currentBranchValue,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Branch',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                ),
                                items: branches
                                    .map(
                                      (b) => DropdownMenuItem<int>(
                                        value: b.id,
                                        child: Text(
                                          b.name,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(growable: false),
                                onChanged: (isBusy || branches.isEmpty)
                                    ? null
                                    : (val) {
                                        if (val != null &&
                                            val != member.storeId) {
                                          _updateStaff(member, newStoreId: val);
                                        }
                                      },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              },
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: Text(
              'Failed to load branch staff: $e',
              style: TextStyle(color: context.criticalColor),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
