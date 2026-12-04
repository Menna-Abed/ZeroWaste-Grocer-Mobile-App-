import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/domain/models/app_user.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../domain/models/chat_models.dart';
import '../messaging_providers.dart';
import '../widgets/message_bubble.dart';

/// Multi-tier branch group conversation screen.
class ChatThreadScreen extends ConsumerStatefulWidget {
  const ChatThreadScreen({
    super.key,
    required this.threadId,
  });

  final int threadId;

  @override
  ConsumerState<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends ConsumerState<ChatThreadScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  bool _sendAsCircular = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final useMock = ref.read(appConfigProvider).useMockData;
      if (!useMock) {
        _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
          if (mounted) {
            ref
                .read(chatMessagesProvider(widget.threadId).notifier)
                .refresh(silent: true);
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _handleSend(bool allowCircular) async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final circularFlag = allowCircular && _sendAsCircular;
    try {
      await ref
          .read(chatMessagesProvider(widget.threadId).notifier)
          .sendMessage(text, isCircular: circularFlag);
      if (!mounted) return;
      _messageController.clear();
      if (_sendAsCircular) {
        setState(() => _sendAsCircular = false);
      }
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to send message: $e'),
          backgroundColor: AppColors.critical,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _channelBannerText(ChatThread thread) {
    switch (thread.resolvedTier) {
      case ChatGroupTier.master:
        return 'Master Group • Enterprise Admin, Store Manager, Clerks & Auditors';
      case ChatGroupTier.managerAdmin:
        return 'Private Channel • Enterprise Admin & Store Manager Only';
      case ChatGroupTier.clerks:
        return 'Clerks Group • Store Manager & Branch Inventory Clerks';
      case ChatGroupTier.auditors:
        return 'Auditors Group • Store Manager & Branch Inventory Auditors';
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final threadsAsync = ref.watch(chatThreadsProvider);
    final messagesAsync = ref.watch(chatMessagesProvider(widget.threadId));
    final isSending = ref.watch(chatSendingProvider(widget.threadId));
    final isPeerTyping = ref.watch(chatPeerTypingProvider(widget.threadId));

    final ChatThread? thread = threadsAsync.valueOrNull
        ?.where((t) => t.id == widget.threadId)
        .firstOrNull;
    final allowCircularToggle =
        user?.role == UserRole.systemAdmin && (thread?.isMasterGroup ?? false);

    ref.listen<AsyncValue<List<ChatMessage>>>(
      chatMessagesProvider(widget.threadId),
      (prev, next) {
        if (next.hasValue &&
            (prev?.valueOrNull?.length ?? 0) != next.value!.length) {
          _scrollToBottom();
        }
      },
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              thread?.title ?? 'Branch Channel',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            if (thread != null && thread.subtitle.isNotEmpty)
              Text(
                thread.subtitle,
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.white.withValues(alpha: 0.85),
                ),
              ),
          ],
        ),
      ),
      body: Column(
        children: [
          if (thread != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: context.primaryBrand.withValues(alpha: 0.08),
                border: Border(
                  bottom: BorderSide(color: context.dividerColor),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.groups_rounded, size: 16, color: context.primaryBrand),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _channelBannerText(thread),
                      style: TextStyle(
                        fontSize: 12,
                        color: context.textSecondaryColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: messagesAsync.when(
              data: (messages) {
                return RefreshIndicator(
                  color: context.primaryBrand,
                  onRefresh: () => ref
                      .read(chatMessagesProvider(widget.threadId).notifier)
                      .refresh(silent: false),
                  child: messages.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(24),
                          children: [
                            const SizedBox(height: 80),
                            Center(
                              child: Text(
                                'No messages in this channel yet. Start the branch update below!',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: context.textSecondaryColor),
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          itemCount: messages.length,
                          itemBuilder: (context, index) => MessageBubble(
                            message: messages[index],
                            showSenderName: true,
                          ),
                        ),
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_outline_rounded,
                          size: 48, color: context.criticalColor),
                      const SizedBox(height: 12),
                      Text(
                        e.toString(),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.criticalColor),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (isPeerTyping)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Typing reply...',
                  style: TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: context.textSecondaryColor,
                  ),
                ),
              ),
            ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                color: context.surfaceColor,
                border: Border(top: BorderSide(color: context.dividerColor)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (allowCircularToggle)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: FilterChip(
                        selected: _sendAsCircular,
                        avatar: Icon(
                          Icons.campaign_rounded,
                          size: 16,
                          color: _sendAsCircular
                              ? Colors.white
                              : context.warningColor,
                        ),
                        label: const Text('Send as Company Broadcast'),
                        selectedColor: AppColors.warning,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _sendAsCircular
                              ? Colors.white
                              : context.textColor,
                        ),
                        onSelected: isSending
                            ? null
                            : (val) => setState(() => _sendAsCircular = val),
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _messageController,
                          enabled: !isSending,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _handleSend(allowCircularToggle),
                          decoration: InputDecoration(
                            hintText: _sendAsCircular
                                ? 'Write a company broadcast for this Branch Master Group...'
                                : 'Type a group message...',
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(22),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Material(
                        color: AppColors.forestGreen,
                        borderRadius: BorderRadius.circular(24),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(24),
                          onTap: isSending
                              ? null
                              : () => _handleSend(allowCircularToggle),
                          child: Padding(
                            padding: const EdgeInsets.all(11),
                            child: isSending
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(
                                    Icons.send_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
