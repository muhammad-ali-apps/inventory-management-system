import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory/database/customer_repository.dart';
import 'package:inventory/database/sale_repository.dart';
import 'package:inventory/models/cart_item_model.dart';
import 'package:inventory/models/customer_model.dart';
import 'package:inventory/models/sale_model.dart';
import 'package:inventory/models/sale_return_model.dart';
import 'package:inventory/screens/sales_screen.dart';
import 'package:sqflite/sqflite.dart';

class _FakeSaleRepository extends SaleRepository {
  List<Sale> sales;
  List<SaleReturn> returns;
  Map<int, SaleReturnSummary> summariesBySaleId;
  Completer<int>? addSaleReturnCompleter;

  double? lastRecordedPaymentAmount;
  String? lastRecordedPaymentMethod;
  SaleReturn? lastAddedReturn;
  double? lastBalanceDeduct;
  List<CartItem>? lastRestockedItems;
  int addSaleReturnCallCount = 0;

  _FakeSaleRepository({
    this.sales = const [],
    this.returns = const [],
    this.summariesBySaleId = const {},
    this.addSaleReturnCompleter,
  });

  @override
  Future<List<Sale>> getAllSales() async => sales;

  @override
  Future<List<SaleReturn>> getAllSaleReturns() async => returns;

  @override
  Future<SaleReturnSummary> getSaleReturnSummary(
    int saleId, {
    DatabaseExecutor? executor,
  }) async {
    final summary = summariesBySaleId[saleId];
    if (summary != null) return summary;
    throw StateError('No stub summary configured for sale $saleId');
  }

  @override
  Future<void> recordInvoicePayment({
    required Sale sale,
    required double amount,
    required String paymentMethod,
    String? notes,
  }) async {
    lastRecordedPaymentAmount = amount;
    lastRecordedPaymentMethod = paymentMethod;
  }

  @override
  Future<int> addSaleReturn(
    SaleReturn ret,
    List<CartItem> itemsToRestock, {
    double? customerBalanceDeduct,
    DatabaseExecutor? executor,
  }) async {
    addSaleReturnCallCount++;
    lastAddedReturn = ret;
    lastRestockedItems = itemsToRestock;
    lastBalanceDeduct = customerBalanceDeduct;
    if (addSaleReturnCompleter != null) {
      return addSaleReturnCompleter!.future;
    }
    return 101;
  }
}

class _FakeCustomerRepository extends CustomerRepository {
  final Map<int, Customer> customers;

  _FakeCustomerRepository({this.customers = const {}});

  @override
  Future<Customer?> getCustomerById(int id) async => customers[id];
}

