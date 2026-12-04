import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerowaste_grocer/core/config/app_config.dart';
import 'package:zerowaste_grocer/core/mock/mock_database.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/core/network/dio_client.dart';
import 'package:zerowaste_grocer/features/alerts/presentation/widgets/alert_card.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/auth/presentation/auth_providers.dart';
import 'package:zerowaste_grocer/features/reorder/data/repositories/remote_reorder_repository.dart';
import 'package:zerowaste_grocer/features/reorder/domain/models/recommendation.dart';
import 'package:zerowaste_grocer/features/reorder/presentation/reorder_providers.dart';
import 'package:zerowaste_grocer/features/reorder/presentation/widgets/recommendation_card.dart';
import 'package:zerowaste_grocer/main.dart';

import 'support/mock_provider_overrides.dart';

void main() {
  const manager1 = AppUser(
    id: 'USR-101',
    name: 'Metro Downtown Manager',
    role: UserRole.storeManager,
    token: 'mgr1_tok',
    storeId: 1,
    assignedStores: [1],
  );

  tearDown(() {
    MockDatabase.instance.resetRecommendations();
    MockDatabase.instance.clearCurrentUser();
  });

  group('Group 2: Reorder Active/History Tabs, Dismiss & Custom Order', () {
    testWidgets('Dismissing a recommendation animates it out and persists across refresh', (tester) async {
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

      await tester.tap(find.text('Reorder'));
      await tester.pumpAndSettle();

      expect(find.text('Pending (10)'), findsOneWidget);
      final firstCard = tester.widget<RecommendationCard>(find.byType(RecommendationCard).first);
      final dismissedName = firstCard.recommendation.productName;

      // Tap Dismiss on the first recommendation card
      await tester.tap(find.widgetWithText(TextButton, 'Dismiss').first);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Pending (9)'), findsOneWidget);
      expect(find.text('Approved Orders (0)'), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is RecommendationCard && w.recommendation.productName == dismissedName),
        findsNothing,
      );

      // Simulate pull-to-refresh / backend refresh: dismissed recommendation must stay gone
      final element = tester.element(find.byType(ZeroWasteGrocerApp));
      final container = ProviderScope.containerOf(element);
      final refreshFuture = container.refresh(recommendationsProvider.future);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      final refreshed = await refreshFuture;

      expect(refreshed.length, 9);
      expect(refreshed.any((r) => r.productName == dismissedName), isFalse);
    });

    testWidgets('Request Custom Order modal submits manual SKU order into Approved Orders', (tester) async {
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
            currentUserProvider.overrideWith((ref) => manager1),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Reorder'));
      await tester.pumpAndSettle();

      // Open custom order dialog
      await tester.tap(find.text('Request Custom Order'));
      await tester.pumpAndSettle();

      expect(find.text('Request Custom Order'), findsWidgets);
      expect(find.text('Current Stock'), findsOneWidget);
      expect(find.text('Safety Stock'), findsNothing);
      expect(find.text('AI Prediction'), findsOneWidget);

      // Validation error when quantity is 0
      await tester.enterText(find.byType(TextFormField).first, '0');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit Order'));
      await tester.pumpAndSettle();
      expect(find.text('Must be greater than 0'), findsOneWidget);

      // Enter valid quantity & note and submit
      await tester.enterText(find.byType(TextFormField).first, '18');
      await tester.enterText(find.byType(TextFormField).last, 'Catering rush');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit Order'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Custom order submitted for'), findsOneWidget);
      expect(find.text('Approved Orders (1)'), findsOneWidget);

      // Verify manual order shows up in Approved Orders tab
      await tester.tap(find.text('Approved Orders (1)'));
      await tester.pumpAndSettle();

      expect(find.text('Manual Order'), findsOneWidget);
      expect(find.text('Order: 18 units'), findsOneWidget);
      expect(find.text('Manual On-Demand Order: Catering rush'), findsOneWidget);
    });

    testWidgets('Alerts screen separates Active Alerts from Applied Markdowns', (tester) async {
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

      await tester.tap(find.text('Alerts'));
      await tester.pumpAndSettle();

      final initialCards = find.byType(AlertCard).evaluate().length;
      expect(initialCards, greaterThan(1));
      expect(find.text('Active Alerts ($initialCards)'), findsOneWidget);
      expect(find.text('Applied Markdowns (0)'), findsOneWidget);

      // Accept first markdown -> animates out of Active Alerts into Applied Markdowns
      await tester.tap(find.text('Accept Markdown').first);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Active Alerts (${initialCards - 1})'), findsOneWidget);
      expect(find.text('Applied Markdowns (1)'), findsOneWidget);

      // Dismiss second alert -> removed from Active Alerts, Applied Markdowns stays 1
      await tester.tap(find.text('Dismiss').first);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Active Alerts (${initialCards - 2})'), findsOneWidget);
      expect(find.text('Applied Markdowns (1)'), findsOneWidget);
    });

    test('RemoteReorderRepository handles /dismiss, /custom-order, /orders and surfaces 403', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(currentUserProvider.notifier).state = manager1;

      final dio = container.read(dioProvider);
      dio.httpClientAdapter = _FakeReorderAdapter();
      final repo = RemoteReorderRepository(dio: dio);

      await repo.dismiss(1, 5);

      final custom = await repo.submitCustomOrder(
        const CustomOrderRequest(storeId: 1, productId: 5, quantity: 14, notes: 'Event'),
      );
      expect(custom.orderId, 42);
      expect(custom.isManual, isTrue);
      expect(custom.quantity, 14);

      final orders = await repo.getApprovedOrders(1);
      expect(orders.length, 1);
      expect(orders.first.productName, 'Whole Milk 1 Gallon');

      // Unauthorized branch -> throws BranchForbiddenException
      await expectLater(
        () => repo.dismiss(2, 5),
        throwsA(isA<BranchForbiddenException>()),
      );
      await expectLater(
        () => repo.submitCustomOrder(
          const CustomOrderRequest(storeId: 2, productId: 5, quantity: 14),
        ),
        throwsA(isA<BranchForbiddenException>()),
      );
    });
  });
}

