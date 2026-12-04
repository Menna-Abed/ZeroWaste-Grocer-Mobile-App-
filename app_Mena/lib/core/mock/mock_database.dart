import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/features/admin/domain/models/admin_models.dart';
import 'package:zerowaste_grocer/features/alerts/domain/models/spoilage_alert.dart';
import 'package:zerowaste_grocer/features/analytics/domain/models/waste_metrics.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/catalog/domain/models/product.dart';
import 'package:zerowaste_grocer/features/messaging/domain/models/chat_models.dart';
import 'package:zerowaste_grocer/features/reorder/domain/models/recommendation.dart';

/// Pre-configured seeded account record inside [MockDatabase].
class MockUserAccount {
  const MockUserAccount({
    required this.id,
    required this.email,
    required this.password,
    required this.name,
    required this.role,
    this.username,
    this.avatarUrl,
    this.storeId,
    this.assignedStores = const [],
    this.acceptedPasswords = const [],
  });

  final String id;
  final String email;
  final String password;
  final String name;
  final UserRole role;
  final String? username;
  final String? avatarUrl;
  final int? storeId;
  final List<int> assignedStores;
  final List<String> acceptedPasswords;

  String get effectiveUsername =>
      (username != null && username!.isNotEmpty)
          ? username!
          : email.split('@').first;

  bool matchesPassword(String candidate) {
    return candidate == password || acceptedPasswords.contains(candidate);
  }

  AppUser toAppUser({required String token}) {
    return AppUser(
      id: id,
      name: name,
      role: role,
      token: token,
      email: email,
      username: effectiveUsername,
      avatarUrl: avatarUrl,
      storeId: storeId,
      assignedStores: assignedStores,
    );
  }
}

/// Singleton in-memory mock database that maintains consistent,
/// mutable state across all features for ZeroWaste Grocer.
class MockDatabase {
  MockDatabase._() {
    _initialize();
  }

  static final MockDatabase instance = MockDatabase._();

  // Stores
  final List<Store> _stores = [];

  // Pre-configured accounts (mutable for dynamic branch creation & staff management)
  final List<MockUserAccount> _users = [];
  int _nextMockUserSeq = 400;

  // Global Master Catalog (mutable for Enterprise Admin curation)
  final List<Product> _masterCatalog = [];
  int _nextBranchProductId = 1000;

  // Currently authenticated mock session user (for standalone mock repository tests)
  AppUser? _currentUser;

  AppUser? get currentUser => _currentUser;

  void setCurrentUser(AppUser? user) {
    _currentUser = user;
  }

  void clearCurrentUser() {
    _currentUser = null;
  }

  List<MockUserAccount> get seededUsers => List.unmodifiable(_users);

  // Products per store: storeId -> List<Product>
  late final Map<int, List<Product>> _productsByStore;

  // Batches per store: storeId -> (productId -> List<ProductBatch>)
  late final Map<int, Map<int, List<ProductBatch>>> _batchesByStore;

  // Predicted demand per product for batch alert evaluation
  late final Map<int, int> _productBatchPredictedDemand;

  // Recommendations per store: storeId -> List<Recommendation>
  late final Map<int, List<Recommendation>> _recommendationsByStore;

  // Dismissed recommendation product IDs per store: storeId -> Set<int>
  late final Map<int, Set<int>> _dismissedRecommendationsByStore;

  // Approved & manual order history per store: storeId -> List<ApprovedOrder>
  late final Map<int, List<ApprovedOrder>> _approvedOrdersByStore;

  int _nextOrderId = 100;

  // Alerts per store: storeId -> List<SpoilageAlert>
  late final Map<int, List<SpoilageAlert>> _alertsByStore;

  // Sales points (30 days)
  late final Map<int, List<SalesPoint>> _salesPointsByStore;

  // Category waste units: storeId -> Map<ProductCategory, int>
  late final Map<int, Map<ProductCategory, int>> _categoryWasteByStore;

  // Two-way internal messaging state (replaces legacy one-way broadcasts)
  final List<_MockChatThread> _chatThreads = [];
  final Map<int, List<ChatMessage>> _chatMessagesByThread = {};
  int _nextThreadId = 1;
  int _nextMessageId = 1;

  void _seedCoreStoresAndUsers() {
    _stores
      ..clear()
      ..addAll(const [
        Store(
          id: 1,
          name: 'Metro Downtown Branch',
          location: '101 Grand Ave, Central Metro',
        ),
        Store(
          id: 2,
          name: 'Suburban Supercenter',
          location: '450 Valley Blvd, Westside Suburbs',
        ),
        Store(
          id: 3,
          name: 'Harbor Organic Market',
          location: '72 Ocean View Dr, Marina Bay',
        ),
      ]);

    _users
      ..clear()
      ..addAll(const [
        MockUserAccount(
          id: 'USR-000',
          email: 'admin@zerowaste.com',
          password: 'password123',
          acceptedPasswords: ['admin123'],
          name: 'Enterprise Admin',
          role: UserRole.systemAdmin,
          storeId: null,
          assignedStores: [1, 2, 3],
        ),
        // Store #1 (Metro Downtown)
        MockUserAccount(
          id: 'USR-101',
          email: 'manager1@zerowaste.com',
          password: 'password123',
          name: 'Metro Downtown Manager',
          role: UserRole.storeManager,
          storeId: 1,
          assignedStores: [1],
        ),
        MockUserAccount(
          id: 'USR-102',
          email: 'auditor1@zerowaste.com',
          password: 'password123',
          name: 'Metro Downtown Auditor',
          role: UserRole.inventoryAuditor,
          storeId: 1,
          assignedStores: [1],
        ),
        MockUserAccount(
          id: 'USR-103',
          email: 'clerk1@zerowaste.com',
          password: 'password123',
          name: 'Metro Downtown Clerk',
          role: UserRole.inventoryClerk,
          storeId: 1,
          assignedStores: [1],
        ),
        // Store #2 (Suburban Supercenter)
        MockUserAccount(
          id: 'USR-201',
          email: 'manager2@zerowaste.com',
          password: 'password123',
          name: 'Suburban Supercenter Manager',
          role: UserRole.storeManager,
          storeId: 2,
          assignedStores: [2],
        ),
        MockUserAccount(
          id: 'USR-202',
          email: 'auditor2@zerowaste.com',
          password: 'password123',
          name: 'Suburban Supercenter Auditor',
          role: UserRole.inventoryAuditor,
          storeId: 2,
          assignedStores: [2],
        ),
        MockUserAccount(
          id: 'USR-203',
          email: 'clerk2@zerowaste.com',
          password: 'password123',
          name: 'Suburban Supercenter Clerk',
          role: UserRole.inventoryClerk,
          storeId: 2,
          assignedStores: [2],
        ),
        // Store #3 (Harbor Organic Market)
        MockUserAccount(
          id: 'USR-301',
          email: 'manager3@zerowaste.com',
          password: 'password123',
          name: 'Harbor Organic Manager',
          role: UserRole.storeManager,
          storeId: 3,
          assignedStores: [3],
        ),
        MockUserAccount(
          id: 'USR-302',
          email: 'auditor3@zerowaste.com',
          password: 'password123',
          name: 'Harbor Organic Auditor',
          role: UserRole.inventoryAuditor,
          storeId: 3,
          assignedStores: [3],
        ),
        MockUserAccount(
          id: 'USR-303',
          email: 'clerk3@zerowaste.com',
          password: 'password123',
          name: 'Harbor Organic Clerk',
          role: UserRole.inventoryClerk,
          storeId: 3,
          assignedStores: [3],
        ),
      ]);
    _nextMockUserSeq = 400;
  }

  void _initialize() {
    _seedCoreStoresAndUsers();

    // Master list of 15 products across 4 categories (Produce, Dairy, Bakery, Butchery)
    final masterProducts = <Product>[
      // Produce (4 products)
      const Product(
        id: 1,
        sku: 'PRD-AVO-01',
        name: 'Organic Hass Avocados',
        category: ProductCategory.produce,
        unitCost: 1.20,
        unitPrice: 2.49,
        shelfLifeDays: 5,
        safetyStock: 15,
        currentStock: 28,
      ),
      const Product(
        id: 2,
        sku: 'PRD-SPN-02',
        name: 'Baby Spinach 200g',
        category: ProductCategory.produce,
        unitCost: 1.10,
        unitPrice: 2.99,
        shelfLifeDays: 6,
        safetyStock: 12,
        currentStock: 18,
      ),
      const Product(
        id: 3,
        sku: 'PRD-APL-03',
        name: 'Honeycrisp Apples 1kg',
        category: ProductCategory.produce,
        unitCost: 1.50,
        unitPrice: 3.49,
        shelfLifeDays: 14,
        safetyStock: 20,
        currentStock: 35,
      ),
      const Product(
        id: 4,
        sku: 'PRD-TOM-04',
        name: 'Roma Tomatoes 500g',
        category: ProductCategory.produce,
        unitCost: 0.90,
        unitPrice: 1.99,
        shelfLifeDays: 7,
        safetyStock: 14,
        currentStock: 24,
      ),

      // Dairy (4 products)
      const Product(
        id: 5,
        sku: 'DAY-MLK-05',
        name: 'Whole Milk 1 Gallon',
        category: ProductCategory.dairy,
        unitCost: 2.10,
        unitPrice: 3.89,
        shelfLifeDays: 10,
        safetyStock: 15,
        currentStock: 25,
      ),
      const Product(
        id: 6,
        sku: 'DAY-YOG-06',
        name: 'Greek Yogurt Plain 500g',
        category: ProductCategory.dairy,
        unitCost: 1.80,
        unitPrice: 3.49,
        shelfLifeDays: 12,
        safetyStock: 12,
        currentStock: 20,
      ),
      const Product(
        id: 7,
        sku: 'DAY-BUT-07',
        name: 'Organic Salted Butter 250g',
        category: ProductCategory.dairy,
        unitCost: 2.50,
        unitPrice: 4.99,
        shelfLifeDays: 30,
        safetyStock: 10,
        currentStock: 16,
      ),
      const Product(
        id: 8,
        sku: 'DAY-CHD-08',
        name: 'Sharp Cheddar Block 200g',
        category: ProductCategory.dairy,
        unitCost: 3.20,
        unitPrice: 5.99,
        shelfLifeDays: 45,
        safetyStock: 8,
        currentStock: 14,
      ),

      // Bakery (4 products)
      const Product(
        id: 9,
        sku: 'BAK-SRD-09',
        name: 'Artisanal Sourdough Loaf',
        category: ProductCategory.bakery,
        unitCost: 1.50,
        unitPrice: 4.49,
        shelfLifeDays: 3,
        safetyStock: 8,
        currentStock: 12,
      ),
      const Product(
        id: 10,
        sku: 'BAK-CRS-10',
        name: 'Butter Croissants 4-Pack',
        category: ProductCategory.bakery,
        unitCost: 2.20,
        unitPrice: 4.99,
        shelfLifeDays: 2,
        safetyStock: 6,
        currentStock: 10,
      ),
      const Product(
        id: 11,
        sku: 'BAK-WGB-11',
        name: 'Whole Grain Sandwich Bread',
        category: ProductCategory.bakery,
        unitCost: 1.40,
        unitPrice: 3.79,
        shelfLifeDays: 5,
        safetyStock: 10,
        currentStock: 16,
      ),
      const Product(
        id: 12,
        sku: 'BAK-BRC-12',
        name: 'Cinnamon Brioche Buns',
        category: ProductCategory.bakery,
        unitCost: 1.80,
        unitPrice: 4.29,
        shelfLifeDays: 3,
        safetyStock: 6,
        currentStock: 9,
      ),

      // Butchery (3 products)
      const Product(
        id: 13,
        sku: 'BTC-RBX-13',
        name: 'Grass-fed Ribeye Steak 350g',
        category: ProductCategory.butchery,
        unitCost: 8.50,
        unitPrice: 16.99,
        shelfLifeDays: 4,
        safetyStock: 6,
        currentStock: 11,
      ),
      const Product(
        id: 14,
        sku: 'BTC-CHK-14',
        name: 'Organic Chicken Breast 500g',
        category: ProductCategory.butchery,
        unitCost: 4.20,
        unitPrice: 8.99,
        shelfLifeDays: 4,
        safetyStock: 10,
        currentStock: 18,
      ),
      const Product(
        id: 15,
        sku: 'BTC-GBF-15',
        name: 'Lean Ground Beef 90/10 500g',
        category: ProductCategory.butchery,
        unitCost: 5.00,
        unitPrice: 9.49,
        shelfLifeDays: 3,
        safetyStock: 8,
        currentStock: 14,
      ),
    ];

    _masterCatalog
      ..clear()
      ..addAll(masterProducts);
    _nextBranchProductId = 1000;

    // Seed products for each store
    _productsByStore = {
      1: List<Product>.from(_masterCatalog),
      2: _masterCatalog.map((p) => p.copyWith(currentStock: (p.currentStock * 1.2).round())).toList(),
      3: _masterCatalog.map((p) => p.copyWith(currentStock: (p.currentStock * 0.9).round())).toList(),
    };

    // Batches per store (mix of expiring within 2 days and fresh inventory)
    _batchesByStore = {
      1: _buildSeedBatchesForStore(1),
      2: _buildSeedBatchesForStore(2),
      3: _buildSeedBatchesForStore(3),
    };

    // Predicted demand for batch surplus calculation
    _productBatchPredictedDemand = {
      2: 4,
      9: 2,
      10: 3,
      14: 3,
    };

    // Derive initial alerts from batches where daysToExpiry <= 2 AND predictedDemand < remainingQty
    _alertsByStore = {
      1: _deriveAlertsForStore(1),
      2: _deriveAlertsForStore(2),
      3: _deriveAlertsForStore(3),
    };

    // Recommendations per store (distinct pending counts across branches)
    _recommendationsByStore = {
      1: _buildRecommendationsForStore(1),
      2: _buildRecommendationsForStore(2),
      3: _buildRecommendationsForStore(3),
    };

    _dismissedRecommendationsByStore = {
      1: <int>{},
      2: <int>{},
      3: <int>{},
    };

    _approvedOrdersByStore = {
      1: <ApprovedOrder>[],
      2: <ApprovedOrder>[],
      3: <ApprovedOrder>[],
    };

    // 30 days of sales points
    _salesPointsByStore = {
      1: _generateSalesSeries(base: 3800.0),
      2: _generateSalesSeries(base: 4500.0),
      3: _generateSalesSeries(base: 3200.0),
    };

    // Category waste units
    _categoryWasteByStore = {
      1: {
        ProductCategory.produce: 42,
        ProductCategory.dairy: 28,
        ProductCategory.bakery: 35,
        ProductCategory.butchery: 16,
      },
      2: {
        ProductCategory.produce: 55,
        ProductCategory.dairy: 34,
        ProductCategory.bakery: 40,
        ProductCategory.butchery: 22,
      },
      3: {
        ProductCategory.produce: 36,
        ProductCategory.dairy: 22,
        ProductCategory.bakery: 28,
        ProductCategory.butchery: 12,
      },
    };

    _seedMessaging();
  }

