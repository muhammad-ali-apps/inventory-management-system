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
    if (sale.id != null) {
      return 'INV-${sale.id.toString().padLeft(5, '0')}';
    }
    return 'INV-${DateFormat('yyMMdd').format(sale.saleDate)}-${(sale.saleDate.millisecond).toString().padLeft(3, '0')}';
  }

  /// Generates the PDF document for a sale
  Future<Uint8List> generateInvoicePdf(Sale sale) async {
    final pdf = pw.Document();

    final profile = ShopProfileService();
    final shopName = profile.shopName;
    final shopTagline = profile.shopTagline.isNotEmpty
        ? profile.shopTagline
        : 'Mobile Phones, Accessories & Retail Store';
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

    // Primary & neutral colors for PDF
    final primaryColor = PdfColor.fromHex('#4F46E5');
    final darkNavy = PdfColor.fromHex('#0F172A');
    final slateGray = PdfColor.fromHex('#475569');
    final lightBg = PdfColor.fromHex('#F8FAFC');
    final borderColor = PdfColor.fromHex('#E2E8F0');
    final emeraldGreen = PdfColor.fromHex('#10B981');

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
                                  border: pw.Border.all(color: borderColor, width: 1),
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
                        pw.SizedBox(height: 2),
                        pw.Container(
                          margin: const pw.EdgeInsets.only(top: 4),
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: pw.BoxDecoration(
                            color: emeraldGreen,
                            borderRadius: pw.BorderRadius.circular(4),
                          ),
                          child: pw.Text(
                            'PAID - CASH',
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

              pw.SizedBox(height: 20),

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
                  pw.SizedBox(width: 16),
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
                            'TRANSACTION SUMMARY',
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
                                'Payment Type:',
                                style: pw.TextStyle(
                                  color: slateGray,
                                  fontSize: 9,
                                ),
                              ),
                              pw.Text(
                                'Instant Cash',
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
                                '${sale.quantity} Unit(s)',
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
                                'Completed',
                                style: pw.TextStyle(
                                  color: emeraldGreen,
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

              pw.SizedBox(height: 24),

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
                      width: 30,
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
                        'ITEM DESCRIPTION',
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

              // Item Row
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  vertical: 12,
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
                      width: 30,
                      child: pw.Text(
                        '1',
                        style: pw.TextStyle(
                          color: darkNavy,
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                    pw.Expanded(
                      flex: 4,
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            sale.productName,
                            style: pw.TextStyle(
                              color: darkNavy,
                              fontSize: 11,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                          pw.Text(
                            'Verified Quality Stock',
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
                        'Rs ${sale.unitPrice.toStringAsFixed(2)}',
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(color: slateGray, fontSize: 10),
                      ),
                    ),
                    pw.Expanded(
                      flex: 1,
                      child: pw.Text(
                        '${sale.quantity}',
                        textAlign: pw.TextAlign.center,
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
                        'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(
                          color: darkNavy,
                          fontSize: 11,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 18),

              // Totals Section (Right Aligned Box)
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.end,
                children: [
                  pw.Container(
                    width: 240,
                    padding: const pw.EdgeInsets.all(12),
                    decoration: pw.BoxDecoration(
                      color: lightBg,
                      borderRadius: pw.BorderRadius.circular(8),
                      border: pw.Border.all(color: borderColor),
                    ),
                    child: pw.Column(
                      children: [
                        pw.Row(
                          mainAxisAlignment:
                              pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text(
                              'Subtotal:',
                              style: pw.TextStyle(
                                color: slateGray,
                                fontSize: 10,
                              ),
                            ),
                            pw.Text(
                              'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                              style: pw.TextStyle(
                                color: darkNavy,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                        pw.SizedBox(height: 4),
                        pw.Row(
                          mainAxisAlignment:
                              pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text(
                              'Discount:',
                              style: pw.TextStyle(
                                color: slateGray,
                                fontSize: 10,
                              ),
                            ),
                            pw.Text(
                              'Rs 0.00',
                              style: pw.TextStyle(
                                color: darkNavy,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                        pw.SizedBox(height: 6),
                        pw.Divider(color: borderColor, height: 1),
                        pw.SizedBox(height: 6),
                        pw.Row(
                          mainAxisAlignment:
                              pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text(
                              'TOTAL DUE / PAID:',
                              style: pw.TextStyle(
                                color: darkNavy,
                                fontSize: 11,
                                fontWeight: pw.FontWeight.bold,
                              ),
                            ),
                            pw.Text(
                              'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                              style: pw.TextStyle(
                                color: primaryColor,
                                fontSize: 14,
                                fontWeight: pw.FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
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
                            '• Warranty claims require intact serial/IMEI sticker.',
                            style: pw.TextStyle(color: slateGray, fontSize: 7),
                          ),
                          pw.Text(
                            '• Thank you for choosing $shopName!',
                            style: pw.TextStyle(
                              color: primaryColor,
                              fontSize: 7.5,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    pw.SizedBox(width: 20),
                    pw.Column(
                      children: [
                        pw.Container(
                          width: 120,
                          height: 1,
                          color: slateGray,
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Authorized Signature',
                          style: pw.TextStyle(color: slateGray, fontSize: 8),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 8),
              pw.Center(
                child: pw.Text(
                  'Generated by $shopName Inventory & POS System',
                  style: pw.TextStyle(color: PdfColors.grey, fontSize: 7),
                ),
              ),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  /// Print invoice directly to printer or system print dialog
  Future<void> printInvoice(Sale sale) async {
    final pdfBytes = await generateInvoicePdf(sale);
    final invoiceNum = getInvoiceNumber(sale);
    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdfBytes,
      name: '$invoiceNum.pdf',
    );
  }

  /// Open Preview Screen for User to inspect, print, or share
  void openInvoicePreview(BuildContext context, Sale sale) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => InvoicePreviewScreen(sale: sale),
      ),
    );
  }
}
