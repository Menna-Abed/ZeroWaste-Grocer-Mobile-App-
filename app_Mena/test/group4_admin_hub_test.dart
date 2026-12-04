import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerowaste_grocer/core/config/app_config.dart';
import 'package:zerowaste_grocer/core/mock/mock_database.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/core/network/dio_client.dart';
import 'package:zerowaste_grocer/features/admin/data/repositories/remote_admin_repository.dart';
import 'package:zerowaste_grocer/features/admin/presentation/screens/branches_screen.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/auth/presentation/auth_providers.dart';
import 'package:zerowaste_grocer/features/catalog/domain/models/product.dart';
import 'package:zerowaste_grocer/main.dart';

void main() {
  const adminUser = AppUser(
    id: 'USR-000',
    name: 'Enterprise Admin',
    role: UserRole.systemAdmin,
    token: 'admin_tok',
    assignedStores: [1, 2, 3],
  );

  tearDown(() {
    MockDatabase.instance.resetAdminState();
    MockDatabase.instance.clearCurrentUser();
  });

  group('Group 4: Branch Control Hub, Auto-Seeding, Staff & Master Catalog', () {
    testWidgets('Branch Control Hub renders without overflow at 360px phone width', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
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
          child: const MaterialApp(home: BranchesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Branch Control Hub'), findsOneWidget);
      expect(find.text('Manage Staff'), findsNWidgets(3));
      expect(find.text('Manage Catalog'), findsNWidgets(3));
    });

    testWidgets('Create Branch auto-seeds 3 accounts with toggle & shows copyable credentials dialog', (tester) async {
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

      // Create Branch #4 with pre-seeded 15 SKUs enabled by default
      await tester.tap(find.widgetWithText(FloatingActionButton, 'Create Branch'));
      await tester.pumpAndSettle();

      expect(find.text('Pre-seed Standard 15 SKUs'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Westside Fresh Hub');
      await tester.enterText(find.byType(TextFormField).last, '500 West Blvd');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create Branch'));
      await tester.pumpAndSettle();

      // Credentials summary dialog appears with generated accounts
      expect(find.text('Branch & Accounts Created'), findsOneWidget);
      expect(find.text('Email: manager_4@zerowaste.com'), findsOneWidget);
      expect(find.text('Email: auditor_4@zerowaste.com'), findsOneWidget);
      expect(find.text('Email: clerk_4@zerowaste.com'), findsOneWidget);
      expect(find.text('Password: password123'), findsNWidgets(3));

      await tester.tap(find.widgetWithText(ElevatedButton, 'Done'));
      await tester.pumpAndSettle();

      expect(find.text('Westside Fresh Hub'), findsOneWidget);

      // Verify generated Manager account can immediately log in via AuthRepository
      final element = tester.element(find.byType(ZeroWasteGrocerApp));
      final container = ProviderScope.containerOf(element);
      final loginFuture = container
          .read(authRepositoryProvider)
          .login('manager_4@zerowaste.com', 'password123');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final loggedInMgr = await loginFuture;
      expect(loggedInMgr.role, UserRole.storeManager);
      expect(loggedInMgr.storeId, 4);

      // Verify unchecking pre-seed toggle yields an empty customizable catalog (0 SKUs)
      final emptyFuture = container
          .read(adminRepositoryProvider)
          .createBranch(
            name: 'Boutique Pop-Up',
            location: '10 Harbor Pier',
            seedDefaultCatalog: false,
          );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      final emptyBranch = await emptyFuture;
      expect(emptyBranch.productCount, 0);
      expect(emptyBranch.staffCount, 3);
    });

    testWidgets('Manage Staff modal updates role and reassigns branch cleanly', (tester) async {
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

      await tester.tap(find.widgetWithText(OutlinedButton, 'Manage Staff').first);
      await tester.pumpAndSettle();

      expect(find.text('Manage Staff'), findsWidgets);
      expect(find.text('Metro Downtown Clerk'), findsOneWidget);

      // Reassign clerk1's role from Clerk -> Auditor using its role dropdown
      await tester.tap(find.byKey(const ValueKey('role-USR-103-clerk')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auditor').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('Updated Metro Downtown Clerk: Inventory Auditor'), findsOneWidget);
      expect(
        MockDatabase.instance.seededUsers.firstWhere((u) => u.id == 'USR-103').role,
        UserRole.inventoryAuditor,
      );
    });

    testWidgets('Master Catalog creation & Branch Catalog add/remove flow', (tester) async {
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

      // Switch to Master Catalog tab and add a brand-new Global SKU
      await tester.tap(find.text('Master Catalog'));
      await tester.pumpAndSettle();

      expect(find.text('Global Master Catalog'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add Global SKU'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Organic Mango Crate');
      await tester.enterText(find.byType(TextFormField).at(1), 'PRD-MNG-99');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add Product'));
      await tester.pumpAndSettle();

      expect(find.text('Organic Mango Crate'), findsOneWidget);

      // Return to Branches tab and customize Branch #1 catalog
      await tester.tap(find.text('Branches'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Manage Catalog').first);
      await tester.pumpAndSettle();

      expect(find.text('In Branch (15)'), findsOneWidget);
      expect(find.text('Master Catalog (1)'), findsOneWidget);

      // Add the newly created Master SKU to Branch #1
      await tester.tap(find.text('Master Catalog (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add').first);
      await tester.pumpAndSettle();

      expect(find.textContaining('Added "Organic Mango Crate"'), findsOneWidget);
      expect(find.text('In Branch (16)'), findsOneWidget);

      // Remove a product from Branch #1
      await tester.tap(find.text('In Branch (16)'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Remove').first);
      await tester.pumpAndSettle();

      expect(find.text('In Branch (15)'), findsOneWidget);
    });

    test('RemoteAdminRepository covers Group 4 endpoints and maps 403 cleanly', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(currentUserProvider.notifier).state = adminUser;

      final dio = container.read(dioProvider);
      dio.httpClientAdapter = _FakeAdminAdapter();
      final repo = RemoteAdminRepository(dio: dio);

      final created = await repo.createBranch(
        name: 'Remote Branch',
        location: 'City Center',
      );
      expect(created.id, 4);
      expect(created.generatedAccounts.length, 3);

      final staff = await repo.getBranchStaff(4);
      expect(staff.single.role, 'manager');

      final master = await repo.createMasterProduct(
        sku: 'PRD-REM-88',
        name: 'Remote Kale',
        category: ProductCategory.produce,
        unitCost: 1.0,
        unitPrice: 2.5,
        shelfLifeDays: 6,
        safetyStock: 10,
      );
      expect(master.sku, 'PRD-REM-88');

      await expectLater(
        () => repo.getBranchCatalog(999),
        throwsA(isA<BranchForbiddenException>()),
      );
    });
  });
}

class _FakeAdminAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    if (path.contains('/branches/999/')) {
      return ResponseBody.fromString(
        jsonEncode({'detail': 'Operation not permitted for current role'}),
        403,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    if (path.endsWith('/admin/branches') && options.method == 'POST') {
      return ResponseBody.fromString(
        jsonEncode({
          'id': 4,
          'name': 'Remote Branch',
          'location': 'City Center',
          'staff_count': 3,
          'product_count': 15,
          'active_stock': 210,
          'generated_accounts': [
            {
              'role': 'manager',
              'username': 'manager_4',
              'email': 'manager_4@zerowaste.com',
              'default_password': 'password123',
              'full_name': 'Remote Branch Manager',
            },
            {
              'role': 'auditor',
              'username': 'auditor_4',
              'email': 'auditor_4@zerowaste.com',
              'default_password': 'password123',
              'full_name': 'Remote Branch Auditor',
            },
            {
              'role': 'clerk',
              'username': 'clerk_4',
              'email': 'clerk_4@zerowaste.com',
              'default_password': 'password123',
              'full_name': 'Remote Branch Clerk',
            },
          ],
        }),
        201,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    if (path.endsWith('/admin/branches/4/staff')) {
      return ResponseBody.fromString(
        jsonEncode([
          {
            'id': 20,
            'username': 'manager_4',
            'email': 'manager_4@zerowaste.com',
            'full_name': 'Remote Branch Manager',
            'role': 'manager',
            'store_id': 4,
            'store_name': 'Remote Branch',
            'is_active': true,
          }
        ]),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    if (path.endsWith('/admin/master-catalog') && options.method == 'POST') {
      return ResponseBody.fromString(
        jsonEncode({
          'id': 16,
          'sku': 'PRD-REM-88',
          'name': 'Remote Kale',
          'category': 'produce',
          'unit_cost': 1.0,
          'unit_price': 2.5,
          'shelf_life_days': 6,
          'safety_stock': 10,
          'is_perishable': true,
        }),
        201,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    return ResponseBody.fromString('{}', 404);
  }
}