  Map<int, List<ProductBatch>> _buildSeedBatchesForStore(int storeId) {
    final now = DateTime.now();
    final prefix = storeId == 1 ? '' : 'S$storeId-';
    final mult = storeId == 1
        ? 1.0
        : (storeId == 2 ? 1.2 : 0.9);
    int scale(int base) => (base * mult).round();
    int totalFor(int productId, int fallback) =>
        _findProduct(storeId, productId)?.currentStock ?? scale(fallback);

    final avo1 = scale(18);
    final avoTotal = totalFor(1, 28);
    // For Store 3, keep Spinach batch 1 non-critical so Store 3 has 3 alerts vs Store 1 & 2's 4.
    final spn1 = storeId == 3 ? 4 : scale(10);
    final spnTotal = totalFor(2, 18);
    final srd1 = scale(6);
    final srdTotal = totalFor(9, 12);
    final crs1 = scale(7);
    final crsTotal = totalFor(10, 10);
    final chk1 = scale(8);
    final chkTotal = totalFor(14, 18);

    return {
      1: [
        ProductBatch(
          id: '${prefix}B-AVO-101',
          productId: 1,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 4)),
          remainingQty: avo1,
          discountPct: 0.0,
        ),
        ProductBatch(
          id: '${prefix}B-AVO-102',
          productId: 1,
          receivedDate: now.subtract(const Duration(days: 2)),
          expirationDate: now.add(const Duration(days: 3)),
          remainingQty: (avoTotal - avo1).clamp(0, avoTotal),
          discountPct: 0.0,
        ),
      ],
      2: [
        ProductBatch(
          id: '${prefix}B-SPN-201',
          productId: 2,
          receivedDate: now.subtract(const Duration(days: 4)),
          expirationDate: now.add(Duration(days: storeId == 3 ? 3 : 1)),
          remainingQty: spn1,
          discountPct: 0.0,
        ),
        ProductBatch(
          id: '${prefix}B-SPN-202',
          productId: 2,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 5)),
          remainingQty: (spnTotal - spn1).clamp(0, spnTotal),
          discountPct: 0.0,
        ),
      ],
      3: [
        ProductBatch(
          id: '${prefix}B-APL-301',
          productId: 3,
          receivedDate: now.subtract(const Duration(days: 2)),
          expirationDate: now.add(const Duration(days: 12)),
          remainingQty: totalFor(3, 35),
          discountPct: 0.0,
        ),
      ],
      4: [
        ProductBatch(
          id: '${prefix}B-TOM-401',
          productId: 4,
          receivedDate: now.subtract(const Duration(days: 3)),
          expirationDate: now.add(const Duration(days: 4)),
          remainingQty: totalFor(4, 24),
          discountPct: 0.0,
        ),
      ],
      5: [
        ProductBatch(
          id: '${prefix}B-MLK-501',
          productId: 5,
          receivedDate: now.subtract(const Duration(days: 3)),
          expirationDate: now.add(const Duration(days: 7)),
          remainingQty: totalFor(5, 25),
          discountPct: 0.0,
        ),
      ],
      6: [
        ProductBatch(
          id: '${prefix}B-YOG-601',
          productId: 6,
          receivedDate: now.subtract(const Duration(days: 4)),
          expirationDate: now.add(const Duration(days: 8)),
          remainingQty: totalFor(6, 20),
          discountPct: 0.0,
        ),
      ],
      7: [
        ProductBatch(
          id: '${prefix}B-BUT-701',
          productId: 7,
          receivedDate: now.subtract(const Duration(days: 5)),
          expirationDate: now.add(const Duration(days: 25)),
          remainingQty: totalFor(7, 16),
          discountPct: 0.0,
        ),
      ],
      8: [
        ProductBatch(
          id: '${prefix}B-CHD-801',
          productId: 8,
          receivedDate: now.subtract(const Duration(days: 10)),
          expirationDate: now.add(const Duration(days: 35)),
          remainingQty: totalFor(8, 14),
          discountPct: 0.0,
        ),
      ],
      9: [
        ProductBatch(
          id: '${prefix}B-SRD-901',
          productId: 9,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 2)),
          remainingQty: srd1,
          discountPct: 0.0,
        ),
        ProductBatch(
          id: '${prefix}B-SRD-902',
          productId: 9,
          receivedDate: now,
          expirationDate: now.add(const Duration(days: 3)),
          remainingQty: (srdTotal - srd1).clamp(0, srdTotal),
          discountPct: 0.0,
        ),
      ],
      10: [
        ProductBatch(
          id: '${prefix}B-CRS-1001',
          productId: 10,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 1)),
          remainingQty: crs1,
          discountPct: 0.0,
        ),
        ProductBatch(
          id: '${prefix}B-CRS-1002',
          productId: 10,
          receivedDate: now,
          expirationDate: now.add(const Duration(days: 2)),
          remainingQty: (crsTotal - crs1).clamp(0, crsTotal),
          discountPct: 0.0,
        ),
      ],
      11: [
        ProductBatch(
          id: '${prefix}B-WGB-1101',
          productId: 11,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 4)),
          remainingQty: totalFor(11, 16),
          discountPct: 0.0,
        ),
      ],
      12: [
        ProductBatch(
          id: '${prefix}B-BRC-1201',
          productId: 12,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 3)),
          remainingQty: totalFor(12, 9),
          discountPct: 0.0,
        ),
      ],
      13: [
        ProductBatch(
          id: '${prefix}B-RBX-1301',
          productId: 13,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 3)),
          remainingQty: totalFor(13, 11),
          discountPct: 0.0,
        ),
      ],
      14: [
        ProductBatch(
          id: '${prefix}B-CHK-1401',
          productId: 14,
          receivedDate: now.subtract(const Duration(days: 2)),
          expirationDate: now.add(const Duration(days: 2)),
          remainingQty: chk1,
          discountPct: 0.0,
        ),
        ProductBatch(
          id: '${prefix}B-CHK-1402',
          productId: 14,
          receivedDate: now,
          expirationDate: now.add(const Duration(days: 4)),
          remainingQty: (chkTotal - chk1).clamp(0, chkTotal),
          discountPct: 0.0,
        ),
      ],
      15: [
        ProductBatch(
          id: '${prefix}B-GBF-1501',
          productId: 15,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 3)),
          remainingQty: totalFor(15, 14),
          discountPct: 0.0,
        ),
      ],
    };
  }

  // --- Alert Derivation ---
  List<SpoilageAlert> _deriveAlertsForStore(int storeId) {
    final alerts = <SpoilageAlert>[];
    final now = DateTime.now();
    final storeBatches = _batchesByStore[storeId] ?? const <int, List<ProductBatch>>{};

    for (final entry in storeBatches.entries) {
      final productId = entry.key;
      final batches = entry.value;
      final predictedDemand = _productBatchPredictedDemand[productId] ?? 999;

      for (final batch in batches) {
        final diffDays = batch.expirationDate.difference(now).inDays;
        if (diffDays <= 2 && batch.remainingQty > predictedDemand) {
          final product = _findProduct(storeId, productId);
          final discount = diffDays <= 1 ? 0.40 : 0.25;

          alerts.add(
            SpoilageAlert(
              id: 'ALT-$storeId-${batch.id}',
              batchId: batch.id,
              productId: productId,
              productName: product?.name ?? 'Product #$productId',
              daysToExpiry: diffDays < 0 ? 0 : diffDays,
              remainingQty: batch.remainingQty,
              currentStock: product?.currentStock ?? batch.remainingQty,
              predictedDemand: predictedDemand,
              suggestedDiscountPct: discount,
              status: AlertStatus.open,
            ),
          );
        }
      }
    }
    return alerts;
  }

  // --- Recommendation Construction ---
  Recommendation _buildRec({
    required int storeId,
    required int productId,
    required String productName,
    required ProductCategory category,
    required int fallbackStock,
    required int safetyStock,
    required int predictedDemand,
    required String xaiReason,
    required List<XaiDriver> xaiDrivers,
  }) {
    final currentStock = _findProduct(storeId, productId)?.currentStock ?? fallbackStock;
    final orderQty = (predictedDemand - currentStock).clamp(0, 99999);
    return Recommendation(
      productId: productId,
      productName: productName,
      category: category,
      currentStock: currentStock,
      safetyStock: safetyStock,
      predictedDemand: predictedDemand,
      recommendedQty: orderQty,
      approvedQty: orderQty,
      status: RecommendationStatus.pending,
      xaiReason: xaiReason,
      xaiDrivers: xaiDrivers,
    );
  }

  List<Recommendation> _buildRecommendationsForStore(int storeId) {
    final all = <Recommendation>[
      _buildRec(
        storeId: storeId,
        productId: 1,
        productName: 'Organic Hass Avocados',
        category: ProductCategory.produce,
        fallbackStock: 28,
        safetyStock: 15,
        predictedDemand: 46,
        xaiReason: 'Sunny weekend forecast expected to drive guacamole and brunch demand (+35%).',
        xaiDrivers: const [
          XaiDriver(label: 'Weekend Weather', impactPct: 22.0),
          XaiDriver(label: 'Foot Traffic Surge', impactPct: 13.0),
        ],
      ),
      _buildRec(
        storeId: storeId,
        productId: 2,
        productName: 'Baby Spinach 200g',
        category: ProductCategory.produce,
        fallbackStock: 18,
        safetyStock: 12,
        predictedDemand: 28,
        xaiReason: 'Midweek health & salad trend with high turnover history.',
        xaiDrivers: const [
          XaiDriver(label: 'Health Trend Promotion', impactPct: 16.0),
          XaiDriver(label: 'Historical Sell-Through', impactPct: 12.0),
        ],
      ),
      _buildRec(
        storeId: storeId,
        productId: 3,
        productName: 'Honeycrisp Apples 1kg',
        category: ProductCategory.produce,
        fallbackStock: 35,
        safetyStock: 20,
        predictedDemand: 52,
        xaiReason: 'Autumn harvest seasonal peak and school lunchbox demand surge.',
        xaiDrivers: const [
          XaiDriver(label: 'Harvest Seasonality', impactPct: 24.0),
          XaiDriver(label: 'Family Basket Size', impactPct: 10.0),
        ],
      ),
      _buildRec(
        storeId: storeId,
        productId: 5,
        productName: 'Whole Milk 1 Gallon',
        category: ProductCategory.dairy,
        fallbackStock: 25,
        safetyStock: 15,
        predictedDemand: 54,
        xaiReason: 'Bi-weekly residential restocking cycle with minimal demand elasticity.',
        xaiDrivers: const [
          XaiDriver(label: 'Household Restock Cycle', impactPct: 20.0),
          XaiDriver(label: 'Baseline Stability', impactPct: 14.0),
        ],
      ),
      _buildRec(
        storeId: storeId,
        productId: 6,
        productName: 'Greek Yogurt Plain 500g',
        category: ProductCategory.dairy,
        fallbackStock: 20,
        safetyStock: 12,
        predictedDemand: 36,
        xaiReason: 'Breakfast pantry demand climbing ahead of upcoming long weekend.',
        xaiDrivers: const [
          XaiDriver(label: 'Breakfast Staples Surge', impactPct: 18.0),
          XaiDriver(label: 'Long Weekend Multiplier', impactPct: 9.0),
        ],
      ),
      _buildRec(
        storeId: storeId,
        productId: 9,
        productName: 'Artisanal Sourdough Loaf',
        category: ProductCategory.bakery,
        fallbackStock: 12,
        safetyStock: 8,
        predictedDemand: 28,
        xaiReason: 'Morning commuter foot traffic and rain forecast stimulating bakery purchases.',
        xaiDrivers: const [
          XaiDriver(label: 'Commuter Morning Peak', impactPct: 19.0),
          XaiDriver(label: 'Rainfall Comfort Multiplier', impactPct: 11.0),
        ],
      ),
      _buildRec(
        storeId: storeId,
        productId: 10,
        productName: 'Butter Croissants 4-Pack',
        category: ProductCategory.bakery,
        fallbackStock: 10,
        safetyStock: 6,
        predictedDemand: 22,
        xaiReason: 'Saturday brunch crowd driving quick early morning stock-out risk.',
        xaiDrivers: const [
          XaiDriver(label: 'Weekend Brunch Traffic', impactPct: 26.0),
          XaiDriver(label: 'Coffee Pairing Effect', impactPct: 14.0),
        ],
      ),
      _buildRec(
        storeId: storeId,
        productId: 13,
        productName: 'Grass-fed Ribeye Steak 350g',
        category: ProductCategory.butchery,
        fallbackStock: 11,
        safetyStock: 6,
        predictedDemand: 25,
        xaiReason: 'Sunny outdoor barbecue conditions forecasted across the metro area.',
        xaiDrivers: const [
          XaiDriver(label: 'Outdoor Grilling Weather', impactPct: 30.0),
          XaiDriver(label: 'Payday Weekend Index', impactPct: 15.0),
        ],
      ),
      _buildRec(
        storeId: storeId,
        productId: 14,
        productName: 'Organic Chicken Breast 500g',
        category: ProductCategory.butchery,
        fallbackStock: 18,
        safetyStock: 10,
        predictedDemand: 40,
        xaiReason: 'High weekly meal-prep staple demand following fitness gym partnership promo.',
        xaiDrivers: const [
          XaiDriver(label: 'Local Event Promotion', impactPct: 20.0),
          XaiDriver(label: 'Meal-Prep Baseline', impactPct: 12.0),
        ],
      ),
      _buildRec(
        storeId: storeId,
        productId: 15,
        productName: 'Lean Ground Beef 90/10 500g',
        category: ProductCategory.butchery,
        fallbackStock: 14,
        safetyStock: 8,
        predictedDemand: 32,
        xaiReason: 'Aisle 3 taco/pasta discount promotion stimulating cross-merchandised ground beef.',
        xaiDrivers: const [
          XaiDriver(label: 'Cross-Category Promo', impactPct: 21.0),
          XaiDriver(label: 'Taco Tuesday Baseline', impactPct: 11.0),
        ],
      ),
    ];

    if (storeId == 2) {
      return all.take(9).toList(growable: false);
    }
    if (storeId == 3) {
      return all.take(8).toList(growable: false);
    }
    return all;
  }

  List<SalesPoint> _generateSalesSeries({required double base}) {
    final now = DateTime.now();
    final points = <SalesPoint>[];

    for (int i = 29; i >= 0; i--) {
      final date = now.subtract(Duration(days: i));
      final dayOfWeek = date.weekday;
      final isWeekend = dayOfWeek == DateTime.saturday || dayOfWeek == DateTime.sunday;
      final weekendMultiplier = isWeekend ? 1.35 : 1.0;
      final variation = (i % 5 - 2) * 80.0;

      final predicted = (base * weekendMultiplier) + variation;
      final actual = predicted + ((i % 3 - 1) * 65.0);

      points.add(
        SalesPoint(
          date: date,
          actual: double.parse(actual.toStringAsFixed(2)),
          predicted: double.parse(predicted.toStringAsFixed(2)),
        ),
      );
    }
    return points;
  }

  Product? _findProduct(int storeId, int productId) {
    final list = _productsByStore[storeId] ?? const [];
    for (final p in list) {
      if (p.id == productId) return p;
    }
    return null;
  }

  // --- Authentication & Authorization Helpers ---

  static const Map<String, ({String targetEmail, List<String> extraPasswords})> _legacyEmailAliases = {
    'manager@zerowaste.com': (targetEmail: 'manager1@zerowaste.com', extraPasswords: []),
    'auditor@zerowaste.com': (targetEmail: 'auditor1@zerowaste.com', extraPasswords: ['auditor123']),
    'clerk@zerowaste.com': (targetEmail: 'clerk1@zerowaste.com', extraPasswords: ['clerk123']),
  };

  AppUser authenticate(String email, String password) {
    final normalized = email.trim().toLowerCase();
    final alias = _legacyEmailAliases[normalized];
    final lookupEmail = alias?.targetEmail ?? normalized;

    final account = _users
        .where(
          (u) =>
              u.email.toLowerCase() == lookupEmail ||
              u.effectiveUsername.toLowerCase() == normalized,
        )
        .firstOrNull;
    final validLegacyPassword = alias != null && alias.extraPasswords.contains(password);
    if (account == null || (!account.matchesPassword(password) && !validLegacyPassword)) {
      final req = RequestOptions(path: '/auth/login');
      throw DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 401,
          data: {'detail': 'Invalid email or password'},
        ),
        type: DioExceptionType.badResponse,
        message: 'Invalid email or password',
      );
    }

    final user = account.toAppUser(
      token: 'jwt_mock_${account.id}_${DateTime.now().millisecondsSinceEpoch}',
    );
    _currentUser = user;
    return user;
  }

  AppUser updateOwnProfile({
    String? fullName,
    String? username,
    String? email,
    String? avatarUrl,
    AppUser? actor,
  }) {
    final session = actor ?? _currentUser;
    if (session == null) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/auth/profile'),
        detail: 'Authentication required to update profile.',
      );
    }
    final idx = _users.indexWhere((u) => u.id == session.id);
    if (idx < 0) {
      return session.copyWith(
        name: (fullName != null && fullName.trim().isNotEmpty)
            ? fullName.trim()
            : session.name,
        username: (username != null && username.trim().isNotEmpty)
            ? username.trim()
            : session.username,
        email: (email != null && email.trim().isNotEmpty)
            ? email.trim().toLowerCase()
            : session.email,
        avatarUrl: avatarUrl ?? session.avatarUrl,
      );
    }

    final existing = _users[idx];
    final nextName = (fullName != null && fullName.trim().isNotEmpty)
        ? fullName.trim()
        : existing.name;

    var nextUsername = existing.effectiveUsername;
    if (username != null && username.trim().isNotEmpty) {
      final cleanUname = username.trim();
      if (_users.any((u) =>
          u.id != existing.id &&
          u.effectiveUsername.toLowerCase() == cleanUname.toLowerCase())) {
        throw _conflictError(
          '/auth/profile',
          'Username $cleanUname is already taken.',
        );
      }
      nextUsername = cleanUname;
    }

    var nextEmail = existing.email;
    if (email != null && email.trim().isNotEmpty) {
      final cleanEmail = email.trim().toLowerCase();
      if (cleanEmail != existing.email.trim().toLowerCase()) {
        if (existing.role != UserRole.systemAdmin) {
          throw BranchForbiddenException(
            requestOptions: RequestOptions(path: '/auth/profile'),
            detail: 'Login email address is locked and cannot be changed.',
          );
        }
        if (!cleanEmail.contains('@')) {
          throw BranchForbiddenException(
            requestOptions: RequestOptions(path: '/auth/profile'),
            detail: 'Enter a valid email address.',
          );
        }
        if (_users.any(
            (u) => u.id != existing.id && u.email.toLowerCase() == cleanEmail)) {
          throw _conflictError(
            '/auth/profile',
            'Email $cleanEmail is already registered.',
          );
        }
        nextEmail = cleanEmail;
      }
    }

    final nextAvatar = avatarUrl != null
        ? (avatarUrl.trim().isEmpty ? null : avatarUrl.trim())
        : existing.avatarUrl;

    final updated = MockUserAccount(
      id: existing.id,
      email: nextEmail,
      username: nextUsername,
      avatarUrl: nextAvatar,
      password: existing.password,
      acceptedPasswords: existing.acceptedPasswords,
      name: nextName,
      role: existing.role,
      storeId: existing.storeId,
      assignedStores: existing.assignedStores,
    );
    _users[idx] = updated;
    final updatedAppUser = updated.toAppUser(token: session.token);
    if (_currentUser?.id == updated.id) {
      _currentUser = updatedAppUser;
    }
    return updatedAppUser;
  }

  AppUser uploadOwnAvatar({
    required List<int> bytes,
    required String filename,
    String? contentType,
    AppUser? actor,
  }) {
    final lowerName = filename.toLowerCase();
    final String mime;
    if (contentType != null && contentType.startsWith('image/')) {
      mime = contentType;
    } else if (lowerName.endsWith('.jpg') || lowerName.endsWith('.jpeg')) {
      mime = 'image/jpeg';
    } else if (lowerName.endsWith('.webp')) {
      mime = 'image/webp';
    } else if (lowerName.endsWith('.gif')) {
      mime = 'image/gif';
    } else {
      mime = 'image/png';
    }
    final dataUri = 'data:$mime;base64,${base64Encode(bytes)}';
    return updateOwnProfile(avatarUrl: dataUri, actor: actor);
  }

  void changeOwnPassword({
    required String currentPassword,
    required String newPassword,
    AppUser? actor,
  }) {
    final session = actor ?? _currentUser;
    if (session == null) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/auth/profile/password'),
        detail: 'Authentication required to change password.',
      );
    }
    if (session.role != UserRole.systemAdmin) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/auth/profile/password'),
        detail: 'Operation not permitted for current role',
      );
    }
    final idx = _users.indexWhere((u) => u.id == session.id);
    if (idx < 0) return;

    final existing = _users[idx];
    final matchesCurrent = currentPassword == existing.password ||
        existing.acceptedPasswords.contains(currentPassword);
    if (!matchesCurrent) {
      final req = RequestOptions(path: '/auth/profile/password');
      throw DioException(
        requestOptions: req,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: req,
          statusCode: 400,
          data: {'detail': 'Current password is incorrect.'},
        ),
      );
    }

    final cleanedNew = newPassword.trim();
    if (cleanedNew.length < 4) {
      final req = RequestOptions(path: '/auth/profile/password');
      throw DioException(
        requestOptions: req,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: req,
          statusCode: 400,
          data: {'detail': 'New password must be at least 4 characters.'},
        ),
      );
    }

    _users[idx] = MockUserAccount(
      id: existing.id,
      email: existing.email,
      username: existing.effectiveUsername,
      avatarUrl: existing.avatarUrl,
      password: cleanedNew,
      acceptedPasswords: const [],
      name: existing.name,
      role: existing.role,
      storeId: existing.storeId,
      assignedStores: existing.assignedStores,
    );
  }

  /// Validates that [user] (or [_currentUser] if omitted) is authorized to access [storeId].
  /// Simulates the backend HTTP 403 Forbidden error if an unauthorized store is requested.
  void ensureStoreAccess(int storeId, {AppUser? user, String? path}) {
    final actor = user ?? _currentUser;
    if (actor != null && !actor.canAccessStore(storeId)) {
      throw BranchForbiddenException.forStore(storeId, path: path);
    }
    if (!_productsByStore.containsKey(storeId)) {
      throw BranchForbiddenException.forStore(storeId, path: path);
    }
  }

  // --- Public Read APIs ---

  List<Store> getStores({AppUser? user}) {
    final actor = user ?? _currentUser;
    if (actor == null || actor.role == UserRole.systemAdmin) {
      return List.unmodifiable(_stores);
    }
    final allowed = actor.effectiveAssignedStores;
    if (allowed.isEmpty) {
      return const [];
    }
    return List.unmodifiable(_stores.where((s) => allowed.contains(s.id)));
  }

  List<Product> getProducts(int storeId, {AppUser? user}) {
    ensureStoreAccess(storeId, user: user, path: '/stores/$storeId/inventory');
    return List.unmodifiable(_productsByStore[storeId] ?? const []);
  }

  int _resolveBatchStoreId(int productId, AppUser? actor) {
    if (actor != null && actor.role != UserRole.systemAdmin) {
      return actor.storeId ?? 1;
    }
    if (productId >= 1000 || productId > 15) {
      for (final entry in _productsByStore.entries) {
        if (entry.value.any((p) => p.id == productId)) {
          return entry.key;
        }
      }
    }
    return 1;
  }

  List<ProductBatch> getBatches(int productId, {AppUser? user}) {
    final storeId = _resolveBatchStoreId(productId, user ?? _currentUser);
    return List.unmodifiable(_batchesByStore[storeId]?[productId] ?? const []);
  }

  List<Recommendation> getRecommendations(
    int storeId, [
    DateTime? targetDate,
    AppUser? user,
    bool activeOnly = false,
  ]) {
    ensureStoreAccess(storeId, user: user, path: '/replenishment/recommendations');
    final list = _recommendationsByStore[storeId] ?? const [];
    final dismissed = _dismissedRecommendationsByStore[storeId] ?? const <int>{};
    return List.unmodifiable(
      list.where((r) => !dismissed.contains(r.productId)).map((r) {
        final liveStock = _findProduct(storeId, r.productId)?.currentStock ?? r.currentStock;
        final liveOrder = (r.predictedDemand - liveStock).clamp(0, 99999);
        return r.copyWith(
          currentStock: liveStock,
          recommendedQty: liveOrder,
          approvedQty: r.status == RecommendationStatus.pending ? liveOrder : r.approvedQty,
        );
      }).where(
        (r) => !activeOnly || (r.status == RecommendationStatus.pending && r.recommendedQty > 0),
      ),
    );
  }

  List<ApprovedOrder> getApprovedOrders(int storeId, {AppUser? user}) {
    ensureStoreAccess(storeId, user: user, path: '/replenishment/orders');
    return List.unmodifiable(_approvedOrdersByStore[storeId] ?? const []);
  }

  List<SpoilageAlert> getAlerts(int storeId, {AppUser? user}) {
    ensureStoreAccess(storeId, user: user, path: '/inventory/alerts');
    final alerts = _alertsByStore[storeId] ?? const [];
    return List.unmodifiable(
      alerts.map((a) {
        final liveStock = _findProduct(storeId, a.productId)?.currentStock ?? a.currentStock ?? a.remainingQty;
        return a.copyWith(currentStock: liveStock);
      }),
    );
  }

  List<SalesPoint> getSalesSeries(int storeId, {AppUser? user}) {
    ensureStoreAccess(storeId, user: user, path: '/analytics/sales-series');
    return List.unmodifiable(_salesPointsByStore[storeId] ?? const []);
  }

  List<CategoryWaste> getCategoryWaste(int storeId, {AppUser? user}) {
    ensureStoreAccess(storeId, user: user, path: '/analytics/category-waste');
    final wasteMap = _categoryWasteByStore[storeId] ?? const {};
    return wasteMap.entries
        .map((e) => CategoryWaste(category: e.key, units: e.value))
        .toList(growable: false);
  }

  /// Dashboard metrics dynamically computed from current mock state
  WasteMetrics getMetrics(int storeId, {AppUser? user}) {
    ensureStoreAccess(storeId, user: user, path: '/analytics/waste-metrics');
    final alerts = _alertsByStore[storeId] ?? const [];
    final recommendations = _recommendationsByStore[storeId] ?? const [];

    // Units at risk and exposure from active open alerts
    int unitsAtRisk = 0;
    double projectedExposure = 0.0;

    for (final alert in alerts) {
      if (alert.status == AlertStatus.open) {
        unitsAtRisk += alert.remainingQty;
        final product = _findProduct(storeId, alert.productId);
        final cost = product?.unitCost ?? 2.0;
        projectedExposure += (alert.remainingQty * cost);
      }
    }

    // Pending orders count from active (non-dismissed, qty > 0) recommendations
    final dismissed = _dismissedRecommendationsByStore[storeId] ?? const <int>{};
    final pendingOrders = recommendations.where((r) {
      if (r.status != RecommendationStatus.pending || dismissed.contains(r.productId)) {
        return false;
      }
      final liveStock = _findProduct(storeId, r.productId)?.currentStock ?? r.currentStock;
      final liveOrder = (r.predictedDemand - liveStock).clamp(0, 99999);
      return liveOrder > 0;
    }).length;

    // Computed sustainability metrics
    final acceptedUnits = alerts
        .where((a) => a.status == AlertStatus.accepted)
        .fold<int>(0, (sum, a) => sum + a.remainingQty);
    const kgPerUnitAssumption = 0.35; // assumption, not measured
    final kgSaved = acceptedUnits * kgPerUnitAssumption;
    final co2Saved = kgSaved * 2.5; // assumption

    return WasteMetrics(
      unitsAtRisk: unitsAtRisk,
      projectedExposure: double.parse(projectedExposure.toStringAsFixed(2)),
      pendingOrders: pendingOrders,
      kgSaved: double.parse(kgSaved.toStringAsFixed(1)),
      co2Saved: double.parse(co2Saved.toStringAsFixed(1)),
    );
  }

  // --- Public Mutation APIs (mutates state in memory) ---

  void submitAudit(int storeId, List<AuditEntry> entries, {AppUser? user}) {
    final actor = user ?? _currentUser;
    ensureStoreAccess(storeId, user: actor, path: '/inventory/audit');
    if (actor != null && actor.role != UserRole.inventoryAuditor) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/inventory/audit'),
        detail: 'Operation not permitted for current role',
      );
    }

    final currentProducts = _productsByStore[storeId] ?? [];
    final updatedList = <Product>[];

    for (final product in currentProducts) {
      final entry = entries.where((e) => e.productId == product.id).firstOrNull;
      if (entry != null) {
        final storeBatches = _batchesByStore.putIfAbsent(storeId, () => {});
        final rawBatches =
            List<ProductBatch>.from(storeBatches[product.id] ?? const []);
        // Sort strictly by FEFO: earliest expiration, then receivedDate, then id
        rawBatches.sort((a, b) {
          final expCmp = a.expirationDate.compareTo(b.expirationDate);
          if (expCmp != 0) return expCmp;
          final recCmp = a.receivedDate.compareTo(b.receivedDate);
          if (recCmp != 0) return recCmp;
          return a.id.compareTo(b.id);
        });

        final totalBefore = rawBatches.fold<int>(
          0,
          (sum, b) => sum + (b.remainingQty > 0 ? b.remainingQty : 0),
        );

        // Auto-deduct spoiledQty if auditor left onHandQty unchanged while reporting spoilage
        int effectiveOnHand = entry.onHandQty;
        if (rawBatches.isNotEmpty &&
            entry.onHandQty == totalBefore &&
            entry.spoiledQty > 0) {
          effectiveOnHand =
              (totalBefore - entry.spoiledQty).clamp(0, totalBefore);
        } else if (rawBatches.isEmpty &&
            entry.onHandQty == product.currentStock &&
            entry.spoiledQty > 0) {
          effectiveOnHand =
              (product.currentStock - entry.spoiledQty).clamp(0, product.currentStock);
        }

        final delta = effectiveOnHand - totalBefore;
        if (delta < 0) {
          int unitsToRemove = -delta;
          for (int i = 0; i < rawBatches.length && unitsToRemove > 0; i++) {
            final b = rawBatches[i];
            if (b.remainingQty <= 0) continue;
            final deduct =
                b.remainingQty < unitsToRemove ? b.remainingQty : unitsToRemove;
            rawBatches[i] = b.copyWith(remainingQty: b.remainingQty - deduct);
            unitsToRemove -= deduct;
          }
        } else if (delta > 0) {
          if (rawBatches.isNotEmpty) {
            final lastIdx = rawBatches.length - 1;
            rawBatches[lastIdx] = rawBatches[lastIdx].copyWith(
              remainingQty: rawBatches[lastIdx].remainingQty + delta,
            );
          } else {
            final now = DateTime.now();
            rawBatches.add(
              ProductBatch(
                id: 'AUDIT-ADJ-$storeId-${product.id}-${now.millisecondsSinceEpoch}',
                productId: product.id,
                receivedDate: now,
                expirationDate: now.add(
                  Duration(
                    days: product.shelfLifeDays > 0 ? product.shelfLifeDays : 1,
                  ),
                ),
                remainingQty: delta,
                discountPct: 0.0,
              ),
            );
          }
        }

        _batchesByStore.putIfAbsent(storeId, () => {})[product.id] = rawBatches;
        updatedList.add(product.copyWith(currentStock: effectiveOnHand));

        if (entry.spoiledQty > 0) {
          final wasteMap = _categoryWasteByStore[storeId];
          if (wasteMap != null) {
            wasteMap[product.category] =
                (wasteMap[product.category] ?? 0) + entry.spoiledQty;
          }
        }
      } else {
        updatedList.add(product);
      }
    }
    _productsByStore[storeId] = updatedList;
  }

  bool approveRecommendations(ApprovalRequest request, {AppUser? user}) {
    final actor = user ?? _currentUser;
    ensureStoreAccess(request.storeId, user: actor, path: '/replenishment/approve');
    if (actor != null && actor.role != UserRole.storeManager) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/replenishment/approve'),
        detail: 'Operation not permitted for current role',
      );
    }
    final currentList = _recommendationsByStore[request.storeId] ?? [];
    final updatedList = <Recommendation>[];
    final historyList = _approvedOrdersByStore.putIfAbsent(request.storeId, () => <ApprovedOrder>[]);
    final now = DateTime.now();
    final delivery = now.add(const Duration(days: 1));

    for (final rec in currentList) {
      final item = request.items.where((i) => i.productId == rec.productId).firstOrNull;
      if (item != null) {
        final isOverridden = item.overrideReason != null && item.overrideReason!.isNotEmpty;
        updatedList.add(
          rec.copyWith(
            approvedQty: item.finalQty,
            status: isOverridden ? RecommendationStatus.overridden : RecommendationStatus.approved,
          ),
        );
        historyList.insert(
          0,
          ApprovedOrder(
            orderId: _nextOrderId++,
            productId: rec.productId,
            productName: rec.productName,
            category: rec.category,
            quantity: item.finalQty,
            orderDate: now,
            deliveryDate: delivery,
            status: 'APPROVED',
            reason: isOverridden ? item.overrideReason! : 'Approved AI recommendation',
            isManual: false,
          ),
        );
      } else {
        updatedList.add(rec);
      }
    }
    _recommendationsByStore[request.storeId] = updatedList;
    return true;
  }

  void dismissRecommendation(int storeId, int productId, {AppUser? user}) {
    final actor = user ?? _currentUser;
    ensureStoreAccess(storeId, user: actor, path: '/replenishment/dismiss');
    if (actor != null && actor.role != UserRole.storeManager) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/replenishment/dismiss'),
        detail: 'Operation not permitted for current role',
      );
    }
    _dismissedRecommendationsByStore.putIfAbsent(storeId, () => <int>{}).add(productId);
  }

  ApprovedOrder submitCustomOrder(CustomOrderRequest request, {AppUser? user}) {
    final actor = user ?? _currentUser;
    ensureStoreAccess(request.storeId, user: actor, path: '/replenishment/custom-order');
    if (actor != null && actor.role != UserRole.storeManager) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/replenishment/custom-order'),
        detail: 'Operation not permitted for current role',
      );
    }
    if (request.quantity <= 0) {
      final req = RequestOptions(path: '/replenishment/custom-order');
      throw DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 400,
          data: {'detail': 'Order quantity must be greater than 0.'},
        ),
        type: DioExceptionType.badResponse,
        message: 'Order quantity must be greater than 0.',
      );
    }

    final product = _findProduct(request.storeId, request.productId);
    if (product == null) {
      final req = RequestOptions(path: '/replenishment/custom-order');
      throw DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 404,
          data: {'detail': 'Product #${request.productId} not found in branch #${request.storeId}.'},
        ),
        type: DioExceptionType.badResponse,
        message: 'Product not found.',
      );
    }

    final now = DateTime.now();
    final note = (request.notes ?? '').trim();
    final order = ApprovedOrder(
      orderId: _nextOrderId++,
      productId: product.id,
      productName: product.name,
      category: product.category,
      quantity: request.quantity,
      orderDate: now,
      deliveryDate: now.add(const Duration(days: 1)),
      status: 'APPROVED',
      reason: note.isNotEmpty ? 'Manual On-Demand Order: $note' : 'Manual On-Demand Order',
      isManual: true,
    );
    _approvedOrdersByStore.putIfAbsent(request.storeId, () => <ApprovedOrder>[]).insert(0, order);
    return order;
  }

  void resetRecommendations() {
    for (final storeId in _recommendationsByStore.keys) {
      _recommendationsByStore[storeId] = _recommendationsByStore[storeId]!
          .map((r) => r.copyWith(status: RecommendationStatus.pending))
          .toList();
    }
    for (final set in _dismissedRecommendationsByStore.values) {
      set.clear();
    }
    for (final list in _approvedOrdersByStore.values) {
      list.clear();
    }
  }

  void acceptMarkdown(String alertId) {
    for (final storeId in _alertsByStore.keys) {
      final list = _alertsByStore[storeId] ?? [];
      final index = list.indexWhere((a) => a.id == alertId);
      if (index != -1) {
        final alert = list[index];
        list[index] = alert.copyWith(
          status: AlertStatus.accepted,
          appliedDiscountPct: alert.suggestedDiscountPct,
        );

        // Apply discount strictly to the matching branch batch
        final batches = _batchesByStore[storeId]?[alert.productId] ?? [];
        for (int b = 0; b < batches.length; b++) {
          if (batches[b].id == alert.batchId ||
              batches[b].expirationDate.difference(DateTime.now()).inDays <= 2) {
            batches[b] = batches[b].copyWith(discountPct: alert.suggestedDiscountPct);
          }
        }

        // Phase 3.2: Broadcast automated Clerk Task notification into Branch Clerks Group
        _postClerkMarkdownTask(
          storeId: storeId,
          productName: alert.productName,
          batchId: alert.batchId ?? alert.id,
          discountPct: alert.suggestedDiscountPct,
        );
        break;
      }
    }
  }

  void _postClerkMarkdownTask({
    required int storeId,
    required String productName,
    required String batchId,
    required double discountPct,
  }) {
    final store = _stores.where((s) => s.id == storeId).firstOrNull;
    final groups = _ensureBranchGroupsForStore(
      storeId,
      store?.name ?? 'Store #$storeId',
    );
    final clerksThread = groups[ChatGroupTier.clerks];
    if (clerksThread == null) return;

    MockUserAccount? sender;
    final actor = _currentUser;
    if (actor != null &&
        (actor.storeId == storeId || actor.role == UserRole.systemAdmin)) {
      sender = _users.where((u) => u.id == actor.id).firstOrNull;
    }
    sender ??= _users
        .where((u) => u.role == UserRole.storeManager && u.storeId == storeId)
        .firstOrNull;
    sender ??= _users.where((u) => u.role == UserRole.systemAdmin).firstOrNull;
    if (sender == null) return;

    final pct = (discountPct * 100).round();
    final body =
        '🚨 Task: Re-price $productName (Batch $batchId) with a $pct% markdown. Move to front shelves.';
    final now = DateTime.now();
    final msg = ChatMessage(
      id: _nextMessageId++,
      threadId: clerksThread.id,
      senderId: sender.id,
      senderName: sender.name,
      senderRole: _roleToCanonical(sender.role),
      body: body,
      isCircular: false,
      createdAt: now,
      isMine: false,
    );
    _chatMessagesByThread.putIfAbsent(clerksThread.id, () => []).add(msg);
    clerksThread.updatedAt = now;
  }

  void dismissAlert(String alertId) {
    for (final storeId in _alertsByStore.keys) {
      final list = _alertsByStore[storeId] ?? [];
      list.removeWhere((a) => a.id == alertId || a.batchId == alertId);
    }
  }

  // --- Runtime Mock Demo Helpers (Admin Branches, Broadcasts, Incoming Batches) ---

  void addIncomingBatch({
    required int storeId,
    required int productId,
    required String batchId,
    required int quantity,
    required DateTime expirationDate,
    AppUser? user,
  }) {
    final actor = user ?? _currentUser;
    ensureStoreAccess(storeId, user: actor, path: '/batches/incoming');
    if (actor != null && actor.role != UserRole.inventoryClerk) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/batches/incoming'),
        detail: 'Operation not permitted for current role',
      );
    }
    final cleanBatchId = batchId.trim();
    final duplicateExists = _batchesByStore.values.any(
      (storeMap) => storeMap.values.any(
        (list) => list.any((b) => b.id.toLowerCase() == cleanBatchId.toLowerCase()),
      ),
    );
    if (duplicateExists) {
      final req = RequestOptions(path: '/batches/incoming');
      throw DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 409,
          data: {'detail': 'Batch ID already exists'},
        ),
        type: DioExceptionType.badResponse,
        message: 'Batch ID already exists',
      );
    }

    final storeBatches = _batchesByStore.putIfAbsent(storeId, () => {});
    final existingBatches = storeBatches.putIfAbsent(productId, () => []);
    existingBatches.add(
      ProductBatch(
        id: cleanBatchId,
        productId: productId,
        receivedDate: DateTime.now(),
        expirationDate: expirationDate,
        remainingQty: quantity,
        discountPct: 0.0,
      ),
    );

    final storeProducts = _productsByStore[storeId];
    if (storeProducts != null) {
      _productsByStore[storeId] = storeProducts
          .map((p) => p.id == productId ? p.copyWith(currentStock: p.currentStock + quantity) : p)
          .toList();
    }
  }

  // --- Group 4: Admin Branch Control Hub, Auto-Seeding, Staff & Master Catalog ---

  void resetAdminState() {
    _seedCoreStoresAndUsers();
    final initialMaster = _masterCatalog.take(15).toList(growable: false);
    _masterCatalog
      ..clear()
      ..addAll(initialMaster);
    _nextBranchProductId = 1000;
    _productsByStore
      ..clear()
      ..addAll({
        1: List<Product>.from(_masterCatalog),
        2: _masterCatalog.map((p) => p.copyWith(currentStock: (p.currentStock * 1.2).round())).toList(),
        3: _masterCatalog.map((p) => p.copyWith(currentStock: (p.currentStock * 0.9).round())).toList(),
      });
    _batchesByStore.removeWhere((k, _) => k > 3);
    for (final sId in [1, 2, 3]) {
      _batchesByStore[sId] = _buildSeedBatchesForStore(sId);
    }
    _recommendationsByStore.removeWhere((k, _) => k > 3);
    _alertsByStore
      ..clear()
      ..addAll({
        1: _deriveAlertsForStore(1),
        2: _deriveAlertsForStore(2),
        3: _deriveAlertsForStore(3),
      });
    _salesPointsByStore.removeWhere((k, _) => k > 3);
    _categoryWasteByStore.removeWhere((k, _) => k > 3);
    resetMessaging();
  }

  List<AdminBranchSummary> getAdminBranches() {
    return _stores.map((store) {
      final products = _productsByStore[store.id] ?? const [];
      final activeStock = products.fold<int>(0, (sum, p) => sum + p.currentStock);
      final staffCount = _users.where((u) => u.storeId == store.id).length;
      final manager = _users
          .where((u) => u.role == UserRole.storeManager && u.storeId == store.id)
          .firstOrNull;
      return AdminBranchSummary(
        id: store.id,
        name: store.name,
        location: store.location,
        manager: manager == null
            ? null
            : AdminBranchManager(
                id: manager.id,
                username: manager.email.split('@').first,
                fullName: manager.name,
                email: manager.email,
              ),
        staffCount: staffCount,
        productCount: products.length,
        activeStock: activeStock,
      );
    }).toList(growable: false);
  }

  AdminGlobalAnalytics getAdminGlobalAnalytics() {
    int totalProducts = 0;
    int totalStock = 0;
    for (final store in _stores) {
      final prods = _productsByStore[store.id] ?? const [];
      totalProducts += prods.length;
      totalStock += prods.fold<int>(0, (sum, p) => sum + p.currentStock);
    }
    return AdminGlobalAnalytics(
      totalStores: _stores.length,
      totalProducts: totalProducts,
      totalActiveStock: totalStock,
      totalDivertedKg: double.parse((totalStock * 0.45).toStringAsFixed(1)),
    );
  }

  AdminBranchSummary createAdminBranch({
    required String name,
    required String location,
    bool seedDefaultCatalog = true,
    List<Map<String, String>> customStaff = const [],
  }) {
    final branchName = name.trim();
    final branchLocation = location.trim();
    final nextId = (_stores.map((s) => s.id).fold<int>(0, (a, b) => a > b ? a : b)) + 1;
    _stores.add(Store(id: nextId, name: branchName, location: branchLocation));

    // Auto-seed Manager, Auditor, and Clerk with unique branch emails
    const defaultPassword = 'password123';
    final specs = [
      (prefix: 'manager', role: UserRole.storeManager),
      (prefix: 'auditor', role: UserRole.inventoryAuditor),
      (prefix: 'clerk', role: UserRole.inventoryClerk),
    ];

    final generated = <GeneratedStaffCredential>[];
    for (final spec in specs) {
      var username = '${spec.prefix}_$nextId';
      var email = '$username@zerowaste.com';
      var suffix = 1;
      while (_users.any((u) => u.email.toLowerCase() == email.toLowerCase())) {
        username = '${spec.prefix}_${nextId}_$suffix';
        email = '$username@zerowaste.com';
        suffix++;
      }
      final roleTitle =
          '${spec.prefix[0].toUpperCase()}${spec.prefix.substring(1)}';
      final fullName = '$branchName $roleTitle';
      final newUser = MockUserAccount(
        id: 'USR-${_nextMockUserSeq++}',
        email: email,
        password: defaultPassword,
        name: fullName,
        role: spec.role,
        storeId: nextId,
        assignedStores: [nextId],
      );
      _users.add(newUser);
      generated.add(
        GeneratedStaffCredential(
          role: spec.prefix,
          username: username,
          email: email,
          defaultPassword: defaultPassword,
          fullName: fullName,
        ),
      );
    }

    // Create any optional custom staff requested during branch creation
    for (final custom in customStaff) {
      final fullName = (custom['full_name'] ?? '').trim();
      final email = (custom['email'] ?? '').trim().toLowerCase();
      final password = (custom['password'] ?? '').trim();
      final roleStr = (custom['role'] ?? 'clerk').trim();
      if (email.isEmpty || password.isEmpty) continue;
      final created = createStaffUser(
        fullName: fullName.isEmpty ? email.split('@').first : fullName,
        email: email,
        password: password,
        role: roleStr,
        storeId: nextId,
      );
      generated.add(
        GeneratedStaffCredential(
          role: created.role,
          username: created.username,
          email: created.email,
          defaultPassword: password,
          fullName: created.fullName,
        ),
      );
    }

    // Update Admin's global store list cleanly
    final adminIdx = _users.indexWhere((u) => u.role == UserRole.systemAdmin);
    if (adminIdx >= 0) {
      final admin = _users[adminIdx];
      _users[adminIdx] = MockUserAccount(
        id: admin.id,
        email: admin.email,
        password: admin.password,
        acceptedPasswords: admin.acceptedPasswords,
        name: admin.name,
        role: admin.role,
        storeId: admin.storeId,
        assignedStores: _stores.map((s) => s.id).toList(growable: false),
      );
    }

    _productsByStore[nextId] = seedDefaultCatalog
        ? _masterCatalog.map((p) => p.copyWith()).toList()
        : <Product>[];
    _recommendationsByStore[nextId] = seedDefaultCatalog
        ? _buildRecommendationsForStore(nextId)
        : <Recommendation>[];
    _alertsByStore[nextId] = const [];
    _salesPointsByStore[nextId] = _generateSalesSeries(base: 1400.0);
    _categoryWasteByStore[nextId] = {
      ProductCategory.produce: 0,
      ProductCategory.dairy: 0,
      ProductCategory.bakery: 0,
      ProductCategory.butchery: 0,
    };

    _ensureBranchGroupsForStore(nextId, branchName);

    final products = _productsByStore[nextId] ?? const [];
    final activeStock = products.fold<int>(0, (sum, p) => sum + p.currentStock);
    final mgr = _users
        .where((u) => u.role == UserRole.storeManager && u.storeId == nextId)
        .firstOrNull;

    return AdminBranchSummary(
      id: nextId,
      name: branchName,
      location: branchLocation,
      manager: mgr == null
          ? null
          : AdminBranchManager(
              id: mgr.id,
              username: mgr.email.split('@').first,
              fullName: mgr.name,
              email: mgr.email,
            ),
      staffCount: _users.where((u) => u.storeId == nextId).length,
      productCount: products.length,
      activeStock: activeStock,
      generatedAccounts: generated,
    );
  }

  void deleteAdminBranch(int storeId) {
    final idx = _stores.indexWhere((s) => s.id == storeId);
    if (idx < 0) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/branches/$storeId'),
        detail: 'Branch #$storeId not found.',
      );
    }
    if (_stores.length <= 1) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/branches/$storeId'),
        detail: 'Cannot delete the last remaining branch.',
      );
    }

    _stores.removeAt(idx);
    _productsByStore.remove(storeId);
    _batchesByStore.remove(storeId);
    _recommendationsByStore.remove(storeId);
    _dismissedRecommendationsByStore.remove(storeId);
    _approvedOrdersByStore.remove(storeId);
    _alertsByStore.remove(storeId);
    _salesPointsByStore.remove(storeId);
    _categoryWasteByStore.remove(storeId);

    _users.removeWhere(
      (u) => u.storeId == storeId && u.role != UserRole.systemAdmin,
    );

    final adminIdx = _users.indexWhere((u) => u.role == UserRole.systemAdmin);
    if (adminIdx >= 0) {
      final admin = _users[adminIdx];
      _users[adminIdx] = MockUserAccount(
        id: admin.id,
        email: admin.email,
        username: admin.username,
        avatarUrl: admin.avatarUrl,
        password: admin.password,
        acceptedPasswords: admin.acceptedPasswords,
        name: admin.name,
        role: admin.role,
        storeId: admin.storeId,
        assignedStores: _stores.map((s) => s.id).toList(growable: false),
      );
    }

    final removedThreadIds = _chatThreads
        .where((t) => t.storeId == storeId)
        .map((t) => t.id)
        .toSet();
    _chatThreads.removeWhere((t) => t.storeId == storeId);
    for (final tid in removedThreadIds) {
      _chatMessagesByThread.remove(tid);
    }
  }

  List<StaffMember> getBranchStaff(int storeId) {
    final storeName =
        _stores.where((s) => s.id == storeId).firstOrNull?.name;
    return _users
        .where((u) => u.storeId == storeId)
        .map(
          (u) => StaffMember(
            id: u.id,
            username: u.effectiveUsername,
            email: u.email,
            fullName: u.name,
            role: _roleToCanonical(u.role),
            storeId: u.storeId,
            storeName: storeName,
            currentPassword: u.password,
          ),
        )
        .toList(growable: false);
  }

  List<StaffMember> getAllStaffUsers({int? storeId}) {
    final storeNames = {for (final s in _stores) s.id: s.name};
    return _users
        .where((u) => storeId == null || u.storeId == storeId)
        .map(
          (u) => StaffMember(
            id: u.id,
            username: u.effectiveUsername,
            email: u.email,
            fullName: u.name,
            role: _roleToCanonical(u.role),
            storeId: u.storeId,
            storeName: u.storeId != null
                ? storeNames[u.storeId]
                : (u.role == UserRole.systemAdmin
                    ? 'Global (All Branches)'
                    : null),
            currentPassword: u.password,
          ),
        )
        .toList(growable: false);
  }

  UserRole _parseRoleString(String role) {
    switch (role.trim().toLowerCase()) {
      case 'admin':
      case 'systemadmin':
      case 'enterpriseadmin':
        return UserRole.systemAdmin;
      case 'manager':
      case 'storemanager':
        return UserRole.storeManager;
      case 'auditor':
      case 'inventoryauditor':
        return UserRole.inventoryAuditor;
      case 'clerk':
      case 'inventoryclerk':
      default:
        return UserRole.inventoryClerk;
    }
  }

  DioException _conflictError(String path, String detail) {
    final req = RequestOptions(path: path);
    return DioException(
      requestOptions: req,
      response: Response(
        requestOptions: req,
        statusCode: 409,
        data: {'detail': detail},
      ),
      type: DioExceptionType.badResponse,
      message: detail,
    );
  }

  StaffMember updateUserAssignment(
    String userId, {
    String? role,
    int? storeId,
    String? fullName,
    String? email,
    String? username,
    String? password,
  }) {
    final idx = _users.indexWhere((u) => u.id == userId);
    if (idx < 0) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/users/$userId'),
        detail: 'User $userId not found.',
      );
    }
    final existing = _users[idx];
    final nextRole = role != null ? _parseRoleString(role) : existing.role;

    if (existing.role != UserRole.systemAdmin &&
        nextRole == UserRole.systemAdmin) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/users/$userId'),
        detail:
            'Only one primary Enterprise Admin account is permitted. Allowed operational roles are: manager, auditor, clerk.',
      );
    }

    if (existing.role == UserRole.systemAdmin && nextRole != UserRole.systemAdmin) {
      final activeAdmins =
          _users.where((u) => u.role == UserRole.systemAdmin).length;
      if (activeAdmins <= 1) {
        throw BranchForbiddenException(
          requestOptions: RequestOptions(path: '/admin/users/$userId'),
          detail: 'Cannot demote the last active Enterprise Admin.',
        );
      }
    }

    int? nextStoreId;
    if (nextRole == UserRole.systemAdmin) {
      nextStoreId = null;
    } else {
      nextStoreId = storeId ?? existing.storeId;
      if (nextStoreId == null || !_stores.any((s) => s.id == nextStoreId)) {
        throw BranchForbiddenException(
          requestOptions: RequestOptions(path: '/admin/users/$userId'),
          detail: 'Target branch #${nextStoreId ?? "?"} not found.',
        );
      }
    }

    final nextName = (fullName != null && fullName.trim().isNotEmpty)
        ? fullName.trim()
        : existing.name;

    var nextEmail = existing.email;
    if (email != null && email.trim().isNotEmpty) {
      final cleanEmail = email.trim().toLowerCase();
      if (!cleanEmail.contains('@')) {
        throw BranchForbiddenException(
          requestOptions: RequestOptions(path: '/admin/users/$userId'),
          detail: 'Enter a valid email address.',
        );
      }
      if (_users.any(
          (u) => u.id != userId && u.email.toLowerCase() == cleanEmail)) {
        throw _conflictError(
          '/admin/users/$userId',
          'Email $cleanEmail is already registered.',
        );
      }
      nextEmail = cleanEmail;
    }

    var nextUsername = existing.effectiveUsername;
    if (username != null && username.trim().isNotEmpty) {
      final cleanUname = username.trim();
      if (_users.any((u) =>
          u.id != userId &&
          u.effectiveUsername.toLowerCase() == cleanUname.toLowerCase())) {
        throw _conflictError(
          '/admin/users/$userId',
          'Username $cleanUname is already taken.',
        );
      }
      nextUsername = cleanUname;
    }

    final nextPassword = (password != null && password.trim().isNotEmpty)
        ? password.trim()
        : existing.password;
    final nextAccepted = (password != null && password.trim().isNotEmpty)
        ? const <String>[]
        : existing.acceptedPasswords;

    final updated = MockUserAccount(
      id: existing.id,
      email: nextEmail,
      username: nextUsername,
      password: nextPassword,
      acceptedPasswords: nextAccepted,
      name: nextName,
      role: nextRole,
      storeId: nextStoreId,
      assignedStores: nextRole == UserRole.systemAdmin
          ? _stores.map((s) => s.id).toList(growable: false)
          : (nextStoreId != null ? [nextStoreId] : const []),
    );
    _users[idx] = updated;

    _syncAllBranchGroupParticipants();

    final storeName = nextStoreId != null
        ? _stores.where((s) => s.id == nextStoreId).firstOrNull?.name
        : (nextRole == UserRole.systemAdmin ? 'Global (All Branches)' : null);
    return StaffMember(
      id: updated.id,
      username: updated.effectiveUsername,
      email: updated.email,
      fullName: updated.name,
      role: _roleToCanonical(updated.role),
      storeId: updated.storeId,
      storeName: storeName,
      currentPassword: updated.password,
    );
  }

  StaffMember createStaffUser({
    required String fullName,
    required String email,
    required String password,
    required String role,
    int? storeId,
    String? username,
  }) {
    final cleanEmail = email.trim().toLowerCase();
    final cleanName = fullName.trim();
    if (cleanEmail.isEmpty || cleanName.isEmpty || password.trim().isEmpty) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/users'),
        detail: 'Full name, email, and password are required.',
      );
    }
    final parsedRole = _parseRoleString(role);
    if (parsedRole == UserRole.systemAdmin) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/users'),
        detail:
            'Only one primary Enterprise Admin account is permitted. Allowed operational roles are: manager, auditor, clerk.',
      );
    }
    if (storeId == null || !_stores.any((s) => s.id == storeId)) {
      throw BranchForbiddenException.forStore(
        storeId ?? 0,
        path: '/admin/users',
      );
    }
    final int targetStoreId = storeId;

    if (_users.any((u) => u.email.toLowerCase() == cleanEmail)) {
      throw _conflictError(
        '/admin/users',
        'Email $cleanEmail is already registered.',
      );
    }

    var resolvedUsername = (username ?? '').trim();
    if (resolvedUsername.isNotEmpty) {
      if (_users.any((u) =>
          u.effectiveUsername.toLowerCase() == resolvedUsername.toLowerCase())) {
        throw _conflictError(
          '/admin/users',
          'Username $resolvedUsername is already taken.',
        );
      }
    } else {
      final base = cleanEmail.split('@').first;
      resolvedUsername = base;
      var suffix = 1;
      while (_users.any((u) =>
          u.effectiveUsername.toLowerCase() == resolvedUsername.toLowerCase())) {
        resolvedUsername = '${base}_$suffix';
        suffix++;
      }
    }

    final newUser = MockUserAccount(
      id: 'USR-${_nextMockUserSeq++}',
      email: cleanEmail,
      username: resolvedUsername,
      password: password.trim(),
      name: cleanName,
      role: parsedRole,
      storeId: targetStoreId,
      assignedStores: [targetStoreId],
    );
    _users.add(newUser);
    _syncAllBranchGroupParticipants();

    final storeName =
        _stores.where((s) => s.id == targetStoreId).firstOrNull?.name;
    return StaffMember(
      id: newUser.id,
      username: newUser.effectiveUsername,
      email: cleanEmail,
      fullName: cleanName,
      role: _roleToCanonical(parsedRole),
      storeId: targetStoreId,
      storeName: storeName,
      currentPassword: newUser.password,
    );
  }

  void deleteStaffUser(String userId) {
    final idx = _users.indexWhere((u) => u.id == userId);
    if (idx < 0) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/users/$userId'),
        detail: 'User $userId not found.',
      );
    }
    if (_currentUser?.id == userId) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/users/$userId'),
        detail: 'Cannot delete your own currently signed-in account.',
      );
    }
    if (_users[idx].role == UserRole.systemAdmin) {
      final activeAdmins =
          _users.where((u) => u.role == UserRole.systemAdmin).length;
      if (activeAdmins <= 1) {
        throw BranchForbiddenException(
          requestOptions: RequestOptions(path: '/admin/users/$userId'),
          detail: 'Cannot delete the last active Enterprise Admin account.',
        );
      }
    }
    _users.removeAt(idx);
    _syncAllBranchGroupParticipants();
  }

  List<MasterProductItem> getMasterCatalog() {
    return _masterCatalog
        .map(
          (p) => MasterProductItem(
            id: p.id,
            sku: p.sku,
            name: p.name,
            category: p.category,
            unitCost: p.unitCost,
            unitPrice: p.unitPrice,
            shelfLifeDays: p.shelfLifeDays,
            safetyStock: p.safetyStock,
          ),
        )
        .toList(growable: false);
  }

  MasterProductItem createMasterProduct({
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  }) {
    final cleanSku = sku.trim().toUpperCase();
    final cleanName = name.trim();
    if (_masterCatalog.any((p) => p.sku.toUpperCase() == cleanSku)) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/master-catalog'),
        detail: 'SKU $cleanSku already exists in the Global Master Catalog.',
      );
    }

    final nextId =
        (_masterCatalog.map((p) => p.id).fold<int>(0, (a, b) => a > b ? a : b)) +
            1;
    final created = Product(
      id: nextId,
      sku: cleanSku,
      name: cleanName,
      category: category,
      unitCost: unitCost,
      unitPrice: unitPrice,
      shelfLifeDays: shelfLifeDays,
      safetyStock: safetyStock,
      currentStock: 0,
    );
    _masterCatalog.add(created);

    return MasterProductItem(
      id: created.id,
      sku: created.sku,
      name: created.name,
      category: created.category,
      unitCost: created.unitCost,
      unitPrice: created.unitPrice,
      shelfLifeDays: created.shelfLifeDays,
      safetyStock: created.safetyStock,
    );
  }

  String _canonicalSku(String sku) {
    final upper = sku.trim().toUpperCase();
    return upper.replaceFirst(RegExp(r'-S\d+$'), '');
  }

  MasterProductItem updateMasterProduct(
    int masterProductId, {
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  }) {
    final idx = _masterCatalog.indexWhere((p) => p.id == masterProductId);
    if (idx < 0) {
      throw BranchForbiddenException(
        requestOptions:
            RequestOptions(path: '/admin/master-catalog/$masterProductId'),
        detail: 'Master product #$masterProductId not found.',
      );
    }
    final cleanSku = sku.trim().toUpperCase();
    final cleanName = name.trim();
    if (_masterCatalog.any(
      (p) => p.id != masterProductId && p.sku.toUpperCase() == cleanSku,
    )) {
      throw BranchForbiddenException(
        requestOptions:
            RequestOptions(path: '/admin/master-catalog/$masterProductId'),
        detail: 'SKU $cleanSku is already used by another Master Catalog product.',
      );
    }

    final previous = _masterCatalog[idx];
    final oldCanonical = _canonicalSku(previous.sku);
    final newCanonical = _canonicalSku(cleanSku);

    final updated = previous.copyWith(
      sku: cleanSku,
      name: cleanName,
      category: category,
      unitCost: unitCost,
      unitPrice: unitPrice,
      shelfLifeDays: shelfLifeDays,
      safetyStock: safetyStock,
    );
    _masterCatalog[idx] = updated;

    // Sync core attributes (name, sku, category, unitCost) onto active branch products
    // while preserving each branch's selling unitPrice and currentStock levels.
    for (final entry in _productsByStore.entries) {
      final storeId = entry.key;
      final branchList = entry.value;
      _productsByStore[storeId] = branchList.map((bp) {
        if (_canonicalSku(bp.sku) != oldCanonical) return bp;
        final suffix = '-S$storeId';
        final nextBranchSku = bp.sku.toUpperCase().endsWith(suffix)
            ? '$newCanonical$suffix'
            : newCanonical;
        return bp.copyWith(
          name: cleanName,
          sku: nextBranchSku,
          category: category,
          unitCost: unitCost,
        );
      }).toList();
    }

    return MasterProductItem(
      id: updated.id,
      sku: updated.sku,
      name: updated.name,
      category: updated.category,
      unitCost: updated.unitCost,
      unitPrice: updated.unitPrice,
      shelfLifeDays: updated.shelfLifeDays,
      safetyStock: updated.safetyStock,
    );
  }

  void deleteMasterProduct(int masterProductId) {
    final idx = _masterCatalog.indexWhere((p) => p.id == masterProductId);
    if (idx < 0) {
      throw BranchForbiddenException(
        requestOptions:
            RequestOptions(path: '/admin/master-catalog/$masterProductId'),
        detail: 'Master product #$masterProductId not found.',
      );
    }
    _masterCatalog.removeAt(idx);
  }

  BranchCatalogOverview getBranchCatalog(int storeId) {
    final store = _stores.where((s) => s.id == storeId).firstOrNull;
    if (store == null) {
      throw BranchForbiddenException.forStore(
        storeId,
        path: '/admin/branches/$storeId/catalog',
      );
    }

    final branchProducts = _productsByStore[storeId] ?? const [];
    final assignedSkus = branchProducts.map((p) => p.sku.toUpperCase()).toSet();

    final assigned = branchProducts
        .map(
          (p) => BranchCatalogItem(
            productId: p.id,
            sku: p.sku,
            name: p.name,
            category: p.category,
            unitCost: p.unitCost,
            unitPrice: p.unitPrice,
            shelfLifeDays: p.shelfLifeDays,
            safetyStock: p.safetyStock,
            currentStock: p.currentStock,
          ),
        )
        .toList(growable: false);

    final available = _masterCatalog
        .where((mp) => !assignedSkus.contains(mp.sku.toUpperCase()))
        .map(
          (mp) => MasterProductItem(
            id: mp.id,
            sku: mp.sku,
            name: mp.name,
            category: mp.category,
            unitCost: mp.unitCost,
            unitPrice: mp.unitPrice,
            shelfLifeDays: mp.shelfLifeDays,
            safetyStock: mp.safetyStock,
          ),
        )
        .toList(growable: false);

    return BranchCatalogOverview(
      storeId: store.id,
      storeName: store.name,
      assignedItems: assigned,
      availableMasterItems: available,
    );
  }

  BranchCatalogItem addMasterProductToBranch(
    int storeId,
    int masterProductId,
  ) {
    final master =
        _masterCatalog.where((m) => m.id == masterProductId).firstOrNull;
    if (master == null) {
      throw BranchForbiddenException(
        requestOptions:
            RequestOptions(path: '/admin/branches/$storeId/catalog'),
        detail: 'Master product #$masterProductId not found.',
      );
    }

    final branchList = _productsByStore.putIfAbsent(storeId, () => []);
    if (branchList.any((p) => p.sku.toUpperCase() == master.sku.toUpperCase())) {
      throw BranchForbiddenException(
        requestOptions:
            RequestOptions(path: '/admin/branches/$storeId/catalog'),
        detail: 'SKU ${master.sku} is already assigned to branch #$storeId.',
      );
    }

    final idInUse = branchList.any((p) => p.id == master.id);
    final newProduct = master.copyWith(
      id: idInUse ? _nextBranchProductId++ : master.id,
      currentStock: 0,
    );
    branchList.add(newProduct);

    return BranchCatalogItem(
      productId: newProduct.id,
      sku: newProduct.sku,
      name: newProduct.name,
      category: newProduct.category,
      unitCost: newProduct.unitCost,
      unitPrice: newProduct.unitPrice,
      shelfLifeDays: newProduct.shelfLifeDays,
      safetyStock: newProduct.safetyStock,
      currentStock: newProduct.currentStock,
    );
  }

  void removeProductFromBranch(int storeId, int productId) {
    final branchList = _productsByStore[storeId];
    if (branchList == null) return;
    branchList.removeWhere((p) => p.id == productId);
    final recs = _recommendationsByStore[storeId];
    if (recs != null) {
      _recommendationsByStore[storeId] =
          recs.where((r) => r.productId != productId).toList();
    }
  }

  // --- Phase 1 / Group 3: Multi-Tier Branch Group Messaging ---

  void resetMessaging() {
    _chatThreads.clear();
    _chatMessagesByThread.clear();
    _nextThreadId = 1;
    _nextMessageId = 1;
    _seedMessaging();
  }

  String _roleToCanonical(UserRole role) {
    switch (role) {
      case UserRole.systemAdmin:
        return 'admin';
      case UserRole.storeManager:
        return 'manager';
      case UserRole.inventoryAuditor:
        return 'auditor';
      case UserRole.inventoryClerk:
        return 'clerk';
    }
  }

  String _branchGroupKey(int storeId, ChatGroupTier tier) {
    if (tier == ChatGroupTier.managerAdmin) {
      return 'branch_${storeId}_admin_manager';
    }
    return 'branch_${storeId}_${tier.name}';
  }

  String _tierTitle(String storeName, ChatGroupTier tier) {
    switch (tier) {
      case ChatGroupTier.master:
        return '$storeName — Master Group';
      case ChatGroupTier.managerAdmin:
        return '$storeName — Manager & Admin';
      case ChatGroupTier.clerks:
        return '$storeName — Clerks Group';
      case ChatGroupTier.auditors:
        return '$storeName — Auditors Group';
    }
  }

  String _tierSubtitle(String? storeName, ChatGroupTier tier) {
    final label = storeName ?? 'Branch';
    switch (tier) {
      case ChatGroupTier.master:
        return '$label • Admin, Manager, Clerks & Auditors';
      case ChatGroupTier.managerAdmin:
        return '$label • Private: Store Manager & Enterprise Admin';
      case ChatGroupTier.clerks:
        return '$label • Store Manager & Clerks';
      case ChatGroupTier.auditors:
        return '$label • Store Manager & Auditors';
    }
  }

  bool _isUserEligibleForTier(
    MockUserAccount account,
    int storeId,
    ChatGroupTier tier,
  ) {
    switch (tier) {
      case ChatGroupTier.master:
        if (account.role == UserRole.systemAdmin) return true;
        return account.storeId == storeId ||
            account.assignedStores.contains(storeId);
      case ChatGroupTier.managerAdmin:
        if (account.role == UserRole.systemAdmin) return true;
        return account.role == UserRole.storeManager &&
            (account.storeId == storeId ||
                account.assignedStores.contains(storeId));
      case ChatGroupTier.clerks:
        return (account.role == UserRole.storeManager ||
                account.role == UserRole.inventoryClerk) &&
            (account.storeId == storeId ||
                account.assignedStores.contains(storeId));
      case ChatGroupTier.auditors:
        return (account.role == UserRole.storeManager ||
                account.role == UserRole.inventoryAuditor) &&
            (account.storeId == storeId ||
                account.assignedStores.contains(storeId));
    }
  }

  MockUserAccount _resolveChatActor({AppUser? user}) {
    final sessionUser = user ?? _currentUser;
    if (sessionUser == null) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/threads'),
        detail: 'Authentication required to access messages.',
      );
    }

    if (sessionUser.role != UserRole.systemAdmin &&
        sessionUser.effectiveAssignedStores.isEmpty) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/threads'),
        detail: 'User has no branch assignment.',
      );
    }

    final byId = _users.where((u) => u.id == sessionUser.id).firstOrNull;
    if (byId != null) return byId;

    if (sessionUser.role == UserRole.systemAdmin) {
      return _users.firstWhere((u) => u.role == UserRole.systemAdmin);
    }

    final primaryStore = sessionUser.effectiveAssignedStores.first;
    final byRoleAndStore = _users
        .where((u) => u.role == sessionUser.role && u.storeId == primaryStore)
        .firstOrNull;
    if (byRoleAndStore != null) return byRoleAndStore;

    return MockUserAccount(
      id: sessionUser.id,
      email: '${sessionUser.id.toLowerCase()}@zerowaste.com',
      password: '',
      name: sessionUser.name,
      role: sessionUser.role,
      storeId: primaryStore,
      assignedStores: sessionUser.effectiveAssignedStores,
    );
  }

  Map<ChatGroupTier, _MockChatThread> _ensureBranchGroupsForStore(
    int storeId,
    String storeName,
  ) {
    final now = DateTime.now();
    final created = <ChatGroupTier, _MockChatThread>{};

    for (final tier in [
      ChatGroupTier.master,
      ChatGroupTier.managerAdmin,
      ChatGroupTier.clerks,
      ChatGroupTier.auditors,
    ]) {
      final key = _branchGroupKey(storeId, tier);
      var existing =
          _chatThreads.where((t) => t.groupKey == key).firstOrNull;
      final eligibleIds = _users
          .where((u) => _isUserEligibleForTier(u, storeId, tier))
          .map((u) => u.id)
          .toSet();

      if (existing == null) {
        existing = _MockChatThread(
          id: _nextThreadId++,
          type: ChatThreadType.group,
          groupKey: key,
          groupTier: tier,
          title: _tierTitle(storeName, tier),
          storeId: storeId,
          participantIds: eligibleIds,
          updatedAt: now.subtract(const Duration(hours: 1)),
        );
        _chatThreads.add(existing);
        _chatMessagesByThread[existing.id] = [];
      } else {
        existing.participantIds
          ..clear()
          ..addAll(eligibleIds);
      }
      created[tier] = existing;
    }
    return created;
  }

  void _syncAllBranchGroupParticipants() {
    for (final store in _stores) {
      _ensureBranchGroupsForStore(store.id, store.name);
    }
  }

  void _seedMessaging() {
    for (final store in _stores) {
      _ensureBranchGroupsForStore(store.id, store.name);
    }
  }

  ChatThread _toPublicThread(_MockChatThread raw, MockUserAccount actor) {
    final msgs = _chatMessagesByThread[raw.id] ?? const <ChatMessage>[];
    final lastMsg = msgs.isEmpty ? null : msgs.last;
    final lastReadAt = raw.lastReadAtByUser[actor.id];
    final unread = msgs.where((m) {
      if (m.senderId == actor.id) return false;
      if (lastReadAt == null) return true;
      return m.createdAt.isAfter(lastReadAt);
    }).length;

    final storeName = raw.storeId != null
        ? _stores.where((s) => s.id == raw.storeId).firstOrNull?.name
        : null;

    final participants = raw.participantIds
        .map((pid) => _users.where((u) => u.id == pid).firstOrNull)
        .whereType<MockUserAccount>()
        .map(
          (u) => ChatParticipantSummary(
            userId: u.id,
            name: u.name,
            role: _roleToCanonical(u.role),
            storeId: u.storeId,
          ),
        )
        .toList(growable: false);

    return ChatThread(
      id: raw.id,
      type: raw.type,
      groupKey: raw.groupKey,
      groupTier: raw.groupTier,
      title: raw.title,
      subtitle: _tierSubtitle(storeName, raw.groupTier),
      storeId: raw.storeId,
      storeName: storeName,
      unreadCount: unread,
      lastMessage: lastMsg?.body,
      lastMessageSender: lastMsg?.senderName,
      lastMessageAt: lastMsg?.createdAt ?? raw.updatedAt,
      lastMessageIsCircular: lastMsg?.isCircular ?? false,
      participants: participants,
    );
  }

  _MockChatThread _requireAuthorizedThread(
    int threadId,
    MockUserAccount actor, {
    required String path,
  }) {
    final raw = _chatThreads.where((t) => t.id == threadId).firstOrNull;
    if (raw == null) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: path),
        detail: 'Conversation thread #$threadId not found.',
      );
    }

    if (raw.storeId == null ||
        !_isUserEligibleForTier(actor, raw.storeId!, raw.groupTier)) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: path),
        detail:
            'Access denied: your role or branch is not authorized for ${raw.title}.',
      );
    }

    if (actor.role != UserRole.systemAdmin && raw.storeId != null) {
      ensureStoreAccess(raw.storeId!, user: _currentUser, path: path);
    }

    raw.participantIds.add(actor.id);
    return raw;
  }

  List<ChatThread> getChatThreads({int? storeId, AppUser? user}) {
    final actor = _resolveChatActor(user: user);
    if (storeId != null && actor.role != UserRole.systemAdmin) {
      ensureStoreAccess(
        storeId,
        user: user ?? _currentUser,
        path: '/messages/threads',
      );
    }

    final seenKeys = <String>{};
    final visible = <_MockChatThread>[];
    for (final t in _chatThreads) {
      if (t.storeId == null) continue;
      if (storeId != null && t.storeId != storeId) continue;
      if (!_isUserEligibleForTier(actor, t.storeId!, t.groupTier)) continue;

      final dedupKey = t.groupKey ?? '${t.id}';
      if (seenKeys.contains(dedupKey)) continue;
      seenKeys.add(dedupKey);

      t.participantIds.add(actor.id);
      visible.add(t);
    }

    final list = visible.map((t) => _toPublicThread(t, actor)).toList();
    int tierOrder(ChatGroupTier tier) => switch (tier) {
          ChatGroupTier.master => 0,
          ChatGroupTier.managerAdmin => 1,
          ChatGroupTier.clerks => 2,
          ChatGroupTier.auditors => 3,
        };
    list.sort((a, b) {
      final storeCmp = (a.storeId ?? 0).compareTo(b.storeId ?? 0);
      if (storeCmp != 0) return storeCmp;
      return tierOrder(a.resolvedTier).compareTo(tierOrder(b.resolvedTier));
    });
    return list;
  }

  List<ChatMessage> getThreadMessages(int threadId, {AppUser? user}) {
    final actor = _resolveChatActor(user: user);
    final thread = _requireAuthorizedThread(
      threadId,
      actor,
      path: '/messages/$threadId',
    );
    final rawMsgs = _chatMessagesByThread[thread.id] ?? const <ChatMessage>[];
    if (rawMsgs.isNotEmpty) {
      final latest = rawMsgs.last.createdAt;
      final now = DateTime.now();
      thread.lastReadAtByUser[actor.id] = now.isAfter(latest) ? now : latest;
    } else {
      thread.lastReadAtByUser[actor.id] = DateTime.now();
    }
    return rawMsgs
        .map((m) => m.copyWith(isMine: m.senderId == actor.id))
        .toList(growable: false);
  }

  ChatMessage sendChatMessage(
    int threadId, {
    required String body,
    bool isCircular = false,
    AppUser? user,
  }) {
    final clean = body.trim();
    if (clean.isEmpty) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/$threadId/send'),
        detail: 'Message body cannot be empty.',
      );
    }

    final actor = _resolveChatActor(user: user);
    final thread = _requireAuthorizedThread(
      threadId,
      actor,
      path: '/messages/$threadId/send',
    );

    if (isCircular &&
        (actor.role != UserRole.systemAdmin ||
            thread.groupTier != ChatGroupTier.master)) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/$threadId/send'),
        detail: 'Only Enterprise Admin can post company broadcasts in Branch Master Groups.',
      );
    }

    final now = DateTime.now();
    final msg = ChatMessage(
      id: _nextMessageId++,
      threadId: thread.id,
      senderId: actor.id,
      senderName: actor.name,
      senderRole: _roleToCanonical(actor.role),
      body: clean,
      isCircular: isCircular,
      createdAt: now,
      isMine: true,
    );
    _chatMessagesByThread.putIfAbsent(thread.id, () => []).add(msg);
    thread.updatedAt = now;
    thread.lastReadAtByUser[actor.id] = now;
    return msg;
  }

  List<ChatMessage> postCircular({
    required String body,
    int? storeId,
    AppUser? user,
  }) {
    final clean = body.trim();
    if (clean.isEmpty) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/circular'),
        detail: 'Broadcast message body cannot be empty.',
      );
    }

    final actor = _resolveChatActor(user: user);
    if (actor.role != UserRole.systemAdmin) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/circular'),
        detail: 'Only Enterprise Admin can send company broadcasts.',
      );
    }

    final targetMasters = _chatThreads
        .where((t) =>
            t.groupTier == ChatGroupTier.master &&
            (storeId == null || t.storeId == storeId))
        .toList(growable: false);

    final now = DateTime.now();
    final created = <ChatMessage>[];
    for (final thread in targetMasters) {
      final msg = ChatMessage(
        id: _nextMessageId++,
        threadId: thread.id,
        senderId: actor.id,
        senderName: actor.name,
        senderRole: _roleToCanonical(actor.role),
        body: clean,
        isCircular: true,
        createdAt: now,
        isMine: true,
      );
      _chatMessagesByThread.putIfAbsent(thread.id, () => []).add(msg);
      thread.updatedAt = now;
      thread.lastReadAtByUser[actor.id] = now;
      created.add(msg);
    }
    return created;
  }

  void markThreadRead(int threadId, {AppUser? user}) {
    final actor = _resolveChatActor(user: user);
    final thread = _requireAuthorizedThread(
      threadId,
      actor,
      path: '/messages/$threadId/read',
    );
    final rawMsgs = _chatMessagesByThread[thread.id] ?? const <ChatMessage>[];
    final now = DateTime.now();
    thread.lastReadAtByUser[actor.id] =
        rawMsgs.isNotEmpty && rawMsgs.last.createdAt.isAfter(now)
            ? rawMsgs.last.createdAt
            : now;
  }

  /// Generates a realistic simulated group teammate reply in mock mode.
  ChatMessage? simulateIncomingReply(
    int threadId, {
    required String promptText,
    AppUser? user,
  }) {
    final actor = _resolveChatActor(user: user);
    final raw = _chatThreads.where((t) => t.id == threadId).firstOrNull;
    if (raw == null) return null;

    final peer = raw.participantIds
        .map((id) => _users.where((u) => u.id == id).firstOrNull)
        .whereType<MockUserAccount>()
        .where((u) => u.id != actor.id)
        .firstOrNull;
    if (peer == null) return null;

    final replyText = switch (peer.role) {
      UserRole.systemAdmin =>
        'Enterprise HQ received your update ("$promptText") — approved to proceed with branch prioritization.',
      UserRole.storeManager =>
        'Got it, thanks! Reviewing the branch dashboard now and coordinating floor follow-up.',
      UserRole.inventoryClerk =>
        'Understood — checking Dock A batches and shelf expiry tags right away.',
      UserRole.inventoryAuditor =>
        'Copy that — verifying the on-hand shelf quantities for this SKU now.',
    };

    final now = DateTime.now();
    final msg = ChatMessage(
      id: _nextMessageId++,
      threadId: raw.id,
      senderId: peer.id,
      senderName: peer.name,
      senderRole: _roleToCanonical(peer.role),
      body: replyText,
      isCircular: false,
      createdAt: now,
      isMine: false,
    );
    _chatMessagesByThread.putIfAbsent(raw.id, () => []).add(msg);
    raw.updatedAt = now;
    return msg;
  }
}

class _MockChatThread {
  _MockChatThread({
    required this.id,
    required this.type,
    required this.groupKey,
    required this.groupTier,
    required this.title,
    required this.storeId,
    required this.participantIds,
    required this.updatedAt,
  });

  final int id;
  final ChatThreadType type;
  final String? groupKey;
  final ChatGroupTier groupTier;
  final String title;
  final int? storeId;
  final Set<String> participantIds;
  DateTime updatedAt;
  final Map<String, DateTime> lastReadAtByUser = {};
}
