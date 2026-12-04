import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/models/chat_models.dart';
import '../messaging_providers.dart';

/// Displays strictly scoped Multi-Tier Branch Group chats for the signed-in user.
class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final useMock = ref.read(appConfigProvider).useMockData;
      if (!useMock) {
        _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
          if (mounted) {
            ref.read(chatThreadsProvider.notifier).refresh();
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final threadsAsync = ref.watch(chatThreadsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Branch Group Channels',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(chatThreadsProvider.notifier).refresh(),
        child: threadsAsync.when(
          data: (threads) {
            if (threads.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 80),
                  Icon(
                    Icons.groups_outlined,
                    size: 64,
                    color: context.textSecondaryColor.withValues(alpha: 0.6),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: Text(
                      'No Branch Channels Available',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: Text(
                      'Your branch group channels will appear automatically once a branch is assigned.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.textSecondaryColor),
                    ),
                  ),
                ],
              );
            }

            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: threads.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final thread = threads[index];
                return _GroupThreadTile(
                  thread: thread,
                  onTap: () => context.push('/messages/${thread.id}'),
                );
              },
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(24),
            children: [
              const SizedBox(height: 80),
              Center(
                child: Text(
                  'Failed to load branch channels: $e',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.criticalColor),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      ref.read(chatThreadsProvider.notifier).refresh(),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupThreadTile extends StatelessWidget {
  const _GroupThreadTile({
    required this.thread,
    required this.onTap,
  });

  final ChatThread thread;
  final VoidCallback onTap;

  IconData _tierIcon(ChatGroupTier tier) {
    switch (tier) {
      case ChatGroupTier.master:
        return Icons.hub_rounded;
      case ChatGroupTier.managerAdmin:
        return Icons.lock_person_rounded;
      case ChatGroupTier.clerks:
        return Icons.local_shipping_outlined;
      case ChatGroupTier.auditors:
        return Icons.fact_check_outlined;
    }
  }

  Color _tierColor(BuildContext context, ChatGroupTier tier) {
    switch (tier) {
      case ChatGroupTier.master:
        return context.primaryBrand;
      case ChatGroupTier.managerAdmin:
        return context.isDarkMode
            ? const Color(0xFFCE93D8)
            : const Color(0xFF6A1B9A);
      case ChatGroupTier.clerks:
        return AppColors.mint;
      case ChatGroupTier.auditors:
        return const Color(0xFF0288D1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tier = thread.resolvedTier;
    final tierColor = _tierColor(context, tier);
    final isMaster = tier == ChatGroupTier.master;
    final hasUnread = thread.unreadCount > 0;
    final preview = thread.lastMessage != null && thread.lastMessage!.isNotEmpty
        ? (thread.lastMessageSender != null
            ? '${thread.lastMessageSender}: ${thread.lastMessage}'
            : thread.lastMessage!)
        : 'No messages yet';

    return Card(
      elevation: isMaster ? 2 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isMaster
              ? tierColor.withValues(alpha: 0.45)
              : context.cardBorderColor,
          width: isMaster ? 1.4 : 1.0,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: tierColor.withValues(alpha: 0.14),
                child: Icon(
                  _tierIcon(tier),
                  color: tierColor,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            thread.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight:
                                  hasUnread ? FontWeight.bold : FontWeight.w600,
                              color: context.textColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatChatTimestamp(thread.lastMessageAt),
                          style: TextStyle(
                            fontSize: 11,
                            color: hasUnread
                                ? context.primaryBrand
                                : context.textSecondaryColor,
                            fontWeight:
                                hasUnread ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tierColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            thread.tierLabel.toUpperCase(),
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: tierColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            thread.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: context.textSecondaryColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (thread.lastMessageIsCircular) ...[
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  context.warningColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              'BROADCAST',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: context.warningColor,
                              ),
                            ),
                          ),
                        ],
                        Expanded(
                          child: Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: hasUnread
                                  ? context.textColor
                                  : context.textSecondaryColor,
                              fontWeight:
                                  hasUnread ? FontWeight.w500 : FontWeight.normal,
                            ),
                          ),
                        ),
                        if (hasUnread)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.forestGreen,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              thread.unreadCount > 99
                                  ? '99+'
                                  : '${thread.unreadCount}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
