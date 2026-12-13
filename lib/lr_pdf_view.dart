import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'models.dart';
import 'cloud_sync.dart';

class LRDocumentPreviewScreen extends StatefulWidget {
  final LRModel lr;
  final VoidCallback onMarkPrinted;

  const LRDocumentPreviewScreen({
    Key? key,
    required this.lr,
    required this.onMarkPrinted,
  }) : super(key: key);

  @override
  State<LRDocumentPreviewScreen> createState() => _LRDocumentPreviewScreenState();
}

class _LRDocumentPreviewScreenState extends State<LRDocumentPreviewScreen> {
  TransporterOwnerProfileModel _owner = TransporterOwnerProfileModel();
  bool _loadingOwner = true;

  @override
  void initState() {
    super.initState();
    _loadOwnerDetails();
  }

  Future<void> _loadOwnerDetails() async {
    try {
      final all = await CloudSyncService.fetchAllOwnerProfiles();
      if (all.isNotEmpty) {
        final target = widget.lr.transporterName.trim().toLowerCase();
        final matched = all.firstWhere(
          (o) => o.companyName.trim().toLowerCase() == target,
          orElse: () => all.firstWhere((o) => o.isPrimary, orElse: () => all.first),
        );
        if (mounted) {
          setState(() {
            _owner = matched;
            _loadingOwner = false;
          });
        }
        return;
      }
    } catch (_) {}
    if (mounted) setState(() => _loadingOwner = false);
  }

  String get _jurisdictionCity {
    final addr = _owner.address.trim();
    if (addr.isEmpty) return "Local";
    final parts = addr.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return "Local";
    final lastPart = parts.last.replaceAll(RegExp(r'[-–]?\s*\d{6}\s*$'), '').trim();
    if (lastPart.isNotEmpty) return lastPart;
    if (parts.length >= 2) return parts[parts.length - 2];
    return "Local";
  }

  String get _effectiveTerms {
    if (_owner.customLrTerms.trim().isNotEmpty) {
      return "Terms of Carriage:\n${_owner.customLrTerms.trim()}";
    }
    final city = _jurisdictionCity;
    return "Terms of Carriage (Subject to $city Jurisdiction):\n"
        "1. Goods carried strictly subject to Carriage by Road Act 2007 and Subject to $city Jurisdiction.\n"
        "2. The transporter will not be liable for any loss or damage due to accident, pilferage, theft, strikes, riots, fire, explosion, floods, earthquakes or any natural calamities etc. The transporter's liability will be limited to providing any documentation or coordination required.\n"
        "3. Any shortage or damage must be endorsed on this original LR at the time of delivery before releasing the vehicle.";
  }

  String get _effectiveTaxBanner {
    if (widget.lr.gstMode.toUpperCase() == 'FCM') {
      return "GST ON THIS CONSIGNMENT IS CHARGED UNDER FORWARD CHARGE MECHANISM (FCM 12%) - GSTIN: ${_owner.gstin}";
    }
    return "GST ON THIS CONSIGNMENT IS PAYABLE BY THE CONSIGNEE UNDER REVERSE CHARGE MECHANISM (RCM 5%)";
  }

