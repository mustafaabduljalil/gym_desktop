import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// 80mm Thermal Cashbox Receipt Generator & Direct Windows Printer Service.
class Receipt80mmService {
  static Future<void> printPaymentReceipt({
    required String gymName,
    required String memberName,
    required String memberCode,
    required String planName,
    required double totalPrice,
    required double paidNow,
    required double remaining,
    required String endDate,
    String? receiptRef,
  }) async {
    final doc = pw.Document();
    final nowStr = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        margin: const pw.EdgeInsets.all(10),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Center(
              child: pw.Text(
                gymName,
                style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.Center(
              child: pw.Text('PAYMENT RECEIPT', style: const pw.TextStyle(fontSize: 9)),
            ),
            pw.Divider(),
            _row('Date', nowStr),
            if (receiptRef != null) _row('Ref', receiptRef),
            _row('Member', memberName),
            _row('Code', memberCode),
            _row('Plan', planName),
            _row('Expires', endDate),
            pw.Divider(),
            _row('Total', '${totalPrice.toStringAsFixed(2)} EGP'),
            _row('Paid Now', '${paidNow.toStringAsFixed(2)} EGP', bold: true),
            _row('Remaining', '${remaining.toStringAsFixed(2)} EGP'),
            pw.Divider(),
            pw.Center(
              child: pw.Text(
                'Thank you — Powered by Dumbbell',
                style: const pw.TextStyle(fontSize: 8),
              ),
            ),
          ],
        ),
      ),
    );

    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  static pw.Widget _row(String label, String value, {bool bold = false}) {
    final style = pw.TextStyle(
      fontSize: 9,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: style),
          pw.Text(value, style: style),
        ],
      ),
    );
  }
}
