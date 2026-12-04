import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/config/app_config.dart';
import '../../../core/mock/repositories/mock_messaging_repository.dart';
import '../../../core/network/dio_client.dart';
import '../../auth/domain/models/app_user.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/repositories/remote_messaging_repository.dart';
import '../domain/models/chat_models.dart';
import '../domain/repositories/messaging_repository.dart';

/// Repository provider switching cleanly between live FastAPI REST and [MockDatabase].
final messagingRepositoryProvider = Provider<MessagingRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useMockData) {
    return MockMessagingRepository(
      currentUserReader: () => ref.read(currentUserProvider),
    );
  }
  final dio = ref.watch(dioProvider);
  return RemoteMessagingRepository(dio: dio);
});

/// Active multi-tier branch group threads visible to the signed-in user.
final chatThreadsProvider =
    AsyncNotifierProvider<ChatThreadsNotifier, List<ChatThread>>(
  ChatThreadsNotifier.new,
);

class ChatThreadsNotifier extends AsyncNotifier<List<ChatThread>> {
  @override
  Future<List<ChatThread>> build() async {
    final user = ref.watch(currentUserProvider);
    if (user == null || user.token.isEmpty) return const [];

    final repo = ref.watch(messagingRepositoryProvider);
    final isAdmin = user.role == UserRole.systemAdmin;
    final storeId = isAdmin ? null : ref.watch(activeStoreIdProvider);
    return repo.getThreads(storeId: storeId);
  }

  Future<void> refresh() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final repo = ref.read(messagingRepositoryProvider);
    final isAdmin = user.role == UserRole.systemAdmin;
    final storeId = isAdmin ? null : ref.read(activeStoreIdProvider);
    final latest = await repo.getThreads(storeId: storeId);
    state = AsyncValue.data(latest);
  }

  Future<List<ChatMessage>> postCircular(
    String body, {
    int? storeId,
  }) async {
    final repo = ref.read(messagingRepositoryProvider);
    final sent = await repo.postCircular(body: body, storeId: storeId);
    await refresh();
    for (final msg in sent) {
      ref.invalidate(chatMessagesProvider(msg.threadId));
    }
    return sent;
  }

  void markLocalRead(int threadId) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncValue.data(
      current
          .map((t) => t.id == threadId ? t.copyWith(unreadCount: 0) : t)
          .toList(growable: false),
    );
  }
}

/// Total unread count across all authorized branch group threads.
final totalUnreadMessagesProvider = Provider<int>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return 0;
  final threadsAsync = ref.watch(chatThreadsProvider);
  return threadsAsync.whenOrNull(
        data: (threads) => threads.fold<int>(0, (sum, t) => sum + t.unreadCount),
      ) ??
      0;
});

/// Tracks whether a send request is currently in-flight for a thread.
final chatSendingProvider =
    StateProvider.autoDispose.family<bool, int>((ref, threadId) => false);

/// Tracks whether a simulated peer reply is typing in mock demo mode.
final chatPeerTypingProvider =
    StateProvider.autoDispose.family<bool, int>((ref, threadId) => false);

/// Chronological message history & send controller for a specific [threadId].
final chatMessagesProvider = AsyncNotifierProvider.autoDispose
    .family<ChatMessagesNotifier, List<ChatMessage>, int>(
  ChatMessagesNotifier.new,
);

class ChatMessagesNotifier
    extends AutoDisposeFamilyAsyncNotifier<List<ChatMessage>, int> {
  Timer? _replyTimer;

  @override
  Future<List<ChatMessage>> build(int arg) async {
    ref.onDispose(() {
      _replyTimer?.cancel();
      _replyTimer = null;
    });

    final user = ref.watch(currentUserProvider);
    if (user == null || user.token.isEmpty) return const [];

    final repo = ref.watch(messagingRepositoryProvider);
    final messages = await repo.getMessages(arg);

    try {
      await repo.markThreadRead(arg);
      ref.read(chatThreadsProvider.notifier).markLocalRead(arg);
    } catch (_) {
      // Non-fatal if marking read fails transiently
    }
    return messages;
  }

  Future<void> refresh({bool silent = true}) async {
    final repo = ref.read(messagingRepositoryProvider);
    if (!silent) {
      state = const AsyncValue.loading();
    }
    try {
      final latest = await repo.getMessages(arg);
      state = AsyncValue.data(latest);
      ref.read(chatThreadsProvider.notifier).markLocalRead(arg);
    } catch (e, st) {
      if (!silent) {
        state = AsyncValue.error(e, st);
      }
    }
  }

  Future<ChatMessage> sendMessage(
    String body, {
    bool isCircular = false,
  }) async {
    final sendingCtrl = ref.read(chatSendingProvider(arg).notifier);
    sendingCtrl.state = true;
    try {
      final repo = ref.read(messagingRepositoryProvider);
      final sent = await repo.sendMessage(
        arg,
        body: body,
        isCircular: isCircular,
      );

      final current = state.valueOrNull ?? const <ChatMessage>[];
      state = AsyncValue.data([...current, sent]);

      unawaited(ref.read(chatThreadsProvider.notifier).refresh());

      if (repo is MockMessagingRepository) {
        _scheduleMockReply(repo, body);
      }
      return sent;
    } finally {
      sendingCtrl.state = false;
    }
  }

  void _scheduleMockReply(MockMessagingRepository repo, String promptText) {
    _replyTimer?.cancel();
    final typingCtrl = ref.read(chatPeerTypingProvider(arg).notifier);
    typingCtrl.state = true;

    _replyTimer = Timer(const Duration(milliseconds: 700), () {
      typingCtrl.state = false;
      final reply = repo.simulateIncomingReply(arg, promptText: promptText);
      if (reply != null) {
        final current = state.valueOrNull ?? const <ChatMessage>[];
        state = AsyncValue.data([...current, reply]);
        try {
          repo.markThreadRead(arg);
        } catch (_) {}
        unawaited(ref.read(chatThreadsProvider.notifier).refresh());
      }
    });
  }
}

/// Shared concise timestamp formatting for Inbox & message bubbles.
String formatChatTimestamp(DateTime? dt) {
  if (dt == null) return '';
  final now = DateTime.now();
  final isToday =
      dt.year == now.year && dt.month == now.month && dt.day == now.day;
  return isToday
      ? DateFormat('HH:mm').format(dt)
      : DateFormat('MMM d, HH:mm').format(dt);
}
