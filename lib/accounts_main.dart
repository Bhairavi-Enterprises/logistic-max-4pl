import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'models.dart';
import 'cloud_sync.dart';
import 'invoice_pdf_view.dart';

void main() {
  runApp(const AccountsOwnerApp());
}

class AccountsOwnerApp extends StatelessWidget {
  const AccountsOwnerApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Logistic_Max - Accounts & Owner Portal',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.indigo,
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const AccountsHomeScreen(),
    );
  }
}

class AccountsHomeScreen extends StatefulWidget {
  const AccountsHomeScreen({Key? key}) : super(key: key);

  @override
  State<AccountsHomeScreen> createState() => _AccountsHomeScreenState();
}

class _AccountsHomeScreenState extends State<AccountsHomeScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  bool _isLoadingSession = true;
  bool _isAuthenticating = false;
  String? _loginErrorMsg;

  final TextEditingController _loginTidCtrl = TextEditingController(text: 'TRN-01');
  final TextEditingController _loginPinCtrl = TextEditingController(text: '1111');

  Timer? _pollingTimer;
  String _selectedMasterOwnerFilter = "All Entities";
  String _masterRegisterSearchQuery = "";
  String _indentStatusFilter = "All";
  String _balanceStatusFilter = "Pending";

  final List<ClientMasterModel> _clients = [];
  final List<BrokerMasterModel> _brokers = [];
  final List<IndentModel> _indents = [];
  final List<FreightMemoModel> _memos = [];
  final List<LRModel> _lrs = [];
  final List<BalanceSheetModel> _balanceSheets = [];
  final List<ClientFreightInvoiceModel> _invoices = [];
  final List<MasterBookingRecord> _records = [];
  final List<TransporterOwnerProfileModel> _owners = [];
  TransporterOwnerProfileModel _ownerProfile = TransporterOwnerProfileModel();

  void _scheduleNextPoll() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer(const Duration(seconds: 5), () async {
      if (CloudSyncService.activeTenant != null) {
        await _refreshFromCloud();
      }
      if (mounted) _scheduleNextPoll();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initSession();
    _scheduleNextPoll();
  }

  Future<void> _initSession() async {
    await CloudSyncService.loadActiveTenant();
    if (CloudSyncService.activeTenant != null) {
      await _refreshFromCloud();
    }
    if (mounted) {
      setState(() => _isLoadingSession = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollingTimer?.cancel();
    _loginTidCtrl.dispose();
    _loginPinCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && CloudSyncService.activeTenant != null) {
      _refreshFromCloud();
    }
  }

  Future<void> _handleTenantLogin() async {
    final tid = _loginTidCtrl.text.trim().toUpperCase();
    final pin = _loginPinCtrl.text.trim();
    if (tid.isEmpty || pin.isEmpty) {
      setState(() => _loginErrorMsg = "Enter both Transporter Tenant ID and Access PIN.");
      return;
    }
    setState(() {
      _isAuthenticating = true;
      _loginErrorMsg = null;
    });
    final res = await CloudSyncService.authenticateTenant(tid, pin);
    if (!mounted) return;
    if (res == "SUCCESS") {
      await _refreshFromCloud();
      setState(() {
        _isAuthenticating = false;
        _currentIndex = 0;
      });
    } else {
      setState(() {
        _isAuthenticating = false;
        _loginErrorMsg = res;
      });
    }
  }

  Future<void> _handleTenantLogout() async {
    await CloudSyncService.saveActiveTenant(null);
    if (mounted) {
      setState(() {
        _clients.clear();
        _brokers.clear();
        _indents.clear();
        _memos.clear();
        _lrs.clear();
        _balanceSheets.clear();
        _invoices.clear();
        _records.clear();
        _owners.clear();
        _currentIndex = 0;
      });
    }
  }

  Future<void> _refreshFromCloud() async {
    if (CloudSyncService.activeTenant == null) return;
    try {
      final stillActive = await CloudSyncService.verifyTenantKillSwitch();
      if (!stillActive && mounted) {
        await _handleTenantLogout();
        showAppCaution(
          context,
          "Access Suspended",
          "Your tenant account has been paused by the 4PL Super Admin Kill-Switch.",
        );
        return;
      }

      final flushed = await CloudSyncService.flushOfflineQueue();
      if (flushed > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Wi-Fi Restored: Synced $flushed cached offline entry(s) to Cloud!"),
            backgroundColor: Colors.green.shade800,
            duration: const Duration(seconds: 5),
          ),
        );
      }
      final results = await Future.wait([
        CloudSyncService.fetchFreightMemos(),
        CloudSyncService.fetchMasterBookings(),
        CloudSyncService.fetchLRs(),
        CloudSyncService.fetchBalanceSheets(),
        CloudSyncService.fetchIndents(),
        CloudSyncService.fetchClientInvoices(),
        CloudSyncService.fetchClients(),
        CloudSyncService.fetchBrokers(),
        CloudSyncService.fetchAllOwnerProfiles(),
      ]);
      final cloudMemos = results[0] as List<FreightMemoModel>;
      final cloudBookings = results[1] as List<MasterBookingRecord>;
      final cloudLrs = results[2] as List<LRModel>;
      final cloudSheets = results[3] as List<BalanceSheetModel>;
      final cloudIndents = results[4] as List<IndentModel>;
      final cloudInvoices = results[5] as List<ClientFreightInvoiceModel>;
      final cloudClients = results[6] as List<ClientMasterModel>;
      final cloudBrokers = results[7] as List<BrokerMasterModel>;
      final allOwners = results[8] as List<TransporterOwnerProfileModel>;

      final joined = RelationalMasterDatabase.buildJoinedRegister(
        indents: cloudIndents,
        lrs: cloudLrs,
        memos: cloudMemos,
        balanceSheets: cloudSheets,
        invoices: cloudInvoices,
      );

      if (mounted) {
        setState(() {
          _clients
            ..clear()
            ..addAll(cloudClients);
          _brokers
            ..clear()
            ..addAll(cloudBrokers);
          _invoices
            ..clear()
            ..addAll(cloudInvoices);
          _indents
            ..clear()
            ..addAll(cloudIndents);
          _balanceSheets
            ..clear()
            ..addAll(cloudSheets);
          _lrs
            ..clear()
            ..addAll(cloudLrs);
          _memos
            ..clear()
            ..addAll(cloudMemos);
          _owners
            ..clear()
            ..addAll(allOwners);
          if (allOwners.isNotEmpty) {
            _ownerProfile = allOwners.firstWhere((o) => o.isPrimary, orElse: () => allOwners.first);
          }
          _records
            ..clear()
            ..addAll(joined.isNotEmpty ? joined : cloudBookings);
        });
      }
    } catch (_) {}
  }

  Widget _buildTenantLoginScreen() {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Card(
            elevation: 8,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: Colors.indigo.shade100, borderRadius: BorderRadius.circular(6)),
                        child: Text("4PL MULTI-TENANT", style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.indigo.shade900)),
                      ),
                      const Text("Accounts & Owner APK", style: TextStyle(fontSize: 11, color: Colors.blueGrey, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text("Logistic_Max Accounts Login", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: Colors.indigo)),
                  const SizedBox(height: 4),
                  const Text(
                    "Sign in with your assigned Transporter Tenant ID & Access PIN.",
                    style: TextStyle(fontSize: 12, color: Colors.blueGrey),
                  ),
                  const Divider(height: 24),
                  TextField(
                    controller: _loginTidCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: "Transporter Tenant ID (e.g. TRN-01) *",
                      prefixIcon: Icon(Icons.business),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _loginPinCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: "Tenant Access PIN *",
                      prefixIcon: Icon(Icons.pin),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_loginErrorMsg != null) ...[
                    Container(
                      padding: const EdgeInsets.all(8),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.red.shade300)),
                      child: Text(_loginErrorMsg!, style: TextStyle(color: Colors.red.shade900, fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  ],
                  ElevatedButton.icon(
                    icon: const Icon(Icons.login),
                    label: Text(_isAuthenticating ? "Authenticating..." : "Enter Accounts & Owner Suite", style: const TextStyle(fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.indigo.shade900,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _isAuthenticating ? null : _handleTenantLogin,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingSession) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (CloudSyncService.activeTenant == null) {
      return _buildTenantLoginScreen();
    }

    final tenant = CloudSyncService.activeTenant!;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "${tenant.companyName} (${tenant.transporterId})",
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const Text(
              "Owner Indents, Fulfillment, Billing & Masters",
              style: TextStyle(fontSize: 10.5, color: Colors.white70),
            ),
          ],
        ),
        backgroundColor: Colors.indigo.shade900,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: "Sync Live Accounts Data",
            onPressed: () {
              _refreshFromCloud();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Accounts Data Synced with Cloud"), duration: Duration(seconds: 1)),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.swap_horiz),
            tooltip: "Switch Tenant / Logout",
            onPressed: _handleTenantLogout,
          ),
        ],
      ),
      body: _buildSelectedTab(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.track_changes_outlined),
            selectedIcon: Icon(Icons.track_changes),
            label: "Fulfillment",
          ),
          NavigationDestination(
            icon: Icon(Icons.table_chart_outlined),
            selectedIcon: Icon(Icons.table_chart),
            label: "Register",
          ),
          NavigationDestination(
            icon: Icon(Icons.payments_outlined),
            selectedIcon: Icon(Icons.payments),
            label: "Advances",
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: "Balances",
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: "Invoices",
          ),
          NavigationDestination(
            icon: Icon(Icons.business_center_outlined),
            selectedIcon: Icon(Icons.business_center),
            label: "Masters",
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedTab() {
    switch (_currentIndex) {
      case 0:
        return _buildOwnerIndentsFulfillmentTab();
      case 1:
        return _buildMasterRegister();
      case 2:
        return _buildAdvanceDesk();
      case 3:
        return _buildBalanceDesk();
      case 4:
        return _buildClientInvoicesTab();
      case 5:
        return _buildMastersAndTariffsTab();
      default:
        return _buildOwnerIndentsFulfillmentTab();
    }
  }

  Widget _buildOwnerIndentsFulfillmentTab() {
    final billedLrNos = <String>{};
    for (final inv in _invoices) {
      for (final it in inv.items) {
        billedLrNos.add(it.lrNo.trim().toLowerCase());
      }
    }
    final filters = ["All", "Pending Placement", "Alt Approval Pending", "Truck Assigned / Gate-In", "Dispatched", "Billed"];
    final visible = _indents.where((ind) {
      if (_indentStatusFilter == "All") return ind.status != "Deleted";
      if (_indentStatusFilter == "Pending Placement") {
        return ind.status == "Pending Placement" && ind.assignedTruckNo.trim().isEmpty;
      }
      if (_indentStatusFilter == "Alt Approval Pending") return ind.isAlternatePending;
      if (_indentStatusFilter == "Truck Assigned / Gate-In") {
        return ind.assignedTruckNo.trim().isNotEmpty && ind.status != "Dispatched" && ind.status != "Deleted";
      }
      if (_indentStatusFilter == "Dispatched") return ind.status == "Dispatched";
      if (_indentStatusFilter == "Billed") {
        final linked = _lrs.cast<LRModel?>().firstWhere(
          (l) => l != null && l.indentNo.trim().toLowerCase() == ind.indentNo.trim().toLowerCase(),
          orElse: () => null,
        );
        return linked != null && billedLrNos.contains(linked.lrNo.trim().toLowerCase());
      }
      return true;
    }).toList();

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          color: Colors.indigo.shade50,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: filters.map((f) {
                final sel = _indentStatusFilter == f;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(f, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: sel ? Colors.white : Colors.indigo.shade900)),
                    selected: sel,
                    selectedColor: Colors.indigo.shade900,
                    onSelected: (v) {
                      if (v) setState(() => _indentStatusFilter = f);
                    },
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? const Center(child: Text("No indents match the selected fulfillment filter.", style: TextStyle(color: Colors.grey)))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: visible.length,
                  itemBuilder: (context, idx) {
                    final ind = visible[idx];
                    final linkedLR = _lrs.cast<LRModel?>().firstWhere(
                          (l) => l != null && l.indentNo.trim().toLowerCase() == ind.indentNo.trim().toLowerCase(),
                          orElse: () => null,
                        );
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text("${ind.indentNo} • ${ind.destination}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.indigo)),
                                Chip(
                                  label: Text(ind.status, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ),
                            Text("Client: ${ind.clientName} • Req: ${ind.requiredTonnage} • Placement: ${ind.placementDate.isNotEmpty ? ind.placementDate : ind.date}", style: const TextStyle(fontSize: 12)),
                            if (ind.assignedTruckNo.isNotEmpty)
                              Text(
                                "Truck: ${ind.assignedTruckNo} (${ind.assignedTonnage.isNotEmpty ? ind.assignedTonnage : ind.requiredTonnage}) • Driver: ${ind.assignedDriverName} (${ind.assignedDriverPhone})",
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.teal),
                              ),
                            if (ind.gateInTimestamp.isNotEmpty)
                              Text("Gate-In: ${ind.gateInTimestamp}", style: TextStyle(fontSize: 11, color: Colors.green.shade800, fontWeight: FontWeight.bold)),
                            if (linkedLR != null)
                              Text("LR Issued: ${linkedLR.lrNo} (${linkedLR.date}) • POD: ${linkedLR.podStatus}", style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.deepPurple)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  List<String> _getAvailableRegisterEntities() {
    final Map<String, String> entities = {};
    for (var o in _owners) {
      if (o.companyName.trim().isNotEmpty) {
        entities[o.companyName.trim().toLowerCase()] = o.companyName.trim().toUpperCase();
      }
    }
    for (var r in _records) {
      if (r.transporterOwnerName.trim().isNotEmpty) {
        entities.putIfAbsent(
          r.transporterOwnerName.trim().toLowerCase(),
          () => r.transporterOwnerName.trim().toUpperCase(),
        );
      }
    }
    return ["All Entities", ...entities.values];
  }

  List<MasterBookingRecord> _getFilteredRegisterRecords() {
    Iterable<MasterBookingRecord> res = _records;
    if (_selectedMasterOwnerFilter != "All Entities") {
      final target = _selectedMasterOwnerFilter.trim().toLowerCase();
      res = res.where((r) => r.transporterOwnerName.trim().toLowerCase() == target);
    }
    final q = _masterRegisterSearchQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      res = res.where((r) =>
          r.lrNo.toLowerCase().contains(q) ||
          r.lrDate.toLowerCase().contains(q) ||
          r.lorryNo.toLowerCase().contains(q) ||
          r.indentNo.toLowerCase().contains(q) ||
          r.consignor.toLowerCase().contains(q) ||
          r.consignee.toLowerCase().contains(q) ||
          r.to.toLowerCase().contains(q) ||
          r.brokerName.toLowerCase().contains(q) ||
          r.driverName.toLowerCase().contains(q) ||
          r.weight.toLowerCase().contains(q) ||
          r.customerMaterialInvoiceNo.toLowerCase().contains(q) ||
          r.clientInvoiceNo.toLowerCase().contains(q) ||
          r.fmNo.toLowerCase().contains(q) ||
          r.balanceSheetNo.toLowerCase().contains(q) ||
          r.advanceUtr.toLowerCase().contains(q) ||
          r.balanceUtr.toLowerCase().contains(q) ||
          r.status.toLowerCase().contains(q));
    }
    return res.toList();
  }

  String _generateMasterRegisterCSV(List<MasterBookingRecord> rows) {
    final buffer = StringBuffer();
    buffer.writeln("Transporter Entity,Indent No,Date of Indent,Placement Date,Truck No,LR No,LR Date,Charged Wt,No of Cases,Consignor Name,Consignor Address,Consignee Name,Consignee Address,Customer Material Challan No,Broker Name,Driver Name,Driver Mobile No,Agreed Hire Charge,FM No,FM Date,Advance Amount,Advance Beneficiary,Beneficiary Account No,Beneficiary IFSC Code,Advance Amount Actually Paid,Date of Payment,Bank Remittance UTR Ref No,Pending Balance,Varai,Detention at Factory,Detention at Destination,Other Charges,Breakage,Mamul,Balance Sheet No,Balance Sheet Date,Balance Beneficiary,Balance Beneficiary Account No,Balance Beneficiary IFSC Code,Balance Amount Actually Paid,Date of Balance Payment,Bank Remittance Ref UTR No (Balance),POD Status,Transporter Freight Bill No,Freight Bill Date,Freight Bill Amount,Actual Payment Received,Deductions (TDS/Breakages),Gross Margin,Trip Status");
    for (var r in rows) {
      buffer.writeln('\"${r.transporterOwnerName}\",${r.indentNo},${r.indentDate},${r.placementDate},${r.lorryNo},${r.lrNo},${r.lrDate},\"${r.weight}\",${r.pkgs},\"${r.consignor}\",\"${r.consignorAddress}\",\"${r.consignee}\",\"${r.consigneeAddress}\",${r.customerMaterialInvoiceNo},\"${r.brokerName}\",\"${r.driverName}\",${r.driverMobile},${r.agreedHire.toInt()},${r.fmNo},${r.fmDate},${r.advanceAmount.toInt()},\"${r.advanceBeneficiary}\",${r.advanceAccountNo},${r.advanceIfsc},${r.actualAdvancePaid.toInt()},${r.advancePaymentDate},${r.advanceUtr},${r.pendingBalance.toInt()},${r.varai.toInt()},${r.detentionFactory.toInt()},${r.detentionDestination.toInt()},${r.otherCharges.toInt()},${r.breakage.toInt()},${r.mamul.toInt()},${r.balanceSheetNo},${r.balanceSheetDate},\"${r.balanceBeneficiary}\",${r.balanceAccountNo},${r.balanceIfsc},${r.actualBalancePaid.toInt()},${r.balancePaymentDate},${r.balanceUtr},${r.podStatus},${r.clientInvoiceNo},${r.clientInvoiceDate},${r.clientInvoiceAmount.toInt()},${r.clientPaymentReceived.toInt()},${r.clientDeductions.toInt()},${r.grossMargin.toInt()},\"${r.status}\"');
    }
    return buffer.toString();
  }

  Widget _buildMasterRegister() {
    final entityTabs = _getAvailableRegisterEntities();
    if (!entityTabs.contains(_selectedMasterOwnerFilter)) {
      _selectedMasterOwnerFilter = "All Entities";
    }
    final visibleRecords = _getFilteredRegisterRecords();

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          color: Colors.indigo.shade50,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _selectedMasterOwnerFilter == "All Entities"
                              ? "Master Operations Register (All Entities)"
                              : "Entity Register: $_selectedMasterOwnerFilter",
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        Text(
                          "Showing ${visibleRecords.length} of ${_records.length} Records • Isolated to ${CloudSyncService.activeTransporterId}",
                          style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade700),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.download, size: 16),
                    label: const Text("Export CSV"),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () {
                      final csvData = _generateMasterRegisterCSV(visibleRecords);
                      showDialog(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text("Master Register CSV ($_selectedMasterOwnerFilter)"),
                          content: SizedBox(
                            width: double.maxFinite,
                            height: 350,
                            child: SingleChildScrollView(
                              child: SelectableText(
                                csvData,
                                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                              ),
                            ),
                          ),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Close")),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                decoration: InputDecoration(
                  hintText: "Search Master Register (LR No, Date, Truck, Broker, Client, Bill No, UTR...)",
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _masterRegisterSearchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () => setState(() => _masterRegisterSearchQuery = ""),
                        )
                      : null,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onChanged: (v) => setState(() => _masterRegisterSearchQuery = v),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: entityTabs.map((ent) {
                    final isSel = _selectedMasterOwnerFilter == ent;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(
                          ent,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                            color: isSel ? Colors.white : Colors.indigo.shade900,
                          ),
                        ),
                        selected: isSel,
                        selectedColor: Colors.indigo.shade900,
                        onSelected: (v) {
                          if (v) setState(() => _selectedMasterOwnerFilter = ent);
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SingleChildScrollView(
              child: DataTable(
                headingRowColor: MaterialStateProperty.all(Colors.indigo.shade900),
                headingTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11),
                dataTextStyle: const TextStyle(fontSize: 11),
                columns: const [
                  DataColumn(label: Text("Transporter Entity")),
                  DataColumn(label: Text("Indent No.")),
                  DataColumn(label: Text("Truck No.")),
                  DataColumn(label: Text("LR No.")),
                  DataColumn(label: Text("LR Date")),
                  DataColumn(label: Text("Charged Wt.")),
                  DataColumn(label: Text("Consignor")),
                  DataColumn(label: Text("Consignee")),
                  DataColumn(label: Text("Destination")),
                  DataColumn(label: Text("Broker")),
                  DataColumn(label: Text("Agreed Hire (₹)")),
                  DataColumn(label: Text("Adv Paid (₹)")),
                  DataColumn(label: Text("Pending Bal (₹)")),
                  DataColumn(label: Text("Bal Paid (₹)")),
                  DataColumn(label: Text("POD Status")),
                  DataColumn(label: Text("Freight Bill No.")),
                  DataColumn(label: Text("Bill Amount (₹)")),
                  DataColumn(label: Text("Gross Margin (₹)")),
                  DataColumn(label: Text("Status")),
                ],
                rows: visibleRecords.map((r) {
                  return DataRow(cells: [
                    DataCell(Text(r.transporterOwnerName, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal))),
                    DataCell(Text(r.indentNo, style: const TextStyle(fontWeight: FontWeight.bold))),
                    DataCell(Text(r.lorryNo, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo))),
                    DataCell(Text(r.lrNo, style: const TextStyle(fontWeight: FontWeight.bold))),
                    DataCell(Text(r.lrDate.isNotEmpty ? r.lrDate : r.indentDate)),
                    DataCell(Text(r.weight, style: const TextStyle(fontWeight: FontWeight.bold))),
                    DataCell(Text(r.consignor)),
                    DataCell(Text(r.consignee, style: const TextStyle(fontWeight: FontWeight.bold))),
                    DataCell(Text(r.to)),
                    DataCell(Text(r.brokerName)),
                    DataCell(Text("₹${r.agreedHire.toInt()}")),
                    DataCell(Text("₹${r.actualAdvancePaid.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green))),
                    DataCell(Text("₹${r.pendingBalance.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orange))),
                    DataCell(Text("₹${r.actualBalancePaid.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.purple))),
                    DataCell(Text(r.podStatus, style: TextStyle(fontWeight: FontWeight.bold, color: r.podStatus == 'UPLOADED_CLEAN' ? Colors.green : Colors.amber.shade900))),
                    DataCell(Text(r.clientInvoiceNo.isEmpty ? "Pending Billing" : r.clientInvoiceNo, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo))),
                    DataCell(Text(r.clientInvoiceAmount > 0 ? "₹${r.clientInvoiceAmount.toInt()}" : "-")),
                    DataCell(Text(r.grossMargin > 0 ? "₹${r.grossMargin.toInt()}" : "-", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal))),
                    DataCell(Text(r.status)),
                  ]);
                }).toList(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAdvanceDesk() {
    final pendingMemos = _memos.where((m) => m.status == "Pending Accounts Advance").toList();

    if (pendingMemos.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.check_circle_outline, size: 64, color: Colors.green.shade400),
            const SizedBox(height: 12),
            const Text("All Broker Advances Processed!", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 6),
            const Text("When field staff submits a Freight Memo, it will appear here for Bank NEFT / IMPS remittance.", textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 12)),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: pendingMemos.length,
      itemBuilder: (context, index) {
        final memo = pendingMemos[index];
        return Card(
          elevation: 2,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text("LR #${memo.lrNo} • ${memo.lorryNo}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.indigo)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: Colors.amber.shade100, borderRadius: BorderRadius.circular(4)),
                      child: const Text("Pending Advance", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.brown)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text("Contracted Broker: ${memo.brokerName} (PAN: ${memo.brokerPan})", style: const TextStyle(fontWeight: FontWeight.bold)),
                Text("Agreed Truck Hire: ₹${memo.hireCharge.toInt()} • Advance Requested: ₹${memo.advanceAmount.toInt()}"),
                Text("Balance Payable: ₹${memo.balanceAmount.toInt()} (${memo.balancePayeeRole})", style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold)),
                const Divider(),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(6)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("Actual Payee Instructions:", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.blue)),
                      Text("Role: ${memo.advancePayeeRole}", style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("Payee Account / UPI: ${memo.advancePayeeName}", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.payment, size: 16),
                    label: const Text("Remit Advance & Enter Bank UTR"),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white),
                    onPressed: () => _openRemitAdvanceDialog(memo),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openRemitAdvanceDialog(FreightMemoModel memo) {
    final actualPaidController = TextEditingController(text: memo.advanceAmount.toInt().toString());
    final utrController = TextEditingController(text: "HDFCNEFT" + (99812480 + _records.length).toString());
    final bankController = TextEditingController(text: "HDFC Bank Current A/C");
    final dateController = TextEditingController(text: DateFormat('dd/MM/yy').format(DateTime.now()));

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Record Bank Remittance (LR #${memo.lrNo})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(8)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("Beneficiary: ${memo.advancePayeeName}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.indigo)),
                    Text("Role: ${memo.advancePayeeRole} • Memo Advance: ₹${memo.advanceAmount.toInt()}", style: const TextStyle(fontSize: 12)),
                    Text("Total Agreed Hire Price: ₹${memo.hireCharge.toInt()}", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.brown.shade900)),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: actualPaidController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: "Advance Amount Actually Paid (₹) *",
                  border: OutlineInputBorder(),
                  isDense: true,
                  prefixText: "₹ ",
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: bankController,
                decoration: const InputDecoration(labelText: "Remitting Bank / Source Account *", border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: utrController,
                decoration: const InputDecoration(labelText: "Bank Transaction / UTR No. *", border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: dateController,
                decoration: const InputDecoration(labelText: "Payment Date *", border: OutlineInputBorder(), isDense: true),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade800, foregroundColor: Colors.white),
            onPressed: () {
              final actualPaid = double.tryParse(actualPaidController.text.trim()) ?? memo.advanceAmount;
              final utr = utrController.text.trim();
              final pDate = dateController.text.trim();
              if (actualPaid > memo.hireCharge) {
                showAppCaution(context, "Advance Validation Caution", "Actual Advance Paid cannot exceed Agreed Hire Price!");
                return;
              }
              if (utr.isEmpty) {
                showAppCaution(context, "Missing UTR Caution", "Bank Transaction / UTR number is required!");
                return;
              }

              final fallbackClient = _clients.isNotEmpty ? _clients.first.name : "Client Factory";
              final matchingLR = _lrs.firstWhere(
                (l) => l.lrNo == memo.lrNo,
                orElse: () => LRModel(
                  transporterId: CloudSyncService.activeTransporterId,
                  lrNo: memo.lrNo,
                  indentNo: memo.indentNo,
                  date: pDate,
                  lorryNo: memo.lorryNo,
                  tonnage: memo.tonnage,
                  consignorName: fallbackClient,
                  consigneeName: "Destination Consignee",
                  fromCity: "Origin Plant",
                  toCity: "Destination",
                  pkgs: "750",
                  chargedTonnage: memo.tonnage,
                  driverName: memo.advancePayeeName,
                  brokerName: memo.brokerName,
                ),
              );

              double clientFreight = 21000.0;
              final tUpper = memo.tonnage.toUpperCase();
              if (tUpper.contains("9")) clientFreight = 21000.0;
              else if (tUpper.contains("12")) clientFreight = 25500.0;
              else if (tUpper.contains("16")) clientFreight = 29000.0;
              else if (tUpper.contains("18")) clientFreight = 33000.0;
              else if (tUpper.contains("21")) clientFreight = 38000.0;
              else if (tUpper.contains("25")) clientFreight = 44000.0;

              final booking = MasterBookingRecord(
                transporterId: CloudSyncService.activeTransporterId,
                cnNo: memo.lrNo,
                date: pDate,
                pkgs: matchingLR.pkgs,
                weight: memo.tonnage,
                consignor: matchingLR.consignorName,
                consignee: matchingLR.consigneeName,
                from: matchingLR.fromCity,
                to: matchingLR.toCity,
                lorryNo: memo.lorryNo,
                tonnage: memo.tonnage,
                rate: clientFreight,
                labour: 0,
                detention: 0,
                totalAmount: clientFreight,
                brokerHire: memo.hireCharge,
                advance: actualPaid,
                advancePayeeRole: memo.advancePayeeRole,
                advancePayeeName: memo.advancePayeeName,
                advanceUtr: utr,
                advanceDate: pDate,
                balance: (memo.hireCharge - actualPaid) > 0 ? (memo.hireCharge - actualPaid) : 0.0,
                balancePayeeRole: memo.balancePayeeRole,
                balancePayeeName: memo.balancePayeeName,
                transportName: memo.brokerName,
                panNo: memo.brokerPan,
                clientInvoiceNo: matchingLR.clientInvoiceNo,
                tpNo: matchingLR.exciseTpNo,
                remarks: "Advance paid via ${bankController.text.trim()} • UTR: $utr",
                status: "Advance Paid / In Transit",
              );

              final double newBal = (memo.hireCharge - actualPaid) > 0 ? (memo.hireCharge - actualPaid) : 0.0;
              setState(() {
                memo.actualAdvancePaid = actualPaid;
                memo.advanceAmount = actualPaid;
                memo.advanceUtr = utr;
                memo.advanceDate = pDate;
                memo.balanceAmount = newBal;
                memo.status = "Advance Paid";
                _records.insert(0, booking);
              });
              CloudSyncService.disburseAdvanceAndPostMaster(
                memo: memo,
                utrNo: utr,
                paymentDate: pDate,
                bookingRecord: booking,
                actualPaidAmount: actualPaid,
              );

              Navigator.pop(ctx);
            },
            child: const Text("Confirm Payment & Post to Register"),
          ),
        ],
      ),
    );
  }

  Future<void> _openPodViewer(LRModel lr) async {
    if (lr.podPdfUrl.trim().isEmpty) {
      showAppCaution(context, "POD Not Uploaded", "Signed POD PDF has not been uploaded for ${lr.lrNo} yet.", isError: false);
      return;
    }
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Loading POD PDF for ${lr.lrNo}..."), duration: const Duration(seconds: 2)),
      );
      final resp = await http.get(Uri.parse(lr.podPdfUrl)).timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
        await Printing.layoutPdf(
          name: "${lr.lrNo}_POD.pdf",
          onLayout: (_) async => resp.bodyBytes,
        );
      } else {
        if (!mounted) return;
        showAppCaution(context, "POD Load Error", "Unable to fetch POD PDF (HTTP ${resp.statusCode}).");
      }
    } catch (e) {
      if (!mounted) return;
      showAppCaution(context, "POD Load Error", "Network error loading POD PDF: $e");
    }
  }

  bool _isSheetPaid(BalanceSheetModel s) {
    return s.status == "Approved & Paid" || s.paymentUtr.trim().isNotEmpty;
  }

  Widget _buildBalanceDesk() {
    final visibleSheets = _balanceSheets.where((s) {
      final paid = _isSheetPaid(s);
      if (_balanceStatusFilter == "Pending" && paid) return false;
      if (_balanceStatusFilter == "Paid" && !paid) return false;
      return true;
    }).toList();

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          color: Colors.indigo.shade50,
          child: Row(
            children: ["All", "Pending", "Paid"].map((st) {
              final sel = _balanceStatusFilter == st;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(st, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: sel ? Colors.white : Colors.indigo.shade900)),
                  selected: sel,
                  selectedColor: Colors.indigo.shade900,
                  onSelected: (v) {
                    if (v) setState(() => _balanceStatusFilter = st);
                  },
                ),
              );
            }).toList(),
          ),
        ),
        Expanded(
          child: visibleSheets.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.check_circle_outline, size: 64, color: Colors.green.shade500),
                        const SizedBox(height: 12),
                        Text("No $_balanceStatusFilter Balance Sheets", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 6),
                        const Text(
                          "Balance payment sheets submitted by Field Staff appear here for settlement and payment tracking.",
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: visibleSheets.length,
                  itemBuilder: (context, index) {
                    final s = visibleSheets[index];
                    final bool isPaid = _isSheetPaid(s);
                    final lrObj = _lrs.firstWhere(
                      (l) => l.lrNo.trim().toLowerCase() == s.lrNo.trim().toLowerCase(),
                      orElse: () => LRModel(lrNo: s.lrNo),
                    );
                    final bool hasPod = lrObj.podStatus == 'UPLOADED_CLEAN' && lrObj.podPdfUrl.isNotEmpty;

                    return Card(
                      elevation: 2,
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    "Sheet #${s.sheetNo}",
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.indigo),
                                  ),
                                ),
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: isPaid ? Colors.green.shade100 : Colors.amber.shade100,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        isPaid ? "Paid" : "Pending",
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: isPaid ? Colors.green.shade900 : Colors.brown.shade900),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: hasPod ? Colors.green.shade100 : Colors.red.shade100,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        hasPod ? "POD (${lrObj.podPageCount}p)" : "POD Missing",
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: hasPod ? Colors.green.shade900 : Colors.red.shade900),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              "LR #${s.lrNo}",
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Colors.indigo),
                            ),
                            const SizedBox(height: 6),
                            Text("Vehicle: ${s.lorryNo} • Destination: ${s.destination}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            Text("Broker / Supplier: ${s.brokerName}", style: const TextStyle(fontSize: 12, color: Colors.blueGrey)),
                            Text("Reported: ${s.reportingDate} -> Unloaded: ${s.unloadingDate} (${s.detentionDays}d detention)", style: const TextStyle(fontSize: 12)),
                            const Divider(),
                            Builder(
                              builder: (context) {
                                final memoMatch = _memos.cast<FreightMemoModel?>().firstWhere(
                                  (m) => m != null && m.lrNo.trim().toLowerCase() == s.lrNo.trim().toLowerCase(),
                                  orElse: () => null,
                                );
                                final indMatch = _indents.cast<IndentModel?>().firstWhere(
                                  (i) => i != null && i.indentNo.trim().toLowerCase() == lrObj.indentNo.trim().toLowerCase(),
                                  orElse: () => null,
                                );
                                final double agreedHire = memoMatch?.hireCharge ?? indMatch?.hireCharge ?? 0.0;
                                final double actualAdv = memoMatch != null
                                    ? (memoMatch.actualAdvancePaid > 0 ? memoMatch.actualAdvancePaid : memoMatch.advanceAmount)
                                    : 0.0;
                                Widget itemRow(String label, String val, {Color? color, bool bold = false}) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(label, style: TextStyle(fontSize: 12, fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: color ?? Colors.black87)),
                                        Text(val, style: TextStyle(fontSize: 12, fontWeight: bold ? FontWeight.bold : FontWeight.w600, color: color ?? Colors.black87)),
                                      ],
                                    ),
                                  );
                                }
                                return Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.indigo.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: Colors.indigo.shade100),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (agreedHire > 0) itemRow("Agreed Hire", "₹${agreedHire.toInt()}"),
                                      if (actualAdv > 0) itemRow("Less: Actual Advance Paid", "- ₹${actualAdv.toInt()}", color: Colors.green.shade800),
                                      itemRow("Pending Balance (Hire - Adv)", "₹${s.pendingBalanceAmount.toInt()}", bold: true),
                                      itemRow("Add: Detention (${s.detentionDays} day${s.detentionDays == 1 ? '' : 's'})", "+ ₹${s.detentionCharges.toInt()}"),
                                      itemRow("Add: Varai / Unloading", "+ ₹${s.unloadingVaraiCharges.toInt()}"),
                                      itemRow("Less: Shortage / Breakage Ded.", "- ₹${s.shortageBreakageCharges.toInt()}", color: Colors.red.shade800),
                                      itemRow("Less: Mamul", "- ₹${s.mamulCommission.toInt()}", color: Colors.red.shade800),
                                      const Divider(height: 10),
                                      itemRow("Net Balance Payable", "₹${s.netPayableToBroker.toInt()}", color: Colors.indigo.shade900, bold: true),
                                    ],
                                  ),
                                );
                              },
                            ),
                            if (isPaid) ...[
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.green.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: Colors.green.shade300),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text("Actual Amount Paid: ₹${s.actualBalancePaid.toInt()}", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Colors.green.shade900)),
                                    Text("UTR No.: ${s.paymentUtr} • Date: ${s.paymentDate}", style: const TextStyle(fontSize: 12)),
                                  ],
                                ),
                              ),
                            ],
                            if (hasPod) ...[
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  icon: const Icon(Icons.visibility, size: 16),
                                  label: Text("View POD PDF (${lrObj.podPdfSizeKb} KB)"),
                                  onPressed: () => _openPodViewer(lrObj),
                                ),
                              ),
                            ],
                            if (!isPaid) ...[
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  icon: const Icon(Icons.payment, size: 16),
                                  label: Text("Settle Balance (Payable: ₹${s.netPayableToBroker.toInt()})"),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.indigo.shade900,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                  ),
                                  onPressed: () => _openDisburseBalanceDialog(s),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _openDisburseBalanceDialog(BalanceSheetModel s) {
    final actualPaidCtrl = TextEditingController(text: s.netPayableToBroker.toInt().toString());
    final utrController = TextEditingController(text: "HDFCNEFT" + (99830000 + _balanceSheets.length).toString());
    final bankController = TextEditingController(text: "HDFC Bank Current A/C");
    final dateController = TextEditingController(text: DateFormat('dd/MM/yy').format(DateTime.now()));

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Disburse Balance & Settle (${s.sheetNo})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Payee: ${s.balanceBeneficiary.isNotEmpty ? s.balanceBeneficiary : s.brokerName}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.indigo)),
              Text("Amount Payable: ₹${s.netPayableToBroker.toInt()}", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.green.shade900)),
              const SizedBox(height: 10),
              TextField(
                controller: actualPaidCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: "Actual Amount Paid (₹) *",
                  helperText: "Editable up to Amount Payable (can be lower)",
                  border: OutlineInputBorder(),
                  isDense: true,
                  prefixText: "₹ ",
                ),
              ),
              const SizedBox(height: 8),
              TextField(controller: bankController, decoration: const InputDecoration(labelText: "Remitting Bank *", border: OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: utrController, decoration: const InputDecoration(labelText: "Bank UTR No. *", border: OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: dateController, decoration: const InputDecoration(labelText: "Settlement Date *", border: OutlineInputBorder(), isDense: true)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade800, foregroundColor: Colors.white),
            onPressed: () {
              final paidAmt = double.tryParse(actualPaidCtrl.text.trim());
              if (paidAmt == null || paidAmt < 0) {
                showAppCaution(context, "Invalid Payment Amount", "Enter a valid non-negative Actual Amount Paid.");
                return;
              }
              if (paidAmt > s.netPayableToBroker + 0.01) {
                showAppCaution(context, "Exceeds Amount Payable", "Actual Amount Paid cannot exceed Amount Payable (₹${s.netPayableToBroker.toInt()}).");
                return;
              }
              final utr = utrController.text.trim();
              final pDate = dateController.text.trim();
              if (utr.isEmpty) {
                showAppCaution(context, "Missing UTR", "Bank UTR No. is required.");
                return;
              }

              setState(() {
                s.status = "Approved & Paid";
                s.paymentUtr = utr;
                s.paymentDate = pDate;
                s.actualBalancePaid = paidAmt;
              });

              CloudSyncService.approveBalanceSheetInCloud(s.sheetNo, utr, pDate, paidAmt);
              CloudSyncService.settleBalanceInCloud(
                cnNo: s.lrNo,
                balanceAmount: paidAmt,
                balPaidDt: pDate,
                utrNo: utr,
                payRole: "Broker",
                payeeName: s.balanceBeneficiary.isNotEmpty ? s.balanceBeneficiary : s.brokerName,
              );
              Navigator.pop(ctx);
            },
            child: const Text("Confirm & Mark Paid"),
          ),
        ],
      ),
    );
  }

  Widget _buildClientInvoicesTab() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          color: Colors.indigo.shade50,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text("Client Freight Invoices: ${_invoices.length}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.indigo)),
              ElevatedButton.icon(
                icon: const Icon(Icons.add, size: 16),
                label: const Text("New Freight Bill"),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                onPressed: _openCreateFreightInvoiceDialog,
              ),
            ],
          ),
        ),
        Expanded(
          child: _invoices.isEmpty
              ? const Center(child: Text("No Client Freight Bills Generated Yet", style: TextStyle(color: Colors.grey)))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _invoices.length,
                  itemBuilder: (context, index) {
                    final inv = _invoices[index];
                    final bool isPaid = inv.paymentStatus == "Payment Received";

                    return Card(
                      elevation: 2,
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text("Bill #${inv.invoiceNo}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.indigo)),
                                Chip(
                                  label: Text(
                                    inv.paymentStatus,
                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: isPaid ? Colors.green.shade900 : Colors.brown.shade900),
                                  ),
                                  backgroundColor: isPaid ? Colors.green.shade100 : Colors.amber.shade100,
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text("Billed To: ${inv.clientName}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            Text("Enclosed LRs (${inv.items.length}): ${inv.items.map((it) => it.lrNo).join(', ')}", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.blueGrey)),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text("Freight: ₹${inv.totalFreight.toInt()} | Labour: ₹${inv.totalLabour.toInt()} | Det: ₹${inv.totalDetention.toInt()}", style: const TextStyle(fontSize: 11)),
                                Text("Total Bill: ₹${inv.grandTotal.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.indigo)),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    icon: const Icon(Icons.print, size: 16),
                                    label: const Text("View & Print Bill"),
                                    onPressed: () => _showPrintableInvoiceDialog(inv),
                                  ),
                                ),
                                if (!isPaid) ...[
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      icon: const Icon(Icons.price_check, size: 16),
                                      label: const Text("Record Payment"),
                                      style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade800, foregroundColor: Colors.white),
                                      onPressed: () => _openRecordInvoicePaymentDialog(inv),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  double? _lookupRouteRateFromTable(ClientMasterModel client, String destCity, String tonnage) {
    final normCity = destCity.trim().toLowerCase();
    final matchedDest = client.destinations.cast<DestinationRateModel?>().firstWhere(
          (dest) => dest != null && dest.city.trim().toLowerCase() == normCity,
          orElse: () => null,
        );
    if (matchedDest == null) return null;

    final tUpper = tonnage.trim().toUpperCase();
    double rate = 0.0;
    if (tUpper.contains("9")) {
      rate = matchedDest.rate9MT;
    } else if (tUpper.contains("12")) {
      rate = matchedDest.rate12MT;
    } else if (tUpper.contains("16")) {
      rate = matchedDest.rate16MT;
    } else if (tUpper.contains("18")) {
      rate = matchedDest.rate18MT;
    } else if (tUpper.contains("21")) {
      rate = matchedDest.rate21MT;
    } else if (tUpper.contains("25")) {
      rate = matchedDest.rate25MT;
    } else {
      rate = matchedDest.rate16MT > 0 ? matchedDest.rate16MT : matchedDest.rate9MT;
    }
    if (rate <= 0) return null;
    return rate;
  }

  void _openCreateFreightInvoiceDialog() {
    if (_clients.isEmpty) {
      showAppCaution(context, "No Active Clients", "No active clients found in Client Master. Please add a client first.", isError: false);
      return;
    }

    final prefix = (_ownerProfile.lrPrefix.trim().isNotEmpty
            ? _ownerProfile.lrPrefix.trim()
            : CloudSyncService.activeTransporterId.replaceAll(RegExp(r'[^A-Z0-9]'), ''))
        .toUpperCase();

    int maxInvNum = 1000;
    for (var inv in _invoices) {
      final parts = inv.invoiceNo.split('/');
      if (parts.isNotEmpty) {
        final val = int.tryParse(parts.last);
        if (val != null && val > maxInvNum) maxInvNum = val;
      }
    }
    final invNoController = TextEditingController(text: "$prefix/2026-27/${maxInvNum + 1}");
    final dateController = TextEditingController(text: DateFormat('dd/MM/yy').format(DateTime.now()));

    final clientOptions = _clients.toList();
    String selectedClientName = clientOptions.first.name;

    final ownerOptions = _owners.isNotEmpty ? _owners : [_ownerProfile];
    String selectedBillingOwnerName = ownerOptions.any((o) => o.companyName == _ownerProfile.companyName)
        ? _ownerProfile.companyName
        : ownerOptions.first.companyName;

    final selectedLRNos = <String>{};
    final alreadyBilledLRNos = <String>{};
    for (var inv in _invoices) {
      for (var it in inv.items) {
        alreadyBilledLRNos.add(it.lrNo.trim().toLowerCase());
      }
    }

    List<LRModel> getUnbilledLRsForClient(String cName) {
      final normClient = cName.trim().toLowerCase();
      return _lrs.where((lr) {
        if (lr.consignorName.trim().toLowerCase() != normClient) return false;
        return !alreadyBilledLRNos.contains(lr.lrNo.trim().toLowerCase());
      }).toList();
    }

    final freightAvailableMap = <String, bool>{};
    final freightControllers = <String, TextEditingController>{};
    final unloadingControllers = <String, TextEditingController>{};
    final detentionDaysMap = <String, int>{};
    final detentionDatesSummaryMap = <String, String>{};
    final detentionAmountControllers = <String, TextEditingController>{};
    final otherAmountControllers = <String, TextEditingController>{};

    void rebuildControllersForClient(ClientMasterModel client) {
      freightAvailableMap.clear();
      freightControllers.clear();
      unloadingControllers.clear();
      detentionDaysMap.clear();
      detentionDatesSummaryMap.clear();
      detentionAmountControllers.clear();
      otherAmountControllers.clear();

      final lrsForC = getUnbilledLRsForClient(client.name);
      for (var lr in lrsForC) {
        final k = lr.lrNo.trim().toLowerCase();
        final matchingSheet = _balanceSheets.firstWhere(
          (s) => s.lrNo.trim().toLowerCase() == k,
          orElse: () => BalanceSheetModel(lrNo: lr.lrNo),
        );

        final double? routeRate = _lookupRouteRateFromTable(client, lr.toCity, lr.chargedTonnage);
        final bool rateOk = routeRate != null && routeRate > 0;
        freightAvailableMap[k] = rateOk;
        freightControllers[k] = TextEditingController(text: rateOk ? routeRate.toInt().toString() : "0");

        final double unloadingAmt = matchingSheet.unloadingVaraiCharges;
        final int detDays = matchingSheet.detentionDays;
        final double tableDetAmt = detDays > 0 ? client.calculateDetentionAmount(detDays, lr.chargedTonnage) : 0.0;

        detentionDaysMap[k] = detDays;
        detentionDatesSummaryMap[k] = (matchingSheet.reportingDate.isNotEmpty || matchingSheet.unloadingDate.isNotEmpty)
            ? "Rep: ${matchingSheet.reportingDate} • Unl: ${matchingSheet.unloadingDate} • Det: ${detDays}d"
            : "Detention: ${detDays}d";
        unloadingControllers[k] = TextEditingController(text: unloadingAmt.toInt().toString());
        detentionAmountControllers[k] = TextEditingController(text: tableDetAmt.toInt().toString());
        otherAmountControllers[k] = TextEditingController(text: "0");
      }
    }

    rebuildControllersForClient(clientOptions.first);
    final initialClientLRs = getUnbilledLRsForClient(selectedClientName);
    if (initialClientLRs.isNotEmpty) {
      selectedLRNos.add(initialClientLRs.first.lrNo.trim().toLowerCase());
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final matchedClient = clientOptions.firstWhere((c) => c.name == selectedClientName, orElse: () => clientOptions.first);
          final clientFilteredLRs = getUnbilledLRsForClient(selectedClientName);
          final chosenLRObjects = clientFilteredLRs.where((lr) => selectedLRNos.contains(lr.lrNo.trim().toLowerCase())).toList();

          double totalFreight = 0.0, totalUnloading = 0.0, totalDetention = 0.0, totalOthers = 0.0;
          bool anySelectedRateMissing = false;

          for (var lr in chosenLRObjects) {
            final k = lr.lrNo.trim().toLowerCase();
            final bool rateOk = freightAvailableMap[k] ?? false;
            final double fVal = double.tryParse(freightControllers[k]?.text.trim() ?? '0') ?? 0.0;
            if (!rateOk || fVal <= 0) {
              anySelectedRateMissing = true;
            }
            totalFreight += fVal;
            totalUnloading += double.tryParse(unloadingControllers[k]?.text.trim() ?? '0') ?? 0.0;
            totalDetention += double.tryParse(detentionAmountControllers[k]?.text.trim() ?? '0') ?? 0.0;
            totalOthers += double.tryParse(otherAmountControllers[k]?.text.trim() ?? '0') ?? 0.0;
          }
          final double grandTotal = totalFreight + totalUnloading + totalDetention + totalOthers;

          return AlertDialog(
            title: const Text("Generate Client Freight Tax Invoice", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(flex: 3, child: TextField(controller: invNoController, decoration: const InputDecoration(labelText: "Freight Bill No. *", border: OutlineInputBorder(), isDense: true))),
                        const SizedBox(width: 8),
                        Expanded(flex: 2, child: TextField(controller: dateController, decoration: const InputDecoration(labelText: "Bill Date *", border: OutlineInputBorder(), isDense: true))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: selectedClientName,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: "Select Client to Bill *", border: OutlineInputBorder(), isDense: true),
                      items: clientOptions.map((c) => DropdownMenuItem(value: c.name, child: Text(c.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)))).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          final nextClient = clientOptions.firstWhere((c) => c.name == val, orElse: () => clientOptions.first);
                          setModalState(() {
                            selectedClientName = val;
                            selectedLRNos.clear();
                            rebuildControllersForClient(nextClient);
                            final cLrs = getUnbilledLRsForClient(val);
                            if (cLrs.isNotEmpty) selectedLRNos.add(cLrs.first.lrNo.trim().toLowerCase());
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    ...clientFilteredLRs.map((lr) {
                      final k = lr.lrNo.trim().toLowerCase();
                      final isSelected = selectedLRNos.contains(k);
                      final bool hasPod = lr.podStatus == 'UPLOADED_CLEAN';
                      final bool rateOk = freightAvailableMap[k] ?? false;

                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        color: isSelected ? Colors.indigo.shade50 : Colors.white,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CheckboxListTile(
                                value: isSelected,
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text("LR #${lr.lrNo} (${lr.lorryNo}) • ${hasPod ? 'POD ✓' : 'No POD'}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                subtitle: Text("To: ${lr.toCity} • Wt: ${lr.chargedTonnage}\n${detentionDatesSummaryMap[k] ?? ''}", style: const TextStyle(fontSize: 11)),
                                onChanged: (val) {
                                  setModalState(() {
                                    if (val == true) selectedLRNos.add(k);
                                    else selectedLRNos.remove(k);
                                  });
                                },
                              ),
                              if (!rateOk)
                                Container(
                                  width: double.infinity,
                                  margin: const EdgeInsets.only(bottom: 6),
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: Colors.red.shade50,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: Colors.red.shade300),
                                  ),
                                  child: Text(
                                    "Freight amount not available for ${lr.toCity} (${lr.chargedTonnage}) in route table.",
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.red.shade900),
                                  ),
                                ),
                              if (isSelected) ...[
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: freightControllers[k],
                                        keyboardType: TextInputType.number,
                                        decoration: InputDecoration(
                                          labelText: rateOk ? "Route Freight (₹)" : "Freight amount not available",
                                          border: const OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                        onChanged: (_) => setModalState(() {}),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: TextField(
                                        controller: unloadingControllers[k],
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(labelText: "Unloading (₹)", border: OutlineInputBorder(), isDense: true),
                                        onChanged: (_) => setModalState(() {}),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: detentionAmountControllers[k],
                                        keyboardType: TextInputType.number,
                                        decoration: InputDecoration(labelText: "Detention (${detentionDaysMap[k] ?? 0}d table) ₹", border: const OutlineInputBorder(), isDense: true),
                                        onChanged: (_) => setModalState(() {}),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: TextField(
                                        controller: otherAmountControllers[k],
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(labelText: "Others (₹)", border: OutlineInputBorder(), isDense: true),
                                        onChanged: (_) => setModalState(() {}),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }),
                    const Divider(),
                    Text("GRAND TOTAL: ₹${grandTotal.toInt()}", style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.green.shade900)),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white),
                onPressed: () {
                  if (chosenLRObjects.isEmpty) return;
                  if (anySelectedRateMissing) {
                    showAppCaution(
                      context,
                      "Freight Amount Not Available",
                      "One or more selected LRs has no valid rate in the Freight-Route table. Update the Client Tariff Master first.",
                    );
                    return;
                  }
                  final items = chosenLRObjects.map((lr) {
                    final k = lr.lrNo.trim().toLowerCase();
                    final fAmt = double.tryParse(freightControllers[k]?.text.trim() ?? '0') ?? 0.0;
                    final uAmt = double.tryParse(unloadingControllers[k]?.text.trim() ?? '0') ?? 0.0;
                    final dAmt = double.tryParse(detentionAmountControllers[k]?.text.trim() ?? '0') ?? 0.0;
                    final oAmt = double.tryParse(otherAmountControllers[k]?.text.trim() ?? '0') ?? 0.0;
                    return FreightInvoiceItemModel(
                      lrNo: lr.lrNo,
                      lrDate: lr.date,
                      clientInvoiceRef: lr.clientInvoiceNo,
                      lorryNo: lr.lorryNo,
                      destination: lr.toCity,
                      weight: lr.chargedTonnage,
                      freightRate: fAmt,
                      labourCharges: uAmt,
                      detentionDays: detentionDaysMap[k] ?? 0,
                      detentionCharges: dAmt,
                      otherChargesAmount: oAmt,
                      totalAmount: fAmt + uAmt + dAmt + oAmt,
                    );
                  }).toList();

                  final inv = ClientFreightInvoiceModel(
                    transporterId: CloudSyncService.activeTransporterId,
                    invoiceNo: invNoController.text.trim(),
                    invoiceDate: dateController.text.trim(),
                    clientName: matchedClient.name,
                    clientAddress: matchedClient.address,
                    clientGst: matchedClient.gst,
                    billingOwnerName: selectedBillingOwnerName,
                    items: items,
                    totalFreight: totalFreight,
                    totalLabour: totalUnloading,
                    totalDetention: totalDetention,
                    totalOthers: totalOthers,
                    grandTotal: grandTotal,
                  );

                  setState(() => _invoices.insert(0, inv));
                  CloudSyncService.postClientInvoice(inv);
                  Navigator.pop(ctx);
                  _showPrintableInvoiceDialog(inv);
                },
                child: const Text("Generate & View A4 PDF"),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showPrintableInvoiceDialog(ClientFreightInvoiceModel inv) {
    final matchedOwner = _owners.firstWhere(
      (o) => o.companyName.trim().toLowerCase() == inv.billingOwnerName.trim().toLowerCase(),
      orElse: () => _ownerProfile,
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FreightInvoicePdfScreen(invoice: inv, owner: matchedOwner),
      ),
    );
  }

  void _openRecordInvoicePaymentDialog(ClientFreightInvoiceModel inv) {
    final utrController = TextEditingController(text: "HDFCCMS" + (8821000 + _invoices.length).toString());
    final recdController = TextEditingController(text: inv.grandTotal.toInt().toString());
    final tdsController = TextEditingController(text: (inv.grandTotal * 0.02).toInt().toString());
    final dateController = TextEditingController(text: DateFormat('dd/MM/yy').format(DateTime.now()));

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Record Client Payment (${inv.invoiceNo})"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: recdController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: "Payment Received (₹)", border: OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 8),
            TextField(controller: tdsController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: "TDS Deducted (₹)", border: OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 8),
            TextField(controller: utrController, decoration: const InputDecoration(labelText: "UTR Reference", border: OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 8),
            TextField(controller: dateController, decoration: const InputDecoration(labelText: "Payment Date", border: OutlineInputBorder(), isDense: true)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade800, foregroundColor: Colors.white),
            onPressed: () {
              final recd = double.tryParse(recdController.text.trim()) ?? inv.grandTotal;
              final tds = double.tryParse(tdsController.text.trim()) ?? 0.0;
              final utr = utrController.text.trim();
              final pDate = dateController.text.trim();
              setState(() {
                inv.paymentStatus = "Payment Received";
                inv.paymentReceived = recd;
                inv.tdsDeducted = tds;
                inv.paymentUtr = utr;
                inv.paymentDate = pDate;
              });
              CloudSyncService.recordClientInvoicePayment(
                invoiceNo: inv.invoiceNo,
                paymentReceived: recd,
                tdsDeducted: tds,
                paymentUtr: utr,
                paymentDate: pDate,
              );
              Navigator.pop(ctx);
            },
            child: const Text("Confirm Payment"),
          ),
        ],
      ),
    );
  }

  Widget _buildMastersAndTariffsTab() {
    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          Container(
            color: Colors.indigo.shade50,
            child: const TabBar(
              labelColor: Colors.indigo,
              indicatorColor: Colors.indigo,
              isScrollable: true,
              tabs: [
                Tab(icon: Icon(Icons.domain), text: "Client Tariff Master"),
                Tab(icon: Icon(Icons.location_on), text: "Dest. Consignees"),
                Tab(icon: Icon(Icons.local_shipping), text: "Broker Profiles"),
                Tab(icon: Icon(Icons.business), text: "Firm Profile & LR Terms"),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildClientMaster(),
                _buildDestinationConsigneesMaster(),
                _buildBrokerMaster(),
                _buildOwnerMaster(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClientMaster() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          color: Colors.indigo.shade50,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text("Contracted Clients: ${_clients.length}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.indigo)),
              ElevatedButton.icon(
                icon: const Icon(Icons.add, size: 16),
                label: const Text("Add Client & Rates"),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                onPressed: () => _openAddClientDialog(),
              ),
            ],
          ),
        ),
        Expanded(
          child: _clients.isEmpty
              ? const Center(child: Text("No clients configured yet. Tap 'Add Client & Rates'.", style: TextStyle(color: Colors.grey)))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _clients.length,
                  itemBuilder: (context, index) {
                    final c = _clients[index];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo)),
                        subtitle: Text("${c.address} • ${c.destinations.length} contracted lanes"),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                          onPressed: () {
                            CloudSyncService.deleteClientFromCloud(c.name);
                            setState(() => _clients.removeAt(index));
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _openAddClientDialog() {
    final nameCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    final gstCtrl = TextEditingController();
    final bulkCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Add Client & Contracted Lane Rates"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: "Client Company Name *", border: OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: addrCtrl, decoration: const InputDecoration(labelText: "Factory Address *", border: OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: gstCtrl, decoration: const InputDecoration(labelText: "Client GSTIN", border: OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 8),
              TextField(
                controller: bulkCtrl,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: "Lane Rates (City, KM, 9MT, 12MT, 16MT, 18MT)",
                  hintText: "PUNE, 250, 14500, 19500, 25000, 27500",
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
          ElevatedButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              final dests = <DestinationRateModel>[];
              for (final line in bulkCtrl.text.trim().split('\n')) {
                final p = line.split(',').map((s) => s.trim()).toList();
                if (p.length >= 5) {
                  dests.add(DestinationRateModel(
                    city: p[0].toUpperCase(),
                    km: int.tryParse(p[1]) ?? 0,
                    rate9MT: double.tryParse(p[2]) ?? 0,
                    rate12MT: double.tryParse(p[3]) ?? 0,
                    rate16MT: double.tryParse(p[4]) ?? 0,
                    rate18MT: p.length > 5 ? (double.tryParse(p[5]) ?? 0) : 0,
                  ));
                }
              }
              final newC = ClientMasterModel(
                transporterId: CloudSyncService.activeTransporterId,
                name: nameCtrl.text.trim(),
                address: addrCtrl.text.trim(),
                gst: gstCtrl.text.trim().toUpperCase(),
                phone: "",
                destinations: dests,
              );
              setState(() => _clients.add(newC));
              CloudSyncService.postClient(newC);
              Navigator.pop(ctx);
            },
            child: const Text("Save Client"),
          ),
        ],
      ),
    );
  }


  Widget _buildDestinationConsigneesMaster() {
    final rows = const >[];
    for (final c in _clients) {
      final dests = c.destinations.map((d) => d.city.trim().toUpperCase()).where((s) => s.isNotEmpty).toSet().toList()..sort();
      for (final dest in dests) {
        final consList = CloudSyncService.getConsigneesForDestination(c.name, dest);
        for (final mc in consList) {
          rows.add({
            'id': mc['id'] ?? '',
            'client': c.name,
            'destination': dest,
            'name': mc['name'] ?? '',
            'address': mc['address'] ?? '',
          });
        }
      }
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          color: Colors.indigo.shade50,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text("Saved Consignees: ${rows.length}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.indigo)),
              ElevatedButton.icon(
                icon: const Icon(Icons.add, size: 16),
                label: const Text("Add / Edit Consignee"),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                onPressed: () => _openDestinationConsigneeDialog(),
              ),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text("No Destination-Consignees saved yet.", style: TextStyle(color: Colors.grey)))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: rows.length,
                  itemBuilder: (context, idx) {
                    final r = rows[idx];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text("${r['name']} (${r['destination']})", style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text("${r['client']} • ${r['address']}"),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit_outlined, color: Colors.indigo),
                              onPressed: () => _openDestinationConsigneeDialog(existing: Map<String, String>.from(r)),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              onPressed: () async {
                                await CloudSyncService.deleteDestinationConsignee(
                                  r['id'] ?? '',
                                  r['client'] ?? '',
                                  r['destination'] ?? '',
                                );
                                setState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _openDestinationConsigneeDialog({Map<String, String>? existing}) {
    if (_clients.isEmpty) return;
    String selectedClient = existing?['client'] ?? _clients.first.name;
    final destCtrl = TextEditingController(text: existing?['destination'] ?? '');
    final nameCtrl = TextEditingController(text: existing?['name'] ?? '');
    final addrCtrl = TextEditingController(text: existing?['address'] ?? '');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: Text(existing == null ? "Add Destination Consignee" : "Edit Destination Consignee"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: _clients.any((c) => c.name == selectedClient) ? selectedClient : _clients.first.name,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: "Client Factory *", border: OutlineInputBorder(), isDense: true),
                  items: _clients.map((c) => DropdownMenuItem(value: c.name, child: Text(c.name, style: const TextStyle(fontSize: 12)))).toList(),
                  onChanged: (v) {
                    if (v != null) setDlgState(() => selectedClient = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(controller: destCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: "Destination City *", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: "Consignee Name *", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: addrCtrl, maxLines: 2, decoration: const InputDecoration(labelText: "Consignee Address *", border: OutlineInputBorder(), isDense: true)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: () async {
                if (destCtrl.text.trim().isEmpty || nameCtrl.text.trim().isEmpty) return;
                await CloudSyncService.upsertDestinationConsignee(
                  existingId: existing?['id'],
                  clientName: selectedClient,
                  destination: destCtrl.text.trim().toUpperCase(),
                  consigneeName: nameCtrl.text.trim(),
                  consigneeAddress: addrCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                setState(() {});
              },
              child: const Text("Save"),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBrokerMaster() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          color: Colors.indigo.shade50,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text("Brokers Directory: ${_brokers.length}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.blueGrey)),
              ElevatedButton.icon(
                icon: const Icon(Icons.add, size: 16),
                label: const Text("Add Broker"),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.blueGrey.shade900, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                onPressed: _openAddBrokerDialog,
              ),
            ],
          ),
        ),
        Expanded(
          child: _brokers.isEmpty
              ? const Center(child: Text("No brokers added yet.", style: TextStyle(color: Colors.grey)))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _brokers.length,
                  itemBuilder: (context, index) {
                    final b = _brokers[index];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text("Phone: ${b.phone} • A/C: ${b.accountNo} (${b.ifsc}) • PAN: ${b.pan}"),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit_outlined, color: Colors.indigo),
                              tooltip: "Edit Broker",
                              onPressed: () => _openEditBrokerDialog(b, index),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              tooltip: "Delete Broker",
                              onPressed: () {
                                CloudSyncService.deleteBrokerFromCloud(b.name);
                                setState(() => _brokers.removeAt(index));
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }


  void _openEditBrokerDialog(BrokerMasterModel b, int index) {
    final originalName = b.name;
    final nameCtrl = TextEditingController(text: b.name);
    final ownerCtrl = TextEditingController(text: b.ownerName);
    final phoneCtrl = TextEditingController(text: b.phone);
    final addrCtrl = TextEditingController(text: b.address);
    final beneCtrl = TextEditingController(text: b.beneficiaryName.isNotEmpty ? b.beneficiaryName : b.name);
    final bankCtrl = TextEditingController(text: b.bankName);
    final acctCtrl = TextEditingController(text: b.accountNo);
    final acctTypeCtrl = TextEditingController(text: b.accountType.isNotEmpty ? b.accountType : "Current");
    final ifscCtrl = TextEditingController(text: b.ifsc);
    final panCtrl = TextEditingController(text: b.pan);
    String tdsVal = (b.tdsApplicable.toUpperCase() == "YES") ? "YES" : "NO";

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: const Text("Edit Broker Profile", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: "Broker Name *", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: ownerCtrl, decoration: const InputDecoration(labelText: "Proprietor / Contact Name", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: "Phone", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: addrCtrl, maxLines: 2, decoration: const InputDecoration(labelText: "Address", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: beneCtrl, decoration: const InputDecoration(labelText: "Beneficiary Name", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: bankCtrl, decoration: const InputDecoration(labelText: "Bank Name", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: acctCtrl, decoration: const InputDecoration(labelText: "Account No.", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: ifscCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: "IFSC Code", border: OutlineInputBorder(), isDense: true))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: acctTypeCtrl, decoration: const InputDecoration(labelText: "Account Type", border: OutlineInputBorder(), isDense: true))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: panCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: "PAN", border: OutlineInputBorder(), isDense: true))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: tdsVal,
                        decoration: const InputDecoration(labelText: "TDS", border: OutlineInputBorder(), isDense: true),
                        items: const [
                          DropdownMenuItem(value: "NO", child: Text("NO")),
                          DropdownMenuItem(value: "YES", child: Text("YES")),
                        ],
                        onChanged: (v) {
                          if (v != null) setDlgState(() => tdsVal = v);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white),
              onPressed: () {
                final newName = nameCtrl.text.trim();
                if (newName.isEmpty) return;
                final updated = BrokerMasterModel(
                  transporterId: b.transporterId.isNotEmpty ? b.transporterId : CloudSyncService.activeTransporterId,
                  name: newName,
                  ownerName: ownerCtrl.text.trim(),
                  phone: phoneCtrl.text.trim(),
                  address: addrCtrl.text.trim(),
                  beneficiaryName: beneCtrl.text.trim().isNotEmpty ? beneCtrl.text.trim() : newName,
                  bankName: bankCtrl.text.trim().isNotEmpty ? bankCtrl.text.trim() : "Bank",
                  accountNo: acctCtrl.text.trim(),
                  accountType: acctTypeCtrl.text.trim().isNotEmpty ? acctTypeCtrl.text.trim() : "Current",
                  ifsc: ifscCtrl.text.trim().toUpperCase(),
                  chequeStatus: b.chequeStatus,
                  pan: panCtrl.text.trim().toUpperCase(),
                  panCopyStatus: b.panCopyStatus,
                  tdsApplicable: tdsVal,
                  declarationDate: b.declarationDate,
                );
                setState(() {
                  if (index >= 0 && index < _brokers.length) {
                    _brokers[index] = updated;
                  }
                });
                CloudSyncService.postBroker(updated, previousName: originalName);
                Navigator.pop(ctx);
              },
              child: const Text("Save Changes"),
            ),
          ],
        ),
      ),
    );
  }

  void _openAddBrokerDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final acctCtrl = TextEditingController();
    final ifscCtrl = TextEditingController();
    final panCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Add New Broker"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: "Broker Name *", border: OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 8),
            TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: "Phone *", border: OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 8),
            TextField(controller: acctCtrl, decoration: const InputDecoration(labelText: "Account No *", border: OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 8),
            TextField(controller: ifscCtrl, decoration: const InputDecoration(labelText: "IFSC *", border: OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 8),
            TextField(controller: panCtrl, decoration: const InputDecoration(labelText: "PAN", border: OutlineInputBorder(), isDense: true)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
          ElevatedButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              final b = BrokerMasterModel(
                transporterId: CloudSyncService.activeTransporterId,
                name: nameCtrl.text.trim(),
                phone: phoneCtrl.text.trim(),
                address: "",
                bankName: "Bank",
                accountNo: acctCtrl.text.trim(),
                ifsc: ifscCtrl.text.trim().toUpperCase(),
                pan: panCtrl.text.trim().toUpperCase(),
              );
              setState(() => _brokers.add(b));
              CloudSyncService.postBroker(b);
              Navigator.pop(ctx);
            },
            child: const Text("Save Broker"),
          ),
        ],
      ),
    );
  }

  Widget _buildOwnerMaster() {
    final ownerList = _owners.isNotEmpty ? _owners : [_ownerProfile];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("Firm Letterhead & Custom LR Terms (${ownerList.length})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.indigo)),
          const SizedBox(height: 10),
          ...ownerList.map((o) => Card(
            elevation: 2,
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: Text("${o.companyName} (Prefix: ${o.lrPrefix})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.indigo))),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.edit, size: 15),
                        label: const Text("Edit Firm & LR Terms"),
                        onPressed: () => _openEditOwnerDialog(o),
                      ),
                    ],
                  ),
                  Text(o.address, style: const TextStyle(fontSize: 12)),
                  Text("GSTIN: ${o.gstin.isNotEmpty ? o.gstin : 'Unregistered / RCM'} • PAN: ${o.pan}", style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  if (o.customLrTerms.isNotEmpty) ...[
                    const Divider(),
                    Text("Custom LR Terms:\n${o.customLrTerms}", style: const TextStyle(fontSize: 11, color: Colors.blueGrey)),
                  ],
                ],
              ),
            ),
          )).toList(),
        ],
      ),
    );
  }

  void _openEditOwnerDialog(TransporterOwnerProfileModel p) {
    final nameCtrl = TextEditingController(text: p.companyName);
    final prefixCtrl = TextEditingController(text: p.lrPrefix.isNotEmpty ? p.lrPrefix : "LMX");
    final addrCtrl = TextEditingController(text: p.address);
    final gstinCtrl = TextEditingController(text: p.gstin);
    final panCtrl = TextEditingController(text: p.pan);
    final phoneCtrl = TextEditingController(text: p.phone);
    final bankNameCtrl = TextEditingController(text: p.bankName);
    final acctCtrl = TextEditingController(text: p.bankAccountNo);
    final ifscCtrl = TextEditingController(text: p.bankIfsc);
    final termsCtrl = TextEditingController(text: p.customLrTerms);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Edit Firm & Custom LR Terms", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: "Firm / Company Name *", border: OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: prefixCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: "Running LR Prefix (e.g. APX) *", border: OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: addrCtrl, maxLines: 2, decoration: const InputDecoration(labelText: "Registered Office Address (Determines Jurisdiction) *", border: OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: gstinCtrl, decoration: const InputDecoration(labelText: "15-Digit GSTIN", border: OutlineInputBorder(), isDense: true))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: panCtrl, decoration: const InputDecoration(labelText: "PAN Number *", border: OutlineInputBorder(), isDense: true))),
                ],
              ),
              const SizedBox(height: 8),
              TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: "Contact Phone *", border: OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: bankNameCtrl, decoration: const InputDecoration(labelText: "Bank Name", border: OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: acctCtrl, decoration: const InputDecoration(labelText: "Account No.", border: OutlineInputBorder(), isDense: true))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: ifscCtrl, decoration: const InputDecoration(labelText: "IFSC Code", border: OutlineInputBorder(), isDense: true))),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: termsCtrl,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: "Custom Terms & Conditions Printed on LR PDF (Optional)",
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white),
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              setState(() {
                p.companyName = nameCtrl.text.trim();
                p.lrPrefix = prefixCtrl.text.trim().isNotEmpty ? prefixCtrl.text.trim().toUpperCase() : "LMX";
                p.address = addrCtrl.text.trim();
                p.gstin = gstinCtrl.text.trim().toUpperCase();
                p.pan = panCtrl.text.trim().toUpperCase();
                p.phone = phoneCtrl.text.trim();
                p.bankName = bankNameCtrl.text.trim();
                p.bankAccountNo = acctCtrl.text.trim();
                p.bankIfsc = ifscCtrl.text.trim().toUpperCase();
                p.customLrTerms = termsCtrl.text.trim();
                if (p.isPrimary) _ownerProfile = p;
              });
              CloudSyncService.saveOwnerProfile(p);
              Navigator.pop(ctx);
            },
            child: const Text("Save Firm & LR Terms"),
          ),
        ],
      ),
    );
  }
}
