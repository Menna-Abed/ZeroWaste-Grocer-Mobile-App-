import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerowaste_grocer/core/config/app_config.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/core/network/dio_client.dart';
import 'package:zerowaste_grocer/features/admin/presentation/screens/branches_screen.dart';
import 'package:zerowaste_grocer/features/alerts/presentation/alerts_providers.dart';
import 'package:zerowaste_grocer/features/analytics/presentation/analytics_providers.dart';
import 'package:zerowaste_grocer/features/auth/data/models/user_model.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/auth/presentation/auth_providers.dart';
import 'package:zerowaste_grocer/features/catalog/data/repositories/remote_catalog_repository.dart';
import 'package:zerowaste_grocer/features/catalog/domain/models/product.dart';
import 'package:zerowaste_grocer/features/catalog/presentation/catalog_providers.dart';
import 'package:zerowaste_grocer/features/dashboard/presentation/dashboard_providers.dart';
import 'package:zerowaste_grocer/features/messaging/presentation/messaging_providers.dart';
import 'package:zerowaste_grocer/features/notifications/presentation/notifications_providers.dart';
import 'package:zerowaste_grocer/features/reorder/data/repositories/remote_reorder_repository.dart';
import 'package:zerowaste_grocer/features/reorder/domain/models/recommendation.dart';
import 'package:zerowaste_grocer/features/reorder/presentation/reorder_providers.dart';
import 'package:zerowaste_grocer/main.dart';

import 'support/mock_database.dart';
import 'support/mock_provider_overrides.dart';
import 'support/repositories/mock_auth_repository.dart';
import 'support/repositories/mock_catalog_repository.dart';

