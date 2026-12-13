import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'models.dart';

class FreightInvoicePdfScreen extends StatelessWidget {
  final ClientFreightInvoiceModel invoice;
  final TransporterOwnerProfileModel owner;

  const FreightInvoicePdfScreen({
    Key? key,
    required this.invoice,
    required this.owner,
  }) : super(key: key);

  String get _jurisdictionCity {
    final addr = owner.address.trim();
    if (addr.isEmpty) return "Local";
    final parts = addr.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return "Local";
    final lastPart = parts.last.replaceAll(RegExp(r'[-–]?\s*\d{6}\s*$'), '').trim();
    if (lastPart.isNotEmpty) return lastPart;
    if (parts.length >= 2) return parts[parts.length - 2];
    return "Local";
  }

  Future<Uint8List> _buildA4PdfBytes() async {
    final inv = invoice;
    final o = owner;
    final pdf = pw.Document();

    final String gstLine = o.gstin.trim().isNotEmpty
        ? "GSTIN: ${o.gstin.trim()}   |   PAN: ${o.pan.trim()}"
        : "PAN: ${o.pan.trim()}";

    final String grandTotalWords = amountToIndianWords(inv.grandTotal);
    final String city = _jurisdictionCity;

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(20),
        build: (pw.Context context) {
          return pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.black, width: 1.8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text(
                  o.companyName.toUpperCase(),
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
                ),
                if (o.narration.trim().isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 2),
                    child: pw.Text(
                      "(${o.narration.trim()})",
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(fontSize: 9.5, fontStyle: pw.FontStyle.italic),
                    ),
                  ),
                pw.SizedBox(height: 2),
                pw.Text(
                  "${o.address}  |  Ph: ${o.phone}",
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 9),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  gstLine,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                ),
                pw.Divider(thickness: 1.5, height: 12),
                pw.Center(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                    decoration: pw.BoxDecoration(border: pw.Border.all(width: 1)),
                    child: pw.Text(
                      "TAX INVOICE FOR FREIGHT SERVICES",
                      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                ),
                pw.SizedBox(height: 10),
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      flex: 3,
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(7),
                        decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8)),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text("BILLED TO (CONSIGNOR / CLIENT):", style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline)),
                            pw.SizedBox(height: 3),
                            pw.Text(inv.clientName, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                            if (inv.clientAddress.trim().isNotEmpty)
                              pw.Text(inv.clientAddress, style: const pw.TextStyle(fontSize: 8.5)),
                            if (inv.clientGst.trim().isNotEmpty)
                              pw.Text("GSTIN: ${inv.clientGst}", style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),
                    pw.SizedBox(width: 8),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(7),
                        decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8)),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text("INVOICE DETAILS:", style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline)),
                            pw.SizedBox(height: 3),
                            pw.Text("Bill No: ${inv.invoiceNo}", style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                            pw.Text("Bill Date: ${inv.invoiceDate}", style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                            pw.Text("Total Consignments: ${inv.items.length} LR(s)", style: const pw.TextStyle(fontSize: 8.5)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 10),
                pw.Table(
                  border: pw.TableBorder.all(width: 0.8),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(1.55),
                    1: const pw.FlexColumnWidth(1.35),
                    2: const pw.FlexColumnWidth(1.45),
                    3: const pw.FlexColumnWidth(1.00),
                    4: const pw.FlexColumnWidth(1.35),
                    5: const pw.FlexColumnWidth(1.10),
                    6: const pw.FlexColumnWidth(1.00),
                    7: const pw.FlexColumnWidth(1.00),
                    8: const pw.FlexColumnWidth(1.05),
                    9: const pw.FlexColumnWidth(1.25),
                  },
                  children: [
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                      children: [
                        _pdfTh("LR No. &\nDate"),
                        _pdfTh("Invoice /\nRef. No."),
                        _pdfTh("Vehicle\nNo."),
                        _pdfTh("Charged\nWt."),
                        _pdfTh("Destination"),
                        _pdfTh("Freight\n(Rs.)"),
                        _pdfTh("Unloading\n(Rs.)"),
                        _pdfTh("Detention\n(Rs.)"),
                        _pdfTh("Other\n(Rs.)"),
                        _pdfTh("Total\n(Rs.)"),
                      ],
                    ),
                    ...inv.items.map((it) {
                      final double rowTotal = it.freightRate + it.labourCharges + it.detentionCharges + it.otherChargesAmount;
                      return pw.TableRow(
                        children: [
                          _pdfTd("${it.lrNo}\n${it.lrDate}"),
                          _pdfTd(it.clientInvoiceRef.trim().isNotEmpty ? it.clientInvoiceRef : "-"),
                          _pdfTd(it.lorryNo),
                          _pdfTd(it.weight),
                          _pdfTd(it.destination),
                          _pdfTdNum(it.freightRate.toInt().toString()),
                          _pdfTdNum(it.labourCharges.toInt().toString()),
                          _pdfTdNum(it.detentionCharges.toInt().toString()),
                          _pdfTdNum(it.otherChargesAmount.toInt().toString()),
                          _pdfTdNum(rowTotal.toInt().toString(), bold: true),
                        ],
                      );
                    }).toList(),
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(4),
                          child: pw.Text("GRAND TOTAL", style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                        ),
                        _pdfTd(""),
                        _pdfTd(""),
                        _pdfTd(""),
                        _pdfTd(""),
                        _pdfTdNum(inv.totalFreight.toInt().toString(), bold: true),
                        _pdfTdNum(inv.totalLabour.toInt().toString(), bold: true),
                        _pdfTdNum(inv.totalDetention.toInt().toString(), bold: true),
                        _pdfTdNum(inv.totalOthers.toInt().toString(), bold: true),
                        _pdfTdNum("Rs.${inv.grandTotal.toInt()}", bold: true),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: 8),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.9)),
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text("Amount in Words: ", style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                      pw.Expanded(
                        child: pw.Text(grandTotalWords, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 8),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 8),
                  decoration: pw.BoxDecoration(border: pw.Border.all(width: 1.3)),
                  child: pw.Text(
                    "GST TO BE PAID BY THE CONSIGNEE UNDER RCM",
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
                  ),
                ),
                pw.SizedBox(height: 8),
                pw.Container(
                  padding: const pw.EdgeInsets.all(7),
                  decoration: pw.BoxDecoration(color: PdfColors.grey100, border: pw.Border.all(width: 0.6)),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text("Bank Remittance Details:", style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9)),
                      pw.Text("Account Name: ${o.companyName}   |   Bank: ${o.bankName}", style: const pw.TextStyle(fontSize: 8.5)),
                      pw.Text("Current A/C No.: ${o.bankAccountNo}   |   IFSC: ${o.bankIfsc}   |   Branch: ${o.bankBranch}", style: const pw.TextStyle(fontSize: 8.5)),
                    ],
                  ),
                ),
                pw.SizedBox(height: 24),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text("Encl.: Original Receipted Lorry Receipts (${inv.items.length} Nos.)", style: const pw.TextStyle(fontSize: 8.5)),
                        pw.Text("Subject to $city Jurisdiction", style: pw.TextStyle(fontSize: 8.5, fontStyle: pw.FontStyle.italic)),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text("For ${o.companyName}", style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                        pw.SizedBox(height: 18),
                        pw.Text("Authorized Signatory", style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );

    return pdf.save();
  }

  static pw.Widget _pdfTh(String label) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(3.5),
      child: pw.Text(label, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 7.5)),
    );
  }

  static pw.Widget _pdfTd(String text) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(3.5),
      child: pw.Text(text, style: const pw.TextStyle(fontSize: 7.5)),
    );
  }

  static pw.Widget _pdfTdNum(String text, {bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(3.5),
      child: pw.Text(
        text,
        textAlign: pw.TextAlign.right,
        style: pw.TextStyle(fontSize: 7.5, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal),
      ),
    );
  }

  Future<void> _printA4Pdf() async {
    final bytes = await _buildA4PdfBytes();
    final safeName = "TaxInvoice_${invoice.invoiceNo.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf";
    await Printing.layoutPdf(
      name: safeName,
      onLayout: (PdfPageFormat format) async => bytes,
    );
  }

  Future<void> _shareOrSaveA4Pdf() async {
    final bytes = await _buildA4PdfBytes();
    final safeName = "TaxInvoice_${invoice.invoiceNo.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf";
    await Printing.sharePdf(bytes: bytes, filename: safeName);
  }

  @override
  Widget build(BuildContext context) {
    final inv = invoice;
    final o = owner;
    final grandWords = amountToIndianWords(inv.grandTotal);
    final city = _jurisdictionCity;

    return Scaffold(
      backgroundColor: Colors.grey.shade300,
      appBar: AppBar(
        title: Text("Freight Tax Bill (A4 PDF): ${inv.invoiceNo}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        backgroundColor: Colors.indigo.shade900,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf),
            tooltip: "Save / Share A4 PDF on Mobile",
            onPressed: _shareOrSaveA4Pdf,
          ),
          IconButton(
            icon: const Icon(Icons.print),
            tooltip: "Print A4 PDF",
            onPressed: _printA4Pdf,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              elevation: 4,
              color: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(border: Border.all(color: Colors.black, width: 2)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      o.companyName.toUpperCase(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: Colors.indigo),
                    ),
                    if (o.narration.trim().isNotEmpty)
                      Text(
                        "(${o.narration.trim()})",
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 10.5, fontStyle: FontStyle.italic),
                      ),
                    Text("${o.address} • Ph: ${o.phone}", textAlign: TextAlign.center, style: const TextStyle(fontSize: 9.5)),
                    Text(
                      o.gstin.trim().isNotEmpty ? "GSTIN: ${o.gstin.trim()} • PAN: ${o.pan.trim()}" : "PAN: ${o.pan.trim()}",
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold),
                    ),
                    const Divider(color: Colors.black, thickness: 1.5),
                    const Center(
                      child: Text(
                        "TAX INVOICE FOR FREIGHT SERVICES",
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, decoration: TextDecoration.underline),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text("Bill No: ${inv.invoiceNo}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                        Text("Date: ${inv.invoiceDate}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text("Billed To: ${inv.clientName}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    if (inv.clientAddress.trim().isNotEmpty)
                      Text("Address: ${inv.clientAddress}", style: const TextStyle(fontSize: 10)),
                    if (inv.clientGst.trim().isNotEmpty)
                      Text("Client GSTIN: ${inv.clientGst}", style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                    const Divider(),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowColor: MaterialStateProperty.all(Colors.grey.shade200),
                        columnSpacing: 12,
                        dataRowMinHeight: 34,
                        dataRowMaxHeight: 48,
                        border: TableBorder.all(color: Colors.grey.shade400),
                        columns: const [
                          DataColumn(label: Text("LR No. & Date", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                          DataColumn(label: Text("Invoice / Ref No.", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                          DataColumn(label: Text("Vehicle No.", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                          DataColumn(label: Text("Charged Wt.", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                          DataColumn(label: Text("Destination", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                          DataColumn(label: Text("Freight (₹)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10)), numeric: true),
                          DataColumn(label: Text("Unloading (₹)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10)), numeric: true),
                          DataColumn(label: Text("Detention (₹)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10)), numeric: true),
                          DataColumn(label: Text("Other (₹)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10)), numeric: true),
                          DataColumn(label: Text("Total (₹)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10)), numeric: true),
                        ],
                        rows: [
                          ...inv.items.map((it) {
                            final rTot = it.freightRate + it.labourCharges + it.detentionCharges + it.otherChargesAmount;
                            return DataRow(cells: [
                              DataCell(Text("${it.lrNo}\n${it.lrDate}", style: const TextStyle(fontSize: 9.5))),
                              DataCell(Text(it.clientInvoiceRef.isNotEmpty ? it.clientInvoiceRef : "-", style: const TextStyle(fontSize: 9.5))),
                              DataCell(Text(it.lorryNo, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold))),
                              DataCell(Text(it.weight, style: const TextStyle(fontSize: 9.5))),
                              DataCell(Text(it.destination, style: const TextStyle(fontSize: 9.5))),
                              DataCell(Text("₹${it.freightRate.toInt()}", style: const TextStyle(fontSize: 9.5))),
                              DataCell(Text("₹${it.labourCharges.toInt()}", style: const TextStyle(fontSize: 9.5))),
                              DataCell(Text("₹${it.detentionCharges.toInt()}", style: const TextStyle(fontSize: 9.5))),
                              DataCell(Text("₹${it.otherChargesAmount.toInt()}", style: const TextStyle(fontSize: 9.5))),
                              DataCell(Text("₹${rTot.toInt()}", style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold))),
                            ]);
                          }),
                          DataRow(
                            color: MaterialStateProperty.all(Colors.indigo.shade50),
                            cells: [
                              const DataCell(Text("GRAND TOTAL", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                              const DataCell(Text("")),
                              const DataCell(Text("")),
                              const DataCell(Text("")),
                              const DataCell(Text("")),
                              DataCell(Text("₹${inv.totalFreight.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                              DataCell(Text("₹${inv.totalLabour.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                              DataCell(Text("₹${inv.totalDetention.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                              DataCell(Text("₹${inv.totalOthers.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                              DataCell(Text("₹${inv.grandTotal.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.indigo))),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Colors.green.shade50, border: Border.all(color: Colors.green.shade300)),
                      child: Text(
                        "Amount in Words: $grandWords",
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5, color: Colors.green.shade900),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                      color: Colors.grey.shade200,
                      child: const Center(
                        child: Text(
                          "GST TO BE PAID BY THE CONSIGNEE UNDER RCM",
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(7),
                      color: Colors.grey.shade100,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("Bank Remittance Details:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10)),
                          Text("Bank: ${o.bankName} • Current A/C: ${o.bankAccountNo}", style: const TextStyle(fontSize: 10)),
                          Text("IFSC Code: ${o.bankIfsc} • Branch: ${o.bankBranch}", style: const TextStyle(fontSize: 10)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text("Subject to $city Jurisdiction", style: const TextStyle(fontSize: 9, fontStyle: FontStyle.italic)),
                        Text("For ${o.companyName}\nAuthorized Signatory", textAlign: TextAlign.right, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.picture_as_pdf, size: 18),
                    label: const Text("Save / Share A4 PDF"),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade800, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
                    onPressed: _shareOrSaveA4Pdf,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.print, size: 18),
                    label: const Text("Print A4 PDF"),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
                    onPressed: _printA4Pdf,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}