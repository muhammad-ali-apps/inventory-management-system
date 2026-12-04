import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory/database/compatibility_repository.dart';
import 'package:inventory/database/database_helper.dart';
import 'package:inventory/database/product_repository.dart';
import 'package:inventory/database/sale_repository.dart';
import 'package:inventory/models/cart_item_model.dart';
import 'package:inventory/models/compatibility_models.dart';
import 'package:inventory/models/product_model.dart';
import 'package:inventory/models/sale_model.dart';
import 'package:inventory/models/sale_return_model.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ims_step21_test_');
    final tempDbPath = p.join(tempDir.path, 'step21_isolated.db');
    await DatabaseHelper.configureForTesting(databasePath: tempDbPath);
  });

  tearDown(() async {
    await DatabaseHelper.closeAndResetForTesting();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Phase 2 Step 2.1 — Variant ID Preservation & Atomic Product Save', () {
    test(
      'Editing a product without changing its variants preserves all existing variant IDs',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();

        final productId = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Fast Charger 20W',
            category: 'Chargers & Adapters',
            buyingPrice: 600,
            sellingPrice: 1000,
            currentQuantity: 15,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: 'Black • USB-C',
              color: 'Black',
              connectorType: 'USB-C',
              sku: 'FC-BLK',
              stockQuantity: 10,
              priceAdjustment: 0,
            ),
            SellableProductVariant(
              variantLabel: 'White • USB-C',
              color: 'White',
              connectorType: 'USB-C',
              sku: 'FC-WHT',
              stockQuantity: 5,
              priceAdjustment: 50,
            ),
          ],
        );

        final initialVariants = await compatRepo.getVariantsForProduct(
          productId,
        );
        expect(initialVariants, hasLength(2));
        final blackId = initialVariants[0].id!;
        final whiteId = initialVariants[1].id!;

        // Edit product details only (name, prices, description) while passing
        // existing variants unchanged
        final loadedProduct = (await productRepo.getProductById(productId))!;
        loadedProduct.name = 'Fast Charger 20W Pro';
        loadedProduct.sellingPrice = 1150;
        loadedProduct.description = 'Updated description';

        await productRepo.saveProductWithDetails(
          product: loadedProduct,
          deviceModelIds: const [],
          variants: initialVariants,
        );

        final updatedProduct = (await productRepo.getProductById(productId))!;
        expect(updatedProduct.name, 'Fast Charger 20W Pro');
        expect(updatedProduct.sellingPrice, 1150);

        final afterVariants = await compatRepo.getVariantsForProduct(productId);
        expect(afterVariants, hasLength(2));
        expect(afterVariants[0].id, blackId);
        expect(afterVariants[1].id, whiteId);
        expect(afterVariants[0].variantLabel, 'Black • USB-C');
        expect(afterVariants[1].variantLabel, 'White • USB-C');
      },
    );

    test(
      'Updating an existing variant preserves its ID regardless of list order',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();

        final productId = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Braided Cable',
            category: 'USB Cables',
            buyingPrice: 200,
            sellingPrice: 400,
            currentQuantity: 12,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: '1m Black',
              color: 'Black',
              cableLength: '1m',
              stockQuantity: 7,
              priceAdjustment: 0,
            ),
            SellableProductVariant(
              variantLabel: '2m Red',
              color: 'Red',
              cableLength: '2m',
              stockQuantity: 5,
              priceAdjustment: 100,
            ),
          ],
        );

        final initial = await compatRepo.getVariantsForProduct(productId);
        final firstId = initial[0].id!;
        final secondId = initial[1].id!;

        // Submit variants in REVERSED order with modified attributes to verify
        // matching uses persisted primary key `id`, never list position
        final loaded = (await productRepo.getProductById(productId))!;
        await productRepo.saveProductWithDetails(
          product: loaded,
          deviceModelIds: const [],
          variants: [
            SellableProductVariant(
              id: secondId,
              productId: productId,
              variantLabel: '2m Crimson',
              color: 'Crimson',
              cableLength: '2m',
              stockQuantity: 8,
              priceAdjustment: 150,
            ),
            SellableProductVariant(
              id: firstId,
              productId: productId,
              variantLabel: '1m Matte Black',
              color: 'Matte Black',
              cableLength: '1m',
              stockQuantity: 9,
              priceAdjustment: 25,
            ),
          ],
        );

        final after = await compatRepo.getVariantsForProduct(productId);
        expect(after, hasLength(2));
        final byId = {for (final v in after) v.id!: v};
        expect(byId.keys.toSet(), {firstId, secondId});
        expect(byId[firstId]!.variantLabel, '1m Matte Black');
        expect(byId[firstId]!.stockQuantity, 9);
        expect(byId[firstId]!.priceAdjustment, 25);
        expect(byId[secondId]!.variantLabel, '2m Crimson');
        expect(byId[secondId]!.stockQuantity, 8);
        expect(byId[secondId]!.priceAdjustment, 150);
      },
    );

    test(
      'Adding a new variant creates a new ID without changing existing IDs',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();

        final productId = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Silicone Case',
            category: 'Mobile Covers',
            buyingPrice: 150,
            sellingPrice: 350,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: 'Black',
              color: 'Black',
              stockQuantity: 6,
            ),
            SellableProductVariant(
              variantLabel: 'Blue',
              color: 'Blue',
              stockQuantity: 4,
            ),
          ],
        );

        final initial = await compatRepo.getVariantsForProduct(productId);
        final blackId = initial[0].id!;
        final blueId = initial[1].id!;

        final loaded = (await productRepo.getProductById(productId))!;
        await productRepo.saveProductWithDetails(
          product: loaded,
          deviceModelIds: const [],
          variants: [
            ...initial,
            const SellableProductVariant(
              variantLabel: 'Green',
              color: 'Green',
              stockQuantity: 3,
              priceAdjustment: 30,
            ),
          ],
        );

        final after = await compatRepo.getVariantsForProduct(productId);
        expect(after, hasLength(3));
        expect(after[0].id, blackId);
        expect(after[1].id, blueId);
        final green = after.firstWhere((v) => v.variantLabel == 'Green');
        expect(green.id, isNotNull);
        expect(green.id, greaterThan(blueId));
      },
    );

    test(
      'Intentionally removing a variant removes only that variant and preserves remaining IDs',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();

        final productId = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Tempered Glass',
            category: 'Screen Protectors',
            buyingPrice: 80,
            sellingPrice: 250,
            currentQuantity: 15,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(variantLabel: 'Clear', stockQuantity: 5),
            SellableProductVariant(variantLabel: 'Matte', stockQuantity: 5),
            SellableProductVariant(variantLabel: 'Privacy', stockQuantity: 5),
          ],
        );

        final initial = await compatRepo.getVariantsForProduct(productId);
        final clearId = initial[0].id!;
        final matteId = initial[1].id!;
        final privacyId = initial[2].id!;

        // Remove only the middle variant ('Matte')
        final loaded = (await productRepo.getProductById(productId))!;
        await productRepo.saveProductWithDetails(
          product: loaded,
          deviceModelIds: const [],
          variants: [initial[0], initial[2]],
        );

        final after = await compatRepo.getVariantsForProduct(productId);
        expect(after, hasLength(2));
        expect(after.map((v) => v.id).toList(), [clearId, privacyId]);
        expect(after.any((v) => v.id == matteId), isFalse);
      },
    );

    test(
      'A failure during variant saving rolls back both the product update and all variant changes',
      () async {
        final db = await DatabaseHelper().database;
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final models = await compatRepo.getDeviceModels();
        final initialModelId = models.first.id!;
        final newModelId = models.last.id!;

        final productId = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Original Power Bank',
            category: 'Power Banks',
            buyingPrice: 1200,
            sellingPrice: 2000,
            currentQuantity: 10,
            deviceType: 'mobile',
          ),
          deviceModelIds: [initialModelId],
          variants: const [
            SellableProductVariant(
              variantLabel: '10000mAh Black',
              stockQuantity: 6,
            ),
            SellableProductVariant(
              variantLabel: '20000mAh White',
              stockQuantity: 4,
            ),
          ],
        );

        final initialVariants = await compatRepo.getVariantsForProduct(
          productId,
        );
        final v1Id = initialVariants[0].id!;
        final v2Id = initialVariants[1].id!;

        // 1. Trigger failure during variant insert after product & delete run
        await db.execute('''
          CREATE TRIGGER fail_variant_insert
          BEFORE INSERT ON product_variants
          BEGIN
            SELECT RAISE(ABORT, 'simulated_variant_insert_failure');
          END;
        ''');

        final edited = (await productRepo.getProductById(productId))!;
        edited.name = 'Mutated Name Should Roll Back';
        edited.sellingPrice = 9999;

        await expectLater(
          productRepo.saveProductWithDetails(
            product: edited,
            deviceModelIds: [newModelId],
            variants: [
              SellableProductVariant(
                id: v1Id,
                productId: productId,
                variantLabel: 'Modified V1 Should Roll Back',
                stockQuantity: 99,
              ),
              // v2 intentionally omitted (would be deleted) + new variant triggers failure
              const SellableProductVariant(
                variantLabel: 'Triggers Failure',
                stockQuantity: 1,
              ),
            ],
          ),
          throwsA(isA<DatabaseException>()),
        );

        await db.execute('DROP TRIGGER fail_variant_insert');

        // Verify product, compatibility, AND both variants rolled back cleanly
        final productAfter = (await productRepo.getProductById(productId))!;
        expect(productAfter.name, 'Original Power Bank');
        expect(productAfter.sellingPrice, 2000);

        final modelsAfter = await compatRepo.getModelsForProduct(productId);
        expect(modelsAfter.map((m) => m.id).toList(), [initialModelId]);

        final variantsAfter = await compatRepo.getVariantsForProduct(productId);
        expect(variantsAfter, hasLength(2));
        expect(variantsAfter[0].id, v1Id);
        expect(variantsAfter[0].variantLabel, '10000mAh Black');
        expect(variantsAfter[0].stockQuantity, 6);
        expect(variantsAfter[1].id, v2Id);
        expect(variantsAfter[1].variantLabel, '20000mAh White');
        expect(variantsAfter[1].stockQuantity, 4);

        // 2. Also verify unknown/cross-product variant ID rolls back product update
        edited.name = 'Invalid Variant ID Should Roll Back';
        await expectLater(
          productRepo.saveProductWithDetails(
            product: edited,
            deviceModelIds: [initialModelId],
            variants: const [
              SellableProductVariant(
                id: 999999,
                variantLabel: 'Cross-product bogus ID',
                stockQuantity: 1,
              ),
            ],
          ),
          throwsA(isA<StateError>()),
        );

        final productAfterInvalid =
            (await productRepo.getProductById(productId))!;
        expect(productAfterInvalid.name, 'Original Power Bank');
        final variantsAfterInvalid = await compatRepo.getVariantsForProduct(
          productId,
        );
        expect(variantsAfterInvalid.map((v) => v.id).toList(), [v1Id, v2Id]);
      },
    );

    test(
      'Existing sales and held-cart references remain valid after editing a product',
      () async {
        final productRepo = ProductRepository();
        final compatRepo = CompatibilityRepository();
        final saleRepo = SaleRepository();

        final productId = await productRepo.saveProductWithDetails(
          product: Product(
            name: 'Type-C Earphones',
            category: 'Earphones & Headphones',
            buyingPrice: 400,
            sellingPrice: 750,
            currentQuantity: 10,
          ),
          deviceModelIds: const [],
          variants: const [
            SellableProductVariant(
              variantLabel: 'Black',
              color: 'Black',
              stockQuantity: 10,
              priceAdjustment: 0,
            ),
          ],
        );

        final initialVariant =
            (await compatRepo.getVariantsForProduct(productId)).first;
        final originalVariantId = initialVariant.id!;

        // 1. Record a sale referencing originalVariantId
        final soldItem = CartItem(
          productId: productId,
          variantId: originalVariantId,
          variantLabel: initialVariant.variantLabel,
          productName: 'Type-C Earphones',
          unitPrice: 750,
          buyingPrice: 400,
          quantity: 2,
          maxStock: 10,
        );
        final saleId = await saleRepo.addSale(
          Sale(
            invoiceNo: 'INV-VAR-001',
            productId: productId,
            productName: 'Type-C Earphones',
            quantity: 2,
            unitPrice: 750,
            buyingPrice: 400,
            totalAmount: 1500,
            profit: 700,
            itemsJson: CartItem.encodeList([soldItem]),
          ),
        );

        // 2. Simulate a held POS cart item referencing originalVariantId
        final heldCartItem = CartItem(
          productId: productId,
          variantId: originalVariantId,
          variantLabel: 'Black',
          productName: 'Type-C Earphones',
          unitPrice: 750,
          buyingPrice: 400,
          quantity: 1,
          maxStock: 8,
        );

        // 3. Edit the product and update the variant's label & priceAdjustment
        final loadedProduct = (await productRepo.getProductById(productId))!;
        final currentVariant =
            (await compatRepo.getVariantsForProduct(productId)).first;
        expect(currentVariant.stockQuantity, 8);

        loadedProduct.name = 'Type-C HiFi Earphones';
        await productRepo.saveProductWithDetails(
          product: loadedProduct,
          deviceModelIds: const [],
          variants: [
            SellableProductVariant(
              id: currentVariant.id,
              productId: productId,
              variantLabel: 'Matte Black',
              color: 'Matte Black',
              stockQuantity: currentVariant.stockQuantity,
              priceAdjustment: 50,
            ),
          ],
        );

        // 4. Held POS cart lookup by variantId still resolves to the exact variant
        final liveVariants = await compatRepo.getVariantsForProduct(productId);
        final matchedForHeldCart = liveVariants.where(
          (v) => v.id == heldCartItem.variantId,
        );
        expect(matchedForHeldCart, hasLength(1));
        expect(matchedForHeldCart.first.id, originalVariantId);
        expect(matchedForHeldCart.first.variantLabel, 'Matte Black');
        expect(matchedForHeldCart.first.stockQuantity, 8);

        // 5. Returning the earlier sale successfully restocks the preserved variant row
        final storedSale = (await saleRepo.getAllSales()).firstWhere(
          (s) => s.id == saleId,
        );
        await saleRepo.addSaleReturn(
          SaleReturn(
            saleId: saleId,
            invoiceNo: 'INV-VAR-001',
            customerName: 'Walk-in Customer',
            totalRefund: 1500,
            itemsJson: storedSale.itemsJson,
          ),
          storedSale.cartItems,
        );

        final afterReturnVariant =
            (await compatRepo.getVariantsForProduct(productId)).first;
        final afterReturnProduct =
            (await productRepo.getProductById(productId))!;
        expect(afterReturnVariant.id, originalVariantId);
        expect(afterReturnVariant.stockQuantity, 10);
        expect(afterReturnProduct.currentQuantity, 10);
      },
    );
  });
}