class _FakeReorderAdapter implements HttpClientAdapter {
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

    if (bodyMap['store_id'] == 2 || options.queryParameters['store_id'] == 2) {
      return ResponseBody.fromString(
        jsonEncode({'detail': 'Access denied: User is assigned to branch [1], cannot access branch 2.'}),
        403,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    if (path.endsWith('/replenishment/dismiss')) {
      return ResponseBody.fromString(
        jsonEncode({'status': 'dismissed', 'store_id': 1, 'product_id': 5, 'target_date': '2026-11-29'}),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    if (path.endsWith('/replenishment/custom-order')) {
      return ResponseBody.fromString(
        jsonEncode({
          'order_id': 42,
          'product_id': 5,
          'product_name': 'Whole Milk 1 Gallon',
          'category': 'dairy',
          'quantity': 14,
          'order_date': '2026-11-29',
          'delivery_date': '2026-11-30',
          'status': 'APPROVED',
          'reason': 'Manual On-Demand Order: Event',
          'is_manual': true,
        }),
        201,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    if (path.endsWith('/replenishment/orders')) {
      return ResponseBody.fromString(
        jsonEncode({
          'store_id': 1,
          'total_items': 1,
          'items': [
            {
              'order_id': 42,
              'product_id': 5,
              'product_name': 'Whole Milk 1 Gallon',
              'category': 'dairy',
              'quantity': 14,
              'order_date': '2026-11-29',
              'delivery_date': '2026-11-30',
              'status': 'APPROVED',
              'reason': 'Manual On-Demand Order: Event',
              'is_manual': true,
            }
          ],
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    return ResponseBody.fromString('{}', 404);
  }
}
