import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/sale_model.dart';
import '../screens/invoice_preview_screen.dart';
import 'shop_profile_service.dart';

class InvoiceService {
  static final InvoiceService _instance = InvoiceService._internal();
  factory InvoiceService() => _instance;
  InvoiceService._internal();

  /// Formats date and time
  static String formatDateTime(DateTime dateTime) {
    return DateFormat('dd MMM yyyy, hh:mm a').format(dateTime);
  }

  /// Generates invoice number based on sale ID or timestamp
  static String getInvoiceNumber(Sale sale) {
    if (sale.invoiceNo != null && sale.invoiceNo!.isNotEmpty) {
      return sale.invoiceNo!;
    }
    if (sale.id != null) {
      return 'INV-${sale.id.toString().padLeft(5, '0')}';
    }
    return 'INV-${DateFormat('yyMMdd').format(sale.saleDate)}-${(sale.saleDate.millisecond).toString().padLeft(3, '0')}';
  }

  /// Generates the PDF document for a sale (supports both single product and multi-item POS cart)
  Future<Uint8List> generateInvoicePdf(Sale sale) async {
    final pdf = pw.Document();

    final profile = ShopProfileService();
    final shopName = profile.shopName;
    final shopTagline = profile.shopTagline.isNotEmpty
        ? profile.shopTagline
        : 'Retail & Inventory Management System';
    final shopAddress = profile.shopAddress;
    final shopPhone = profile.shopPhone;
    final logoBytes = profile.logoBytes;
    final initials = profile.initials;

    final invoiceNum = getInvoiceNumber(sale);
    final dateStr = formatDateTime(sale.saleDate);
    final customerName = (sale.customerName?.trim().isNotEmpty ?? false)
        ? sale.customerName!.trim()
        : 'Walk-in Customer';
    final customerPhone = (sale.customerPhone?.trim().isNotEmpty ?? false)
        ? sale.customerPhone!.trim()
        : 'N/A';
    final customerAddress = (sale.customerAddress?.trim().isNotEmpty ?? false)
        ? sale.customerAddress!.trim()
        : 'N/A';

    final primaryColor = PdfColor.fromHex('#2563EB');
    final darkNavy = PdfColor.fromHex('#0B1728');
    final slateGray = PdfColor.fromHex('#475569');
    final lightBg = PdfColor.fromHex('#F8FAFC');
    final borderColor = PdfColor.fromHex('#E2E8F0');
    final emeraldGreen = PdfColor.fromHex('#10B981');
    final amberOrange = PdfColor.fromHex('#F59E0B');
    final roseRed = PdfColor.fromHex('#EF4444');

    final items = sale.cartItems;
    final hasMultiItems = items.isNotEmpty;
    final totalUnits = hasMultiItems
        ? items.fold<int>(0, (sum, i) => sum + i.quantity)
        : sale.quantity;

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Top Brand Header Banner
              pw.Container(
                padding: const pw.EdgeInsets.all(16),
                decoration: pw.BoxDecoration(
                  color: lightBg,
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(color: borderColor),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Row(
                          children: [
                            if (logoBytes != null && logoBytes.isNotEmpty)
                              pw.Container(
                                width: 42,
                                height: 42,
                                decoration: pw.BoxDecoration(
                                  borderRadius: pw.BorderRadius.circular(8),
                                  border: pw.Border.all(
                                    color: borderColor,
                                    width: 1,
                                  ),
                                ),
                                child: pw.ClipRRect(
                                  horizontalRadius: 8,
                                  verticalRadius: 8,
                                  child: pw.Image(
                                    pw.MemoryImage(logoBytes),
                                    fit: pw.BoxFit.contain,
                                  ),
                                ),
                              )
                            else
                              pw.Container(
                                width: 38,
                                height: 38,
                                decoration: pw.BoxDecoration(
                                  color: primaryColor,
                                  borderRadius: pw.BorderRadius.circular(8),
                                ),
                                child: pw.Center(
                                  child: pw.Text(
                                    initials,
                                    style: pw.TextStyle(
                                      color: PdfColors.white,
                                      fontSize: 16,
                                      fontWeight: pw.FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            pw.SizedBox(width: 12),
                            pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                pw.Text(
                                  shopName.toUpperCase(),
                                  style: pw.TextStyle(
                                    color: darkNavy,
                                    fontSize: 18,
                                    fontWeight: pw.FontWeight.bold,
                                    letterSpacing: 1.1,
                                  ),
                                ),
                                pw.Text(
                                  shopTagline,
                                  style: pw.TextStyle(
                                    color: slateGray,
                                    fontSize: 9,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        pw.SizedBox(height: 10),
                        pw.Text(
                          shopAddress,
                          style: pw.TextStyle(color: slateGray, fontSize: 9),
                        ),
                        pw.Text(
                          'Phone / WhatsApp: $shopPhone',
                          style: pw.TextStyle(color: slateGray, fontSize: 9),
                        ),
                      ],
                    ),

                    // Invoice Tag & Meta
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: pw.BoxDecoration(
                            color: primaryColor,
                            borderRadius: pw.BorderRadius.circular(6),
                          ),
                          child: pw.Text(
                            'SALES INVOICE',
                            style: pw.TextStyle(
                              color: PdfColors.white,
                              fontSize: 12,
                              fontWeight: pw.FontWeight.bold,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                        pw.SizedBox(height: 8),
                        pw.Text(
                          invoiceNum,
                          style: pw.TextStyle(
                            color: darkNavy,
                            fontSize: 14,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Date: $dateStr',
                          style: pw.TextStyle(color: slateGray, fontSize: 9),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: pw.BoxDecoration(
                            color: sale.dueAmount <= 0
                                ? emeraldGreen
                                : (sale.paidAmount > 0
                                      ? amberOrange
                                      : roseRed),
                            borderRadius: pw.BorderRadius.circular(4),
                          ),
                          child: pw.Text(
                            sale.dueAmount <= 0
                                ? 'PAID - ${(sale.paymentMethod == 'Bank' ? 'BANK TRANSFER' : sale.paymentMethod.toUpperCase())}'
                                : (sale.paidAmount > 0
                                      ? 'PARTIALLY PAID (DUE: Rs ${sale.dueAmount.toStringAsFixed(0)})'
                                      : 'UNPAID (DUE: Rs ${sale.dueAmount.toStringAsFixed(0)})'),
                            style: pw.TextStyle(
                              color: PdfColors.white,
                              fontSize: 8,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 16),

              // Customer Details & Bill Info Row
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Container(
                      padding: const pw.EdgeInsets.all(12),
                      decoration: pw.BoxDecoration(
                        color: lightBg,
                        borderRadius: pw.BorderRadius.circular(8),
                        border: pw.Border.all(color: borderColor),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            'CUSTOMER DETAILS',
                            style: pw.TextStyle(
                              color: primaryColor,
                              fontSize: 9,
                              fontWeight: pw.FontWeight.bold,
                              letterSpacing: 0.5,
                            ),
                          ),
                          pw.SizedBox(height: 6),
                          pw.Text(
                            customerName,
                            style: pw.TextStyle(
                              color: darkNavy,
                              fontSize: 12,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                          pw.SizedBox(height: 3),
                          pw.Text(
                            'Phone: $customerPhone',
                            style: pw.TextStyle(color: slateGray, fontSize: 9),
                          ),
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'Address: $customerAddress',
                            style: pw.TextStyle(color: slateGray, fontSize: 9),
                          ),
                        ],
                      ),
                    ),
                  ),
                  pw.SizedBox(width: 14),
                  pw.Expanded(
                    child: pw.Container(
                      padding: const pw.EdgeInsets.all(12),
                      decoration: pw.BoxDecoration(
                        color: lightBg,
                        borderRadius: pw.BorderRadius.circular(8),
                        border: pw.Border.all(color: borderColor),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            'BILLING & PAYMENT',
                            style: pw.TextStyle(
                              color: primaryColor,
                              fontSize: 9,
                              fontWeight: pw.FontWeight.bold,
                              letterSpacing: 0.5,
                            ),
                          ),
                          pw.SizedBox(height: 6),
                          pw.Row(
                            mainAxisAlignment:
                                pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text(
                                'Payment Mode:',
                                style: pw.TextStyle(
                                  color: slateGray,
                                  fontSize: 9,
                                ),
                              ),
                              pw.Text(
                                sale.paymentMethod == 'Bank'
                                    ? 'Bank Transfer'
                                    : sale.paymentMethod,
                                style: pw.TextStyle(
                                  color: darkNavy,
                                  fontSize: 9,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          pw.SizedBox(height: 3),
                          pw.Row(
                            mainAxisAlignment:
                                pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text(
                                'Total Items:',
                                style: pw.TextStyle(
                                  color: slateGray,
                                  fontSize: 9,
                                ),
                              ),
                              pw.Text(
                                '$totalUnits Unit(s)',
                                style: pw.TextStyle(
                                  color: darkNavy,
                                  fontSize: 9,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          pw.SizedBox(height: 3),
                          pw.Row(
                            mainAxisAlignment:
                                pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text(
                                'Status:',
                                style: pw.TextStyle(
                                  color: slateGray,
                                  fontSize: 9,
                                ),
                              ),
                              pw.Text(
                                sale.dueAmount <= 0
                                    ? 'Paid'
                                    : (sale.paidAmount > 0
                                          ? 'Partially Paid'
                                          : 'Unpaid'),
                                style: pw.TextStyle(
                                  color: sale.dueAmount > 0
                                      ? amberOrange
                                      : emeraldGreen,
                                  fontSize: 9,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              pw.SizedBox(height: 18),

              // Items Table Header
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 10,
                ),
                decoration: pw.BoxDecoration(
                  color: darkNavy,
                  borderRadius: const pw.BorderRadius.only(
                    topLeft: pw.Radius.circular(6),
                    topRight: pw.Radius.circular(6),
                  ),
                ),
                child: pw.Row(
                  children: [
                    pw.SizedBox(
                      width: 28,
                      child: pw.Text(
                        '#',
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                    pw.Expanded(
                      flex: 4,
                      child: pw.Text(
                        'ITEM / PRODUCT',
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Text(
                        'UNIT PRICE',
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                    pw.Expanded(
                      flex: 1,
                      child: pw.Text(
                        'QTY',
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Text(
                        'TOTAL (RS)',
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Items Rows
              if (hasMultiItems)
                ...items.asMap().entries.map((entry) {
                  final idx = entry.key + 1;
                  final item = entry.value;
                  return pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 10,
                    ),
                    decoration: pw.BoxDecoration(
                      color: idx.isEven ? lightBg : PdfColors.white,
                      border: pw.Border(
                        left: pw.BorderSide(color: borderColor),
                        right: pw.BorderSide(color: borderColor),
                        bottom: pw.BorderSide(color: borderColor),
                      ),
                    ),
                    child: pw.Row(
                      children: [
                        pw.SizedBox(
                          width: 28,
                          child: pw.Text(
                            '$idx',
                            style: pw.TextStyle(color: darkNavy, fontSize: 9),
                          ),
                        ),
                        pw.Expanded(
                          flex: 4,
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                item.productName,
                                style: pw.TextStyle(
                                  color: darkNavy,
                                  fontSize: 10,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              if (item.variantLabel != null &&
                                  item.variantLabel!.trim().isNotEmpty)
                                pw.Text(
                                  item.variantLabel!.trim(),
                                  style: pw.TextStyle(
                                    color: primaryColor,
                                    fontSize: 8.5,
                                    fontWeight: pw.FontWeight.bold,
                                  ),
                                ),
                              if (item.sku != null && item.sku!.isNotEmpty)
                                pw.Text(
                                  'SKU: ${item.sku}',
                                  style: pw.TextStyle(
                                    color: slateGray,
                                    fontSize: 8,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        pw.Expanded(
                          flex: 2,
                          child: pw.Text(
                            'Rs ${item.unitPrice.toStringAsFixed(2)}',
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(color: slateGray, fontSize: 9),
                          ),
                        ),
                        pw.Expanded(
                          flex: 1,
                          child: pw.Text(
                            '${item.quantity} ${item.unit}',
                            textAlign: pw.TextAlign.center,
                            style: pw.TextStyle(
                              color: darkNavy,
                              fontSize: 9,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                        pw.Expanded(
                          flex: 2,
                          child: pw.Text(
                            'Rs ${item.subtotal.toStringAsFixed(2)}',
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(
                              color: darkNavy,
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                })
              else
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 10,
                  ),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.white,
                    border: pw.Border(
                      left: pw.BorderSide(color: borderColor),
                      right: pw.BorderSide(color: borderColor),
                      bottom: pw.BorderSide(color: borderColor),
                    ),
                  ),
                  child: pw.Row(
                    children: [
                      pw.SizedBox(
                        width: 28,
                        child: pw.Text(
                          '1',
                          style: pw.TextStyle(color: darkNavy, fontSize: 9),
                        ),
                      ),
                      pw.Expanded(
                        flex: 4,
                        child: pw.Text(
                          sale.productName,
                          style: pw.TextStyle(
                            color: darkNavy,
                            fontSize: 10,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ),
                      pw.Expanded(
                        flex: 2,
                        child: pw.Text(
                          'Rs ${sale.unitPrice.toStringAsFixed(2)}',
                          textAlign: pw.TextAlign.right,
                          style: pw.TextStyle(color: slateGray, fontSize: 9),
                        ),
                      ),
                      pw.Expanded(
                        flex: 1,
                        child: pw.Text(
                          '${sale.quantity}',
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(
                            color: darkNavy,
                            fontSize: 9,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ),
                      pw.Expanded(
                        flex: 2,
                        child: pw.Text(
                          'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                          textAlign: pw.TextAlign.right,
                          style: pw.TextStyle(
                            color: darkNavy,
                            fontSize: 10,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              pw.SizedBox(height: 14),

              // Totals Section (Right Aligned Box)
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.end,
                children: [
                  pw.Container(
                    width: 250,
                    padding: const pw.EdgeInsets.all(12),
                    decoration: pw.BoxDecoration(
                      color: lightBg,
                      borderRadius: pw.BorderRadius.circular(8),
                      border: pw.Border.all(color: borderColor),
                    ),
                    child: pw.Column(
                      children: [
                        pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text(
                              'Subtotal:',
                              style: pw.TextStyle(
                                color: slateGray,
                                fontSize: 9,
                              ),
                            ),
                            pw.Text(
                              'Rs ${sale.subtotal.toStringAsFixed(2)}',
                              style: pw.TextStyle(color: darkNavy, fontSize: 9),
                            ),
                          ],
                        ),
                        if (sale.discount > 0) ...[
                          pw.SizedBox(height: 3),
                          pw.Row(
                            mainAxisAlignment:
                                pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text(
                                'Discount:',
                                style: pw.TextStyle(
                                  color: roseRed,
                                  fontSize: 9,
                                ),
                              ),
                              pw.Text(
                                '- Rs ${sale.discount.toStringAsFixed(2)}',
                                style: pw.TextStyle(
                                  color: roseRed,
                                  fontSize: 9,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (sale.tax > 0) ...[
                          pw.SizedBox(height: 3),
                          pw.Row(
                            mainAxisAlignment:
                                pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text(
                                'Tax / GST:',
                                style: pw.TextStyle(
                                  color: slateGray,
                                  fontSize: 9,
                                ),
                              ),
                              pw.Text(
                                '+ Rs ${sale.tax.toStringAsFixed(2)}',
                                style: pw.TextStyle(
                                  color: darkNavy,
                                  fontSize: 9,
                                ),
                              ),
                            ],
                          ),
                        ],
                        pw.SizedBox(height: 5),
                        pw.Divider(color: borderColor, height: 1),
                        pw.SizedBox(height: 5),
                        pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text(
                              'NET TOTAL:',
                              style: pw.TextStyle(
                                color: darkNavy,
                                fontSize: 10,
                                fontWeight: pw.FontWeight.bold,
                              ),
                            ),
                            pw.Text(
                              'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                              style: pw.TextStyle(
                                color: primaryColor,
                                fontSize: 13,
                                fontWeight: pw.FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        pw.SizedBox(height: 4),
                        pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text(
                              'Paid Amount:',
                              style: pw.TextStyle(
                                color: slateGray,
                                fontSize: 9,
                              ),
                            ),
                            pw.Text(
                              'Rs ${sale.paidAmount.toStringAsFixed(2)}',
                              style: pw.TextStyle(
                                color: emeraldGreen,
                                fontSize: 9,
                                fontWeight: pw.FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        if (sale.dueAmount > 0) ...[
                          pw.SizedBox(height: 3),
                          pw.Row(
                            mainAxisAlignment:
                                pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text(
                                'Due Balance (Udhaar):',
                                style: pw.TextStyle(
                                  color: roseRed,
                                  fontSize: 9,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              pw.Text(
                                'Rs ${sale.dueAmount.toStringAsFixed(2)}',
                                style: pw.TextStyle(
                                  color: roseRed,
                                  fontSize: 10,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),

              pw.Spacer(),

              // Terms & Conditions Footer
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: lightBg,
                  borderRadius: pw.BorderRadius.circular(8),
                  border: pw.Border.all(color: borderColor),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            'TERMS & CONDITIONS',
                            style: pw.TextStyle(
                              color: darkNavy,
                              fontSize: 8,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                          pw.SizedBox(height: 3),
                          pw.Text(
                            '• Goods once sold cannot be returned without original cash receipt.',
                            style: pw.TextStyle(color: slateGray, fontSize: 7),
                          ),
                          pw.Text(
                            '• In case of Udhaar, balance must be cleared within agreed credit period.',
                            style: pw.TextStyle(color: slateGray, fontSize: 7),
                          ),
                          pw.Text(
                            '• Thank you for your business!',
                            style: pw.TextStyle(
                              color: primaryColor,
                              fontSize: 8,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        pw.Container(
                          width: 100,
                          decoration: pw.BoxDecoration(
                            border: pw.Border(
                              top: pw.BorderSide(color: darkNavy, width: 0.8),
                            ),
                          ),
                          padding: const pw.EdgeInsets.only(top: 3),
                          child: pw.Text(
                            'Authorized Signature',
                            textAlign: pw.TextAlign.center,
                            style: pw.TextStyle(color: darkNavy, fontSize: 7),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  /// Opens the invoice preview screen
  void openInvoicePreview(BuildContext context, Sale sale) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => InvoicePreviewScreen(sale: sale)),
    );
  }

  /// Prints invoice directly using default printer dialog
  Future<void> printInvoice(Sale sale) async {
    final pdfBytes = await generateInvoicePdf(sale);
    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdfBytes,
      name: '${getInvoiceNumber(sale)}.pdf',
    );
  }
}