void main() {
  tearDown(() {
    MockDatabase.instance.clearCurrentUser();
  });

  group('Group 1: Seeded Accounts & UserModel Mapping', () {
    test('MockDatabase seeds 3 stores and 10 pre-configured branch accounts', () async {
      final db = MockDatabase.instance;
      final stores = db.getStores();
      expect(stores.length, 3);
      expect(stores[0].name, 'Metro Downtown Branch');
      expect(stores[1].name, 'Suburban Supercenter');
      expect(stores[2].name, 'Harbor Organic Market');

      expect(db.seededUsers.length, 10);

      final authRepo = MockAuthRepository();

      final admin = await authRepo.login('admin@zerowaste.com', 'password123');
      expect(admin.role, UserRole.systemAdmin);
      expect(admin.storeId, isNull);
      expect(admin.assignedStores, [1, 2, 3]);
      expect(admin.canAccessStore(1), isTrue);
      expect(admin.canAccessStore(2), isTrue);
      expect(admin.canAccessStore(3), isTrue);

      final expectedAccounts = <({String email, UserRole role, int storeId})>[
        (email: 'manager1@zerowaste.com', role: UserRole.storeManager, storeId: 1),
        (email: 'auditor1@zerowaste.com', role: UserRole.inventoryAuditor, storeId: 1),
        (email: 'clerk1@zerowaste.com', role: UserRole.inventoryClerk, storeId: 1),
        (email: 'manager2@zerowaste.com', role: UserRole.storeManager, storeId: 2),
        (email: 'auditor2@zerowaste.com', role: UserRole.inventoryAuditor, storeId: 2),
        (email: 'clerk2@zerowaste.com', role: UserRole.inventoryClerk, storeId: 2),
        (email: 'manager3@zerowaste.com', role: UserRole.storeManager, storeId: 3),
        (email: 'auditor3@zerowaste.com', role: UserRole.inventoryAuditor, storeId: 3),
        (email: 'clerk3@zerowaste.com', role: UserRole.inventoryClerk, storeId: 3),
      ];

      for (final expected in expectedAccounts) {
        final user = await authRepo.login(expected.email, 'password123');
        expect(user.role, expected.role, reason: 'Role mismatch for ${expected.email}');
        expect(user.storeId, expected.storeId, reason: 'storeId mismatch for ${expected.email}');
        expect(
          user.effectiveAssignedStores,
          [expected.storeId],
          reason: 'assignedStores mismatch for ${expected.email}',
        );
      }
    });

    test('Invalid password throws 401 DioException in MockAuthRepository', () async {
      final authRepo = MockAuthRepository();
      await expectLater(
        () => authRepo.login('clerk1@zerowaste.com', 'wrong_password'),
        throwsA(
          isA<DioException>().having((e) => e.response?.statusCode, 'statusCode', 401),
        ),
      );
    });

    test('UserModel.fromJson supports assigned_stores list and scalar store_id fallback', () {
      final singleBranchUser = UserModel.fromJson({
        'token': 'tok1',
        'user': {
          'id': 11,
          'name': 'Clerk Two',
          'role': 'clerk',
          'store_id': 2,
        },
      }).toDomain();

      expect(singleBranchUser.role, UserRole.inventoryClerk);
      expect(singleBranchUser.storeId, 2);
      expect(singleBranchUser.effectiveAssignedStores, [2]);

      final multiBranchUser = UserModel.fromJson({
        'token': 'tok2',
        'user': {
          'id': 12,
          'name': 'Regional Auditor',
          'role': 'auditor',
          'assigned_stores': [1, 3],
        },
      }).toDomain();

      expect(multiBranchUser.role, UserRole.inventoryAuditor);
      expect(multiBranchUser.storeId, 1);
      expect(multiBranchUser.effectiveAssignedStores, [1, 3]);
    });
  });

  group('Group 1: Mock 403 Branch Authorization Simulation', () {
    test('MockCatalogRepository throws 403 BranchForbiddenException for unauthorized store', () async {
      final authRepo = MockAuthRepository();
      final catalogRepo = MockCatalogRepository();

      await authRepo.login('clerk1@zerowaste.com', 'password123');

      final store1Products = await catalogRepo.getProducts(1);
      expect(store1Products, isNotEmpty);

      await expectLater(
        () => catalogRepo.getProducts(2),
        throwsA(
          allOf(
            isA<DioException>().having((e) => e.response?.statusCode, 'statusCode', 403),
            isA<BranchForbiddenException>(),
          ),
        ),
      );

      await expectLater(
        () => catalogRepo.submitAudit(3, const [AuditEntry(productId: 1, onHandQty: 10, spoiledQty: 0)]),
        throwsA(
          isA<DioException>().having((e) => e.response?.statusCode, 'statusCode', 403),
        ),
      );
    });

    test('MockCatalogRepository allows Admin access across all 3 stores', () async {
      final authRepo = MockAuthRepository();
      final catalogRepo = MockCatalogRepository();

      await authRepo.login('admin@zerowaste.com', 'password123');

      expect(await catalogRepo.getProducts(1), isNotEmpty);
      expect(await catalogRepo.getProducts(2), isNotEmpty);
      expect(await catalogRepo.getProducts(3), isNotEmpty);
    });
  });

  group('Group 1: Branch Header UI Filtering & Graceful 403 Handling', () {
    testWidgets('Single-branch Clerk hides dropdown and displays static branch header', (tester) async {
      final clerk2 = MockDatabase.instance.authenticate('clerk2@zerowaste.com', 'password123');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockRepositoryOverrides,
            currentUserProvider.overrideWith((ref) => clerk2),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButton<int>), findsNothing);
      expect(find.byIcon(Icons.arrow_drop_down), findsNothing);
      expect(find.text('Suburban Supercenter'), findsOneWidget);
      expect(find.text('Metro Downtown Branch'), findsNothing);
      expect(find.text('Harbor Organic Market'), findsNothing);
    });

    testWidgets('Single-branch Auditor hides dropdown and displays static branch header', (tester) async {
      final auditor3 = MockDatabase.instance.authenticate('auditor3@zerowaste.com', 'password123');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockRepositoryOverrides,
            currentUserProvider.overrideWith((ref) => auditor3),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButton<int>), findsNothing);
      expect(find.text('Harbor Organic Market'), findsOneWidget);
      expect(find.text('Audit'), findsWidgets);
    });

    testWidgets('Multi-branch Auditor restricts dropdown strictly to assignedStores', (tester) async {
      const multiAuditor = AppUser(
        id: 'USR-MULTI',
        name: 'Multi Branch Auditor',
        role: UserRole.inventoryAuditor,
        token: 'tok_multi',
        storeId: 1,
        assignedStores: [1, 3],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockRepositoryOverrides,
            currentUserProvider.overrideWith((ref) => multiAuditor),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      final dropdownFinder = find.byType(DropdownButton<int>);
      expect(dropdownFinder, findsOneWidget);

      await tester.tap(dropdownFinder);
      await tester.pumpAndSettle();

      expect(find.text('Metro Downtown Branch'), findsWidgets);
      expect(find.text('Harbor Organic Market'), findsWidgets);
      expect(find.text('Suburban Supercenter'), findsNothing);
    });

    testWidgets('System Admin sees dropdown with all 3 branches', (tester) async {
      final admin = MockDatabase.instance.authenticate('admin@zerowaste.com', 'password123');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockRepositoryOverrides,
            currentUserProvider.overrideWith((ref) => admin),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      final dropdownFinder = find.byType(DropdownButton<int>);
      expect(dropdownFinder, findsOneWidget);

      await tester.tap(dropdownFinder);
      await tester.pumpAndSettle();

      expect(find.text('Metro Downtown Branch'), findsWidgets);
      expect(find.text('Suburban Supercenter'), findsWidgets);
      expect(find.text('Harbor Organic Market'), findsWidgets);
    });

    testWidgets('Unassigned non-admin user is redirected safely to No Branch Assigned screen', (tester) async {
      const unassigned = AppUser(
        id: 'USR-NONE',
        name: 'Unassigned Clerk',
        role: UserRole.inventoryClerk,
        token: 'tok_none',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockRepositoryOverrides,
            currentUserProvider.overrideWith((ref) => unassigned),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No Branch Assigned'), findsOneWidget);
      expect(find.text('Back to Login'), findsOneWidget);
    });

    testWidgets('CatalogScreen handles 403 BranchForbiddenException gracefully without crashing', (tester) async {
      final clerk1 = MockDatabase.instance.authenticate('clerk1@zerowaste.com', 'password123');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockRepositoryOverrides,
            currentUserProvider.overrideWith((ref) => clerk1),
            // Force an unauthorized store ID request to verify graceful 403 UI handling
            productsProvider.overrideWith((ref) async {
              final repo = ref.read(catalogRepositoryProvider);
              return repo.getProducts(2);
            }),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Access denied: You are not authorized to access branch #2.'),
        findsWidgets,
      );
      expect(find.text('Retry'), findsOneWidget);
    });

    test('Dio 403 interceptor preserves session, emits BranchForbiddenException, and blocks offline queueing', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      const clerk1 = AppUser(
        id: 'USR-103',
        name: 'Metro Downtown Clerk',
        role: UserRole.inventoryClerk,
        token: 'tok_clerk1',
        storeId: 1,
        assignedStores: [1],
      );
      container.read(currentUserProvider.notifier).state = clerk1;

      final dio = container.read(dioProvider);
      dio.httpClientAdapter = _Fake403Adapter();

      final catalogRepo = RemoteCatalogRepository(dio: dio);
      final reorderRepo = RemoteReorderRepository(dio: dio);

      await expectLater(
        () => catalogRepo.getProducts(2),
        throwsA(
          isA<BranchForbiddenException>().having(
            (e) => e.message,
            'message',
            'Access denied: User is assigned to branch 1, cannot access branch 2.',
          ),
        ),
      );

      // 403 must NOT buffer unauthorized mutations into offline queue
      await expectLater(
        () => catalogRepo.submitAudit(2, const [AuditEntry(productId: 1, onHandQty: 5, spoiledQty: 0)]),
        throwsA(isA<BranchForbiddenException>()),
      );

      await expectLater(
        () => reorderRepo.approve(
          const ApprovalRequest(
            storeId: 2,
            items: [ApprovalItem(productId: 1, finalQty: 10)],
          ),
        ),
        throwsA(isA<BranchForbiddenException>()),
      );

      // Session must remain authenticated on 403 (unlike 401)
      expect(container.read(currentUserProvider), isNotNull);
    });
  });

  group('Runtime useMockData Flag Wiring', () {
    test('AppConfig(useMockData: true) wires all Riverpod repositories and Admin/Messaging to MockDatabase', () async {
      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(authRepositoryProvider), isA<MockAuthRepository>());
      expect(container.read(catalogRepositoryProvider), isA<MockCatalogRepository>());
      expect(container.read(dashboardRepositoryProvider).runtimeType.toString(), 'MockDashboardRepository');
      expect(container.read(reorderRepositoryProvider).runtimeType.toString(), 'MockReorderRepository');
      expect(container.read(alertsRepositoryProvider).runtimeType.toString(), 'MockAlertsRepository');
      expect(container.read(analyticsRepositoryProvider).runtimeType.toString(), 'MockAnalyticsRepository');
      expect(container.read(notificationsRepositoryProvider).runtimeType.toString(), 'MockNotificationsRepository');
      expect(container.read(messagingRepositoryProvider).runtimeType.toString(), 'MockMessagingRepository');

      final user = await container.read(authRepositoryProvider).login('manager2@zerowaste.com', 'password123');
      container.read(currentUserProvider.notifier).state = user;
      expect(container.read(activeStoreIdProvider), 2);

      // Non-admin roles safely skip admin branch endpoints
      expect(await container.read(adminBranchesProvider.future), isEmpty);
      final threads = await container.read(chatThreadsProvider.future);
      expect(threads, isNotEmpty);

      final admin = await container.read(authRepositoryProvider).login('admin@zerowaste.com', 'password123');
      container.read(currentUserProvider.notifier).state = admin;
      final branches = await container.read(adminBranchesProvider.future);
      expect(branches.length, 3);
    });

    testWidgets('Full app boots and logs in using useMockData: true without test mock overrides', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'clerk3@zerowaste.com');
      await tester.enterText(find.byType(TextFormField).last, 'password123');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Log In'));
      await tester.pumpAndSettle();

      expect(find.text('Harbor Organic Market'), findsOneWidget);
      expect(find.byType(DropdownButton<int>), findsNothing);
      expect(find.text('Clerk'), findsOneWidget);
      expect(find.text('Add Shipment'), findsWidgets);
    });
  });
}

class _Fake403Adapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      '{"detail":"Access denied: User is assigned to branch 1, cannot access branch 2."}',
      403,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}
