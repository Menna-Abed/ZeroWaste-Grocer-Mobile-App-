import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerowaste_grocer/core/config/app_config.dart';
import 'package:zerowaste_grocer/core/mock/mock_database.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/core/network/dio_client.dart';
import 'package:zerowaste_grocer/features/admin/presentation/screens/branches_screen.dart';
import 'package:zerowaste_grocer/features/admin/presentation/widgets/manage_staff_dialog.dart';
import 'package:zerowaste_grocer/features/alerts/presentation/alerts_providers.dart';
import 'package:zerowaste_grocer/features/alerts/presentation/widgets/alert_card.dart';
import 'package:zerowaste_grocer/features/analytics/presentation/analytics_providers.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/auth/presentation/auth_providers.dart';
import 'package:zerowaste_grocer/features/catalog/domain/models/product.dart';
import 'package:zerowaste_grocer/features/dashboard/presentation/dashboard_providers.dart';
import 'package:zerowaste_grocer/features/messaging/domain/models/chat_models.dart';
import 'package:zerowaste_grocer/features/reorder/presentation/reorder_providers.dart';
import 'package:zerowaste_grocer/features/reorder/presentation/widgets/custom_order_dialog.dart';
import 'package:zerowaste_grocer/main.dart';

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

  const clerk1 = AppUser(
    id: 'USR-103',
    name: 'Metro Downtown Clerk',
    role: UserRole.inventoryClerk,
    token: 'clk1_tok',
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

  tearDown(() {
    MockDatabase.instance.resetAdminState();
    MockDatabase.instance.clearCurrentUser();
  });

  group('Phase 3 & Phase 4 Regression Suite', () {
    testWidgets(
      'CustomOrderDialog shows Current Stock and single AI Prediction (no Safety Stock) and Use AI Qty copies exact AI Prediction',
      (tester) async {
        MockDatabase.instance.setCurrentUser(manager1);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
              currentUserProvider.overrideWith((ref) => manager1),
            ],
            child: const MaterialApp(
              home: Scaffold(body: CustomOrderDialog()),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(find.text('AI Demand Guidance'), findsOneWidget);
        expect(find.text('Current Stock'), findsOneWidget);
        expect(find.text('Safety Stock'), findsNothing);
        expect(find.text('AI Prediction'), findsOneWidget);
        expect(find.text('46 units'), findsOneWidget);
        expect(find.textContaining('AI Recommended'), findsNothing);
        expect(find.text('Use AI Qty'), findsOneWidget);

        // Tap quick-fill and verify order quantity matches AI Prediction (46) directly
        await tester.tap(find.text('Use AI Qty'));
        await tester.pumpAndSettle();
        final qtyField = tester.widget<TextFormField>(find.byType(TextFormField).first);
        expect(qtyField.controller?.text, '46');

        // Enter excessive quantity -> Overstock warning displays
        await tester.enterText(find.byType(TextFormField).first, '90');
        await tester.pumpAndSettle();
        expect(find.textContaining('Overstock warning:'), findsOneWidget);
      },
    );

    test('Accepting markdown alert posts automated Clerk task in Branch Clerks Group only', () {
      final db = MockDatabase.instance;
      db.setCurrentUser(manager1);

      final alerts = db.getAlerts(1, user: manager1);
      expect(alerts, isNotEmpty);
      final targetAlert = alerts.first;

      db.acceptMarkdown(targetAlert.id);

      final clerkThreads = db.getChatThreads(user: clerk1);
      final clerksGroup = clerkThreads.firstWhere(
        (t) => t.groupTier == ChatGroupTier.clerks,
      );
      final clerkMessages = db.getThreadMessages(clerksGroup.id, user: clerk1);
      final expectedTask = clerkMessages.where(
        (m) =>
            m.body.contains(targetAlert.productName) &&
            m.body.contains(targetAlert.batchId ?? targetAlert.id) &&
            m.body.contains('Re-price'),
      );
      expect(expectedTask, isNotEmpty);

      final auditorThreads = db.getChatThreads(user: auditor1);
      final auditorsGroup = auditorThreads.firstWhere(
        (t) => t.groupTier == ChatGroupTier.auditors,
      );
      final auditorMessages =
          db.getThreadMessages(auditorsGroup.id, user: auditor1);
      expect(
        auditorMessages.any((m) => m.body.contains(targetAlert.batchId ?? targetAlert.id)),
        isFalse,
      );
    });

    test('Branch dashboard metrics and batches are strictly isolated per store', () {
      final db = MockDatabase.instance;
      db.setCurrentUser(adminUser);

      final m1 = db.getMetrics(1, user: adminUser);
      final m2 = db.getMetrics(2, user: adminUser);
      final m3 = db.getMetrics(3, user: adminUser);

      expect(
        {(m1.unitsAtRisk, m1.pendingOrders), (m2.unitsAtRisk, m2.pendingOrders), (m3.unitsAtRisk, m3.pendingOrders)}.length,
        3,
      );

      // Verify store-level access denial for Store #1 manager inspecting Store #2
      db.setCurrentUser(manager1);
      expect(
        () => db.getMetrics(2, user: manager1),
        throwsA(isA<BranchForbiddenException>()),
      );
    });

    test('Editing Master SKU syncs name/sku/category/unitCost while preserving branch selling price', () {
      final db = MockDatabase.instance;

      final master = db.createMasterProduct(
        sku: 'PRD-SYNC-01',
        name: 'Sync Test Mango',
        category: ProductCategory.produce,
        unitCost: 1.40,
        unitPrice: 3.20,
        shelfLifeDays: 6,
        safetyStock: 8,
      );
      final assigned = db.addMasterProductToBranch(1, master.id);
      expect(assigned.unitPrice, 3.20);

      final updated = db.updateMasterProduct(
        master.id,
        sku: 'DRY-SYNC-02',
        name: 'Sync Updated Yogurt',
        category: ProductCategory.dairy,
        unitCost: 2.05,
        unitPrice: 4.50,
        shelfLifeDays: 9,
        safetyStock: 10,
      );
      expect(updated.sku, 'DRY-SYNC-02');
      expect(updated.unitCost, 2.05);

      final branchProduct = db
          .getProducts(1, user: adminUser)
          .firstWhere((p) => p.id == assigned.productId);
      expect(branchProduct.name, 'Sync Updated Yogurt');
      expect(branchProduct.sku, 'DRY-SYNC-02');
      expect(branchProduct.category, ProductCategory.dairy);
      expect(branchProduct.unitCost, 2.05);
      // Selling unitPrice on existing branch SKU must remain preserved
      expect(branchProduct.unitPrice, 3.20);

      db.deleteMasterProduct(master.id);
      expect(db.getMasterCatalog().any((m) => m.id == master.id), isFalse);
    });

    testWidgets('Master Catalog Tab allows editing and deleting a Master SKU via UI', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
            currentUserProvider.overrideWith((ref) => adminUser),
          ],
          child: const MaterialApp(home: BranchesScreen()),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      // Header Refresh button removed (Pull-to-Refresh used instead)
      expect(find.byTooltip('Refresh'), findsNothing);

      // Switch to Master Catalog tab
      await tester.tap(find.text('Master Catalog'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Edit Master SKU'), findsWidgets);
      expect(find.byTooltip('Delete Master SKU'), findsWidgets);

      await tester.tap(find.byTooltip('Edit Master SKU').first);
      await tester.pumpAndSettle();
      expect(find.text('Edit Master Product'), findsOneWidget);
      expect(find.text('Shelf Life (Days)'), findsNothing);
      expect(find.text('Save Changes'), findsOneWidget);
    });

    testWidgets('ManageStaffDialog supports + Add Custom User and enrolls user in branch group chats', (tester) async {
      final db = MockDatabase.instance;
      db.setCurrentUser(adminUser);

      final branch1 = db.getAdminBranches().first;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
            currentUserProvider.overrideWith((ref) => adminUser),
          ],
          child: MaterialApp(
            home: Scaffold(body: ManageStaffDialog(branch: branch1)),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add User'));
      await tester.pumpAndSettle();
      expect(find.text('Add Custom Staff User'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Full Name'),
        'Tariq Extra Clerk',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email Address'),
        'tariq.clerk@zerowaste.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'tariq123',
      );
      await tester.tap(find.text('Create User'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      // New user can log in and receives Store 1 Clerks + Master groups
      final customUser = db.authenticate('tariq.clerk@zerowaste.com', 'tariq123');
      expect(customUser.role, UserRole.inventoryClerk);
      expect(customUser.storeId, 1);
      expect(customUser.email, 'tariq.clerk@zerowaste.com');
      expect(customUser.username, 'tariq.clerk');

      final threads = db.getChatThreads(user: customUser);
      expect(
        threads.map((t) => t.groupKey).toSet(),
        equals({'branch_1_clerks', 'branch_1_master'}),
      );

      // Edit the custom user's independent profile & credentials via ManageStaffDialog
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Tariq Extra Clerk'),
        120,
        scrollable: find.descendant(
          of: find.byType(ManageStaffDialog),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit Staff Account').last);
      await tester.pumpAndSettle();
      expect(find.text('Edit Staff Account'), findsOneWidget);
      expect(find.text('Current Password'), findsNothing);
      expect(find.textContaining('Encrypted'), findsNothing);
      final newPwEditable = tester.widget<EditableText>(
        find.descendant(
          of: find.widgetWithText(TextFormField, 'New Password'),
          matching: find.byType(EditableText),
        ),
      );
      expect(newPwEditable.controller.text, isEmpty);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Full Name'),
        'Tariq Senior Auditor',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Username'),
        'tariq.auditor',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email Address'),
        'tariq.auditor@zerowaste.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'New Password'),
        'newpass99',
      );
      await tester.tap(find.text('Save Changes'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      final editedUser = db.authenticate('tariq.auditor@zerowaste.com', 'newpass99');
      expect(editedUser.name, 'Tariq Senior Auditor');
      expect(editedUser.username, 'tariq.auditor');
    });

    testWidgets(
      'Dashboard, Reorder & dedicated Profile Page render cleanly at 360px phone width',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          MockDatabase.instance.resetAdminState();
        });

        final db = MockDatabase.instance;
        final loggedInMgr = db.authenticate('manager1@zerowaste.com', 'password123');

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
              currentUserProvider.overrideWith((ref) => loggedInMgr),
            ],
            child: const ZeroWasteGrocerApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Store Dashboard'), findsOneWidget);
        expect(find.text('Kg Saved / CO₂e'), findsOneWidget);
        // Manual Refresh & Log Out buttons removed from headers
        expect(find.byTooltip('Refresh metrics'), findsNothing);
        expect(find.byTooltip('Log Out'), findsNothing);

        // Open dedicated Profile page from AppBar role pill
        await tester.tap(find.text('Manager'));
        await tester.pumpAndSettle();
        expect(find.text('My Profile'), findsOneWidget);
        expect(find.text('Full Name'), findsOneWidget);
        expect(find.text('Username'), findsOneWidget);
        expect(find.text('Email'), findsOneWidget);
        final emailFieldFinder = find.widgetWithText(TextFormField, 'Email');
        final emailField = tester.widget<TextFormField>(emailFieldFinder);
        expect(emailField.enabled, isTrue);
        final emailEditable = tester.widget<EditableText>(
          find.descendant(
            of: emailFieldFinder,
            matching: find.byType(EditableText),
          ),
        );
        expect(emailEditable.readOnly, isTrue);
        expect(find.text('Email address cannot be changed.'), findsOneWidget);
        expect(find.text('Change Profile Picture'), findsOneWidget);
        expect(find.text('Log Out'), findsOneWidget);

        // Edit profile fields & save
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Full Name'),
          'Lina Haddad',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Username'),
          'lina.haddad',
        );
        await tester.tap(find.text('Change Profile Picture'));
        await tester.pumpAndSettle();
        expect(find.text('Upload'), findsOneWidget);
        expect(find.text('Or Paste Image URL / Data URI'), findsNothing);
        await tester.tap(find.text('Eco Leaf'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply Photo'));
        await tester.pumpAndSettle();

        final saveBtn = find.text('Save Profile');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        expect(find.text('Profile updated successfully'), findsOneWidget);

        // Navigate back to Dashboard -> Reorder tab and verify clean layout & no Safety metric
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reorder'));
        await tester.pumpAndSettle();
        expect(find.text('AI Replenishment'), findsOneWidget);
        expect(find.text('Safety'), findsNothing);
        expect(find.widgetWithText(ElevatedButton, 'Approve'), findsWidgets);
      },
    );

    testWidgets(
      'ManageStaffDialog renders cleanly at 360px phone width & enforces single Enterprise Admin rule',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          MockDatabase.instance.resetAdminState();
        });

        final db = MockDatabase.instance;
        final branch1 = db.getAdminBranches().first;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
              currentUserProvider.overrideWith((ref) => adminUser),
            ],
            child: MaterialApp(
              home: Scaffold(body: ManageStaffDialog(branch: branch1)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Manage Staff'), findsOneWidget);
        expect(find.text('All Branches'), findsNothing);
        expect(find.text('Enterprise Admins'), findsNothing);

        // Verify Single Source of Truth stock sync & direct order formula across Catalog, Reorder, Alerts
        final prods = db.getProducts(1, user: adminUser);
        final prodById = {for (final p in prods) p.id: p};
        for (final rec in db.getRecommendations(1, null, adminUser)) {
          expect(rec.currentStock, prodById[rec.productId]!.currentStock);
          expect(
            rec.recommendedQty,
            (rec.predictedDemand - rec.currentStock).clamp(0, 99999),
          );
        }
        for (final alert in db.getAlerts(1, user: adminUser)) {
          expect(alert.currentStock, prodById[alert.productId]!.currentStock);
        }

        // Staff creation dropdown excludes Enterprise Admin & backend mock enforces single admin
        await tester.tap(find.text('Add User'));
        await tester.pumpAndSettle();
        expect(find.text('Enterprise Admin'), findsNothing);
        expect(
          () => db.createStaffUser(
            fullName: 'Second Admin',
            email: 'admin2@zerowaste.com',
            password: 'secret',
            role: 'admin',
            storeId: 1,
          ),
          throwsA(isA<BranchForbiddenException>()),
        );
      },
    );

    testWidgets(
      'Enterprise Admin can freely edit own email on My Profile page',
      (tester) async {
        addTearDown(() => MockDatabase.instance.resetAdminState());
        final db = MockDatabase.instance;
        final loggedInAdmin =
            db.authenticate('admin@zerowaste.com', 'admin123');

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
              currentUserProvider.overrideWith((ref) => loggedInAdmin),
            ],
            child: const ZeroWasteGrocerApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Admin'));
        await tester.pumpAndSettle();

        final emailFieldFinder = find.widgetWithText(TextFormField, 'Email');
        final emailEditable = tester.widget<EditableText>(
          find.descendant(
            of: emailFieldFinder,
            matching: find.byType(EditableText),
          ),
        );
        expect(emailEditable.readOnly, isFalse);

        await tester.enterText(emailFieldFinder, 'lead.admin@zerowaste.com');
        final saveBtn = find.text('Save Profile');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(find.text('Profile updated successfully'), findsOneWidget);
        final reAuth =
            db.authenticate('lead.admin@zerowaste.com', 'admin123');
        expect(reAuth.role, UserRole.systemAdmin);

        // Verify Admin Change Password button opens modal dialog cleanly (keeping main profile uncluttered)
        expect(find.widgetWithText(TextFormField, 'Current Password'), findsNothing);
        final changePwBtn = find.text('Change Password');
        await tester.ensureVisible(changePwBtn);
        await tester.pumpAndSettle();
        await tester.tap(changePwBtn);
        await tester.pumpAndSettle();

        expect(find.widgetWithText(TextFormField, 'Current Password'), findsOneWidget);
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Current Password'),
          'wrongpass',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'New Password'),
          'superadmin99',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Confirm New Password'),
          'superadmin99',
        );
        final updatePwBtn = find.text('Update Password');
        await tester.tap(updatePwBtn);
        await tester.pumpAndSettle();
        expect(find.text('Current password is incorrect.'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Current Password'),
          'admin123',
        );
        await tester.tap(updatePwBtn);
        await tester.pumpAndSettle();
        expect(find.text('Password updated successfully'), findsOneWidget);

        final reAuthNewPw =
            db.authenticate('lead.admin@zerowaste.com', 'superadmin99');
        expect(reAuthNewPw.role, UserRole.systemAdmin);
      },
    );

    testWidgets(
      'BranchesScreen delete branch button shows confirmation modal and deletes branch',
      (tester) async {
        addTearDown(() => MockDatabase.instance.resetAdminState());
        final db = MockDatabase.instance;
        final initialCount = db.getAdminBranches().length;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
              currentUserProvider.overrideWith((ref) => adminUser),
            ],
            child: const MaterialApp(
              home: Scaffold(body: BranchesScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final deleteBtn = find.byTooltip('Delete Branch').last;
        await tester.ensureVisible(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'Are you sure you want to delete this branch? This action cannot be undone.',
          ),
          findsOneWidget,
        );
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text('Confirm Delete'), findsOneWidget);

        await tester.tap(find.text('Confirm Delete'));
        await tester.pumpAndSettle();

        expect(db.getAdminBranches().length, initialCount - 1);
      },
    );

    testWidgets(
      'AlertCard renders concise surplus banner and toggles calculation details',
      (tester) async {
        final db = MockDatabase.instance;
        final alerts = db.getAlerts(1, user: manager1);
        expect(alerts, isNotEmpty);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
              currentUserProvider.overrideWith((ref) => manager1),
            ],
            child: MaterialApp(
              home: Scaffold(body: AlertCard(alert: alerts.first)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final summaryFinder = find.textContaining('at risk · Apply');
        expect(summaryFinder, findsOneWidget);
        expect(
          find.textContaining('expected sales before expiry leaves'),
          findsNothing,
        );

        await tester.tap(summaryFinder);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('expected sales before expiry leaves'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Clerk login safely short-circuits manager/admin providers and never emits 403 toast',
      (tester) async {
        final db = MockDatabase.instance;
        final loggedInClerk =
            db.authenticate('clerk1@zerowaste.com', 'password123');

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
              currentUserProvider.overrideWith((ref) => loggedInClerk),
            ],
            child: const ZeroWasteGrocerApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Operation not permitted for current role'), findsNothing);
        expect(find.text('Add Shipment'), findsWidgets);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ZeroWasteGrocerApp)),
        );
        final dash = await container.read(dashboardMetricsProvider.future);
        expect(dash.pendingOrders, 0);
        expect(await container.read(alertsProvider.future), isEmpty);
        expect(await container.read(recommendationsProvider.future), isEmpty);
        expect(await container.read(approvedOrdersProvider.future), isEmpty);
        expect(await container.read(analyticsSalesSeriesProvider.future), isEmpty);
        expect(await container.read(adminBranchesProvider.future), isEmpty);
      },
    );

    test(
      'Dio attaches Bearer token to admin endpoints and clears session on 401',
      () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final dio = container.read(dioProvider);
        String? seenAuthHeader;
        int responseStatus = 200;
        String responseBody = '[]';
        dio.httpClientAdapter = _CapturingAuthAdapter((options) {
          seenAuthHeader = options.headers['Authorization']?.toString();
          return (status: responseStatus, body: responseBody);
        });

        // Unauthenticated call to protected route is blocked before hitting network
        await expectLater(
          () => dio.get('/admin/branches'),
          throwsA(
            isA<SessionExpiredException>().having(
              (e) => e.response?.statusCode,
              'statusCode',
              401,
            ),
          ),
        );
        expect(seenAuthHeader, isNull);
        expect(await container.read(adminBranchesProvider.future), isEmpty);

        // Authenticated call attaches Bearer <token>
        container.read(currentUserProvider.notifier).state = adminUser;
        await dio.get('/admin/branches');
        expect(seenAuthHeader, 'Bearer ${adminUser.token}');

        // 401 Unauthorized clears currentUserProvider so router redirects to login
        responseStatus = 401;
        responseBody = '{"detail":"Token has expired"}';
        await expectLater(
          () => dio.get('/admin/branches'),
          throwsA(isA<SessionExpiredException>()),
        );
        expect(container.read(currentUserProvider), isNull);
      },
    );

    test(
      'RecommendationsNotifier hides zero-quantity items while keeping lookup forecasts',
      () async {
        addTearDown(() => MockDatabase.instance.resetAdminState());
        final db = MockDatabase.instance;
        // Stock up product 2 (Baby Spinach 200g) above predicted demand so its order qty becomes 0
        db.addIncomingBatch(
          storeId: 1,
          productId: 2,
          batchId: 'B-TEST-SPINACH-999',
          quantity: 100,
          expirationDate: DateTime.now().add(const Duration(days: 5)),
          user: clerk1,
        );
        final mgr = db.authenticate('manager1@zerowaste.com', 'password123');
        final container = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
            currentUserProvider.overrideWith((ref) => mgr),
          ],
        );
        addTearDown(container.dispose);

        final activeRecs = await container.read(recommendationsProvider.future);
        expect(activeRecs, isNotEmpty);
        expect(activeRecs.every((r) => r.recommendedQty > 0), isTrue);
        expect(activeRecs.any((r) => r.productId == 2), isFalse);

        final allForecasts =
            await container.read(storeRecommendationsLookupProvider.future);
        expect(allForecasts.length, greaterThan(activeRecs.length));
        expect(
          allForecasts.any((r) => r.productId == 2 && r.recommendedQty == 0),
          isTrue,
        );
      },
    );

    testWidgets(
      'Live Dio Clerk login only requests permitted endpoints (never dashboard/alerts/reorder/admin)',
      (tester) async {
        final requestedPaths = <String>[];
        final container = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: false)),
          ],
        );
        addTearDown(container.dispose);

        final dio = container.read(dioProvider);
        dio.httpClientAdapter = _CapturingAuthAdapter((options) {
          requestedPaths.add('${options.method} ${options.path}');
          if (options.path.contains('/auth/login')) {
            return (
              status: 200,
              body:
                  '{"token":"jwt_clerk_live","user":{"id":"1","name":"Inventory Clerk","email":"clerk@zerowaste.com","username":"clerk","role":"clerk","role_id":"clerk","store_id":1,"branch_id":1,"assigned_stores":[1]}}',
            );
          }
          if (options.path == '/stores') {
            expect(options.headers['Authorization'], 'Bearer jwt_clerk_live');
            return (
              status: 200,
              body: '[{"id":1,"name":"Metro Downtown Branch","location":"123 Main St"}]',
            );
          }
          if (options.path == '/stores/1/inventory') {
            expect(options.headers['Authorization'], 'Bearer jwt_clerk_live');
            return (
              status: 200,
              body: '{"store_id":1,"store_name":"Metro Downtown Branch","items":[]}',
            );
          }
          if (options.path == '/messages/threads') {
            expect(options.headers['Authorization'], 'Bearer jwt_clerk_live');
            return (status: 200, body: '[]');
          }
          return (
            status: 403,
            body: '{"detail":"Operation not permitted for current role"}',
          );
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const ZeroWasteGrocerApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextFormField).first,
          'clerk@zerowaste.com',
        );
        await tester.enterText(find.byType(TextFormField).last, 'password123');
        await tester.tap(find.widgetWithText(ElevatedButton, 'Log In'));
        await tester.pumpAndSettle();

        expect(find.text('Operation not permitted for current role'), findsNothing);
        expect(find.textContaining('session has expired'), findsNothing);
        expect(find.text('Add Shipment'), findsWidgets);

        expect(requestedPaths, contains('POST /auth/login'));
        expect(requestedPaths, contains('GET /stores'));
        expect(requestedPaths, contains('GET /stores/1/inventory'));
        expect(requestedPaths, contains('GET /messages/threads'));
        expect(
          requestedPaths.any(
            (p) =>
                p.contains('/alerts') ||
                p.contains('/analytics') ||
                p.contains('/replenishment') ||
                p.contains('/notifications') ||
                p.contains('/admin') ||
                p.contains('/inventory/audit'),
          ),
          isFalse,
        );
      },
    );
  });
}

class _CapturingAuthAdapter implements HttpClientAdapter {
  _CapturingAuthAdapter(this._onRequest);

  final ({int status, String body}) Function(RequestOptions options) _onRequest;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final result = _onRequest(options);
    return ResponseBody.fromString(
      result.body,
      result.status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}
