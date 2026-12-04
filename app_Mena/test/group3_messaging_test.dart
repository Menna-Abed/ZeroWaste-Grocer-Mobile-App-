import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerowaste_grocer/core/config/app_config.dart';
import 'package:zerowaste_grocer/core/mock/mock_database.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/core/network/dio_client.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/auth/presentation/auth_providers.dart';
import 'package:zerowaste_grocer/features/messaging/data/repositories/remote_messaging_repository.dart';
import 'package:zerowaste_grocer/features/messaging/domain/models/chat_models.dart';
import 'package:zerowaste_grocer/features/messaging/presentation/screens/chat_thread_screen.dart';
import 'package:zerowaste_grocer/features/messaging/presentation/screens/inbox_screen.dart';
import 'package:zerowaste_grocer/main.dart';

import 'support/mock_provider_overrides.dart';

void main() {
  const adminUser = AppUser(
    id: 'USR-000',
    name: 'Enterprise Admin',
    role: UserRole.systemAdmin,
    token: 'admin_tok',
    assignedStores: [1, 2, 3],
  );

  const manager1 = AppUser(
    id: 'USR-101',
    name: 'Metro Downtown Manager',
    role: UserRole.storeManager,
    token: 'mgr1_tok',
    storeId: 1,
    assignedStores: [1],
  );

  const auditor1 = AppUser(
    id: 'USR-102',
    name: 'Metro Downtown Auditor',
    role: UserRole.inventoryAuditor,
    token: 'aud1_tok',
    storeId: 1,
    assignedStores: [1],
  );

  const clerk1 = AppUser(
    id: 'USR-103',
    name: 'Metro Downtown Clerk',
    role: UserRole.inventoryClerk,
    token: 'clk1_tok',
    storeId: 1,
    assignedStores: [1],
  );

  tearDown(() {
    MockDatabase.instance.resetMessaging();
    MockDatabase.instance.clearCurrentUser();
  });

  group('Phase 1 / Group 3: Multi-Tier Branch Group Messaging & RBAC', () {
    testWidgets(
        'Store Manager sees all 4 branch channels (including private Manager & Admin chat) and NO 1-to-1 New Chat FAB',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockRepositoryOverrides,
            currentUserProvider.overrideWith((ref) => manager1),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Broadcasts'), findsNothing);
      expect(find.byTooltip('Messages'), findsOneWidget);

      await tester.tap(find.byTooltip('Messages'));
      await tester.pumpAndSettle();

      expect(find.byType(InboxScreen), findsOneWidget);
      expect(find.text('New Chat'), findsNothing);
      expect(find.byIcon(Icons.add_comment_rounded), findsNothing);
      expect(
        find.text('Metro Downtown Branch — Master Group'),
        findsOneWidget,
      );
      expect(
        find.text('Metro Downtown Branch — Manager & Admin'),
        findsOneWidget,
      );
      expect(
        find.text('Metro Downtown Branch — Clerks Group'),
        findsOneWidget,
      );
      expect(
        find.text('Metro Downtown Branch — Auditors Group'),
        findsOneWidget,
      );
    });

    testWidgets(
        'Clerk sees Clerks Group + Master Group only (not Auditors Group) and receives group reply',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
            currentUserProvider.overrideWith((ref) => clerk1),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Messages'));
      await tester.pumpAndSettle();

      expect(find.text('New Chat'), findsNothing);
      expect(
        find.text('Metro Downtown Branch — Master Group'),
        findsOneWidget,
      );
      expect(
        find.text('Metro Downtown Branch — Clerks Group'),
        findsOneWidget,
      );
      expect(
        find.text('Metro Downtown Branch — Auditors Group'),
        findsNothing,
      );

      // Open Clerks Group and send message
      await tester.tap(find.text('Metro Downtown Branch — Clerks Group'));
      await tester.pumpAndSettle();

      expect(find.byType(ChatThreadScreen), findsOneWidget);

      await tester.enterText(
        find.byType(TextField),
        'Dock A milk batch temperatures logged at 3C.',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('Dock A milk batch temperatures logged at 3C.'),
        findsOneWidget,
      );

      // Wait for simulated group teammate reply in mock mode
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();

      expect(find.textContaining('Got it, thanks!'), findsOneWidget);
    });

    testWidgets(
        'Auditor sees Auditors Group + Master Group only (excluded from Clerks Group)',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
            currentUserProvider.overrideWith((ref) => auditor1),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Messages'));
      await tester.pumpAndSettle();

      expect(
        find.text('Metro Downtown Branch — Master Group'),
        findsOneWidget,
      );
      expect(
        find.text('Metro Downtown Branch — Auditors Group'),
        findsOneWidget,
      );
      expect(
        find.text('Metro Downtown Branch — Clerks Group'),
        findsNothing,
      );
    });

    testWidgets(
        'Enterprise Admin posts company-wide circular from Branches screen into all Branch Master Groups',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
            currentUserProvider.overrideWith((ref) => adminUser),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Stores'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Company Broadcasts'));
      await tester.pumpAndSettle();

      expect(find.text('All Branches (Company-Wide)'), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).first,
        'All branches: prioritize avocado markdowns before 4 PM.',
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Send Broadcast'));
      await tester.pumpAndSettle();

      expect(
        find.text('Company broadcast sent to all Branch Master Groups!'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Messages'));
      await tester.pumpAndSettle();

      // Admin sees Master Groups across branches (and zero Clerks/Auditors groups)
      expect(
        find.text('Metro Downtown Branch — Master Group'),
        findsOneWidget,
      );
      expect(
        find.text('Suburban Supercenter — Master Group'),
        findsOneWidget,
      );
      expect(
        find.text('Metro Downtown Branch — Clerks Group'),
        findsNothing,
      );

      await tester.tap(find.text('Metro Downtown Branch — Master Group'));
      await tester.pumpAndSettle();

      expect(
        find.text('All branches: prioritize avocado markdowns before 4 PM.'),
        findsOneWidget,
      );
      expect(find.text('COMPANY BROADCAST'), findsWidgets);
    });

    test(
        'MockDatabase & RemoteMessagingRepository strictly enforce multi-tier RBAC and 403',
        () async {
      final db = MockDatabase.instance;

      final mgrThreads = db.getChatThreads(storeId: 1, user: manager1);
      expect(mgrThreads.length, 4);
      // Group channels start completely clean and empty (no static seeded messages)
      for (final thread in mgrThreads) {
        expect(db.getThreadMessages(thread.id, user: manager1), isEmpty);
      }
      expect(
        mgrThreads.map((t) => t.resolvedTier).toSet(),
        {
          ChatGroupTier.master,
          ChatGroupTier.managerAdmin,
          ChatGroupTier.clerks,
          ChatGroupTier.auditors,
        },
      );

      final clkThreads = db.getChatThreads(storeId: 1, user: clerk1);
      expect(clkThreads.length, 2);
      expect(
        clkThreads.map((t) => t.resolvedTier).toSet(),
        {ChatGroupTier.master, ChatGroupTier.clerks},
      );

      final audThreads = db.getChatThreads(storeId: 1, user: auditor1);
      expect(audThreads.length, 2);
      expect(
        audThreads.map((t) => t.resolvedTier).toSet(),
        {ChatGroupTier.master, ChatGroupTier.auditors},
      );

      final clerksThreadId =
          mgrThreads.firstWhere((t) => t.isClerksGroup).id;
      final auditorsThreadId =
          mgrThreads.firstWhere((t) => t.isAuditorsGroup).id;
      final masterThreadId =
          mgrThreads.firstWhere((t) => t.isMasterGroup).id;
      final privateAdminMgrThreadId =
          mgrThreads.firstWhere((t) => t.isManagerAdminPrivate).id;

      // Clerk and Auditor cannot open private Manager & Admin channel
      expect(
        () => db.getThreadMessages(privateAdminMgrThreadId, user: clerk1),
        throwsA(isA<BranchForbiddenException>()),
      );
      expect(
        () => db.getThreadMessages(privateAdminMgrThreadId, user: auditor1),
        throwsA(isA<BranchForbiddenException>()),
      );

      // Manager & Admin can communicate directly in private Manager & Admin channel
      final mgrPrivateMsg = db.sendChatMessage(
        privateAdminMgrThreadId,
        body: 'Requesting approval for weekend bakery promo.',
        user: manager1,
      );
      expect(mgrPrivateMsg.body, 'Requesting approval for weekend bakery promo.');
      final adminPrivateMsgs = db.getThreadMessages(
        privateAdminMgrThreadId,
        user: adminUser,
      );
      expect(
        adminPrivateMsgs.any((m) => m.body == 'Requesting approval for weekend bakery promo.'),
        isTrue,
      );

      // Clerk cannot open Auditors Group; Auditor cannot open Clerks Group
      expect(
        () => db.getThreadMessages(auditorsThreadId, user: clerk1),
        throwsA(isA<BranchForbiddenException>()),
      );
      expect(
        () => db.getThreadMessages(clerksThreadId, user: auditor1),
        throwsA(isA<BranchForbiddenException>()),
      );
      // Store Manager cannot spoof circular flag in Master Group
      expect(
        () => db.sendChatMessage(
          masterThreadId,
          body: 'Unauthorized circular',
          isCircular: true,
          user: manager1,
        ),
        throwsA(isA<BranchForbiddenException>()),
      );

      // Remote repository maps /messages endpoints and propagates 403 cleanly
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(currentUserProvider.notifier).state = clerk1;

      final dio = container.read(dioProvider);
      dio.httpClientAdapter = _FakeMessagingAdapter();
      final repo = RemoteMessagingRepository(dio: dio);

      final threads = await repo.getThreads(storeId: 1);
      expect(threads.length, 2);
      expect(threads.every((t) => t.type == ChatThreadType.group), isTrue);

      final sent = await repo.sendMessage(2, body: 'Hello Clerks Group');
      expect(sent.body, 'Hello Clerks Group');
      expect(sent.isMine, isTrue);

      await expectLater(
        () => repo.getMessages(3),
        throwsA(isA<BranchForbiddenException>()),
      );
    });
  });
}