void main() {
  final decimalFormatters = <TextInputFormatter>[
    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
  ];

  void setDesktopViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Sale makeSale({
    required int id,
    required List<CartItem> items,
    double discount = 0.0,
    double tax = 0.0,
    required double paidAmount,
    required double dueAmount,
    int? customerId,
    String? customerName,
    int isReturned = 0,
  }) {
    final subtotal = items.fold<double>(0.0, (s, i) => s + i.subtotal);
    final total = subtotal - discount + tax;
    final cogs = items.fold<double>(
      0.0,
      (s, i) => s + (i.buyingPrice * i.quantity),
    );
    final qty = items.fold<int>(0, (s, i) => s + i.quantity);
    return Sale(
      id: id,
      invoiceNo: 'INV-${id.toString().padLeft(5, '0')}',
      productId: items.first.productId,
      productName: items.first.displayName,
      quantity: qty,
      unitPrice: items.first.unitPrice,
      buyingPrice: items.first.buyingPrice,
      subtotal: subtotal,
      discount: discount,
      tax: tax,
      totalAmount: total,
      profit: (subtotal - discount) - cogs,
      paidAmount: paidAmount,
      dueAmount: dueAmount,
      paymentStatus: dueAmount <= 0
          ? 'Paid'
          : (paidAmount > 0 ? 'Partial' : 'Unpaid'),
      paymentMethod: 'Cash',
      customerId: customerId,
      customerName: customerName,
      saleDate: DateTime(2026, 6, 15, 10, 0),
      isReturned: isReturned,
      itemsJson: CartItem.encodeList(items),
    );
  }

  group('Phase B.2 — RecordInvoicePaymentDialog', () {
    testWidgets(
      'prefills min(D_rem, liveCustomerBalance), rejects excess, and submits valid amount',
      (tester) async {
        setDesktopViewport(tester);
        final item = CartItem(
          productId: 1,
          productName: 'Earbuds',
          unitPrice: 1000,
          buyingPrice: 600,
          quantity: 2,
          maxStock: 10,
        );
        final sale = makeSale(
          id: 1,
          items: [item],
          paidAmount: 500,
          dueAmount: 1500,
          customerId: 10,
          customerName: 'Bilal',
        );
        // Prior partial return deducted 500 -> D_rem = 1000, but live balance = 700
        const summary = SaleReturnSummary(
          saleId: 1,
          remainingQtyByKey: {'1:0': 1},
          remainingRefundableAmount: 1500,
          remainingAttributableDue: 1000,
          remainingPaidRefundable: 500,
          isFullyReturned: false,
          priorRefundedTotal: 0,
          priorBalanceDeducted: 500,
        );
        final repo = _FakeSaleRepository();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RecordInvoicePaymentDialog(
                sale: sale,
                summary: summary,
                liveCustomerBalance: 700,
                dialogWidth: 420,
                decimalInputFormatters: decimalFormatters,
                saleRepo: repo,
              ),
            ),
          ),
        );

        final amountField = find.byKey(
          const Key('record_payment_amount_field'),
        );
        expect(amountField, findsOneWidget);
        final tf = tester.widget<TextField>(amountField);
        expect(tf.controller?.text, '700');

        // Enter excess amount (> 700)
        await tester.enterText(amountField, '850');
        await tester.tap(
          find.byKey(const Key('record_payment_submit_button')),
        );
        await tester.pump();
        expect(find.textContaining('cannot exceed'), findsOneWidget);
        expect(repo.lastRecordedPaymentAmount, isNull);

        // Enter valid amount (<= 700)
        await tester.enterText(amountField, '600');
        await tester.tap(
          find.byKey(const Key('record_payment_submit_button')),
        );
        await tester.pumpAndSettle();
        expect(repo.lastRecordedPaymentAmount, closeTo(600.0, 1e-6));
      },
    );

    testWidgets(
      'blocks submission with explicit warning on legacy unknown balance deduction',
      (tester) async {
        setDesktopViewport(tester);
        final item = CartItem(
          productId: 1,
          productName: 'Cable',
          unitPrice: 500,
          buyingPrice: 300,
          quantity: 2,
          maxStock: 10,
        );
        final sale = makeSale(
          id: 2,
          items: [item],
          paidAmount: 200,
          dueAmount: 800,
          customerId: 11,
          customerName: 'Legacy User',
        );
        const summary = SaleReturnSummary(
          saleId: 2,
          remainingQtyByKey: {'1:0': 1},
          remainingRefundableAmount: 800,
          remainingAttributableDue: 800,
          remainingPaidRefundable: 200,
          isFullyReturned: false,
          priorRefundedTotal: 200,
          priorBalanceDeducted: 0,
          hasUnknownLegacyBalanceDeduction: true,
        );
        final repo = _FakeSaleRepository();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RecordInvoicePaymentDialog(
                sale: sale,
                summary: summary,
                liveCustomerBalance: 800,
                dialogWidth: 420,
                decimalInputFormatters: decimalFormatters,
                saleRepo: repo,
              ),
            ),
          ),
        );

        expect(
          find.textContaining('Automatic invoice payment is blocked'),
          findsOneWidget,
        );
        final saveBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('record_payment_submit_button')),
        );
        expect(saveBtn.onPressed, isNull);
      },
    );

    testWidgets(
      'L1: allows eligible invoice payment for legacy walk-in invoice with positive dueAmount while preserving legacy NULL block',
      (tester) async {
        setDesktopViewport(tester);
        final item = CartItem(
          productId: 3,
          productName: 'Power Bank',
          unitPrice: 1000,
          buyingPrice: 600,
          quantity: 1,
          maxStock: 10,
        );
        final walkInDueSale = makeSale(
          id: 99,
          items: [item],
          paidAmount: 600,
          dueAmount: 400,
          customerId: null,
          customerName: null,
        );
        // SaleRepository.getSaleReturnSummary returns remainingAttributableDue = 0
        // for walk-in sales (customerId == null) because customer balance deductions
        // are disallowed on walk-in sales.
        const walkInSummary = SaleReturnSummary(
          saleId: 99,
          remainingQtyByKey: {'3:0': 1},
          remainingRefundableAmount: 1000,
          remainingAttributableDue: 0.0,
          remainingPaidRefundable: 600,
          isFullyReturned: false,
          priorRefundedTotal: 0,
          priorBalanceDeducted: 0,
        );
        final repo = _FakeSaleRepository(
          sales: [walkInDueSale],
          summariesBySaleId: {99: walkInSummary},
        );

        // End-to-end through SalesScreen: tap invoice row -> Record Payment -> submit
        await tester.pumpWidget(
          MaterialApp(
            home: SalesScreen(
              saleRepository: repo,
              customerRepository: _FakeCustomerRepository(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('INV-00099'));
        await tester.pumpAndSettle();

        expect(find.text('Record Payment'), findsOneWidget);
        await tester.tap(find.text('Record Payment'));
        await tester.pumpAndSettle();

        final amountField = find.byKey(
          const Key('record_payment_amount_field'),
        );
        expect(amountField, findsOneWidget);
        expect(tester.widget<TextField>(amountField).controller?.text, '400');

        // Rejects excess above actual remaining invoice due (450 > 400)
        await tester.enterText(amountField, '450');
        await tester.tap(
          find.byKey(const Key('record_payment_submit_button')),
        );
        await tester.pump();
        expect(find.textContaining('cannot exceed'), findsOneWidget);
        expect(repo.lastRecordedPaymentAmount, isNull);

        // Accepts valid payment against actual remaining invoice due (300 <= 400)
        await tester.enterText(amountField, '300');
        await tester.tap(
          find.byKey(const Key('record_payment_submit_button')),
        );
        await tester.pumpAndSettle();
        expect(repo.lastRecordedPaymentAmount, closeTo(300.0, 1e-6));

        // Legacy NULL return on walk-in due invoice still blocks automatic payment
        const legacyWalkInSummary = SaleReturnSummary(
          saleId: 99,
          remainingQtyByKey: {'3:0': 1},
          remainingRefundableAmount: 1000,
          remainingAttributableDue: 0.0,
          remainingPaidRefundable: 600,
          isFullyReturned: false,
          priorRefundedTotal: 0,
          priorBalanceDeducted: 0,
          hasUnknownLegacyBalanceDeduction: true,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RecordInvoicePaymentDialog(
                sale: walkInDueSale,
                summary: legacyWalkInSummary,
                liveCustomerBalance: null,
                dialogWidth: 420,
                decimalInputFormatters: decimalFormatters,
                saleRepo: repo,
              ),
            ),
          ),
        );
        expect(
          find.textContaining('Automatic invoice payment is blocked'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<ElevatedButton>(
                find.byKey(const Key('record_payment_submit_button')),
              )
              .onPressed,
          isNull,
        );
      },
    );
  });

  group('Phase B.2 — SaleReturnDialog (Two Inputs & Ceilings)', () {
    testWidgets(
      'auto-suggests due deduction first then cash refund, enforces P_rem / D_rem / live balance / V_rem ceilings independently and combined',
      (tester) async {
        setDesktopViewport(tester);
        final item = CartItem(
          productId: 5,
          productName: 'Laptop Hub',
          unitPrice: 1000,
          buyingPrice: 600,
          quantity: 2,
          maxStock: 10,
        );
        // Subtotal 2000, Discount 200 -> Total 1800; Paid 800, Due 1000
        // Live customer balance = 600 (caps balance deduction below D_rem = 1000)
        final sale = makeSale(
          id: 10,
          items: [item],
          discount: 200,
          paidAmount: 800,
          dueAmount: 1000,
          customerId: 20,
          customerName: 'Usman',
        );
        const summary = SaleReturnSummary(
          saleId: 10,
          remainingQtyByKey: {'5:0': 2},
          remainingRefundableAmount: 1800, // V_rem
          remainingAttributableDue: 1000, // D_rem
          remainingPaidRefundable: 800, // P_rem
          isFullyReturned: false,
          priorRefundedTotal: 0,
          priorBalanceDeducted: 0,
        );
        final repo = _FakeSaleRepository();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SaleReturnDialog(
                sale: sale,
                summary: summary,
                liveCustomerBalance: 600,
                returnableItems: [(item: item, remainingQty: 2)],
                dialogWidth: 500,
                decimalInputFormatters: decimalFormatters,
                saleRepo: repo,
              ),
            ),
          ),
        );

        final cashField = find.byKey(
          const Key('sale_return_cash_refund_field'),
        );
        final deductField = find.byKey(
          const Key('sale_return_balance_deduct_field'),
        );
        expect(cashField, findsOneWidget);
        expect(deductField, findsOneWidget);

        // Full remaining return (2 units, value 1800):
        // Max balance deduct = min(D_rem=1000, live=600) = 600 (due-first!)
        // Remaining cash refund = min(1800 - 600, P_rem=800) = 800
        expect(tester.widget<TextField>(deductField).controller?.text, '600');
        expect(tester.widget<TextField>(cashField).controller?.text, '800');

        // Exceeding P_rem (850 > 800) must be rejected
        await tester.enterText(cashField, '850');
        await tester.tap(find.byKey(const Key('sale_return_confirm_button')));
        await tester.pump();
        expect(find.textContaining('P_rem'), findsWidgets);
        expect(repo.lastAddedReturn, isNull);

        // Exceeding live customer balance (650 > 600) must be rejected
        await tester.enterText(cashField, '500');
        await tester.enterText(deductField, '650');
        await tester.tap(find.byKey(const Key('sale_return_confirm_button')));
        await tester.pump();
        expect(find.textContaining('live customer balance'), findsWidgets);
        expect(repo.lastAddedReturn, isNull);

        // Valid split (cash 400 + balance deduct 500 = 900 <= V_rem 1800) succeeds
        await tester.enterText(cashField, '400');
        await tester.enterText(deductField, '500');
        await tester.tap(find.byKey(const Key('sale_return_confirm_button')));
        await tester.pumpAndSettle();

        expect(repo.lastAddedReturn, isNotNull);
        expect(repo.lastAddedReturn!.totalRefund, closeTo(400.0, 1e-6));
        expect(repo.lastBalanceDeduct, closeTo(500.0, 1e-6));
      },
    );

    testWidgets(
      'locks balance deduction to 0 on legacy unknown deduction while permitting cash refund up to P_rem',
      (tester) async {
        setDesktopViewport(tester);
        final item = CartItem(
          productId: 6,
          productName: 'Adapter',
          unitPrice: 500,
          buyingPrice: 300,
          quantity: 2,
          maxStock: 10,
        );
        final sale = makeSale(
          id: 11,
          items: [item],
          paidAmount: 400,
          dueAmount: 600,
          customerId: 21,
          customerName: 'Legacy Buyer',
        );
        const summary = SaleReturnSummary(
          saleId: 11,
          remainingQtyByKey: {'6:0': 1},
          remainingRefundableAmount: 700,
          remainingAttributableDue: 600,
          remainingPaidRefundable: 400,
          isFullyReturned: false,
          priorRefundedTotal: 0,
          priorBalanceDeducted: 0,
          hasUnknownLegacyBalanceDeduction: true,
        );
        final repo = _FakeSaleRepository();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SaleReturnDialog(
                sale: sale,
                summary: summary,
                liveCustomerBalance: 600,
                returnableItems: [(item: item, remainingQty: 1)],
                dialogWidth: 500,
                decimalInputFormatters: decimalFormatters,
                saleRepo: repo,
              ),
            ),
          ),
        );

        final deductField = tester.widget<TextField>(
          find.byKey(const Key('sale_return_balance_deduct_field')),
        );
        expect(deductField.enabled, isFalse);
        expect(deductField.controller?.text, '0');
        expect(find.textContaining('Legacy return detected'), findsOneWidget);

        // Cash refund up to P_rem (400) remains enabled and submittable
        final cashField = tester.widget<TextField>(
          find.byKey(const Key('sale_return_cash_refund_field')),
        );
        expect(cashField.enabled, isTrue);
        expect(cashField.controller?.text, '400');

        await tester.tap(find.byKey(const Key('sale_return_confirm_button')));
        await tester.pumpAndSettle();

        expect(repo.lastAddedReturn, isNotNull);
        expect(repo.lastAddedReturn!.totalRefund, closeTo(400.0, 1e-6));
        expect(repo.lastBalanceDeduct, 0.0);
      },
    );

    testWidgets(
      'enforces combined V_rem limit even when individual P_rem and D_rem ceilings are higher',
      (tester) async {
        setDesktopViewport(tester);
        final item = CartItem(
          productId: 7,
          productName: 'Keyboard',
          unitPrice: 1000,
          buyingPrice: 600,
          quantity: 1,
          maxStock: 10,
        );
        final sale = makeSale(
          id: 12,
          items: [item],
          paidAmount: 600,
          dueAmount: 400,
          customerId: 22,
          customerName: 'Zain',
        );
        // Suppose V_rem = 500, P_rem = 400, D_rem = 400, liveBalance = 400
        // Entering cash=300 + deduct=300 = 600 > V_rem (500) must be rejected!
        const summary = SaleReturnSummary(
          saleId: 12,
          remainingQtyByKey: {'7:0': 1},
          remainingRefundableAmount: 500,
          remainingAttributableDue: 400,
          remainingPaidRefundable: 400,
          isFullyReturned: false,
          priorRefundedTotal: 200,
          priorBalanceDeducted: 300,
        );
        final repo = _FakeSaleRepository();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SaleReturnDialog(
                sale: sale,
                summary: summary,
                liveCustomerBalance: 400,
                returnableItems: [(item: item, remainingQty: 1)],
                dialogWidth: 500,
                decimalInputFormatters: decimalFormatters,
                saleRepo: repo,
              ),
            ),
          ),
        );

        await tester.enterText(
          find.byKey(const Key('sale_return_cash_refund_field')),
          '300',
        );
        await tester.enterText(
          find.byKey(const Key('sale_return_balance_deduct_field')),
          '300',
        );
        await tester.tap(find.byKey(const Key('sale_return_confirm_button')));
        await tester.pump();

        expect(find.textContaining('V_rem'), findsWidgets);
        expect(repo.lastAddedReturn, isNull);
      },
    );

    testWidgets(
      'L1: keeps customer balance deduction disabled on walk-in invoice even when dueAmount > 0',
      (tester) async {
        setDesktopViewport(tester);
        final item = CartItem(
          productId: 8,
          productName: 'Tripod',
          unitPrice: 1000,
          buyingPrice: 600,
          quantity: 1,
          maxStock: 10,
        );
        final walkInDueSale = makeSale(
          id: 13,
          items: [item],
          paidAmount: 600,
          dueAmount: 400,
          customerId: null,
          customerName: null,
        );
        const summary = SaleReturnSummary(
          saleId: 13,
          remainingQtyByKey: {'8:0': 1},
          remainingRefundableAmount: 1000,
          remainingAttributableDue: 0.0,
          remainingPaidRefundable: 600,
          isFullyReturned: false,
          priorRefundedTotal: 0,
          priorBalanceDeducted: 0,
        );
        final repo = _FakeSaleRepository();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SaleReturnDialog(
                sale: walkInDueSale,
                summary: summary,
                liveCustomerBalance: null,
                returnableItems: [(item: item, remainingQty: 1)],
                dialogWidth: 500,
                decimalInputFormatters: decimalFormatters,
                saleRepo: repo,
              ),
            ),
          ),
        );

        final deductField = tester.widget<TextField>(
          find.byKey(const Key('sale_return_balance_deduct_field')),
        );
        expect(deductField.enabled, isFalse);
        expect(deductField.controller?.text, '0');

        final cashField = tester.widget<TextField>(
          find.byKey(const Key('sale_return_cash_refund_field')),
        );
        expect(cashField.enabled, isTrue);
        expect(cashField.controller?.text, '600');

        await tester.tap(find.byKey(const Key('sale_return_confirm_button')));
        await tester.pumpAndSettle();

        expect(repo.addSaleReturnCallCount, 1);
        expect(repo.lastAddedReturn?.totalRefund, closeTo(600.0, 1e-6));
        expect(repo.lastBalanceDeduct, 0.0);
      },
    );

    testWidgets(
      'L2: guards against duplicate submission while addSaleReturn is in flight',
      (tester) async {
        setDesktopViewport(tester);
        final item = CartItem(
          productId: 9,
          productName: 'Mouse',
          unitPrice: 800,
          buyingPrice: 400,
          quantity: 1,
          maxStock: 10,
        );
        final sale = makeSale(
          id: 14,
          items: [item],
          paidAmount: 800,
          dueAmount: 0,
        );
        const summary = SaleReturnSummary(
          saleId: 14,
          remainingQtyByKey: {'9:0': 1},
          remainingRefundableAmount: 800,
          remainingAttributableDue: 0,
          remainingPaidRefundable: 800,
          isFullyReturned: false,
          priorRefundedTotal: 0,
          priorBalanceDeducted: 0,
        );
        final completer = Completer<int>();
        final repo = _FakeSaleRepository(addSaleReturnCompleter: completer);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SaleReturnDialog(
                sale: sale,
                summary: summary,
                liveCustomerBalance: null,
                returnableItems: [(item: item, remainingQty: 1)],
                dialogWidth: 500,
                decimalInputFormatters: decimalFormatters,
                saleRepo: repo,
              ),
            ),
          ),
        );

        final confirmFinder = find.byKey(
          const Key('sale_return_confirm_button'),
        );
        // Trigger two rapid taps before a frame rebuilds the disabled button.
        await tester.tap(confirmFinder);
        await tester.tap(confirmFinder);
        await tester.pump();

        expect(repo.addSaleReturnCallCount, 1);
        expect(
          tester.widget<ElevatedButton>(confirmFinder).onPressed,
          isNull,
        );

        completer.complete(101);
        await tester.pumpAndSettle();

        expect(repo.addSaleReturnCallCount, 1);
      },
    );
  });

  group('Phase B.2 — SalesScreen KPIs & Incomplete Accounting Banner', () {
    testWidgets(
      'displays Incomplete headline, amber warning banner, and verified-basis subtitle when legacy NULL return exists',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final item = CartItem(
          productId: 1,
          productName: 'SSD 512GB',
          unitPrice: 2000,
          buyingPrice: 1200,
          quantity: 2,
          maxStock: 10,
        );
        final legacySale = makeSale(
          id: 1,
          items: [item],
          paidAmount: 2000,
          dueAmount: 2000,
          customerId: 10,
          customerName: 'Legacy Cust',
        );
        final cleanSale = makeSale(
          id: 2,
          items: [item.copyWith(quantity: 1)],
          paidAmount: 2000,
          dueAmount: 0,
        );
        final legacyRet = SaleReturn(
          id: 1,
          saleId: 1,
          invoiceNo: 'INV-00001',
          customerName: 'Legacy Cust',
          totalRefund: 500,
          balanceDeducted: null, // legacy unknown
          returnedCogs: 1200,
          returnDate: DateTime(2026, 6, 15, 11, 0),
          itemsJson: CartItem.encodeList([item.copyWith(quantity: 1)]),
        );

        final fakeSaleRepo = _FakeSaleRepository(
          sales: [legacySale, cleanSale],
          returns: [legacyRet],
        );
        final fakeCustomerRepo = _FakeCustomerRepository(
          customers: {
            10: Customer(id: 10, name: 'Legacy Cust', outstandingBalance: 1500),
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            home: SalesScreen(
              saleRepository: fakeSaleRepo,
              customerRepository: fakeCustomerRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Net Sales (Pre-Tax)'), findsOneWidget);
        expect(find.text('Gross Profit'), findsOneWidget);
        expect(find.text('Incomplete'), findsWidgets);
        expect(
          find.textContaining('Verified basis: Rs 2,000 (1 incomplete record)'),
          findsOneWidget,
        );
        expect(
          find.textContaining('1 legacy return with unknown balance deduction'),
          findsOneWidget,
        );
        expect(find.text('Partial Return'), findsOneWidget);
      },
    );
  });
}
