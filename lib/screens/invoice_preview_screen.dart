import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import '../models/sale_model.dart';
import '../services/invoice_service.dart';
import '../utils/constants.dart';

class InvoicePreviewScreen extends StatelessWidget {
  final Sale sale;

  const InvoicePreviewScreen({super.key, required this.sale});

  @override
  Widget build(BuildContext context) {
    final invoiceService = InvoiceService();
    final invoiceNumber = InvoiceService.getInvoiceNumber(sale);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Invoice Preview',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            Text(
              invoiceNumber,
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withOpacity(0.85),
              ),
            ),
          ],
        ),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: Icon(Icons.print_rounded),
            tooltip: 'Direct Print',
            onPressed: () async {
              await invoiceService.printInvoice(sale);
            },
          ),
          IconButton(
            icon: Icon(Icons.share_rounded),
            tooltip: 'Share Invoice',
            onPressed: () async {
              final pdfBytes = await invoiceService.generateInvoicePdf(sale);
              await Printing.sharePdf(
                bytes: pdfBytes,
                filename: '$invoiceNumber.pdf',
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: PdfPreview(
          build: (format) => invoiceService.generateInvoicePdf(sale),
          canChangeOrientation: false,
          canChangePageFormat: false,
          canDebug: false,
          maxPageWidth: 700,
          pdfFileName: '$invoiceNumber.pdf',
          loadingWidget: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircularProgressIndicator(
                  color: AppColors.primary,
                ),
                SizedBox(height: 16),
                Text(
                  'Preparing Professional Invoice...',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
