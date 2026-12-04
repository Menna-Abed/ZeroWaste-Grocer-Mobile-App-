import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerowaste_grocer/core/config/app_config.dart';
import 'package:zerowaste_grocer/core/mock/mock_database.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/auth/presentation/auth_providers.dart';
import 'package:zerowaste_grocer/features/catalog/domain/models/product.dart';
import 'package:zerowaste_grocer/features/catalog/presentation/catalog_providers.dart';
import 'package:zerowaste_grocer/features/catalog/presentation/screens/catalog_screen.dart';
import 'package:zerowaste_grocer/features/catalog/presentation/widgets/closing_audit_dialog.dart';
import 'package:zerowaste_grocer/features/catalog/presentation/widgets/product_card.dart';
import 'package:zerowaste_grocer/features/reorder/domain/models/recommendation.dart';
import 'package:zerowaste_grocer/main.dart';

void main() {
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
    MockDatabase.instance.resetAdminState();
    MockDatabase.instance.clearCurrentUser();
  });

  group('Phase 2: Auditor FEFO Batch Deduction & Permission Guardrails', () {
    test('MockDatabase.submitAudit deducts batches in FEFO order and auto-adjusts unchanged onHandQty', () {
      final db = MockDatabase.instance;

      // Create an isolated SKU in Store #1 with 2 batches:
      // Batch EARLY expires in 1 day (qty=5), Batch LATE expires in 5 days (qty=16), total=21
      final master = db.createMasterProduct(
        sku: 'PRD-FEFO-TEST',
        name: 'FEFO Test Strawberries',
        category: ProductCategory.produce,
        unitCost: 2.0,
        unitPrice: 4.99,
        shelfLifeDays: 5,
        safetyStock: 4,
      );
      final assigned = db.addMasterProductToBranch(1, master.id);
      final prodId = assigned.productId;

      db.addIncomingBatch(
        storeId: 1,
        productId: prodId,
        batchId: 'B-FEFO-LATE',
        quantity: 16,
        expirationDate: DateTime.now().add(const Duration(days: 5)),
        user: clerk1,
      );
      db.addIncomingBatch(
        storeId: 1,
        productId: prodId,
        batchId: 'B-FEFO-EARLY',
        quantity: 5,
        expirationDate: DateTime.now().add(const Duration(days: 1)),
        user: clerk1,
      );

      // Case 1: Adjust On-hand 21 -> 18, Spoiled = 3 => deduct 3 from earliest batch (5 -> 2)
      db.submitAudit(
        1,
        [AuditEntry(productId: prodId, onHandQty: 18, spoiledQty: 3)],
        user: auditor1,
      );

      var batches = db.getBatches(prodId, user: auditor1);
      var byId = {for (final b in batches) b.id: b.remainingQty};
      expect(byId['B-FEFO-EARLY'], 2);
      expect(byId['B-FEFO-LATE'], 16);
      var prod = db.getProducts(1, user: auditor1).firstWhere((p) => p.id == prodId);
      expect(prod.currentStock, 18);

      // Case 2: Unchanged On-hand (18) + Spoiled = 4 => auto-adjust to 14, deduct 4 in FEFO (2->0, 16->14)
      db.submitAudit(
        1,
        [AuditEntry(productId: prodId, onHandQty: 18, spoiledQty: 4)],
        user: auditor1,
      );

      batches = db.getBatches(prodId, user: auditor1);
      byId = {for (final b in batches) b.id: b.remainingQty};
      expect(byId['B-FEFO-EARLY'], 0);
      expect(byId['B-FEFO-LATE'], 14);
      prod = db.getProducts(1, user: auditor1).firstWhere((p) => p.id == prodId);
      expect(prod.currentStock, 14);
      expect(batches.fold<int>(0, (s, b) => s + b.remainingQty), prod.currentStock);
    });

    test('Auditor role is strictly blocked from receiving shipments and approving/modifying reorders', () {
      final db = MockDatabase.instance;

      expect(
        () => db.addIncomingBatch(
          storeId: 1,
          productId: 1,
          batchId: 'B-AUD-BLOCKED',
          quantity: 10,
          expirationDate: DateTime.now().add(const Duration(days: 5)),
          user: auditor1,
        ),
        throwsA(isA<BranchForbiddenException>()),
      );

      expect(
        () => db.approveRecommendations(
          const ApprovalRequest(
            storeId: 1,
            items: [ApprovalItem(productId: 1, finalQty: 10)],
          ),
          user: auditor1,
        ),
        throwsA(isA<BranchForbiddenException>()),
      );

      expect(
        () => db.dismissRecommendation(1, 1, user: auditor1),
        throwsA(isA<BranchForbiddenException>()),
      );

      expect(
        () => db.submitCustomOrder(
          const CustomOrderRequest(storeId: 1, productId: 1, quantity: 5),
          user: auditor1,
        ),
        throwsA(isA<BranchForbiddenException>()),
      );
    });

    testWidgets(
        'ClosingAuditDialog invalidates productBatchesProvider so batch sheet shows FEFO deduction',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final db = MockDatabase.instance;
      final master = db.createMasterProduct(
        sku: 'PRD-AUD-UI',
        name: 'Audit UI Apples',
        category: ProductCategory.produce,
        unitCost: 1.5,
        unitPrice: 3.0,
        shelfLifeDays: 6,
        safetyStock: 3,
      );
      final assigned = db.addMasterProductToBranch(1, master.id);
      final prodId = assigned.productId;
      db.addIncomingBatch(
        storeId: 1,
        productId: prodId,
        batchId: 'B-UI-EXP-1',
        quantity: 6,
        expirationDate: DateTime.now().add(const Duration(days: 1)),
        user: clerk1,
      );
      db.addIncomingBatch(
        storeId: 1,
        productId: prodId,
        batchId: 'B-UI-EXP-2',
        quantity: 10,
        expirationDate: DateTime.now().add(const Duration(days: 5)),
        user: clerk1,
      );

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

      // Warm productBatchesProvider cache BEFORE audit
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ZeroWasteGrocerApp)),
      );
      final preFuture = container.read(productBatchesProvider(prodId).future);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      final preBatches = await preFuture;
      expect(preBatches.fold<int>(0, (s, b) => s + b.remainingQty), 16);

      // Submit audit via ClosingAuditDialog
      await tester.tap(find.text('Audit'));
      await tester.pumpAndSettle();

      // Scroll inside ClosingAuditDialog's ListView to our newly added product
      await tester.scrollUntilVisible(
        find.text('Audit UI Apples'),
        300,
        scrollable: find.descendant(
          of: find.descendant(
            of: find.byType(ClosingAuditDialog),
            matching: find.byType(ListView),
          ),
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pumpAndSettle();

      final targetCard = find.ancestor(
        of: find.text('Audit UI Apples'),
        matching: find.byType(Card),
      );
      expect(targetCard, findsOneWidget);
      final fields = find.descendant(
        of: targetCard,
        matching: find.byType(TextFormField),
      );
      await tester.enterText(fields.at(0), '12');
      await tester.enterText(fields.at(1), '4');

      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit Audit'));
      await tester.pumpAndSettle();

      expect(find.text('Audit submitted'), findsOneWidget);

      // Verify productBatchesProvider was invalidated and reflects FEFO deduction (6 -> 2, 10 -> 10)
      final postFuture = container.read(productBatchesProvider(prodId).future);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      final postBatches = await postFuture;
      final postMap = {for (final b in postBatches) b.id: b.remainingQty};
      expect(postMap['B-UI-EXP-1'], 2);
      expect(postMap['B-UI-EXP-2'], 10);

      // Scroll vertical CatalogScreen ListView to open ProductCard batch sheet
      await tester.scrollUntilVisible(
        find.text('Audit UI Apples'),
        300,
        scrollable: find.descendant(
          of: find.descendant(
            of: find.byType(CatalogScreen),
            matching: find.byType(ListView),
          ),
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.tap(find.ancestor(
        of: find.text('Audit UI Apples'),
        matching: find.byType(ProductCard),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Remaining: 2 units'), findsOneWidget);
      expect(find.text('Remaining: 10 units'), findsOneWidget);
    });
  });
}