  Future<Uint8List> _buildA4PdfBytes() async {
    final lr = widget.lr;
    final o = _owner;
    final pdf = pw.Document();

    final String gstLine = o.gstin.trim().isNotEmpty
        ? "GSTIN: ${o.gstin.trim()}  |  PAN: ${o.pan.trim()}  |  Carriage by Road Act 2007"
        : "PAN: ${o.pan.trim()}  |  Carriage by Road Act 2007";

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context context) {
          return pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.black, width: 2),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text(
                  o.companyName.toUpperCase(),
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
                ),
                if (o.narration.trim().isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 2),
                    child: pw.Text(
                      "(${o.narration.trim()})",
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(fontSize: 10, fontStyle: pw.FontStyle.italic),
                    ),
                  ),
                pw.SizedBox(height: 3),
                pw.Text(
                  "${o.address}  |  Ph: ${o.phone}",
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  gstLine,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                ),
                pw.Divider(thickness: 1.8, height: 14),
                pw.Center(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                    decoration: pw.BoxDecoration(border: pw.Border.all(width: 1)),
                    child: pw.Text(
                      "CONSIGNMENT NOTE / LORRY RECEIPT (LR)",
                      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                ),
                pw.SizedBox(height: 10),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("LR NO: ${lr.lrNo}", style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
                    pw.Text("DATE: ${lr.date}", style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                    pw.Text("VEHICLE NO: ${lr.lorryNo} (${lr.tonnage})", style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
                pw.SizedBox(height: 6),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Expanded(child: pw.Text("ROUTE: ${lr.fromCity}  -->  ${lr.toCity}", style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold))),
                    pw.Text("DRIVER: ${lr.driverName} (${lr.driverPhone})", style: const pw.TextStyle(fontSize: 10)),
                  ],
                ),
                pw.Divider(thickness: 1, height: 14),
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(8),
                        decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8)),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text("CONSIGNOR (Shipper):", style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline)),
                            pw.SizedBox(height: 3),
                            pw.Text(lr.consignorName, style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                            pw.Text(lr.consignorAddress, style: const pw.TextStyle(fontSize: 9.5)),
                            if (lr.consignorGst.trim().isNotEmpty)
                              pw.Text("GSTIN: ${lr.consignorGst}", style: const pw.TextStyle(fontSize: 9)),
                          ],
                        ),
                      ),
                    ),
                    pw.SizedBox(width: 10),
                    pw.Expanded(
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(8),
                        decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8)),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text("CONSIGNEE (Receiver):", style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline)),
                            pw.SizedBox(height: 3),
                            pw.Text(lr.consigneeName, style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                            pw.Text(lr.consigneeAddress, style: const pw.TextStyle(fontSize: 9.5)),
                            pw.Text("Destination: ${lr.toCity}", style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 10),
                pw.Text(
                  "Client Invoice / DC Ref: ${lr.clientInvoiceNo.isNotEmpty ? lr.clientInvoiceNo : 'N/A'}    |    Excise TP No: ${lr.exciseTpNo.isNotEmpty ? lr.exciseTpNo : 'N/A'}    |    E-Way Bill: ${lr.ewayBillNo.isNotEmpty ? lr.ewayBillNo : 'N/A'}${lr.permitValidUntil.isNotEmpty ? ' (Valid: ${lr.permitValidUntil})' : ''}",
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
                pw.SizedBox(height: 10),
                pw.Table(
                  border: pw.TableBorder.all(width: 1),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(2.5),
                    1: const pw.FlexColumnWidth(5.0),
                    2: const pw.FlexColumnWidth(2.0),
                    3: const pw.FlexColumnWidth(2.5),
                  },
                  children: [
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                      children: [
                        pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text("Packages & Type", style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
                        pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text("Description of Goods", style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
                        pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text("Charged Weight", style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
                        pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text("Freight Terms", style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
                      ],
                    ),
                    pw.TableRow(
                      children: [
                        pw.Padding(padding: const pw.EdgeInsets.all(8), child: pw.Text("${lr.pkgs} ${lr.packingType}", style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
                        pw.Padding(padding: const pw.EdgeInsets.all(8), child: pw.Text(lr.goodsDescription, style: const pw.TextStyle(fontSize: 10))),
                        pw.Padding(padding: const pw.EdgeInsets.all(8), child: pw.Text(lr.chargedTonnage, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
                        pw.Padding(padding: const pw.EdgeInsets.all(8), child: pw.Text("TO BE BILLED", style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: 12),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                  decoration: pw.BoxDecoration(border: pw.Border.all(width: 1.4)),
                  child: pw.Text(
                    _effectiveTaxBanner,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
                  ),
                ),
                pw.SizedBox(height: 10),
                pw.Text(
                  _effectiveTerms,
                  style: const pw.TextStyle(fontSize: 8.0),
                ),
                pw.SizedBox(height: 28),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text("___________________________", style: const pw.TextStyle(fontSize: 10)),
                        pw.Text("Driver Signature (${lr.driverName})", style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        pw.Text("___________________________", style: const pw.TextStyle(fontSize: 10)),
                        pw.Text("Consignee Stamp & Sign", style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text("For ${o.companyName}", style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                        pw.SizedBox(height: 16),
                        pw.Text("Authorized Signatory", style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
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

  Future<void> _printA4Pdf() async {
    widget.onMarkPrinted();
    final bytes = await _buildA4PdfBytes();
    await Printing.layoutPdf(
      name: "LR_${widget.lr.lrNo.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf",
      onLayout: (PdfPageFormat format) async => bytes,
    );
  }

  Future<void> _shareOrSaveA4Pdf() async {
    widget.onMarkPrinted();
    final bytes = await _buildA4PdfBytes();
    final safeName = "LR_${widget.lr.lrNo.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf";
    await Printing.sharePdf(bytes: bytes, filename: safeName);
  }

  @override
  Widget build(BuildContext context) {
    final lr = widget.lr;
    final o = _owner;

    return Scaffold(
      backgroundColor: Colors.grey.shade300,
      appBar: AppBar(
        title: Text("Official LR (A4 PDF): ${lr.lrNo}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        backgroundColor: Colors.blueGrey.shade900,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            tooltip: "Save / Share A4 PDF",
            onPressed: _shareOrSaveA4Pdf,
          ),
          IconButton(
            icon: const Icon(Icons.print),
            tooltip: "Print A4 PDF",
            onPressed: _printA4Pdf,
          ),
        ],
      ),
      body: _loadingOwner
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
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
                      decoration: BoxDecoration(border: Border.all(color: Colors.black, width: 2.2)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            o.companyName.toUpperCase(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, letterSpacing: 1.1, color: Colors.black),
                          ),
                          if (o.narration.trim().isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              "(${o.narration.trim()})",
                              textAlign: TextAlign.center,
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5, fontStyle: FontStyle.italic, color: Colors.blueGrey.shade800),
                            ),
                          ],
                          const SizedBox(height: 2),
                          Text("${o.address} | Ph: ${o.phone}", textAlign: TextAlign.center, style: const TextStyle(fontSize: 9.5)),
                          Text(
                            o.gstin.trim().isNotEmpty
                                ? "GSTIN: ${o.gstin.trim()} • PAN: ${o.pan.trim()} • Carriage by Road Act 2007"
                                : "PAN: ${o.pan.trim()} • Carriage by Road Act 2007",
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold),
                          ),
                          const Divider(color: Colors.black, thickness: 1.8, height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text("LR NO: ${lr.lrNo}", style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Colors.indigo)),
                              Text("DATE: ${lr.date}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                              Text("VEHICLE: ${lr.lorryNo} (${lr.tonnage})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text("ROUTE: ${lr.fromCity} -> ${lr.toCity}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                          const SizedBox(height: 4),
                          Text("DRIVER: ${lr.driverName} (${lr.driverPhone})", style: const TextStyle(fontSize: 11)),
                          const Divider(color: Colors.black, thickness: 1, height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text("CONSIGNOR (Shipper):", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5, decoration: TextDecoration.underline)),
                                    const SizedBox(height: 2),
                                    Text(lr.consignorName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                                    Text(lr.consignorAddress, style: const TextStyle(fontSize: 10)),
                                    if (lr.consignorGst.trim().isNotEmpty)
                                      Text("GSTIN: ${lr.consignorGst}", style: const TextStyle(fontSize: 9.5, color: Colors.black87)),
                                  ],
                                ),
                              ),
                              Container(width: 1, height: 75, color: Colors.black),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text("CONSIGNEE (Receiver):", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5, decoration: TextDecoration.underline)),
                                    const SizedBox(height: 2),
                                    Text(lr.consigneeName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                                    Text(lr.consigneeAddress, style: const TextStyle(fontSize: 10)),
                                    Text("Destination: ${lr.toCity}", style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const Divider(color: Colors.black, thickness: 1, height: 14),
                          Text("Invoice / DC Ref: ${lr.clientInvoiceNo.isNotEmpty ? lr.clientInvoiceNo : 'N/A'}  •  TP No: ${lr.exciseTpNo.isNotEmpty ? lr.exciseTpNo : 'N/A'}  •  E-Way: ${lr.ewayBillNo.isNotEmpty ? lr.ewayBillNo : 'N/A'}", style: const TextStyle(fontSize: 10)),
                          const SizedBox(height: 6),
                          Container(
                            decoration: BoxDecoration(border: Border.all(color: Colors.black)),
                            child: Column(
                              children: [
                                Container(
                                  color: Colors.grey.shade200,
                                  padding: const EdgeInsets.all(5),
                                  child: const Row(
                                    children: [
                                      Expanded(flex: 3, child: Text("Packages & Type", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5))),
                                      Expanded(flex: 5, child: Text("Description of Goods", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5))),
                                      Expanded(flex: 2, child: Text("Charged Wt", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5))),
                                      Expanded(flex: 3, child: Text("Freight Terms", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5))),
                                    ],
                                  ),
                                ),
                                const Divider(height: 1, color: Colors.black),
                                Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Row(
                                    children: [
                                      Expanded(flex: 3, child: Text("${lr.pkgs} ${lr.packingType}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                      Expanded(flex: 5, child: Text(lr.goodsDescription, style: const TextStyle(fontSize: 10.5))),
                                      Expanded(flex: 2, child: Text(lr.chargedTonnage, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                      const Expanded(flex: 3, child: Text("TO BE BILLED", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5, color: Colors.purple))),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                            decoration: BoxDecoration(border: Border.all(color: Colors.black, width: 1.5)),
                            child: Text(
                              _effectiveTaxBanner,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 9.5),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _effectiveTerms.replaceAll('\n', ' '),
                            style: const TextStyle(fontSize: 8.5, color: Colors.black87),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text("________________________", style: TextStyle(fontSize: 10)),
                                  Text("Driver: ${lr.driverName}", style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold)),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text("For ${o.companyName}", style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 12),
                                  const Text("Authorized Signatory", style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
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