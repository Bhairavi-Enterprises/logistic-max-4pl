import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'models.dart';
import 'cloud_sync.dart';
import 'lr_pdf_view.dart';

void main() {
  runApp(const FieldStaffApp());
}

class FieldStaffApp extends StatelessWidget {
  const FieldStaffApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Logistic_Max - Field Staff Operations',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.blueGrey,
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const FieldStaffHomeScreen(),
    );
  }
}

class FieldStaffHomeScreen extends StatefulWidget {
  const FieldStaffHomeScreen({Key? key}) : super(key: key);

  @override
  State<FieldStaffHomeScreen> createState() => _FieldStaffHomeScreenState();
}

class _FieldStaffHomeScreenState extends State<FieldStaffHomeScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  bool _protectedViewsUnlocked = false;
  bool _isLoadingSession = true;
  bool _isAuthenticating = false;
  String? _loginErrorMsg;

  final TextEditingController _loginTidCtrl = TextEditingController(text: 'TRN-01');
  final TextEditingController _loginPinCtrl = TextEditingController(text: '1111');

  final Set<String> _locallyDeletedIndentNos = {};
  String _selectedMasterOwnerFilter = "All Entities";
  String _masterRegisterSearchQuery = "";
  Timer? _pollingTimer;
  String _memoStatusFilter = "Pending";
  String _memoSearchQuery = "";
  String _sheetStatusFilter = "Pending";
  String _sheetSearchQuery = "";

  final List<ClientFreightInvoiceModel> _invoices = [];
  final List<BrokerMasterModel> _brokers = [];
  final List<ClientMasterModel> _clients = [];
  final List<TransporterOwnerProfileModel> _owners = [];
  TransporterOwnerProfileModel _ownerProfile = TransporterOwnerProfileModel();
  String _selectedClientFilter = "All Clients";

  final String _lrSearchQuery = "";
  DateTimeRange? _selectedDateRange;
  String _lrPrintFilter = "Ready to Print";

  final List<LRModel> _lrs = [];
  final List<FreightMemoModel> _memos = [];
  final List<IndentModel> _indents = [];
  final List<BalanceSheetModel> _balanceSheets = [];
  final List<MasterBookingRecord> _records = [];

  bool _isIndentOver30Days(String dateStr) {
    try {
      DateTime? dt;
      if (dateStr.contains("-")) {
        final p = dateStr.split("-");
        if (p[0].length == 4) {
          dt = DateTime.parse(dateStr);
        } else {
          dt = DateTime(int.parse(p[2]), int.parse(p[1]), int.parse(p[0]));
        }
      } else if (dateStr.contains("/")) {
        final p = dateStr.split("/");
        int y = int.parse(p[2]);
        if (y < 100) y += 2000;
        dt = DateTime(y, int.parse(p[1]), int.parse(p[0]));
      }
      if (dt != null) {
        return DateTime.now().difference(dt).inDays >= 30;
      }
    } catch (_) {}
    return false;
  }

  DateTime? _parseAnyDate(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final iso = DateTime.tryParse(s);
    if (iso != null) return DateTime(iso.year, iso.month, iso.day);
    final parts = s.split(RegExp(r'[-/]'));
    if (parts.length == 3) {
      try {
        int d, m, y;
        if (parts[0].length == 4) {
          y = int.parse(parts[0]);
          m = int.parse(parts[1]);
          d = int.parse(parts[2]);
        } else {
          d = int.parse(parts[0]);
          m = int.parse(parts[1]);
          y = int.parse(parts[2]);
          if (y < 100) y += 2000;
        }
        return DateTime(y, m, d);
      } catch (_) {}
    }
    return null;
  }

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
        _protectedViewsUnlocked = false;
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
        _indents.clear();
        _lrs.clear();
        _memos.clear();
        _balanceSheets.clear();
        _brokers.clear();
        _clients.clear();
        _owners.clear();
        _invoices.clear();
        _records.clear();
        _protectedViewsUnlocked = false;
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
            content: Text("Wi-Fi Restored: Synced $flushed cached offline record(s) to Cloud!"),
            backgroundColor: Colors.green.shade800,
            duration: const Duration(seconds: 5),
          ),
        );
      }
      final results = await Future.wait([
        CloudSyncService.fetchIndents(),
        CloudSyncService.fetchLRs(),
        CloudSyncService.fetchFreightMemos(),
        CloudSyncService.fetchMasterBookings(),
        CloudSyncService.fetchBalanceSheets(),
        CloudSyncService.fetchBrokers(),
        CloudSyncService.fetchClients(),
        CloudSyncService.fetchAllOwnerProfiles(),
        CloudSyncService.fetchClientInvoices(),
        CloudSyncService.fetchBrokerTrucks(),
        CloudSyncService.fetchDestinationConsignees(),
      ]);
      final cloudList = results[0] as List<IndentModel>;
      final cloudLrs = results[1] as List<LRModel>;
      final cloudMemos = results[2] as List<FreightMemoModel>;
      final cloudBookings = results[3] as List<MasterBookingRecord>;
      final cloudSheets = results[4] as List<BalanceSheetModel>;
      final cloudBrokers = results[5] as List<BrokerMasterModel>;
      final cloudClients = results[6] as List<ClientMasterModel>;
      final cloudOwners = results[7] as List<TransporterOwnerProfileModel>;
      final cloudInvs = results[8] as List<ClientFreightInvoiceModel>;

      for (var c in cloudList) {
        if (_locallyDeletedIndentNos.contains(c.indentNo.trim().toLowerCase())) {
          c.status = "Deleted";
        }
      }
      final joined = RelationalMasterDatabase.buildJoinedRegister(
        indents: cloudList,
        lrs: cloudLrs,
        memos: cloudMemos,
        balanceSheets: cloudSheets,
        invoices: cloudInvs,
      );

      if (mounted) {
        setState(() {
          _indents
            ..clear()
            ..addAll(cloudList);
          _lrs
            ..clear()
            ..addAll(cloudLrs);
          _memos
            ..clear()
            ..addAll(cloudMemos);
          _balanceSheets
            ..clear()
            ..addAll(cloudSheets);
          _brokers
            ..clear()
            ..addAll(cloudBrokers);
          _clients
            ..clear()
            ..addAll(cloudClients);
          if (cloudOwners.isNotEmpty) {
            _owners
              ..clear()
              ..addAll(cloudOwners);
            _ownerProfile = cloudOwners.firstWhere((o) => o.isPrimary, orElse: () => cloudOwners.first);
          }
          _invoices
            ..clear()
            ..addAll(cloudInvs);
          _records
            ..clear()
            ..addAll(joined.isNotEmpty ? joined : cloudBookings);
        });
      }
    } catch (_) {}
  }

  Future<void> _acceptDespatchDeletionRequest(IndentModel ind) async {
    final nowAudit = DateFormat('dd-MM-yyyy HH:mm:ss').format(DateTime.now());
    final no = ind.indentNo.trim().toLowerCase();
    _locallyDeletedIndentNos.add(no);
    setState(() {
      ind.status = "Deleted";
      ind.deletedTimestamp = nowAudit;
      ind.deletionNote = "Deletion accepted by Field Staff";
    });
    await CloudSyncService.deleteIndentFromCloud(
      ind.indentNo,
      deletionNote: "Deletion accepted by Field Staff",
      deletedTimestamp: nowAudit,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Deletion accepted for ${ind.indentNo} (kept in audit trail)."), backgroundColor: Colors.green.shade800),
      );
    }
  }

  Future<void> _declineDespatchDeletionRequest(IndentModel ind) async {
    setState(() {
      ind.status = "Fulfilled";
      ind.deletionNote = "";
    });
    await CloudSyncService.updateIndentStatusWithNote(ind.indentNo, "Fulfilled", deletionNote: "");
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Deletion declined; ${ind.indentNo} remains Fulfilled.")),
      );
    }
  }

  void _openProtectedTab(int targetIdx, String title) {
    if (_protectedViewsUnlocked) {
      setState(() => _currentIndex = targetIdx);
      return;
    }
    final pinCtrl = TextEditingController();
    String? errText;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.lock_outline, color: Colors.indigo),
              const SizedBox(width: 8),
              Expanded(child: Text("Unlock $title", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Enter Tenant Security PIN to access Financial & Register views:",
                style: TextStyle(fontSize: 12, color: Colors.blueGrey),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pinCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                maxLength: 4,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: "4-Digit Security PIN *",
                  errorText: errText,
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.pin),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
            ElevatedButton.icon(
              icon: const Icon(Icons.lock_open, size: 16),
              label: const Text("Unlock"),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white),
              onPressed: () {
                final expectedPin = CloudSyncService.activeTenant?.accessPin.trim() ?? _ownerProfile.setupPin.trim();
                if (pinCtrl.text.trim() == expectedPin || pinCtrl.text.trim() == _ownerProfile.setupPin.trim()) {
                  Navigator.pop(ctx);
                  setState(() {
                    _protectedViewsUnlocked = true;
                    _currentIndex = targetIdx;
                  });
                } else {
                  setDlgState(() => errText = "Incorrect PIN. Try again.");
                }
              },
            ),
          ],
        ),
      ),
    );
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
                        decoration: BoxDecoration(color: Colors.green.shade100, borderRadius: BorderRadius.circular(6)),
                        child: Text("4PL MULTI-TENANT", style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.green.shade900)),
                      ),
                      const Text("Field Staff APK", style: TextStyle(fontSize: 11, color: Colors.blueGrey, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text("Logistic_Max Carrier Login", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: Colors.indigo)),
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
                    label: Text(_isAuthenticating ? "Authenticating..." : "Enter Isolated Carrier Workspace", style: const TextStyle(fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade800,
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
              "Field Staff Operations • Sequential LRs & POD Upload",
              style: TextStyle(fontSize: 10.5, color: Colors.white70),
            ),
          ],
        ),
        backgroundColor: Colors.blueGrey.shade900,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: "Sync Live Cloud Status",
            onPressed: () {
              _refreshFromCloud();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Live Operational Data Synced with Cloud"), duration: Duration(seconds: 1)),
              );
            },
          ),
          PopupMenuButton<String>(
            icon: Icon(_protectedViewsUnlocked ? Icons.lock_open : Icons.more_vert),
            tooltip: "Protected Accounts & Tenant Menu",
            onSelected: (val) {
              if (val == 'register') _openProtectedTab(2, "Master Register");
              else if (val == 'memos') _openProtectedTab(3, "Freight Memos");
              else if (val == 'sheets') _openProtectedTab(4, "Balance Sheets");
              else if (val == 'lock') {
                setState(() {
                  _protectedViewsUnlocked = false;
                  if (_currentIndex > 1) _currentIndex = 0;
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Protected views locked"), duration: Duration(seconds: 2)),
                );
              } else if (val == 'switch_tenant') {
                _handleTenantLogout();
              }
            },
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'register',
                child: Row(
                  children: [
                    Icon(_protectedViewsUnlocked ? Icons.table_chart : Icons.lock_outline, size: 18, color: Colors.indigo),
                    const SizedBox(width: 8),
                    const Text("Master Register", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'memos',
                child: Row(
                  children: [
                    Icon(_protectedViewsUnlocked ? Icons.request_quote : Icons.lock_outline, size: 18, color: Colors.teal),
                    const SizedBox(width: 8),
                    const Text("Freight Memos (Advance)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'sheets',
                child: Row(
                  children: [
                    Icon(_protectedViewsUnlocked ? Icons.account_balance_wallet : Icons.lock_outline, size: 18, color: Colors.deepPurple),
                    const SizedBox(width: 8),
                    const Text("Balance Payment Sheets", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ],
                ),
              ),
              if (_protectedViewsUnlocked) ...[
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'lock',
                  child: Row(
                    children: [
                      Icon(Icons.lock, size: 18, color: Colors.red),
                      SizedBox(width: 8),
                      Text("Lock Protected Views", style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 12)),
                    ],
                  ),
                ),
              ],
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'switch_tenant',
                child: Row(
                  children: [
                    Icon(Icons.swap_horiz, size: 18, color: Colors.deepOrange),
                    SizedBox(width: 8),
                    Text("Switch Tenant / Logout", style: TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.bold, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          _buildClientNotificationBar(),
          if (_currentIndex == 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              color: Colors.blueGrey.shade50,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text("Carrier Indents Desk", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.blueGrey)),
                  ElevatedButton.icon(
                    onPressed: _openFieldStaffPlaceIndentDialog,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.amber.shade700,
                      foregroundColor: Colors.black,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text("Place New Indent", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ],
              ),
            ),
          Expanded(child: _buildSelectedTab()),
        ],
      ),
      floatingActionButton: _currentIndex == 3
          ? FloatingActionButton.extended(
              onPressed: _openCreateFreightMemoDialog,
              backgroundColor: Colors.blueGrey.shade900,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text("New Freight Memo", style: TextStyle(fontWeight: FontWeight.bold)),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex <= 1 ? _currentIndex : 0,
        onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment),
            label: "Indents Desk",
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: "LRs & POD Upload",
          ),
        ],
      ),
    );
  }

  int _getPendingCountForClient(String clientName) {
    return _indents.where((ind) {
      final isPending = ind.status == "Pending Placement" && ind.assignedTruckNo.trim().isEmpty;
      if (!isPending) return false;
      if (clientName == "All Clients") return true;
      return ind.clientName.trim().toLowerCase() == clientName.trim().toLowerCase();
    }).length;
  }

  void _openClientSelectorSheet() {
    final Map<String, String> clientNamesMap = {};
    for (var c in _clients) {
      if (c.name.trim().isNotEmpty) {
        clientNamesMap[c.name.trim().toLowerCase()] = c.name.trim();
      }
    }
    final allClientOptions = ["All Clients", ...clientNamesMap.values];

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text("Select Client Factory / Plant", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.indigo)),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            const Text(
              "Clients with new unfulfilled indents are highlighted below:",
              style: TextStyle(fontSize: 12, color: Colors.blueGrey),
            ),
            const SizedBox(height: 10),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: allClientOptions.length,
                itemBuilder: (context, idx) {
                  final cname = allClientOptions[idx];
                  final pendingCnt = _getPendingCountForClient(cname);
                  final bool isSelected = _selectedClientFilter.trim().toLowerCase() == cname.trim().toLowerCase();
                  final bool hasNewIndent = pendingCnt > 0 && cname != "All Clients";

                  ClientMasterModel? matchedMaster;
                  for (var c in _clients) {
                    if (c.name.trim().toLowerCase() == cname.trim().toLowerCase()) {
                      matchedMaster = c;
                      break;
                    }
                  }

                  return Card(
                    elevation: hasNewIndent ? 3 : 1,
                    color: hasNewIndent
                        ? Colors.amber.shade100
                        : (isSelected ? Colors.indigo.shade50 : Colors.white),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(
                        color: hasNewIndent
                            ? Colors.deepOrange
                            : (isSelected ? Colors.indigo : Colors.grey.shade300),
                        width: hasNewIndent || isSelected ? 1.8 : 1.0,
                      ),
                    ),
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        cname == "All Clients" ? Icons.apps : Icons.factory,
                        color: hasNewIndent ? Colors.deepOrange : Colors.indigo,
                      ),
                      title: Text(
                        cname,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: hasNewIndent ? Colors.brown.shade900 : Colors.black87,
                        ),
                      ),
                      subtitle: matchedMaster != null && matchedMaster.address.isNotEmpty
                          ? Text(matchedMaster.address, style: const TextStyle(fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis)
                          : (cname == "All Clients" ? const Text("Show indents & LRs across all factories", style: TextStyle(fontSize: 11)) : null),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (pendingCnt > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: hasNewIndent ? Colors.deepOrange : Colors.indigo,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                "$pendingCnt New",
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11),
                              ),
                            ),
                          if (isSelected) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.check_circle, color: Colors.indigo, size: 20),
                          ],
                        ],
                      ),
                      onTap: () {
                        setState(() {
                          _selectedClientFilter = cname;
                        });
                        Navigator.pop(ctx);
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClientNotificationBar() {
    final totalNewIndents = _getPendingCountForClient("All Clients");
    final clientsWithNew = <String>{};
    for (var ind in _indents) {
      if (ind.status == "Pending Placement" && ind.assignedTruckNo.trim().isEmpty && ind.clientName.trim().isNotEmpty) {
        clientsWithNew.add(ind.clientName.trim());
      }
    }

    return InkWell(
      onTap: _openClientSelectorSheet,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: totalNewIndents > 0 ? Colors.amber.shade100 : Colors.indigo.shade50,
          border: Border(
            bottom: BorderSide(
              color: totalNewIndents > 0 ? Colors.deepOrange.shade300 : Colors.indigo.shade200,
              width: 1.2,
            ),
          ),
        ),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  Icons.factory,
                  size: 22,
                  color: totalNewIndents > 0 ? Colors.deepOrange.shade800 : Colors.indigo.shade900,
                ),
                if (totalNewIndents > 0)
                  Positioned(
                    right: -6,
                    top: -5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.red.shade700,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        "$totalNewIndents",
                        style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text("Client Filter: ", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.blueGrey)),
                      Expanded(
                        child: Text(
                          _selectedClientFilter,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.indigo),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  if (totalNewIndents > 0)
                    Text(
                      "$totalNewIndents New Indent(s) from: ${clientsWithNew.join(', ')} (Tap to view)",
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.deepOrange.shade900),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    )
                  else
                    const Text(
                      "Tap here to switch Client Factory or view client-wise indents",
                      style: TextStyle(fontSize: 10.5, color: Colors.blueGrey),
                    ),
                ],
              ),
            ),
            const Icon(Icons.arrow_drop_down_circle_outlined, color: Colors.indigo, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedTab() {
    switch (_currentIndex) {
      case 0:
        return _buildIndentsDesk();
      case 1:
        return _buildLRGenerator();
      case 2:
        return _buildMasterRegister();
      case 3:
        return _buildFreightMemos();
      case 4:
        return _buildBalanceSheetsTab();
      default:
        return _buildIndentsDesk();
    }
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
    buffer.writeln("Transporter Entity,Indent No,Date of Indent,Placement Date,Truck No,LR No,LR Date,Charged Wt,No of Cases,Consignor Name,Consignor Address,Consignee Name,Consignee Address,Customer Material Challan No,Broker Name,Driver Name,Driver Mobile No,Agreed Hire Charge,FM No,FM Date,Advance Amount,Advance Beneficiary,Beneficiary Account No,Beneficiary IFSC Code,Advance Amount Actually Paid,Date of Payment,Bank Remittance UTR Ref No,Pending Balance,Varai,Detention at Factory,Detention at Destination,Other Charges,Breakage,Mamul,Balance Sheet No,Balance Sheet Date,Balance Beneficiary,Balance Beneficiary Account No,Balance Beneficiary IFSC Code,Balance Amount Actually Paid,Date of Balance Payment,Bank Remittance Ref UTR No (Balance),POD Status,Freight Tax Bill Status,Trip Status");
    for (var r in rows) {
      final billStatus = r.clientInvoiceNo.trim().isNotEmpty ? "Freight Bill Raised (${r.clientInvoiceNo})" : "Pending Billing";
      buffer.writeln('\"${r.transporterOwnerName}\",${r.indentNo},${r.indentDate},${r.placementDate},${r.lorryNo},${r.lrNo},${r.lrDate},\"${r.weight}\",${r.pkgs},\"${r.consignor}\",\"${r.consignorAddress}\",\"${r.consignee}\",\"${r.consigneeAddress}\",${r.customerMaterialInvoiceNo},\"${r.brokerName}\",\"${r.driverName}\",${r.driverMobile},${r.agreedHire.toInt()},${r.fmNo},${r.fmDate},${r.advanceAmount.toInt()},\"${r.advanceBeneficiary}\",${r.advanceAccountNo},${r.advanceIfsc},${r.actualAdvancePaid.toInt()},${r.advancePaymentDate},${r.advanceUtr},${r.pendingBalance.toInt()},${r.varai.toInt()},${r.detentionFactory.toInt()},${r.detentionDestination.toInt()},${r.otherCharges.toInt()},${r.breakage.toInt()},${r.mamul.toInt()},${r.balanceSheetNo},${r.balanceSheetDate},\"${r.balanceBeneficiary}\",${r.balanceAccountNo},${r.balanceIfsc},${r.actualBalancePaid.toInt()},${r.balancePaymentDate},${r.balanceUtr},${r.podStatus},\"$billStatus\",\"${r.status}\"');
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
          color: Colors.blueGrey.shade50,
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
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text("Close"),
                            ),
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
                            color: isSel ? Colors.white : Colors.blueGrey.shade900,
                          ),
                        ),
                        selected: isSel,
                        selectedColor: Colors.blueGrey.shade900,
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
                headingRowColor: MaterialStateProperty.all(Colors.blueGrey.shade900),
                headingTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11),
                dataTextStyle: const TextStyle(fontSize: 11),
                columns: const [
                  DataColumn(label: Text("Transporter Entity")),
                  DataColumn(label: Text("Indent No.")),
                  DataColumn(label: Text("Truck No.")),
                  DataColumn(label: Text("LR No.")),
                  DataColumn(label: Text("LR Date")),
                  DataColumn(label: Text("Charged Wt.")),
                  DataColumn(label: Text("Cases")),
                  DataColumn(label: Text("Consignor")),
                  DataColumn(label: Text("Consignee")),
                  DataColumn(label: Text("Destination")),
                  DataColumn(label: Text("Broker")),
                  DataColumn(label: Text("Driver")),
                  DataColumn(label: Text("Agreed Hire (₹)")),
                  DataColumn(label: Text("FM No.")),
                  DataColumn(label: Text("Adv Paid (₹)")),
                  DataColumn(label: Text("Pending Bal (₹)")),
                  DataColumn(label: Text("BS No.")),
                  DataColumn(label: Text("Bal Paid (₹)")),
                  DataColumn(label: Text("POD Status")),
                  DataColumn(label: Text("Freight Tax Bill")),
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
                    DataCell(Text(r.pkgs)),
                    DataCell(Text(r.consignor)),
                    DataCell(Text(r.consignee, style: const TextStyle(fontWeight: FontWeight.bold))),
                    DataCell(Text(r.to)),
                    DataCell(Text(r.brokerName)),
                    DataCell(Text(r.driverName)),
                    DataCell(Text("₹${r.agreedHire.toInt()}")),
                    DataCell(Text(r.fmNo)),
                    DataCell(Text("₹${r.actualAdvancePaid.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green))),
                    DataCell(Text("₹${r.pendingBalance.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orange))),
                    DataCell(Text(r.balanceSheetNo)),
                    DataCell(Text("₹${r.actualBalancePaid.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.purple))),
                    DataCell(Text(r.podStatus, style: TextStyle(fontWeight: FontWeight.bold, color: r.podStatus == 'UPLOADED_CLEAN' ? Colors.green : Colors.amber.shade900))),
                    DataCell(Text(r.clientInvoiceNo.isNotEmpty ? r.clientInvoiceNo : "Pending")),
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

  Widget _buildIndentsDesk() {
    final activeIndents = _indents.where((ind) {
      if (ind.status == "Dispatched" || ind.status == "Deleted") return false;
      if (_selectedClientFilter != "All Clients") {
        return ind.clientName.trim().toLowerCase() == _selectedClientFilter.trim().toLowerCase();
      }
      return true;
    }).toList();

    if (activeIndents.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.check_circle_outline, size: 64, color: Colors.green.shade400),
              const SizedBox(height: 12),
              const Text("Indents Desk Clear!", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 6),
              const Text("All truck indents have been placed or dispatched with official LRs. Tap 'Place New Indent' above to log an emergency phone indent.", textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 12)),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _refreshFromCloud,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: activeIndents.length,
        itemBuilder: (context, index) {
          final ind = activeIndents[index];
          final bool isFulfilled = ind.assignedTruckNo.trim().isNotEmpty;
          final bool isGatedIn = ind.isGatedIn;
          final bool isAltPending = ind.isAlternatePending;
          final bool isAltRejected = ind.status == "Alternate Rejected by Despatch";
          final bool isDeletionRequestedByDespatch = ind.status == "Deletion Requested by Despatch";
          final bool isDeletionRequestedByField = ind.status == "Deletion Requested";

          return Card(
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
                      Row(
                        children: [
                          Text(ind.indentNo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          const SizedBox(width: 4),
                          if (!isGatedIn && !isDeletionRequestedByDespatch && !isDeletionRequestedByField)
                            IconButton(
                              icon: Icon(
                                _isIndentOver30Days(ind.date) ? Icons.delete_outline : Icons.delete_sweep_outlined,
                                size: 18,
                                color: _isIndentOver30Days(ind.date) ? Colors.red.shade400 : Colors.blueGrey.shade400,
                              ),
                              tooltip: "Request Deletion from Despatch",
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              onPressed: () {
                                final bool canPurge = _isIndentOver30Days(ind.date);
                                if (canPurge) {
                                  final no = ind.indentNo.trim().toLowerCase();
                                  _locallyDeletedIndentNos.add(no);
                                  setState(() {
                                    ind.status = "Deleted";
                                    ind.deletionNote = "Purged after 30 days by Field Staff";
                                  });
                                  CloudSyncService.deleteIndentFromCloud(
                                    ind.indentNo,
                                    deletionNote: "Purged after 30 days by Field Staff",
                                  );
                                } else {
                                  setState(() => ind.status = "Deletion Requested");
                                  CloudSyncService.updateIndentStatus(ind.indentNo, "Deletion Requested");
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text("Deletion request sent to Factory Despatch for ${ind.indentNo}")),
                                  );
                                }
                              },
                            ),
                        ],
                      ),
                      Chip(
                        label: Text(
                          isGatedIn
                              ? "Gate-In Locked"
                              : (isDeletionRequestedByDespatch
                                  ? "Deletion Req. by Despatch"
                                  : (isAltPending ? "Alt Approval Pending" : ind.status)),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isGatedIn
                                ? Colors.green.shade900
                                : (isDeletionRequestedByDespatch || isAltPending || isAltRejected
                                    ? Colors.deepOrange.shade900
                                    : Colors.amber.shade900),
                          ),
                        ),
                        backgroundColor: isGatedIn
                            ? Colors.green.shade100
                            : (isDeletionRequestedByDespatch || isAltPending || isAltRejected
                                ? Colors.amber.shade200
                                : Colors.amber.shade100),
                        padding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                  Builder(
                    builder: (context) {
                      String pickupAddr = "";
                      for (var c in _clients) {
                        if (c.name.trim().toLowerCase() == ind.clientName.trim().toLowerCase()) {
                          pickupAddr = c.address;
                          break;
                        }
                      }
                      return Container(
                        margin: const EdgeInsets.only(top: 4, bottom: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.indigo.shade50,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.indigo.shade200),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "${ind.clientName} -> ${ind.destination}",
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.indigo),
                            ),
                            if (pickupAddr.isNotEmpty)
                              Text(
                                "Pickup Dock: $pickupAddr",
                                style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade800),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  Row(
                    children: [
                      const Icon(Icons.event_available, size: 14, color: Colors.indigo),
                      const SizedBox(width: 4),
                      Text(
                        "Truck Required: ${ind.placementDate.isNotEmpty ? ind.placementDate : ind.date}",
                        style: const TextStyle(color: Colors.indigo, fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      Text("• ${ind.requiredTonnage}", style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
                    ],
                  ),
                  if (isAltRejected) ...[
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.red.shade300),
                      ),
                      child: Text(
                        "Alternate truck capacity rejected by despatch. Indent is unassigned.",
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.red.shade900),
                      ),
                    ),
                  ],
                  if (isDeletionRequestedByDespatch) ...[
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.deepOrange.shade300),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Despatch requested deletion of this assigned indent. Accept or decline:",
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.deepOrange.shade900),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              ElevatedButton.icon(
                                icon: const Icon(Icons.check, size: 16),
                                label: const Text("Accept Deletion", style: TextStyle(fontSize: 11)),
                                style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white),
                                onPressed: () => _acceptDespatchDeletionRequest(ind),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: () => _declineDespatchDeletionRequest(ind),
                                child: const Text("Decline", style: TextStyle(fontSize: 11)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (isFulfilled) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("Truck: ${ind.assignedTruckNo} (${ind.assignedTonnage.isNotEmpty ? ind.assignedTonnage : ind.requiredTonnage})", style: const TextStyle(fontWeight: FontWeight.bold)),
                          Text("Driver: ${ind.assignedDriverName} (${ind.assignedDriverPhone})"),
                          if (isAltPending)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                "Awaiting Factory Despatch approval for alternate truck size (${ind.assignedTonnage}).",
                                style: TextStyle(color: Colors.deepOrange.shade900, fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (isGatedIn) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(color: Colors.green.shade50, borderRadius: BorderRadius.circular(6), border: Border.all(color: Colors.green.shade300)),
                          child: Text("Truck Locked at Gate-In", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.green.shade900)),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.assignment, size: 16),
                          label: const Text("Generate Sequential LR"),
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade800, foregroundColor: Colors.white),
                          onPressed: () => _openGenerateLRDialog(ind),
                        ),
                      ] else ...[
                        if (isFulfilled && !isAltPending && !isDeletionRequestedByDespatch)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text("Awaiting Factory Gate-In", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.blue.shade800)),
                          ),
                        OutlinedButton(
                          onPressed: () => _openFulfillDialog(ind),
                          child: Text(isFulfilled ? "Change Truck" : "Assign Truck"),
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
    );
  }

  Future<void> _openPodViewer(LRModel lr) async {
    if (lr.podPdfUrl.trim().isEmpty) {
      showAppCaution(context, "POD Not Uploaded", "Signed POD PDF has not been uploaded for ${lr.lrNo} yet.", isError: false);
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) {
        return Dialog(
          insetPadding: const EdgeInsets.all(14),
          child: SizedBox(
            width: double.maxFinite,
            height: MediaQuery.of(context).size.height * 0.85,
            child: Column(
              children: [
                AppBar(
                  title: Text("POD Viewer — ${lr.lrNo}", style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  automaticallyImplyLeading: false,
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                Expanded(
                  child: FutureBuilder(
                    future: _rasterizePodPages(lr.podPdfUrl),
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(),
                              SizedBox(height: 10),
                              Text("Rendering all POD pages...", style: TextStyle(fontSize: 12)),
                            ],
                          ),
                        );
                      }
                      final rawData = snap.data;
                      if (snap.hasError || rawData == null || rawData.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text("Unable to render POD pages: ${snap.error ?? 'Empty PDF'}", textAlign: TextAlign.center),
                          ),
                        );
                      }
                      return ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: rawData.length,
                        itemBuilder: (context, idx) {
                          final pageImg = rawData[idx];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            elevation: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  color: Colors.blueGrey.shade50,
                                  child: Text(
                                    "Page ${idx + 1} of ${rawData.length}",
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.indigo),
                                  ),
                                ),
                                Image.memory(pageImg, fit: BoxFit.contain),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<List> _rasterizePodPages(String urlStr) async {
    final resp = await http.get(Uri.parse(urlStr)).timeout(const Duration(seconds: 25));
    if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
      throw Exception("HTTP ${resp.statusCode}");
    }
    final rendered = [];
    await for (final rasterPage in Printing.raster(resp.bodyBytes, dpi: 120)) {
      rendered.add(await rasterPage.toPng());
    }
    return rendered;
  }

  Future<Uint8List> _compressImageForPdf(Uint8List rawBytes, {int maxWidth = 720}) async {
    try {
      final codec = await ui.instantiateImageCodec(rawBytes, targetWidth: maxWidth);
      final frame = await codec.getNextFrame();
      final byteData = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      if (byteData != null && byteData.lengthInBytes > 0) {
        final out = byteData.buffer.asUint8List();
        return out.lengthInBytes < rawBytes.lengthInBytes ? out : rawBytes;
      }
    } catch (_) {}
    return rawBytes;
  }

  Widget _buildLRGenerator() {
    final query = _lrSearchQuery.trim().toLowerCase();

    final filteredLRs = _lrs.where((lr) {
      if (_selectedClientFilter != "All Clients" && lr.consignorName.trim().toLowerCase() != _selectedClientFilter.trim().toLowerCase()) {
        return false;
      }
      if (_lrPrintFilter == "Ready to Print" && lr.isPrinted) return false;
      if (_lrPrintFilter == "Printed" && !lr.isPrinted) return false;
      if (_lrPrintFilter == "POD Pending" && lr.podStatus == 'UPLOADED_CLEAN') return false;
      if (_lrPrintFilter == "POD Uploaded" && lr.podStatus != 'UPLOADED_CLEAN') return false;

      if (query.isNotEmpty) {
        final matchLR = lr.lrNo.toLowerCase().contains(query);
        final matchTruck = lr.lorryNo.toLowerCase().contains(query);
        final matchBroker = lr.brokerName.toLowerCase().contains(query);
        final matchConsignee = lr.consigneeName.toLowerCase().contains(query);
        final matchDest = lr.toCity.toLowerCase().contains(query);
        if (!matchLR && !matchTruck && !matchBroker && !matchConsignee && !matchDest) {
          return false;
        }
      }

      if (_selectedDateRange != null) {
        try {
          DateTime? lrDate;
          if (lr.date.contains("-")) {
            lrDate = DateTime.tryParse(lr.date);
          } else if (lr.date.contains("/")) {
            final p = lr.date.split("/");
            int y = int.parse(p[2]);
            if (y < 100) y += 2000;
            lrDate = DateTime(y, int.parse(p[1]), int.parse(p[0]));
          }
          if (lrDate != null) {
            final start = DateTime(_selectedDateRange!.start.year, _selectedDateRange!.start.month, _selectedDateRange!.start.day);
            final end = DateTime(_selectedDateRange!.end.year, _selectedDateRange!.end.month, _selectedDateRange!.end.day, 23, 59, 59);
            if (lrDate.isBefore(start) || lrDate.isAfter(end)) {
              return false;
            }
          }
        } catch (_) {}
      }

      return true;
    }).toList();

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          color: Colors.blueGrey.shade50,
          child: Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: ["All", "Ready to Print", "Printed", "POD Pending", "POD Uploaded"].map((f) {
                    final bool isSel = _lrPrintFilter == f;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(f, style: TextStyle(fontSize: 11, fontWeight: isSel ? FontWeight.bold : FontWeight.normal, color: isSel ? Colors.white : Colors.black87)),
                        selected: isSel,
                        selectedColor: Colors.blueGrey.shade900,
                        onSelected: (val) {
                          if (val) setState(() => _lrPrintFilter = f);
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
          child: filteredLRs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.receipt_long_outlined, size: 64, color: Colors.grey.shade400),
                        const SizedBox(height: 12),
                        Text(
                          _lrs.isEmpty ? "No LRs generated yet" : "No matching LRs found",
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filteredLRs.length,
                  itemBuilder: (context, index) {
                    final lr = filteredLRs[index];
                    final bool hasPod = lr.podStatus == 'UPLOADED_CLEAN' && lr.podPdfUrl.isNotEmpty;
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
                                Text(lr.lrNo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.indigo)),
                                Row(
                                  children: [
                                    Chip(
                                      label: Text(
                                        hasPod ? "POD (${lr.podPageCount}p)" : "POD Pending",
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: hasPod ? Colors.green.shade900 : Colors.brown.shade900),
                                      ),
                                      backgroundColor: hasPod ? Colors.green.shade100 : Colors.amber.shade100,
                                      padding: EdgeInsets.zero,
                                    ),
                                    const SizedBox(width: 4),
                                    Chip(
                                      label: Text(
                                        lr.isPrinted ? "Printed" : "Ready",
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: lr.isPrinted ? Colors.green.shade900 : Colors.blue.shade900),
                                      ),
                                      backgroundColor: lr.isPrinted ? Colors.green.shade100 : Colors.blue.shade100,
                                      padding: EdgeInsets.zero,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text("Vehicle: ${lr.lorryNo} (${lr.tonnage})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            Text("Destination: ${lr.toCity} • Consignee: ${lr.consigneeName}"),
                            Text("Cargo: ${lr.pkgs} ${lr.packingType} (${lr.goodsDescription}) • Tax: ${lr.gstMode}"),
                            Text("Driver: ${lr.driverName} (${lr.driverPhone})"),
                            if (lr.clientInvoiceNo.isNotEmpty || lr.exciseTpNo.isNotEmpty)
                              Text("Client Inv: ${lr.clientInvoiceNo} • TP/EWB: ${lr.exciseTpNo.isNotEmpty ? lr.exciseTpNo : lr.ewayBillNo}"),
                            if (hasPod && lr.attachedDocTypes.isNotEmpty)
                              Text("Attached POD Docs: ${lr.attachedDocTypes} (${lr.podPdfSizeKb} KB)", style: TextStyle(color: Colors.green.shade800, fontSize: 11, fontWeight: FontWeight.bold)),
                            const Divider(height: 18),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    icon: const Icon(Icons.print, size: 16),
                                    label: const Text("A4 LR PDF", style: TextStyle(fontSize: 12)),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.indigo.shade900,
                                      foregroundColor: Colors.white,
                                    ),
                                    onPressed: () => _showMonochromeLRDialog(lr),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    icon: const Icon(Icons.upload_file, size: 16),
                                    label: Text(hasPod ? "Update POD" : "Upload POD", style: const TextStyle(fontSize: 12)),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.green.shade800,
                                      foregroundColor: Colors.white,
                                    ),
                                    onPressed: () => _openMobilePodUploadDialog(lr),
                                  ),
                                ),
                              ],
                            ),
                            if (hasPod) ...[
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  icon: const Icon(Icons.visibility, size: 16),
                                  label: Text("View All POD Pages (${lr.podPdfSizeKb} KB)"),
                                  onPressed: () => _openPodViewer(lr),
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

  void _openMobilePodUploadDialog(LRModel lr) {
    final List pickedFiles = [];
    final selectedTypes = {"POD Front", "POD Back Stamp"};
    bool isUploading = false;
    String statusText = "";

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: Text("Upload Compressed POD (${lr.lrNo})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Select Front/Back POD photos or PDFs. Files are scaled down and assembled into a compact POD PDF.",
                  style: TextStyle(fontSize: 11.5, color: Colors.blueGrey),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: ["POD Front", "POD Back Stamp", "Excise TP / Mathadi Slip", "Weighbridge / Other"].map((t) {
                    final checked = selectedTypes.contains(t);
                    return FilterChip(
                      label: Text(t, style: const TextStyle(fontSize: 11)),
                      selected: checked,
                      onSelected: (v) {
                        setDlgState(() {
                          if (v) selectedTypes.add(t);
                          else selectedTypes.remove(t);
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add_photo_alternate),
                  label: const Text("Select Photos / PDF Files"),
                  onPressed: isUploading
                      ? null
                      : () async {
                          final res = await FilePicker.platform.pickFiles(
                            allowMultiple: true,
                            withData: true,
                            type: FileType.custom,
                            allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
                          );
                          if (res != null && res.files.isNotEmpty) {
                            setDlgState(() {
                              pickedFiles.addAll(res.files.where((f) => f.bytes != null));
                            });
                          }
                        },
                ),
                if (pickedFiles.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ...pickedFiles.asMap().entries.map((e) {
                    final pf = e.value as PlatformFile;
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            "${e.key + 1}. ${pf.name} (${(pf.size / 1024).ceil()} KB)",
                            style: const TextStyle(fontSize: 11.5),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 16, color: Colors.red),
                          onPressed: isUploading ? null : () => setDlgState(() => pickedFiles.removeAt(e.key)),
                        ),
                      ],
                    );
                  }),
                ],
                if (statusText.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(statusText, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.indigo)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: isUploading ? null : () => Navigator.pop(ctx), child: const Text("Cancel")),
            ElevatedButton.icon(
              icon: const Icon(Icons.cloud_upload, size: 16),
              label: Text(isUploading ? "Compressing..." : "Compress & Upload POD"),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade800, foregroundColor: Colors.white),
              onPressed: (isUploading || pickedFiles.isEmpty)
                  ? null
                  : () async {
                      setDlgState(() {
                        isUploading = true;
                        statusText = "Compressing & assembling POD PDF...";
                      });
                      try {
                        final pdf = pw.Document();
                        int pageCount = 0;
                        int rawTotalBytes = 0;

                        for (int i = 0; i < pickedFiles.length; i++) {
                          final f = pickedFiles[i] as PlatformFile;
                          final rawBytes = f.bytes!;
                          rawTotalBytes += rawBytes.lengthInBytes;
                          setDlgState(() => statusText = "Processing file ${i + 1} of ${pickedFiles.length}...");
                          await Future.delayed(Duration.zero);

                          if (f.name.toLowerCase().endsWith('.pdf')) {
                            await for (final rasterPage in Printing.raster(rawBytes, dpi: 100)) {
                              final pngBytes = await rasterPage.toPng();
                              final compressedPage = await _compressImageForPdf(pngBytes, maxWidth: 720);
                              pageCount++;
                              pdf.addPage(
                                pw.Page(
                                  pageFormat: PdfPageFormat.a4,
                                  margin: const pw.EdgeInsets.all(14),
                                  build: (_) => pw.Column(
                                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                                    children: [
                                      pw.Text(
                                        "LOGISTIC_MAX | ${CloudSyncService.activeTransporterId} | LR: ${lr.lrNo} | Page $pageCount",
                                        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
                                      ),
                                      pw.SizedBox(height: 4),
                                      pw.Expanded(child: pw.Center(child: pw.Image(pw.MemoryImage(compressedPage), fit: pw.BoxFit.contain))),
                                    ],
                                  ),
                                ),
                              );
                            }
                          } else {
                            final compressedImgBytes = await _compressImageForPdf(rawBytes, maxWidth: 720);
                            pageCount++;
                            pdf.addPage(
                              pw.Page(
                                pageFormat: PdfPageFormat.a4,
                                margin: const pw.EdgeInsets.all(14),
                                build: (_) => pw.Column(
                                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                                  children: [
                                    pw.Text(
                                      "LOGISTIC_MAX | ${CloudSyncService.activeTransporterId} | LR: ${lr.lrNo} | Page $pageCount",
                                      style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
                                    ),
                                    pw.SizedBox(height: 4),
                                    pw.Expanded(child: pw.Center(child: pw.Image(pw.MemoryImage(compressedImgBytes), fit: pw.BoxFit.contain))),
                                  ],
                                ),
                              ),
                            );
                          }
                        }

                        final builtPdf = await pdf.save();
                        final Uint8List finalBytes =
                            (pickedFiles.length == 1 && rawTotalBytes > 0 && rawTotalBytes < builtPdf.lengthInBytes)
                                ? (pickedFiles.first as PlatformFile).bytes!
                                : builtPdf;

                        final sizeKb = (finalBytes.lengthInBytes / 1024).ceil();
                        setDlgState(() => statusText = "Uploading POD ($sizeKb KB, ${pageCount}p) to Supabase...");
                        final res = await CloudSyncService.uploadPodPdfBytes(
                          lrNo: lr.lrNo,
                          pdfBytes: finalBytes,
                          pageCount: pageCount,
                          attachedDocTypes: selectedTypes.join(', '),
                        );

                        if (res == "SUCCESS") {
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _refreshFromCloud();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text("POD uploaded ($sizeKb KB, ${pageCount}p) for ${lr.lrNo}!"), backgroundColor: Colors.green.shade800),
                            );
                          }
                        } else {
                          setDlgState(() {
                            isUploading = false;
                            statusText = res;
                          });
                        }
                      } catch (e) {
                        setDlgState(() {
                          isUploading = false;
                          statusText = "Error: $e";
                        });
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }
  void _showMonochromeLRDialog(LRModel lr) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => LRDocumentPreviewScreen(
          lr: lr,
          onMarkPrinted: () {
            setState(() {
              lr.isPrinted = true;
              lr.status = "Printed & Dispatched";
            });
            CloudSyncService.markLRAsPrinted(lr.lrNo);
          },
        ),
      ),
    );
  }

  bool _isMemoPaid(FreightMemoModel m) {
    return m.status == "Advance Paid" || m.advanceUtr.trim().isNotEmpty;
  }

  Widget _buildFreightMemos() {
    final filtered = _memos.where((m) {
      final paid = _isMemoPaid(m);
      if (_memoStatusFilter == "Pending" && paid) return false;
      if (_memoStatusFilter == "Paid" && !paid) return false;
      if (_memoSearchQuery.isNotEmpty) {
        final q = _memoSearchQuery.toLowerCase();
        if (!m.lrNo.toLowerCase().contains(q) &&
            !m.lorryNo.toLowerCase().contains(q) &&
            !m.brokerName.toLowerCase().contains(q) &&
            !m.memoNo.toLowerCase().contains(q) &&
            !m.advanceUtr.toLowerCase().contains(q) &&
            !m.advancePayeeName.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          color: Colors.blueGrey.shade50,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: "Search Memo, LR No., Truck No., Broker...",
                        prefixIcon: const Icon(Icons.search, size: 20),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                        fillColor: Colors.white,
                        filled: true,
                        isDense: true,
                      ),
                      onChanged: (val) => setState(() => _memoSearchQuery = val.trim()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text("New Memo"),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.blueGrey.shade900, foregroundColor: Colors.white),
                    onPressed: _openCreateFreightMemoDialog,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: ["All", "Pending", "Paid"].map((st) {
                  final selected = _memoStatusFilter == st;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(st, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: selected ? Colors.white : Colors.blueGrey.shade900)),
                      selected: selected,
                      selectedColor: Colors.blueGrey.shade900,
                      onSelected: (val) {
                        if (val) setState(() => _memoStatusFilter = st);
                      },
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text("No Freight Memos found.", style: TextStyle(color: Colors.grey)))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final memo = filtered[index];
                    final bool isPaid = _isMemoPaid(memo);
                    final double amtPaid = memo.actualAdvancePaid > 0 ? memo.actualAdvancePaid : memo.advanceAmount;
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
                                Text("${memo.memoNo} • LR #${memo.lrNo} (${memo.lorryNo})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.indigo)),
                                Chip(
                                  label: Text(isPaid ? "Paid" : "Pending", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: isPaid ? Colors.green.shade900 : Colors.brown.shade900)),
                                  backgroundColor: isPaid ? Colors.green.shade100 : Colors.amber.shade100,
                                  padding: EdgeInsets.zero,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text("Broker: ${memo.brokerName} • Agreed Hire: ₹${memo.hireCharge.toInt()} • Adv Req: ₹${memo.advanceAmount.toInt()}"),
                            Text("Pending Balance: ₹${memo.balanceAmount.toInt()}", style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold)),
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
                                    Text("Beneficiary: ${memo.advancePayeeName.isNotEmpty ? memo.advancePayeeName : memo.brokerName}", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.green.shade900)),
                                    Text("Amount Paid: ₹${amtPaid.toInt()}", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.green.shade900)),
                                    Text("UTR No.: ${memo.advanceUtr}", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                    Text("Payment Date: ${memo.advanceDate}", style: const TextStyle(fontSize: 12)),
                                  ],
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

  Widget _buildBalanceSheetsTab() {
    final filtered = _balanceSheets.where((s) {
      final bool isPaid = s.status == "Approved & Paid" || s.paymentUtr.trim().isNotEmpty;
      if (_sheetStatusFilter == "Pending" && isPaid) return false;
      if (_sheetStatusFilter == "Paid" && !isPaid) return false;
      if (_sheetSearchQuery.isNotEmpty) {
        final q = _sheetSearchQuery.toLowerCase();
        if (!s.sheetNo.toLowerCase().contains(q) && !s.lrNo.toLowerCase().contains(q) && !s.lorryNo.toLowerCase().contains(q) && !s.brokerName.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          color: Colors.blueGrey.shade50,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: "Search Sheet No., LR No., Truck, Broker...",
                        prefixIcon: const Icon(Icons.search, size: 20),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                        fillColor: Colors.white,
                        filled: true,
                        isDense: true,
                      ),
                      onChanged: (val) => setState(() => _sheetSearchQuery = val.trim()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text("New Sheet"),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.blueGrey.shade900, foregroundColor: Colors.white),
                    onPressed: _openCreateBalanceSheetDialog,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: ["Pending", "Paid", "All"].map((st) {
                  final selected = _sheetStatusFilter == st;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(st, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: selected ? Colors.white : Colors.blueGrey.shade900)),
                      selected: selected,
                      selectedColor: Colors.blueGrey.shade900,
                      onSelected: (val) {
                        if (val) setState(() => _sheetStatusFilter = st);
                      },
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text("No Balance Payment Sheets found.", style: TextStyle(color: Colors.grey)))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final sheet = filtered[index];
                    final bool isPaid = sheet.status == "Approved & Paid" || sheet.paymentUtr.isNotEmpty;
                    final lrObj = _lrs.firstWhere(
                      (l) => l.lrNo.trim().toLowerCase() == sheet.lrNo.trim().toLowerCase(),
                      orElse: () => LRModel(lrNo: sheet.lrNo),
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
                                Text("${sheet.sheetNo} • LR #${sheet.lrNo}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.indigo)),
                                Chip(
                                  label: Text(hasPod ? "POD Attached" : "POD Missing", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: hasPod ? Colors.green.shade900 : Colors.red.shade900)),
                                  backgroundColor: hasPod ? Colors.green.shade100 : Colors.red.shade100,
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ),
                            Text("Vehicle: ${sheet.lorryNo} (${sheet.destination}) • Broker: ${sheet.brokerName}"),
                            Text("Reported: ${sheet.reportingDate} -> Unloading: ${sheet.unloadingDate} (${sheet.detentionDays}d detention)"),
                            Text("Net Payable to Broker: ₹${sheet.netPayableToBroker.toInt()}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo)),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    icon: const Icon(Icons.upload_file, size: 16),
                                    label: Text(hasPod ? "Update POD PDF" : "Upload POD PDF", style: const TextStyle(fontSize: 12)),
                                    style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade800, foregroundColor: Colors.white),
                                    onPressed: () => _openMobilePodUploadDialog(lrObj),
                                  ),
                                ),
                                if (!isPaid) ...[
                                  const SizedBox(width: 8),
                                  OutlinedButton(
                                    onPressed: () => _openEditBalanceSheetDialog(sheet),
                                    child: const Text("Edit Sheet"),
                                  ),
                                ],
                              ],
                            ),
                            if (hasPod) ...[
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  icon: const Icon(Icons.visibility, size: 16),
                                  label: Text("View All POD Pages (${lrObj.podPdfSizeKb} KB)"),
                                  onPressed: () => _openPodViewer(lrObj),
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

  void _openFieldStaffPlaceIndentDialog() {
    if (_clients.isEmpty) {
      showAppCaution(context, "No Active Clients", "No Client Factories found in Master for ${CloudSyncService.activeTransporterId}. Ask Accounts to add a client first.", isError: false);
      return;
    }

    ClientMasterModel selectedClient = _clients.firstWhere(
      (c) => _selectedClientFilter != "All Clients" && c.name.trim().toLowerCase() == _selectedClientFilter.trim().toLowerCase(),
      orElse: () => _clients.first,
    );
    final destController = TextEditingController();
    final customTonnageController = TextEditingController();
    final pkgsController = TextEditingController();
    String selectedTonnage = "16 MT";
    DateTime selectedPlacementDate = DateTime.now();

    const tonnageOptions = ["5.5 MT", "7.5 MT", "9 MT", "12 MT", "16 MT", "18 MT", "21 MT", "25 MT", "32FT SXL", "32FT MXL", "CUSTOM"];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final destList = selectedClient.destinations
              .map((d) => d.city.trim().toUpperCase())
              .where((c) => c.isNotEmpty)
              .toSet()
              .toList()
            ..sort();
          if (destController.text.isNotEmpty && !destList.contains(destController.text.trim().toUpperCase())) {
            destController.clear();
          }

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom + 16, left: 16, right: 16, top: 16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("Place New Truck Indent (Phone / Emergency)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.indigo)),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<ClientMasterModel>(
                    value: selectedClient,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: "Select Client Factory / Plant *", border: OutlineInputBorder(), isDense: true),
                    items: _clients.map((c) => DropdownMenuItem(value: c, child: Text(c.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)))).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() {
                          selectedClient = val;
                          destController.clear();
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  if (destList.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.amber.shade400)),
                      child: Text(
                        "No approved destinations configured under ${selectedClient.name}.",
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.brown.shade900),
                      ),
                    )
                  else
                    Autocomplete<String>(
                      key: ValueKey(selectedClient.name),
                      initialValue: TextEditingValue(text: destController.text),
                      optionsBuilder: (val) => val.text.isEmpty ? destList : destList.where((opt) => opt.toLowerCase().contains(val.text.toLowerCase())),
                      onSelected: (selection) => destController.text = selection,
                      fieldViewBuilder: (context, textEditingController, focusNode, onFieldSubmitted) {
                        textEditingController.addListener(() => destController.text = textEditingController.text.toUpperCase());
                        return TextField(
                          controller: textEditingController,
                          focusNode: focusNode,
                          decoration: InputDecoration(labelText: "Approved Destination (${destList.length} routes) *", border: const OutlineInputBorder(), isDense: true),
                        );
                      },
                    ),
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: () async {
                      final now = DateTime.now();
                      final today = DateTime(now.year, now.month, now.day);
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: selectedPlacementDate.isBefore(today) ? today : selectedPlacementDate,
                        firstDate: today,
                        lastDate: today.add(const Duration(days: 60)),
                      );
                      if (picked != null) setModalState(() => selectedPlacementDate = picked);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: "Truck Required Date *", border: OutlineInputBorder(), isDense: true),
                      child: Text(DateFormat('dd-MM-yyyy (EEE)').format(selectedPlacementDate), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: selectedTonnage,
                    decoration: const InputDecoration(labelText: "Truck Size / Capacity *", border: OutlineInputBorder(), isDense: true),
                    items: tonnageOptions.map((t) => DropdownMenuItem(value: t, child: Text(t == 'CUSTOM' ? 'Custom / Other (Specify)' : t))).toList(),
                    onChanged: (val) => setModalState(() => selectedTonnage = val!),
                  ),
                  if (selectedTonnage == 'CUSTOM') ...[
                    const SizedBox(height: 10),
                    TextField(controller: customTonnageController, decoration: const InputDecoration(labelText: "Specify Custom Truck Type *", border: OutlineInputBorder(), isDense: true)),
                  ],
                  const SizedBox(height: 10),
                  TextField(controller: pkgsController, decoration: const InputDecoration(labelText: "Material / Cases (Optional)", border: OutlineInputBorder(), isDense: true)),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.amber.shade700, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 12)),
                      onPressed: destList.isEmpty
                          ? null
                          : () async {
                              final chosenDest = destController.text.trim().toUpperCase();
                              if (chosenDest.isEmpty || !destList.contains(chosenDest)) {
                                showAppCaution(context, "Approved Destination Required", "Please select a destination approved under ${selectedClient.name}.");
                                return;
                              }
                              if (selectedTonnage == 'CUSTOM' && customTonnageController.text.trim().isEmpty) return;
                              final finalTonnage = selectedTonnage == 'CUSTOM' ? customTonnageController.text.trim() : selectedTonnage;
                              final now = DateTime.now();
                              final clientAcronym = selectedClient.effectiveAcronym;
                              final currentClientName = selectedClient.name.trim();
                              final carrierId = CloudSyncService.activeTransporterId;
                              final cleanCarrierCode = carrierId.replaceAll(RegExp(r'[^A-Z0-9]'), '').toUpperCase();
                              final serialPrefix = "IND-$clientAcronym-$cleanCarrierCode-";

                              int maxSerial = 0;
                              for (var ind in _indents) {
                                final sameClient = ind.clientName.trim().toLowerCase() == currentClientName.toLowerCase();
                                final sameCarrier = ind.transporterId.trim().toUpperCase() == carrierId.trim().toUpperCase();
                                if (sameClient && sameCarrier) {
                                  final parts = ind.indentNo.split('-');
                                  if (parts.isNotEmpty) {
                                    final val = int.tryParse(parts.last);
                                    if (val != null && val > maxSerial) maxSerial = val;
                                  }
                                }
                              }
                              final nextSerialStr = (maxSerial + 1).toString().padLeft(4, '0');
                              final reqPlacementDate = DateFormat('yyyy-MM-dd').format(selectedPlacementDate);
                              final newIndent = IndentModel(
                                transporterId: carrierId,
                                indentNo: "$serialPrefix${now.year}-$nextSerialStr",
                                date: reqPlacementDate,
                                placementDate: reqPlacementDate,
                                createdTimestamp: DateFormat('dd-MM-yyyy HH:mm:ss').format(now),
                                clientName: currentClientName,
                                destination: chosenDest,
                                requiredTonnage: finalTonnage,
                                pkgs: pkgsController.text.trim(),
                              );
                              setState(() => _indents.insert(0, newIndent));
                              Navigator.pop(ctx);
                              final res = await CloudSyncService.postIndent(newIndent);
                              if (!mounted) return;
                              if (res == "SUCCESS") {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text("Emergency Indent ${newIndent.indentNo} synced to Cloud!"), backgroundColor: Colors.green.shade800),
                                );
                              } else if (res == "QUEUED_OFFLINE") {
                                showOfflineQueuedBanner(context, "Indent ${newIndent.indentNo} ($chosenDest)");
                              }
                            },
                      child: const Text("Create Indent & Sync to Cloud", style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openFulfillDialog(IndentModel ind) {
    if (ind.isGatedIn) {
      showAppCaution(context, "Locked at Gate-In", "This vehicle is already marked Gate-In at the factory and cannot be changed.");
      return;
    }

    const String newBrokerSentinel = "__NEW_BROKER__";
    const String newTruckSentinel = "__NEW_TRUCK__";
    final truckController = TextEditingController(text: ind.assignedTruckNo);
    final driverController = TextEditingController(text: ind.assignedDriverName);
    final phoneController = TextEditingController(text: ind.assignedDriverPhone);
    final hireController = TextEditingController(text: ind.hireCharge > 0 ? ind.hireCharge.toInt().toString() : "");

    final existingBrokerNames = _brokers.map((b) => b.name.trim()).where((n) => n.isNotEmpty).toSet().toList()..sort();
    String? selectedBrokerOption = existingBrokerNames.contains(ind.brokerName.trim()) ? ind.brokerName.trim() : null;
    final newBrokerNameCtrl = TextEditingController();
    bool addingNewTruck = false;

    const tonnageOptions = ["5.5 MT", "7.5 MT", "9 MT", "12 MT", "16 MT", "18 MT", "21 MT", "25 MT", "32FT SXL", "32FT MXL"];
    String selectedTonnage = tonnageOptions.contains(ind.assignedTonnage)
        ? ind.assignedTonnage
        : (tonnageOptions.contains(ind.requiredTonnage) ? ind.requiredTonnage : "16 MT");
    String? validationError;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final bool isAltSize = selectedTonnage.trim().toLowerCase() != ind.requiredTonnage.trim().toLowerCase();
          final bool addingNewBroker = selectedBrokerOption == newBrokerSentinel;
          final effectiveBroker = addingNewBroker ? newBrokerNameCtrl.text.trim() : (selectedBrokerOption ?? "");
          final brokerTrucks = effectiveBroker.isNotEmpty
              ? CloudSyncService.getTrucksForBroker(effectiveBroker)
              : const >[];

          return AlertDialog(
            title: Text(ind.assignedTruckNo.isNotEmpty ? "Change Truck (${ind.indentNo})" : "Assign Truck (${ind.indentNo})"),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (validationError != null)
                    Container(
                      padding: const EdgeInsets.all(8),
                      margin: const EdgeInsets.only(bottom: 10),
                      color: Colors.red.shade50,
                      child: Text(validationError!, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  DropdownButtonFormField<String>(
                    value: selectedBrokerOption,
                    isExpanded: true,
                    hint: const Text("-- 1. Select Broker --", style: TextStyle(fontSize: 12)),
                    decoration: const InputDecoration(labelText: "1. Broker / Fleet Owner", border: OutlineInputBorder(), isDense: true),
                    items: [
                      ...existingBrokerNames.map((b) => DropdownMenuItem(value: b, child: Text(b, style: const TextStyle(fontSize: 12)))),
                      const DropdownMenuItem(
                        value: newBrokerSentinel,
                        child: Text("+ Add New Broker", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.indigo)),
                      ),
                    ],
                    onChanged: (val) => setDialogState(() {
                      selectedBrokerOption = val;
                      addingNewTruck = false;
                    }),
                  ),
                  if (addingNewBroker) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: newBrokerNameCtrl,
                      decoration: const InputDecoration(
                        labelText: "New Broker Name *",
                        helperText: "Bank & KYC details can be added/edited in Accounts Broker Master",
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => setDialogState(() {}),
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (brokerTrucks.isNotEmpty && !addingNewTruck) ...[
                    Autocomplete<String>(
                      key: ValueKey("truck_auto_${effectiveBroker}_${ind.indentNo}"),
                      initialValue: TextEditingValue(text: truckController.text),
                      optionsBuilder: (TextEditingValue tv) {
                        final q = tv.text.trim().toUpperCase();
                        final all = brokerTrucks.map((t) => t['truck_no'] ?? '').where((t) => t.isNotEmpty).toList();
                        final filtered = q.isEmpty ? all : all.where((t) => t.contains(q)).toList();
                        return [...filtered, newTruckSentinel];
                      },
                      displayStringForOption: (opt) => opt == newTruckSentinel ? "+ Add New Truck No." : opt,
                      onSelected: (selection) {
                        if (selection == newTruckSentinel) {
                          setDialogState(() {
                            addingNewTruck = true;
                            truckController.clear();
                            driverController.clear();
                            phoneController.clear();
                          });
                        } else {
                          final match = brokerTrucks.firstWhere(
                            (t) => (t['truck_no'] ?? '').toUpperCase() == selection.toUpperCase(),
                            orElse: () => const {},
                          );
                          setDialogState(() {
                            truckController.text = selection;
                            if ((match['driver_name'] ?? '').isNotEmpty) {
                              driverController.text = match['driver_name']!;
                            }
                            if ((match['driver_phone'] ?? '').isNotEmpty) {
                              phoneController.text = match['driver_phone']!;
                            }
                          });
                        }
                      },
                      fieldViewBuilder: (context, textCtrl, focusNode, onFieldSubmitted) {
                        return TextField(
                          controller: textCtrl,
                          focusNode: focusNode,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(
                            labelText: "2. Truck No. (${brokerTrucks.length} linked — type to filter)",
                            border: const OutlineInputBorder(),
                            isDense: true,
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.add_circle_outline),
                              tooltip: "Add New Truck",
                              onPressed: () => setDialogState(() {
                                addingNewTruck = true;
                                truckController.clear();
                              }),
                            ),
                          ),
                          onChanged: (v) => truckController.text = v.toUpperCase(),
                        );
                      },
                    ),
                  ] else ...[
                    TextField(
                      controller: truckController,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: "2. Truck / Lorry No *",
                        border: const OutlineInputBorder(),
                        isDense: true,
                        suffixIcon: brokerTrucks.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.list),
                                tooltip: "Pick from Broker's Trucks",
                                onPressed: () => setDialogState(() => addingNewTruck = false),
                              )
                            : null,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: selectedTonnage,
                    decoration: const InputDecoration(labelText: "Actual Truck Size Placed *", border: OutlineInputBorder(), isDense: true),
                    items: tonnageOptions.map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
                    onChanged: (v) => setDialogState(() => selectedTonnage = v!),
                  ),
                  if (isAltSize)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(6), border: Border.all(color: Colors.amber.shade400)),
                      child: Text(
                        "Alternate truck size ($selectedTonnage vs indented ${ind.requiredTonnage}) will require Factory Despatch approval before Gate-In.",
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.brown.shade900),
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: driverController,
                    decoration: const InputDecoration(
                      labelText: "Driver Name * (updates truck link if changed)",
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: "Driver Mobile Number * (updates truck link if changed)",
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: hireController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: "Agreed Hire Charges (Optional)",
                      hintText: "Leave blank if not yet finalized",
                      prefixText: "₹ ",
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
                onPressed: () async {
                  final tNo = truckController.text.trim().toUpperCase();
                  final dName = driverController.text.trim();
                  final dPhone = phoneController.text.trim();
                  if (tNo.isEmpty || dName.isEmpty || dPhone.isEmpty) {
                    setDialogState(() => validationError = "Truck No., Driver Name, and Driver Mobile Number are mandatory.");
                    return;
                  }

                  String finalBrokerName = "";
                  if (addingNewBroker) {
                    final nbName = newBrokerNameCtrl.text.trim();
                    if (nbName.isEmpty) {
                      setDialogState(() => validationError = "Enter New Broker Name or select an existing broker.");
                      return;
                    }
                    final newBroker = BrokerMasterModel(
                      transporterId: CloudSyncService.activeTransporterId,
                      name: nbName,
                      phone: "",
                      address: "",
                      bankName: "Bank",
                      accountNo: "",
                      ifsc: "",
                      pan: "",
                    );
                    setState(() => _brokers.add(newBroker));
                    await CloudSyncService.postBroker(newBroker);
                    finalBrokerName = nbName;
                  } else if (selectedBrokerOption != null) {
                    finalBrokerName = selectedBrokerOption!;
                  }

                  if (finalBrokerName.isNotEmpty) {
                    await CloudSyncService.upsertBrokerTruck(
                      brokerName: finalBrokerName,
                      truckNo: tNo,
                      driverName: dName,
                      driverPhone: dPhone,
                    );
                  }

                  final double parsedHire = hireController.text.trim().isEmpty
                      ? 0.0
                      : (double.tryParse(hireController.text.trim()) ?? 0.0);

                  Navigator.pop(ctx);
                  setState(() {
                    ind.assignedTruckNo = tNo;
                    ind.assignedTonnage = selectedTonnage;
                    ind.alternateApproved = !isAltSize;
                    ind.assignedDriverName = dName;
                    ind.assignedDriverPhone = dPhone;
                    ind.brokerName = finalBrokerName;
                    ind.hireCharge = parsedHire;
                    ind.status = isAltSize ? "Alternate Pending Approval" : "Fulfilled";
                  });

                  await CloudSyncService.assignTruckInCloud(
                    indentNo: ind.indentNo,
                    truckNo: tNo,
                    driverName: dName,
                    driverPhone: dPhone,
                    tonnage: selectedTonnage,
                    requiredTonnage: ind.requiredTonnage,
                    brokerName: finalBrokerName,
                    hireCharge: parsedHire > 0 ? parsedHire : 17000.0,
                  );
                },
                child: const Text("Save & Notify Gate"),
              ),
            ],
          );
        },
      ),
    );
  }
  String _computeNextFactorySerialLR(ClientMasterModel? client) {
    final prefix = (_ownerProfile.lrPrefix.trim().isNotEmpty
            ? _ownerProfile.lrPrefix.trim()
            : CloudSyncService.activeTransporterId.replaceAll(RegExp(r'[^A-Z0-9]'), ''))
        .toUpperCase();
    final factoryCode = (client != null && client.portalCode.trim().isNotEmpty
            ? client.portalCode.trim().split('-').first
            : (client?.effectiveAcronym ?? 'AUR'))
        .toUpperCase();
    final seriesPrefix = "$prefix-$factoryCode-";

    int maxSeq = 0;
    for (final l in _lrs) {
      final no = l.lrNo.trim().toUpperCase();
      if (no.startsWith(seriesPrefix)) {
        final tail = int.tryParse(no.substring(seriesPrefix.length));
        if (tail != null && tail > maxSeq) maxSeq = tail;
      } else {
        final m = RegExp(r'(\d+)$').firstMatch(no);
        if (m != null && maxSeq == 0) {
          final n = int.tryParse(m.group(1)!) ?? 0;
          if (n < 9000 && n > maxSeq) maxSeq = n;
        }
      }
    }
    return "$seriesPrefix${(maxSeq + 1).toString().padLeft(4, '0')}";
  }

  void _openGenerateLRDialog(IndentModel ind) {
    final Map<String, ClientMasterModel> clientLookup = {};
    for (var c in _clients) {
      clientLookup[c.name.trim().toLowerCase()] = c;
    }
    if (ind.clientName.trim().isNotEmpty && !clientLookup.containsKey(ind.clientName.trim().toLowerCase())) {
      clientLookup[ind.clientName.trim().toLowerCase()] = ClientMasterModel(
        name: ind.clientName.trim(),
        address: "Factory Despatch Gate",
        gst: "",
        phone: "",
        destinations: [],
      );
    }
    final clientChoices = clientLookup.values.toList();
    final chosenInitialClient = clientChoices.isNotEmpty
        ? clientChoices.firstWhere(
            (c) => c.name.trim().toLowerCase() == ind.clientName.trim().toLowerCase(),
            orElse: () => clientChoices.first,
          )
        : null;

    final nextLR = _computeNextFactorySerialLR(chosenInitialClient);
    final lrNoController = TextEditingController(text: nextLR);
    String selectedConsignorName = chosenInitialClient?.name ?? ind.clientName;

    final ownerChoices = _owners.isNotEmpty ? _owners : [_ownerProfile];
    String selectedOwnerName = _ownerProfile.companyName;

    final consigneeController = TextEditingController();
    final pkgsController = TextEditingController(text: ind.pkgs.replaceAll(RegExp(r'[^0-9]'), '').isNotEmpty ? ind.pkgs.replaceAll(RegExp(r'[^0-9]'), '') : "750");
    String selectedPacking = "Carton";
    final descController = TextEditingController(text: "Finished Goods (Packed in Carton)");
    final invController = TextEditingController();
    final tpController = TextEditingController();
    final ewayController = TextEditingController();
    DateTime? permitValidDate = DateTime.now().add(const Duration(days: 3));
    String selectedGstMode = "RCM";

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final chosenClient = clientChoices.isNotEmpty
              ? clientChoices.firstWhere((c) => c.name == selectedConsignorName, orElse: () => clientChoices.first)
              : null;
          final originText = (chosenClient != null && chosenClient.address.isNotEmpty) ? chosenClient.address : "Despatch Plant";
          final currentLrSerial = lrNoController.text.trim().isEmpty ? nextLR : lrNoController.text.trim().toUpperCase();

          return AlertDialog(
            title: const Text("Generate Sequential Lorry Receipt (LR)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: lrNoController,
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo),
                    decoration: const InputDecoration(labelText: "Running Factory Serial LR No. *", border: OutlineInputBorder(), isDense: true),
                    onChanged: (_) => setModalState(() {}),
                  ),
                  const SizedBox(height: 8),
                  if (clientChoices.isNotEmpty)
                    DropdownButtonFormField<String>(
                      value: selectedConsignorName,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: "Consignor / Client Factory *", border: OutlineInputBorder(), isDense: true),
                      items: clientChoices.map((c) => DropdownMenuItem(value: c.name, child: Text(c.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)))).toList(),
                      onChanged: (val) {
                        if (val != null) setModalState(() => selectedConsignorName = val);
                      },
                    ),
                  const SizedBox(height: 8),
                  Text("Vehicle: ${ind.assignedTruckNo} (${ind.assignedTonnage}) -> ${ind.destination}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  const Divider(),
                  Builder(
                    builder: (context) {
                      final masterCons = CloudSyncService.getConsigneesForDestination(
                        selectedConsignorName,
                        ind.destination,
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (masterCons.isNotEmpty) ...[
                            DropdownButtonFormField<String>(
                              isExpanded: true,
                              hint: const Text("-- Pick Saved Consignee for Destination --", style: TextStyle(fontSize: 12)),
                              decoration: const InputDecoration(
                                labelText: "Destination Consignee Master",
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: masterCons.map((mc) {
                                final label = (mc['address'] ?? '').isNotEmpty
                                    ? "${mc['name']} — ${mc['address']}"
                                    : (mc['name'] ?? '');
                                return DropdownMenuItem(
                                  value: mc['id'],
                                  child: Text(label, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                                );
                              }).toList(),
                              onChanged: (idVal) {
                                final hit = masterCons.firstWhere((m) => m['id'] == idVal, orElse: () => const {});
                                if (hit.isNotEmpty) {
                                  final cName = hit['name'] ?? '';
                                  final cAddr = hit['address'] ?? '';
                                  consigneeController.text = cAddr.isNotEmpty ? "$cName, $cAddr" : cName;
                                }
                              },
                            ),
                            const SizedBox(height: 6),
                          ],
                          TextField(
                            controller: consigneeController,
                            decoration: const InputDecoration(labelText: "Consignee Name & Address *", border: OutlineInputBorder(), isDense: true),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              icon: const Icon(Icons.bookmark_add_outlined, size: 15),
                              label: const Text("Save to Destination-Consignee Master", style: TextStyle(fontSize: 11)),
                              onPressed: () async {
                                final raw = consigneeController.text.trim();
                                if (raw.isEmpty) return;
                                final splitIdx = raw.indexOf(',');
                                final cName = splitIdx > 0 ? raw.substring(0, splitIdx).trim() : raw;
                                final cAddr = splitIdx > 0 ? raw.substring(splitIdx + 1).trim() : ind.destination;
                                await CloudSyncService.upsertDestinationConsignee(
                                  clientName: selectedConsignorName,
                                  destination: ind.destination,
                                  consigneeName: cName,
                                  consigneeAddress: cAddr,
                                );
                                setModalState(() {});
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text("Saved $cName to ${ind.destination} consignees.")),
                                  );
                                }
                              },
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: pkgsController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: "Packages *", border: OutlineInputBorder(), isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<String>(
                          value: selectedPacking,
                          decoration: const InputDecoration(labelText: "Packaging Type *", border: OutlineInputBorder(), isDense: true),
                          items: ["Carton", "Carboy", "Bags", "Drums", "Wooden Box", "Loose / Bulk"]
                              .map((p) => DropdownMenuItem(value: p, child: Text(p, style: const TextStyle(fontSize: 12)))).toList(),
                          onChanged: (v) => setModalState(() => selectedPacking = v!),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: descController,
                    decoration: const InputDecoration(labelText: "Product & Packaging Description *", border: OutlineInputBorder(), isDense: true),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: invController,
                    decoration: InputDecoration(
                      labelText: "Factory Invoice No. *",
                      helperText: "Must bear LR No. $currentLrSerial on invoice/challan",
                      helperMaxLines: 2,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: tpController,
                          decoration: const InputDecoration(labelText: "Excise TP No. (Alcoholic)", border: OutlineInputBorder(), isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: ewayController,
                          decoration: const InputDecoration(labelText: "E-Way Bill No.", border: OutlineInputBorder(), isDense: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () async {
                      final now = DateTime.now();
                      final today = DateTime(now.year, now.month, now.day);
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: permitValidDate ?? today,
                        firstDate: today,
                        lastDate: today.add(const Duration(days: 30)),
                      );
                      if (picked != null) setModalState(() => permitValidDate = picked);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: "Permit Valid Until (>= Today)", border: OutlineInputBorder(), isDense: true),
                      child: Text(
                        permitValidDate != null ? DateFormat('yyyy-MM-dd').format(permitValidDate!) : "Select Date",
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: selectedGstMode,
                    decoration: const InputDecoration(labelText: "GST Liability Mode *", border: OutlineInputBorder(), isDense: true),
                    items: const [
                      DropdownMenuItem(value: "RCM", child: Text("RCM (5% Payable by Consignee/Client)", style: TextStyle(fontSize: 12))),
                      DropdownMenuItem(value: "FCM", child: Text("FCM (12% Forward Charge - GSTIN Compulsory)", style: TextStyle(fontSize: 12))),
                    ],
                    onChanged: (v) => setModalState(() => selectedGstMode = v!),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white),
                onPressed: () {
                  if (consigneeController.text.trim().isEmpty) {
                    showAppCaution(context, "Consignee Required", "Please enter the Consignee Name & Address.");
                    return;
                  }
                  final ownerObj = ownerChoices.firstWhere((o) => o.companyName == selectedOwnerName, orElse: () => _ownerProfile);
                  if (selectedGstMode == "FCM" && ownerObj.gstin.trim().length < 15) {
                    showAppCaution(context, "GSTIN Compulsory for FCM", "15-digit Transporter GSTIN is compulsory in Transporter Master when choosing FCM (12%).");
                    return;
                  }

                  final pkgs = pkgsController.text.trim().isEmpty ? "0" : pkgsController.text.trim();
                  final rawConsignee = consigneeController.text.trim();
                  final formattedConsignee = rawConsignee.toLowerCase().contains(ind.destination.toLowerCase()) ? rawConsignee : "$rawConsignee, ${ind.destination}";

                  final newLR = LRModel(
                    transporterId: CloudSyncService.activeTransporterId,
                    lrNo: currentLrSerial,
                    indentNo: ind.indentNo,
                    date: DateFormat('dd/MM/yyyy').format(DateTime.now()),
                    lorryNo: ind.assignedTruckNo,
                    tonnage: ind.assignedTonnage.isNotEmpty ? ind.assignedTonnage : ind.requiredTonnage,
                    consignorName: selectedConsignorName,
                    consignorAddress: originText,
                    consignorGst: chosenClient?.gst ?? '',
                    consigneeName: formattedConsignee,
                    consigneeAddress: formattedConsignee,
                    fromCity: originText,
                    toCity: ind.destination,
                    pkgs: pkgs,
                    packingType: selectedPacking,
                    goodsDescription: descController.text.trim(),
                    clientInvoiceNo: invController.text.trim(),
                    exciseTpNo: tpController.text.trim(),
                    ewayBillNo: ewayController.text.trim(),
                    permitValidUntil: permitValidDate != null ? DateFormat('yyyy-MM-dd').format(permitValidDate!) : '',
                    chargedTonnage: ind.assignedTonnage.isNotEmpty ? ind.assignedTonnage : ind.requiredTonnage,
                    driverName: ind.assignedDriverName,
                    driverPhone: ind.assignedDriverPhone,
                    transporterName: selectedOwnerName,
                    brokerName: ind.brokerName,
                    gstMode: selectedGstMode,
                    isPrinted: false,
                  );

                  setState(() {
                    ind.status = "Dispatched";
                    _lrs.insert(0, newLR);
                  });
                  Navigator.pop(ctx);
                  CloudSyncService.updateIndentStatus(ind.indentNo, "Dispatched");
                  CloudSyncService.postLR(newLR);
                  _showMonochromeLRDialog(newLR);
                },
                child: const Text("Generate LR & View PDF"),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openCreateFreightMemoDialog() {
    final memoLRNos = _memos.map((m) => m.lrNo.trim().toLowerCase()).toSet();
    final pendingLRs = _lrs.where((l) => !memoLRNos.contains(l.lrNo.trim().toLowerCase())).toList();

    if (pendingLRs.isEmpty) {
      showAppCaution(context, "Freight Memo Caution", "All generated LRs already have Freight Memos created!", isError: false);
      return;
    }

    IndentModel? findIndentForLR(LRModel lr) {
      final targetNo = lr.indentNo.trim().toLowerCase();
      if (targetNo.isEmpty) return null;
      for (final i in _indents) {
        if (i.indentNo.trim().toLowerCase() == targetNo) return i;
      }
      return null;
    }

    double resolveHireForLR(LRModel lr) {
      final indMatch = findIndentForLR(lr);
      if (indMatch != null && indMatch.hireCharge > 0) {
        return indMatch.hireCharge;
      }
      return 0.0;
    }

    String resolveBrokerForLR(LRModel lr) {
      if (lr.brokerName.trim().isNotEmpty) return lr.brokerName.trim();
      final indMatch = findIndentForLR(lr);
      if (indMatch != null && indMatch.brokerName.trim().isNotEmpty) {
        return indMatch.brokerName.trim();
      }
      return "Fleet Vendor";
    }

    LRModel selectedLR = pendingLRs.first;
    double initialHire = resolveHireForLR(selectedLR);
    final hireController = TextEditingController(text: initialHire > 0 ? initialHire.toInt().toString() : "");
    final advanceController = TextEditingController(
      text: initialHire > 0 ? (initialHire * 0.9).roundToDouble().toInt().toString() : "",
    );
    String brokerName = resolveBrokerForLR(selectedLR);
    BrokerMasterModel? matchedBroker;
    for (final br in _brokers) {
      if (br.name.trim().toLowerCase() == brokerName.trim().toLowerCase()) {
        matchedBroker = br;
        break;
      }
    }
    final payeeNameCtrl = TextEditingController(
      text: (matchedBroker != null && matchedBroker.beneficiaryName.trim().isNotEmpty)
          ? matchedBroker.beneficiaryName.trim()
          : brokerName,
    );
    final acctCtrl = TextEditingController(text: matchedBroker?.accountNo ?? '');
    final ifscCtrl = TextEditingController(text: matchedBroker?.ifsc ?? '');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: const Text("Create Freight Memo", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<LRModel>(
                  value: selectedLR,
                  isDense: true,
                  decoration: const InputDecoration(labelText: "Select Dispatched LR *", border: OutlineInputBorder()),
                  items: pendingLRs
                      .map((l) => DropdownMenuItem(value: l, child: Text("${l.lrNo} (${l.lorryNo})", style: const TextStyle(fontSize: 12))))
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setModalState(() {
                      selectedLR = v;
                      final h = resolveHireForLR(v);
                      hireController.text = h > 0 ? h.toInt().toString() : "";
                      advanceController.text = h > 0 ? (h * 0.9).roundToDouble().toInt().toString() : "";
                      brokerName = resolveBrokerForLR(v);
                      BrokerMasterModel? brMatch;
                      for (final br in _brokers) {
                        if (br.name.trim().toLowerCase() == brokerName.trim().toLowerCase()) {
                          brMatch = br;
                          break;
                        }
                      }
                      payeeNameCtrl.text = (brMatch != null && brMatch.beneficiaryName.trim().isNotEmpty)
                          ? brMatch.beneficiaryName.trim()
                          : brokerName;
                      acctCtrl.text = brMatch?.accountNo ?? '';
                      ifscCtrl.text = brMatch?.ifsc ?? '';
                    });
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: hireController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: "Agreed Hire (₹) *", border: OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: advanceController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: "Advance Req. (₹) *", border: OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: payeeNameCtrl,
                  decoration: const InputDecoration(labelText: "Beneficiary Name *", border: OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: acctCtrl,
                  decoration: const InputDecoration(labelText: "Bank Account No.", border: OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: ifscCtrl,
                  decoration: const InputDecoration(labelText: "IFSC Code", border: OutlineInputBorder(), isDense: true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: () {
                final hire = double.tryParse(hireController.text.trim()) ?? 0.0;
                final adv = double.tryParse(advanceController.text.trim()) ?? 0.0;
                if (adv > hire) {
                  showAppCaution(
                    context,
                    "Invalid Advance Amount",
                    "Advance cannot be more than Agreed hire.",
                  );
                  return;
                }
                final memo = FreightMemoModel(
                  transporterId: CloudSyncService.activeTransporterId,
                  memoNo: "FM-${CloudSyncService.activeTransporterId}-${1001 + _memos.length}",
                  lrNo: selectedLR.lrNo,
                  indentNo: selectedLR.indentNo,
                  date: DateFormat('dd/MM/yy').format(DateTime.now()),
                  lorryNo: selectedLR.lorryNo,
                  tonnage: selectedLR.chargedTonnage,
                  brokerName: brokerName,
                  hireCharge: hire,
                  advanceAmount: adv,
                  advancePayeeRole: "Broker Bank Account",
                  advancePayeeName: payeeNameCtrl.text.trim(),
                  advanceAccountNo: acctCtrl.text.trim(),
                  advanceIfsc: ifscCtrl.text.trim().toUpperCase(),
                  balanceAmount: hire - adv,
                );
                setState(() => _memos.insert(0, memo));
                Navigator.pop(ctx);
                CloudSyncService.postFreightMemo(memo);
              },
              child: const Text("Submit Memo"),
            ),
          ],
        ),
      ),
    );
  }

  double _computeSuggestedDetention(LRModel lr, int days) {
    if (days <= 0) return 0.0;
    final matchedClient = _clients.cast<ClientMasterModel?>().firstWhere(
          (c) => c != null && c.name.trim().toLowerCase() == lr.consignorName.trim().toLowerCase(),
          orElse: () => null,
        );
    if (matchedClient != null) {
      return matchedClient.calculateDetentionAmount(days, lr.chargedTonnage);
    }
    return days * 1000.0;
  }

  double _computePendingBalanceForLR(LRModel lr) {
    final matchingMemo = _memos.cast<FreightMemoModel?>().firstWhere(
          (m) => m != null && m.lrNo.trim().toLowerCase() == lr.lrNo.trim().toLowerCase(),
          orElse: () => null,
        );
    if (matchingMemo != null) {
      final double advPaid = matchingMemo.actualAdvancePaid > 0 ? matchingMemo.actualAdvancePaid : matchingMemo.advanceAmount;
      final double diff = matchingMemo.hireCharge - advPaid;
      return diff > 0 ? diff : 0.0;
    }
    final matchingIndent = _indents.cast<IndentModel?>().firstWhere(
          (i) => i != null && i.indentNo.trim().toLowerCase() == lr.indentNo.trim().toLowerCase(),
          orElse: () => null,
        );
    if (matchingIndent != null && matchingIndent.hireCharge > 0) {
      return matchingIndent.hireCharge;
    }
    return 0.0;
  }

  void _openCreateBalanceSheetDialog() {
    final existingSheetLRNos = _balanceSheets.map((s) => s.lrNo.trim().toLowerCase()).toSet();
    final pendingLRs = _lrs.where((l) => !existingSheetLRNos.contains(l.lrNo.trim().toLowerCase())).toList();
    if (pendingLRs.isEmpty) {
      showAppCaution(context, "Balance Sheet Caution", "All LRs already have Balance Sheets created!", isError: false);
      return;
    }

    LRModel selectedLR = pendingLRs.first;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime loadingDate = _parseAnyDate(selectedLR.date) ?? today;
    DateTime reportingDate = loadingDate;
    DateTime unloadingDate = today.isBefore(reportingDate) ? reportingDate : today;
    int detDays = unloadingDate.difference(reportingDate).inDays;
    if (detDays < 0) detDays = 0;

    final detAmtCtrl = TextEditingController(text: _computeSuggestedDetention(selectedLR, detDays).toInt().toString());
    final varaiCtrl = TextEditingController(text: "0");
    final shortageCtrl = TextEditingController(text: "0");
    final balCtrl = TextEditingController(text: _computePendingBalanceForLR(selectedLR).toInt().toString());
    final mamulCtrl = TextEditingController(text: "30");

    void syncForSelectedLR(LRModel lr) {
      loadingDate = _parseAnyDate(lr.date) ?? today;
      if (reportingDate.isBefore(loadingDate)) {
        reportingDate = loadingDate;
      }
      if (unloadingDate.isBefore(reportingDate)) {
        unloadingDate = reportingDate;
      }
      final diff = unloadingDate.difference(reportingDate).inDays;
      detDays = diff > 0 ? diff : 0;
      detAmtCtrl.text = _computeSuggestedDetention(lr, detDays).toInt().toString();
      balCtrl.text = _computePendingBalanceForLR(lr).toInt().toString();
    }

    void syncDetentionFromDates() {
      final diff = unloadingDate.difference(reportingDate).inDays;
      detDays = diff > 0 ? diff : 0;
      detAmtCtrl.text = _computeSuggestedDetention(selectedLR, detDays).toInt().toString();
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: const Text("Create Balance Payment Sheet", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<LRModel>(
                  value: selectedLR,
                  isDense: true,
                  decoration: const InputDecoration(labelText: "Select Receipted LR & Truck Type *", border: OutlineInputBorder()),
                  items: pendingLRs
                      .map((l) => DropdownMenuItem(
                            value: l,
                            child: Text("${l.lrNo} (${l.tonnage.isNotEmpty ? l.tonnage : l.chargedTonnage})", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setModalState(() {
                        selectedLR = v;
                        syncForSelectedLR(v);
                      });
                    }
                  },
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () async {
                    final initialRep = reportingDate.isBefore(loadingDate) ? loadingDate : reportingDate;
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: initialRep,
                      firstDate: loadingDate,
                      lastDate: DateTime(2030),
                    );
                    if (picked != null) {
                      setModalState(() {
                        reportingDate = picked;
                        if (unloadingDate.isBefore(reportingDate)) {
                          unloadingDate = reportingDate;
                        }
                        syncDetentionFromDates();
                      });
                    }
                  },
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: "Date of Reporting (>= Loading ${DateFormat('dd/MM/yyyy').format(loadingDate)}) *",
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: const Icon(Icons.calendar_today, size: 18),
                    ),
                    child: Text(DateFormat('dd/MM/yyyy').format(reportingDate), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: unloadingDate.isBefore(reportingDate) ? reportingDate : unloadingDate,
                      firstDate: reportingDate,
                      lastDate: DateTime(2030),
                    );
                    if (picked != null) {
                      setModalState(() {
                        unloadingDate = picked;
                        syncDetentionFromDates();
                      });
                    }
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: "Date of Unloading *",
                      border: OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: Icon(Icons.calendar_today, size: 18),
                    ),
                    child: Text(DateFormat('dd/MM/yyyy').format(unloadingDate), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.indigo.shade200),
                  ),
                  child: Text(
                    "Calculated Detention Days: $detDays day(s)",
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Colors.indigo),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(controller: detAmtCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: "Detention Amount Payable (₹)", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: varaiCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: "Unloading / Varai (₹)", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: shortageCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: "Breakage / Shortage Ded. (₹)", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: balCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: "Pending Balance: Agreed Hire - Adv Paid (₹)", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: mamulCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: "Mamul Commission (₹)", border: OutlineInputBorder(), isDense: true)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: () {
                if (reportingDate.isBefore(loadingDate)) {
                  showAppCaution(context, "Invalid Reporting Date", "Date of reporting cannot be less than truck loading date (${DateFormat('dd/MM/yyyy').format(loadingDate)}).");
                  return;
                }
                final maxAllowedBal = _computePendingBalanceForLR(selectedLR);
                final bal = double.tryParse(balCtrl.text) ?? 0.0;
                if (bal > maxAllowedBal + 0.01) {
                  showAppCaution(
                    context,
                    "Invalid Pending Balance",
                    "Pending Balance (₹${bal.toInt()}) cannot exceed Agreed Hire minus Advance Paid (₹${maxAllowedBal.toInt()}).",
                  );
                  return;
                }
                final varai = double.tryParse(varaiCtrl.text) ?? 0.0;
                final det = double.tryParse(detAmtCtrl.text) ?? 0.0;
                final sh = double.tryParse(shortageCtrl.text) ?? 0.0;
                final mam = double.tryParse(mamulCtrl.text) ?? 30.0;
                final net = (bal + varai + det) - (sh + mam);

                final sheet = BalanceSheetModel(
                  transporterId: CloudSyncService.activeTransporterId,
                  sheetNo: "BS-${CloudSyncService.activeTransporterId}-${1001 + _balanceSheets.length}",
                  date: DateFormat('dd/MM/yy').format(DateTime.now()),
                  lrNo: selectedLR.lrNo,
                  lorryNo: selectedLR.lorryNo,
                  brokerName: selectedLR.brokerName,
                  destination: selectedLR.toCity,
                  reportingDate: DateFormat('dd/MM/yyyy').format(reportingDate),
                  unloadingDate: DateFormat('dd/MM/yyyy').format(unloadingDate),
                  detentionDays: detDays,
                  detentionCharges: det,
                  unloadingVaraiCharges: varai,
                  shortageBreakageCharges: sh,
                  pendingBalanceAmount: bal,
                  mamulCommission: mam,
                  netPayableToBroker: net > 0 ? net : 0.0,
                );
                setState(() => _balanceSheets.insert(0, sheet));
                Navigator.pop(ctx);
                CloudSyncService.postBalanceSheet(sheet);
              },
              child: const Text("Submit Sheet"),
            ),
          ],
        ),
      ),
    );
  }

  void _openEditBalanceSheetDialog(BalanceSheetModel sheet) {
    final now = DateTime.now();
    final matchedLR = _lrs.cast<LRModel?>().firstWhere(
          (l) => l != null && l.lrNo.trim().toLowerCase() == sheet.lrNo.trim().toLowerCase(),
          orElse: () => null,
        );
    final DateTime loadingDate = (matchedLR != null ? _parseAnyDate(matchedLR.date) : null) ??
        _parseAnyDate(sheet.reportingDate) ??
        DateTime(now.year, now.month, now.day);
    DateTime reportingDate = _parseAnyDate(sheet.reportingDate) ?? loadingDate;
    if (reportingDate.isBefore(loadingDate)) {
      reportingDate = loadingDate;
    }
    DateTime unloadingDate = _parseAnyDate(sheet.unloadingDate) ?? reportingDate;
    if (unloadingDate.isBefore(reportingDate)) {
      unloadingDate = reportingDate;
    }
    int detDays = unloadingDate.difference(reportingDate).inDays;
    if (detDays < 0) detDays = 0;

    final detAmtCtrl = TextEditingController(text: sheet.detentionCharges.toInt().toString());
    final varaiCtrl = TextEditingController(text: sheet.unloadingVaraiCharges.toInt().toString());
    final balCtrl = TextEditingController(text: sheet.pendingBalanceAmount.toInt().toString());

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text("Edit Balance Sheet (${sheet.sheetNo})"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: reportingDate.isBefore(loadingDate) ? loadingDate : reportingDate,
                      firstDate: loadingDate,
                      lastDate: DateTime(2030),
                    );
                    if (picked != null) {
                      setModalState(() {
                        reportingDate = picked;
                        if (unloadingDate.isBefore(reportingDate)) unloadingDate = reportingDate;
                        detDays = unloadingDate.difference(reportingDate).inDays;
                        if (detDays < 0) detDays = 0;
                      });
                    }
                  },
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: "Date of Reporting (>= Loading ${DateFormat('dd/MM/yyyy').format(loadingDate)}) *",
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    child: Text(DateFormat('dd/MM/yyyy').format(reportingDate), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: unloadingDate.isBefore(reportingDate) ? reportingDate : unloadingDate,
                      firstDate: reportingDate,
                      lastDate: DateTime(2030),
                    );
                    if (picked != null) {
                      setModalState(() {
                        unloadingDate = picked;
                        detDays = unloadingDate.difference(reportingDate).inDays;
                        if (detDays < 0) detDays = 0;
                      });
                    }
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: "Date of Unloading *", border: OutlineInputBorder(), isDense: true),
                    child: Text(DateFormat('dd/MM/yyyy').format(unloadingDate), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ),
                const SizedBox(height: 8),
                Text("Detention Days: $detDays day(s)", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.indigo)),
                const SizedBox(height: 8),
                TextField(controller: detAmtCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: "Detention (₹)", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: varaiCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: "Varai (₹)", border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: balCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: "Pending Balance (₹)", border: OutlineInputBorder(), isDense: true)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: () {
                if (reportingDate.isBefore(loadingDate)) {
                  showAppCaution(context, "Invalid Reporting Date", "Date of reporting cannot be less than truck loading date (${DateFormat('dd/MM/yyyy').format(loadingDate)}).");
                  return;
                }
                final det = double.tryParse(detAmtCtrl.text) ?? sheet.detentionCharges;
                final varai = double.tryParse(varaiCtrl.text) ?? sheet.unloadingVaraiCharges;
                final bal = double.tryParse(balCtrl.text) ?? sheet.pendingBalanceAmount;
                if (matchedLR != null) {
                  final maxAllowedBal = _computePendingBalanceForLR(matchedLR);
                  if (maxAllowedBal > 0 && bal > maxAllowedBal + 0.01) {
                    showAppCaution(
                      context,
                      "Invalid Pending Balance",
                      "Pending Balance (₹${bal.toInt()}) cannot exceed Agreed Hire minus Advance Paid (₹${maxAllowedBal.toInt()}).",
                    );
                    return;
                  }
                }
                final net = (bal + varai + det) - (sheet.shortageBreakageCharges + sheet.mamulCommission);
                setState(() {
                  sheet.reportingDate = DateFormat('dd/MM/yyyy').format(reportingDate);
                  sheet.unloadingDate = DateFormat('dd/MM/yyyy').format(unloadingDate);
                  sheet.detentionDays = detDays;
                  sheet.detentionCharges = det;
                  sheet.unloadingVaraiCharges = varai;
                  sheet.pendingBalanceAmount = bal;
                  sheet.netPayableToBroker = net > 0 ? net : 0.0;
                });
                CloudSyncService.updateBalanceSheet(sheet);
                Navigator.pop(ctx);
              },
              child: const Text("Save"),
            ),
          ],
        ),
      ),
    );
  }
}