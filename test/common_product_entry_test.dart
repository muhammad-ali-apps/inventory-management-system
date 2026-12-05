import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory/database/database_helper.dart';
import 'package:inventory/database/product_repository.dart';
import 'package:inventory/models/product_model.dart';
import 'package:inventory/screens/add_product_screen.dart';
import 'package:inventory/screens/in_stocks_screen.dart';
import 'package:inventory/widgets/product_form_dialog.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ims_step22_test_');
    final tempDbPath = p.join(tempDir.path, 'step22_isolated.db');
    await DatabaseHelper.configureForTesting(databasePath: tempDbPath);
  });

  tearDown(() async {
    await DatabaseHelper.closeAndResetForTesting();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  void setDesktopViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() condition, {
    int maxAttempts = 60,
  }) async {
    for (int i = 0; i < maxAttempts; i++) {
      if (condition()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> waitForDialogReady(WidgetTester tester) async {
    await pumpUntil(
      tester,
      () =>
          find.byType(ProductFormDialog).evaluate().isNotEmpty &&
          find
              .descendant(
                of: find.byType(ProductFormDialog),
                matching: find.byType(TextFormField),
              )
              .evaluate()
              .isNotEmpty,
    );
    // Allow 150ms DialogRoute entrance animation and initial autofocus to settle.
    await tester.pump(const Duration(milliseconds: 250));
  }

  Future<void> closeDialogViaCancel(WidgetTester tester) async {
    final cancelButton = find.descendant(
      of: find.byType(ProductFormDialog),
      matching: find.text('Cancel'),
    );
    expect(cancelButton, findsOneWidget);
    await tester.tap(cancelButton);
    // Frame 1 initializes the DialogRoute reverse ticker; Frame 2 advances past
    // the 150ms exit transition; Frame 3 flushes the dismissed OverlayEntry.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(find.byType(ProductFormDialog), findsNothing);
  }

  Finder dialogTextFormFields() => find.descendant(
    of: find.byType(ProductFormDialog),
    matching: find.byType(TextFormField),
  );

  Finder dialogUnitDropdown() => find.descendant(
    of: find.byType(ProductFormDialog),
    matching: find.byType(DropdownButtonFormField<String>),
  );

  Future<void> selectCategory(WidgetTester tester, String categoryName) async {
    final categoryPicker = find.descendant(
      of: find.byType(ProductFormDialog),
      matching: find.text('Select category'),
    );
    expect(categoryPicker, findsOneWidget);
    await tester.ensureVisible(categoryPicker);
    await tester.pump();
    await tester.tap(categoryPicker);
    await tester.pump(const Duration(milliseconds: 200));

    final option = find.text(categoryName).last;
    await tester.ensureVisible(option);
    await tester.pump();
    await tester.tap(option);
    await tester.pump(const Duration(milliseconds: 200));
  }

  Future<void> createProductWithUnit({
    required WidgetTester tester,
    required String name,
    required String unit,
  }) async {
    setDesktopViewport(tester);
    final productRepo = ProductRepository();

    bool saved = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => ProductFormDialog.show(
                context,
                onSaved: () => saved = true,
              ),
              child: const Text('Open Form'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Open Form'));
    await waitForDialogReady(tester);

    final fields = dialogTextFormFields();
    await tester.enterText(fields.at(0), name);
    await selectCategory(tester, 'USB Cables');
    await tester.enterText(fields.at(1), '5');
    await tester.enterText(fields.at(3), '100');
    await tester.enterText(fields.at(4), '200');
    await tester.pump();

    final unitDropdown = dialogUnitDropdown();
    await tester.ensureVisible(unitDropdown);
    await tester.pump();
    await tester.tap(unitDropdown);
    // DropdownButtonFormField menu transition is 300ms.
    await tester.pump(const Duration(milliseconds: 350));

    final unitOption = find.text(unit).last;
    await tester.ensureVisible(unitOption);
    await tester.pump();
    await tester.tap(unitOption);
    await tester.pump(const Duration(milliseconds: 350));

    await tester.tap(find.text('Save Product'));
    await pumpUntil(
      tester,
      () => saved && find.byType(ProductFormDialog).evaluate().isEmpty,
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(saved, isTrue);
    expect(find.byType(ProductFormDialog), findsNothing);

    final products = await tester.runAsync(() => productRepo.getAllProducts());
    final created = products!.firstWhere((p) => p.name == name);
    expect(created.unit, unit);
  }

  group('Phase 2 Step 2.2 — Common Product Entry', () {
    testWidgets(
      'In-Stock empty-state Add Product opens ProductFormDialog instead of AddProductScreen',
      (tester) async {
        setDesktopViewport(tester);

        await tester.pumpWidget(const MaterialApp(home: InStocksScreen()));
        await pumpUntil(
          tester,
          () => find.text('No Products In Stock').evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.text('Add Product'), findsOneWidget);
        await tester.tap(find.text('Add Product'));
        await waitForDialogReady(tester);

        expect(find.byType(ProductFormDialog), findsOneWidget);
        expect(find.byType(AddProductScreen), findsNothing);

        await closeDialogViaCancel(tester);
      },
    );

    testWidgets(
      'In-Stock FAB opens ProductFormDialog, saves product atomically, and refreshes In-Stock list',
      (tester) async {
        final productRepo = ProductRepository();

        // Seed 1 existing in-stock product before mounting so the FAB is displayed
        await tester.runAsync(() async {
          await productRepo.addProduct(
            Product(
              name: 'Existing USB Hub',
              category: 'USB Hubs & Adapters',
              buyingPrice: 800,
              sellingPrice: 1200,
              currentQuantity: 4,
            ),
          );
        });

        setDesktopViewport(tester);
        await tester.pumpWidget(const MaterialApp(home: InStocksScreen()));
        await pumpUntil(
          tester,
          () => find.text('Existing USB Hub').evaluate().isNotEmpty,
        );
        // Allow Scaffold's FloatingActionButton entrance scale animation (200ms)
        // to settle before tapping the visible FAB.
        await tester.pump(const Duration(milliseconds: 300));

        final fab = find.byType(FloatingActionButton);
        expect(fab, findsOneWidget);
        await tester.tap(fab);
        await waitForDialogReady(tester);

        expect(find.byType(ProductFormDialog), findsOneWidget);
        expect(find.byType(AddProductScreen), findsNothing);

        // Fill Product Information + Stock & Pricing and save through the common
        // atomic saveProductWithDetails() path.
        final fields = dialogTextFormFields();
        await tester.enterText(fields.at(0), 'Braided Type-C Cable');
        await selectCategory(tester, 'USB Cables');
        await tester.enterText(fields.at(1), '12'); // Opening Stock
        await tester.enterText(fields.at(3), '200'); // Purchase Price
        await tester.enterText(fields.at(4), '450'); // Selling Price
        await tester.pump();

        await tester.tap(find.text('Save Product'));
        await pumpUntil(
          tester,
          () =>
              find.byType(ProductFormDialog).evaluate().isEmpty &&
              find.text('Braided Type-C Cable').evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(ProductFormDialog), findsNothing);
        expect(find.text('Braided Type-C Cable'), findsOneWidget);

        // Verify persisted SQLite record
        final savedProducts = await tester.runAsync(
          () => productRepo.getAllProducts(),
        );
        final created = savedProducts!.firstWhere(
          (p) => p.name == 'Braided Type-C Cable',
        );
        expect(created.currentQuantity, 12);
        expect(created.category, 'USB Cables');
        expect(created.buyingPrice, 200);
        expect(created.sellingPrice, 450);
      },
    );

    testWidgets(
      'Common dialog validation blocks negative stock and selling prices <= 0 in create mode',
      (tester) async {
        setDesktopViewport(tester);
        final productRepo = ProductRepository();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => ProductFormDialog.show(
                    context,
                    onSaved: () {},
                  ),
                  child: const Text('Open Create Form'),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.text('Open Create Form'));
        await waitForDialogReady(tester);

        final fields = dialogTextFormFields();
        await tester.enterText(fields.at(0), 'Invalid Stock Test');
        await selectCategory(tester, 'USB Cables');
        await tester.enterText(fields.at(1), '-5'); // digitsOnly strips '-'
        await tester.pump();
        final stockWidget = tester.widget<TextFormField>(fields.at(1));
        expect(stockWidget.controller!.text, '5');

        await tester.enterText(fields.at(1), ''); // empty stock invalid
        await tester.enterText(fields.at(3), '100'); // Purchase Price
        await tester.enterText(fields.at(4), '0'); // Selling Price <= 0
        await tester.pump();

        await tester.tap(find.text('Save Product'));
        await tester.pump();

        expect(find.text('Enter 0 or more'), findsOneWidget);
        expect(find.text('Enter valid price'), findsOneWidget);

        final countAfterCreateAttempt = await tester.runAsync(
          () => productRepo.getTotalProductsCount(),
        );
        expect(countAfterCreateAttempt, 0);

        await closeDialogViaCancel(tester);
      },
    );

    testWidgets(
      'Common dialog validation blocks saving legacy product with negative stock in edit mode',
      (tester) async {
        final productRepo = ProductRepository();

        final legacyId = await tester.runAsync(
          () => productRepo.addProduct(
            Product(
              name: 'Legacy Negative Stock Item',
              category: 'USB Cables',
              buyingPrice: 100,
              sellingPrice: 200,
              currentQuantity: -3,
            ),
          ),
        );
        final legacyProduct = await tester.runAsync(
          () => productRepo.getProductById(legacyId!),
        );

        setDesktopViewport(tester);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => ProductFormDialog.show(
                    context,
                    product: legacyProduct,
                    onSaved: () {},
                  ),
                  child: const Text('Open Edit Form'),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.text('Open Edit Form'));
        await waitForDialogReady(tester);

        await tester.tap(find.text('Save Product'));
        await tester.pump();
        expect(find.text('Enter 0 or more'), findsOneWidget);

        await closeDialogViaCancel(tester);
      },
    );

    testWidgets(
      'Kg unit is selectable in ProductFormDialog and persists correctly',
      (tester) async {
        await createProductWithUnit(
          tester: tester,
          name: 'Bulk Copper Wire',
          unit: 'Kg',
        );
      },
    );

    testWidgets(
      'Roll unit is selectable in ProductFormDialog and persists correctly',
      (tester) async {
        await createProductWithUnit(
          tester: tester,
          name: 'Heat Shrink Tape',
          unit: 'Roll',
        );
      },
    );

    testWidgets(
      'Existing custom units remain selected and persist unchanged when editing a product',
      (tester) async {
        final productRepo = ProductRepository();

        final productId = await tester.runAsync(
          () => productRepo.addProduct(
            Product(
              name: 'Bulk Screen Protectors',
              category: 'Screen Protectors',
              unit: 'Carton',
              buyingPrice: 1500,
              sellingPrice: 2500,
              currentQuantity: 8,
            ),
          ),
        );
        final existing = await tester.runAsync(
          () => productRepo.getProductById(productId!),
        );

        bool saved = false;
        setDesktopViewport(tester);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => ProductFormDialog.show(
                    context,
                    product: existing,
                    onSaved: () => saved = true,
                  ),
                  child: const Text('Edit Product'),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.text('Edit Product'));
        await waitForDialogReady(tester);

        // Verify custom unit 'Carton' is displayed and selected in dropdown
        // (not silently reset to 'Pcs')
        final unitDropdown = dialogUnitDropdown();
        await tester.ensureVisible(unitDropdown);
        await tester.pump();
        expect(
          find.descendant(of: unitDropdown, matching: find.text('Carton')),
          findsOneWidget,
        );

        // Scroll back to Product Name before editing, then save without touching unit
        final nameField = dialogTextFormFields().at(0);
        await tester.ensureVisible(nameField);
        await tester.pump();
        await tester.enterText(nameField, 'Bulk Screen Protectors Updated');
        await tester.pump();

        await tester.tap(find.text('Save Product'));
        await pumpUntil(
          tester,
          () => saved && find.byType(ProductFormDialog).evaluate().isEmpty,
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(saved, isTrue);
        expect(find.byType(ProductFormDialog), findsNothing);
        final reloaded = await tester.runAsync(
          () => productRepo.getProductById(productId!),
        );
        expect(reloaded!.name, 'Bulk Screen Protectors Updated');
        expect(reloaded.unit, 'Carton');
      },
    );

    test(
      'No active /add_product route or AddProductScreen caller remains in lib/',
      () {
        for (final relPath in const [
          'lib/main.dart',
          'lib/widgets/app_shell.dart',
          'lib/screens/in_stocks_screen.dart',
        ]) {
          final content = File(relPath).readAsStringSync();
          expect(
            content.contains('/add_product'),
            isFalse,
            reason: '$relPath must not reference /add_product',
          );
          expect(
            content.contains('add_product_screen.dart'),
            isFalse,
            reason: '$relPath must not import add_product_screen.dart',
          );
          expect(
            content.contains('AddProductScreen'),
            isFalse,
            reason: '$relPath must not reference AddProductScreen',
          );
        }

        final libDir = Directory('lib');
        final dartFiles = libDir
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'));

        for (final file in dartFiles) {
          final normalizedPath = file.path.replaceAll('\\', '/');
          if (normalizedPath.endsWith('lib/screens/add_product_screen.dart')) {
            continue;
          }
          final content = file.readAsStringSync();
          expect(
            content.contains('/add_product'),
            isFalse,
            reason: '$normalizedPath must not reference /add_product',
          );
          expect(
            content.contains('add_product_screen.dart'),
            isFalse,
            reason: '$normalizedPath must not import add_product_screen.dart',
          );
          expect(
            content.contains('AddProductScreen'),
            isFalse,
            reason: '$normalizedPath must not reference AddProductScreen',
          );
        }

        // Legacy file remains on disk untouched
        expect(File('lib/screens/add_product_screen.dart').existsSync(), isTrue);
      },
    );
  });
}