class _FakeMessagingAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    final bodyStr = options.data is Map ? jsonEncode(options.data) : '{}';
    final bodyMap = jsonDecode(bodyStr) as Map<String, dynamic>;

    if (path.endsWith('/messages/3')) {
      return ResponseBody.fromString(
        jsonEncode({'detail': 'Access denied: unauthorized branch group.'}),
        403,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    if (path.endsWith('/messages/threads') && options.method == 'GET') {
      return ResponseBody.fromString(
        jsonEncode([
          {
            'id': 1,
            'thread_type': 'GROUP',
            'group_key': 'branch_1_master',
            'group_tier': 'MASTER',
            'title': 'Metro Downtown Branch — Master Group',
            'subtitle': 'Metro Downtown Branch • Admin, Manager, Clerks & Auditors',
            'store_id': 1,
            'store_name': 'Metro Downtown Branch',
            'unread_count': 0,
            'last_message': 'Circular: Welcome',
            'last_message_sender': 'Enterprise Admin',
            'last_message_at': '2026-11-29T11:00:00',
            'last_message_is_circular': true,
            'participants': [],
          },
          {
            'id': 2,
            'thread_type': 'GROUP',
            'group_key': 'branch_1_clerks',
            'group_tier': 'CLERKS',
            'title': 'Metro Downtown Branch — Clerks Group',
            'subtitle': 'Metro Downtown Branch • Store Manager & Clerks',
            'store_id': 1,
            'store_name': 'Metro Downtown Branch',
            'unread_count': 1,
            'last_message': 'Verify Dock A dairy expiry',
            'last_message_sender': 'Metro Downtown Manager',
            'last_message_at': '2026-11-29T12:00:00',
            'last_message_is_circular': false,
            'participants': [],
          },
        ]),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    if (path.endsWith('/messages/2/send')) {
      return ResponseBody.fromString(
        jsonEncode({
          'id': 99,
          'thread_id': 2,
          'sender_id': '103',
          'sender_name': 'Metro Downtown Clerk',
          'sender_role': 'clerk',
          'body': bodyMap['body'],
          'is_circular': false,
          'created_at': '2026-11-29T12:05:00',
          'is_mine': true,
        }),
        201,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    return ResponseBody.fromString('{}', 404);
  }
}
