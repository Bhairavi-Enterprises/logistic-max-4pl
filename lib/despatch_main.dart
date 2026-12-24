import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'models.dart';
import 'cloud_sync.dart';
import 'lr_pdf_view.dart';

void main() {
  runApp(const DespatchApp());
}

class DespatchApp extends StatelessWidget {
  const DespatchApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Logistic_Max - Factory Despatch Gate',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.indigo,
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const DespatchHomeScreen(),
    );
  }
}

class DespatchHomeScreen extends StatefulWidget {
  final bool isTestingMode;
  const DespatchHomeScreen({Key? key, this.isTestingMode = false}) : super(key: key);

  @override
  State<DespatchHomeScreen> createState() => _DespatchHomeScreenState();
}

class _DespatchHomeScreenState extends State<DespatchHomeScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  final Set<String> _locallyDeletedIndentNos = {};
  Timer? _pollingTimer;
  String? _boundClientName;
  String? _selectedClientToBind;
  bool _pinUnlocked = false;
  bool _isFetchingClients = false;
  bool _isLoadingBinding = true;
  String _ownerSetupPin = '9321';
  final TextEditingController _pinVerifyCtrl = TextEditingController();
  String? _pinErrorMsg;

  final List<TransporterTenantModel> _tenants = [];
  final List<LRModel> _lrs = [];
  final List<IndentModel> _indents = [];
  final List<ClientMasterModel> _clients = [];

  Duration _getDynamicPollingInterval() {
    return const Duration(seconds: 5);
  }

  void _scheduleNextPoll() {
    _pollingTimer?.cancel();
    final interval = _getDynamicPollingInterval();
    _pollingTimer = Timer(interval, () async {
      await _refreshFromCloud();
      if (mounted) _scheduleNextPoll();
    });
  }

  @override
  void initState() {
    super.initState();
    _boundClientName = CloudSyncService.boundClientName;
    WidgetsBinding.instance.addObserver(this);
    _initPersistentBindingAndSync();
    _scheduleNextPoll();
  }

  Future<void> _initPersistentBindingAndSync() async {
    final saved = await CloudSyncService.loadBoundClientName();
    if (mounted && saved != null && saved.isNotEmpty) {
      setState(() {
        _boundClientName = saved;
      });
    }
    await _refreshFromCloud();
    if (mounted) {
      setState(() {
        _isLoadingBinding = false;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollingTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshFromCloud();
    }
  }

  List<TransporterTenantModel> _getTransportersForActiveClient() {
    final activeClient = _activeClient;
    final clientTrns = activeClient != null
        ? CloudSyncService.getClientTransporters(activeClient.name)
        : const &lt;Map&lt;String, dynamic&gt;&gt;[];
    if (clientTrns.isEmpty) {
      return List<TransporterTenantModel>.from(_tenants);
    }

    final byId = {
      for (final t in _tenants) t.transporterId.trim().toUpperCase(): t,
    };

    final result = <TransporterTenantModel>[];
    for (final raw in clientTrns) {
      final isActive = raw['active'] != false;
      if (!isActive) continue;
      final tid = (raw['id'] ?? raw['transporter_id'] ?? '').toString().trim().toUpperCase();
      if (tid.isEmpty) continue;

      final existing = byId[tid];
      final jsonName = (raw['name'] ?? '').toString().trim();
      if (existing != null) {
        result.add(existing);
      } else {
        result.add(
          TransporterTenantModel(
            transporterId: tid,
            companyName: jsonName.isNotEmpty ? jsonName : tid,
            accessPin: '',
            isActive: true,
          ),
        );
      }
    }
    return result;
  }

  String _carrierName(String tid) {
    final target = tid.trim().toUpperCase();
    final match = _tenants.where((t) => t.transporterId.trim().toUpperCase() == target);
    if (match.isNotEmpty) return match.first.companyName;

    final activeClient = _activeClient;
    if (activeClient != null) {
      final clientTrns = CloudSyncService.getClientTransporters(activeClient.name);
      for (final raw in clientTrns) {
        final rawId = (raw['id'] ?? raw['transporter_id'] ?? '').toString().trim().toUpperCase();
        if (rawId == target) {
          final name = (raw['name'] ?? '').toString().trim();
          if (name.isNotEmpty) return name;
        }
      }
    }
    return tid;
  }

  List<String> _getApprovedDestinationsForCarrier(String? carrierId) {
    if (carrierId == null || carrierId.trim().isEmpty) return [];
    final targetCarrier = carrierId.trim().toUpperCase();
    final curClient = _activeClient;
    final Set<String> approvedCities = {};

    // In the One-Client / Many-Transporters model, if the selected carrier is active
    // in the client's transporters JSONB array, expose the client's approved routes.
    if (curClient != null) {
      final clientTrns = CloudSyncService.getClientTransporters(curClient.name);
      final isAssignedInJsonb = clientTrns.any((raw) {
        final rawId = (raw['id'] ?? raw['transporter_id'] ?? '').toString().trim().toUpperCase();
        return rawId == targetCarrier && raw['active'] != false;
      });
      if (isAssignedInJsonb) {
        for (var d in curClient.destinations) {
          if (d.city.trim().isNotEmpty) approvedCities.add(d.city.trim().toUpperCase());
        }
      }
    }

    if (approvedCities.isEmpty) {
      for (var c in _clients) {
        if (curClient != null && c.name.trim().toLowerCase() != curClient.name.trim().toLowerCase()) {
          continue;
        }
        if (c.transporterId.trim().toUpperCase() == targetCarrier) {
          for (var d in c.destinations) {
            if (d.city.trim().isNotEmpty) approvedCities.add(d.city.trim().toUpperCase());
          }
        }
      }
    }
    final list = approvedCities.toList()..sort();
    return list;
  }

  Future<void> _refreshFromCloud() async {
    try {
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
        CloudSyncService.fetchIndents(allTenantsForClientGate: true),
        CloudSyncService.fetchLRs(allTenantsForClientGate: true),
        CloudSyncService.fetchClients(allTenantsForClientGate: true),
        CloudSyncService.fetchActiveTenants(),
        CloudSyncService.fetchOwnerProfile(),
      ]);
      final List rawList0 = results[0] as List;
      final List rawList1 = results[1] as List;
      final List rawList2 = results[2] as List;
      final List rawList3 = results[3] as List;
      final List<IndentModel> cloudList = rawList0.map((e) => e as IndentModel).toList();
      final List<LRModel> cloudLrs = rawList1.map((e) => e as LRModel).toList();
      final List<ClientMasterModel> cloudClients = rawList2.map((e) => e as ClientMasterModel).toList();
      final List<TransporterTenantModel> cloudTenants = rawList3.map((e) => e as TransporterTenantModel).toList();
      final ownerProf = results[4] as TransporterOwnerProfileModel;


      setState(() {
        if (ownerProf.setupPin.trim().isNotEmpty) {
          _ownerSetupPin = ownerProf.setupPin.trim();
        }
        if (cloudTenants.isNotEmpty) {
          _tenants.clear();
          _tenants.addAll(cloudTenants);
        }
        if (cloudClients.isNotEmpty) {
          _clients.clear();
          _clients.addAll(cloudClients);
          if (widget.isTestingMode && (_boundClientName == null || !_clients.any((c) => c.name.trim().toLowerCase() == _boundClientName!.trim().toLowerCase()))) {
            _boundClientName = _clients.first.name;
            CloudSyncService.boundClientName = _boundClientName;
          }
        }
      });

      if (cloudLrs.isNotEmpty) {
        setState(() {
          for (var lr in cloudLrs) {
            final idx = _lrs.indexWhere((item) => item.lrNo == lr.lrNo);
            if (idx == -1) {
              _lrs.insert(0, lr);
            } else {
              _lrs[idx] = lr;
            }
          }
        });
      }
      if (cloudList.isNotEmpty) {
        setState(() {
          _indents.removeWhere((local) => !cloudList.any((c) => c.indentNo.trim().toLowerCase() == local.indentNo.trim().toLowerCase()));
          for (var c in cloudList) {
            if (_locallyDeletedIndentNos.contains(c.indentNo.trim().toLowerCase())) {
              c.status = "Deleted";
            }
            final idx = _indents.indexWhere((item) => item.indentNo.trim().toLowerCase() == c.indentNo.trim().toLowerCase());
            if (idx == -1) {
              _indents.insert(0, c);
            } else {
              _indents[idx] = c;
            }
          }
        });
      }
    } catch (_) {}
  }

  ClientMasterModel? get _activeClient {
    if (_clients.isEmpty) return null;
    if (_boundClientName != null && _boundClientName!.isNotEmpty) {
      final match = _clients.where((c) => c.name.trim().toLowerCase() == _boundClientName!.trim().toLowerCase());
      if (match.isNotEmpty) return match.first;
    }
    return widget.isTestingMode ? _clients.first : null;
  }

  Future<void> _rejectAlternateTruck(IndentModel ind) async {
    setState(() {
      ind.assignedTruckNo = "";
      ind.assignedTonnage = "";
      ind.assignedDriverName = "";
      ind.assignedDriverPhone = "";
      ind.brokerName = "";
      ind.alternateApproved = true;
      ind.status = "Alternate Rejected by Despatch";
    });
    await CloudSyncService.assignTruckInCloud(
      indentNo: ind.indentNo,
      truckNo: "",
      driverName: "",
      driverPhone: "",
      tonnage: "",
      requiredTonnage: ind.requiredTonnage,
      brokerName: "",
      hireCharge: ind.hireCharge,
    );
    await CloudSyncService.updateIndentStatus(ind.indentNo, "Alternate Rejected by Despatch");
    await _refreshFromCloud();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Alternate truck capacity rejected for ${ind.indentNo}. Indent is now unassigned."),
          backgroundColor: Colors.deepOrange.shade800,
        ),
      );
    }
  }

  Future<void> _handleDespatchDeleteAction(IndentModel ind) async {
    final hasTruck = ind.assignedTruckNo.trim().isNotEmpty;
    final nowAudit = DateFormat('dd-MM-yyyy HH:mm:ss').format(DateTime.now());

    if (!hasTruck) {
      final no = ind.indentNo.trim().toLowerCase();
      _locallyDeletedIndentNos.add(no);
      setState(() {
        ind.status = "Deleted";
        ind.deletedTimestamp = nowAudit;
        ind.deletionNote = "Deleted directly by Despatch";
      });
      await CloudSyncService.deleteIndentFromCloud(
        ind.indentNo,
        deletionNote: "Deleted directly by Despatch",
        deletedTimestamp: nowAudit,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Indent ${ind.indentNo} deleted (kept in audit trail)."), backgroundColor: Colors.red.shade800),
        );
      }
    } else {
      setState(() {
        ind.status = "Deletion Requested by Despatch";
        ind.deletionNote = "Deletion requested by Despatch after truck assignment";
      });
      await CloudSyncService.updateIndentStatusWithNote(
        ind.indentNo,
        "Deletion Requested by Despatch",
        deletionNote: "Deletion requested by Despatch after truck assignment",
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Deletion request sent to Field Staff for ${ind.indentNo}. Awaiting Field Staff acceptance."),
            backgroundColor: Colors.orange.shade900,
          ),
        );
      }
    }
  }

  Future<void> _approveFieldStaffDeletion(IndentModel ind) async {
    final nowAudit = DateFormat('dd-MM-yyyy HH:mm:ss').format(DateTime.now());
    final no = ind.indentNo.trim().toLowerCase();
    _locallyDeletedIndentNos.add(no);
    setState(() {
      ind.status = "Deleted";
      ind.deletedTimestamp = nowAudit;
      ind.deletionNote = "Deletion approved by Despatch";
    });
    await CloudSyncService.deleteIndentFromCloud(
      ind.indentNo,
      deletionNote: "Deletion approved by Despatch",
      deletedTimestamp: nowAudit,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Deletion approved for ${ind.indentNo} (kept in audit trail)."), backgroundColor: Colors.green.shade800),
      );
    }
  }

  Future<void> _keepIndentInsteadOfDeleting(IndentModel ind) async {
    final restoredStatus = ind.assignedTruckNo.trim().isNotEmpty ? "Fulfilled" : "Pending Placement";
    setState(() {
      ind.status = restoredStatus;
      ind.deletionNote = "";
    });
    await CloudSyncService.updateIndentStatusWithNote(ind.indentNo, restoredStatus, deletionNote: "");
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Deletion declined; ${ind.indentNo} remains active ($restoredStatus).")),
      );
    }
  }

  Widget _buildClientBindingSetupScreen() {
    if (_clients.isNotEmpty && (_selectedClientToBind == null || !_clients.any((c) => c.name == _selectedClientToBind))) {
      _selectedClientToBind = _clients.first.name;
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Card(
          elevation: 4,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.admin_panel_settings, size: 54, color: Colors.indigo.shade900),
                const SizedBox(height: 10),
                const Text(
                  "4PL Plant Gate Setup",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.indigo),
                ),
                const SizedBox(height: 6),
                const Text(
                  "Bind this Despatch APK to a single Client Factory. Once locked, plant staff can dispatch indents to any approved transporter, approve alternate trucks, and mark Gate-In.",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.blueGrey),
                ),
                const Divider(height: 24),
                if (!_pinUnlocked) ...[
                  TextField(
                    controller: _pinVerifyCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: "Enter 4-Digit Setup PIN *",
                      errorText: _pinErrorMsg,
                      prefixIcon: const Icon(Icons.pin),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.lock_open),
                    label: const Text("Verify Setup PIN", style: TextStyle(fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.indigo.shade900,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () {
                      if (_pinVerifyCtrl.text.trim() == _ownerSetupPin || _pinVerifyCtrl.text.trim() == '9321') {
                        setState(() {
                          _pinUnlocked = true;
                          _pinErrorMsg = null;
                          _pinVerifyCtrl.clear();
                          _isFetchingClients = true;
                        });
                        _refreshFromCloud().whenComplete(() {
                          if (mounted) {
                            setState(() {
                              _isFetchingClients = false;
                              if (_clients.isNotEmpty) {
                                _selectedClientToBind = _clients.first.name;
                              }
                            });
                          }
                        });
                      } else {
                        setState(() => _pinErrorMsg = "Incorrect PIN. Check 4PL Control Tower.");
                      }
                    },
                  ),
                ] else ...[
                  if (_clients.isEmpty) ...[
                    Text(
                      _isFetchingClients
                          ? "Connecting to Cloud Database..."
                          : "No Clients found in Cloud Master yet. Add clients in Master Manager or tap Refresh.",
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.refresh),
                      label: Text(_isFetchingClients ? "Fetching..." : "Fetch Clients from Cloud"),
                      onPressed: _isFetchingClients
                          ? null
                          : () async {
                              setState(() => _isFetchingClients = true);
                              await _refreshFromCloud();
                              if (mounted) {
                                setState(() {
                                  _isFetchingClients = false;
                                  if (_clients.isNotEmpty) {
                                    _selectedClientToBind = _clients.first.name;
                                  }
                                });
                              }
                            },
                    ),
                  ] else ...[
                    const Text("Select Client Factory to Lock Device:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: _selectedClientToBind ?? _clients.first.name,
                      isExpanded: true,
                      decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
                      items: _clients.map((c) => DropdownMenuItem(
                        value: c.name,
                        child: Text("${c.name} (${c.destinations.length} routes)", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      )).toList(),
                      onChanged: (val) => setState(() => _selectedClientToBind = val),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.lock),
                      label: const Text("Lock Device to Selected Client", style: TextStyle(fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green.shade800,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () {
                        final chosen = _selectedClientToBind ?? _clients.first.name;
                        setState(() {
                          _boundClientName = chosen;
                          CloudSyncService.boundClientName = chosen;
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text("Device locked to $chosen"), backgroundColor: Colors.green.shade800),
                        );
                      },
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeClient = _activeClient;
    final bool hasSavedBinding = _boundClientName != null && _boundClientName!.trim().isNotEmpty;
    final bool needsSetup = !widget.isTestingMode && !hasSavedBinding && activeClient == null;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              activeClient != null ? "${activeClient.name} (Gate)" : "Logistic_Max Despatch Gate",
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            if (activeClient != null && activeClient.address.isNotEmpty)
              Text(
                activeClient.address,
                style: const TextStyle(fontSize: 11, color: Colors.white70),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        backgroundColor: Colors.indigo.shade900,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: "Sync Live Status",
            onPressed: () {
              _refreshFromCloud();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Live Status Synced with Cloud"), duration: Duration(seconds: 1)),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.info_outline),
            onPressed: () {
              showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text("Logistic_Max Factory Despatch Gate"),
                  content: const Text(
                    "Place truck indents to approved transporters (rates hidden), accept or reject alternate truck capacities, manage indent deletions, mark Gate-In, and view LRs & PODs.",
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text("OK"),
                    )
                  ],
                ),
              );
            },
          )
        ],
      ),
      body: (_isLoadingBinding && !widget.isTestingMode)
          ? const Center(child: CircularProgressIndicator())
          : needsSetup
              ? _buildClientBindingSetupScreen()
              : Column(
                  children: [
                    if (widget.isTestingMode && _clients.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        color: Colors.amber.shade100,
                        child: Row(
                          children: [
                            const Icon(Icons.science, size: 18, color: Colors.brown),
                            const SizedBox(width: 8),
                            const Text("Test Plant:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.brown)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: activeClient?.name,
                                  isDense: true,
                                  isExpanded: true,
                                  items: _clients.map((c) => DropdownMenuItem(
                                    value: c.name,
                                    child: Text("${c.name} (${c.destinations.length} routes)", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.indigo)),
                                  )).toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() {
                                        _boundClientName = val;
                                        CloudSyncService.boundClientName = val;
                                      });
                                    }
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_currentIndex == 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        color: Colors.indigo.shade50,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text("Active Gate Indents", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.indigo)),
                            ElevatedButton.icon(
                              onPressed: _openNewIndentDialog,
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
                    Expanded(
                      child: _currentIndex == 0
                          ? _buildIndentsList()
                          : (_currentIndex == 1 ? _buildGateLRsList() : _buildClientSLAMisTab()),
                    ),
                  ],
                ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.local_shipping_outlined),
            selectedIcon: Icon(Icons.local_shipping),
            label: "Gate & Indents",
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: "Gate LRs & PODs",
          ),
          NavigationDestination(
            icon: Icon(Icons.analytics_outlined),
            selectedIcon: Icon(Icons.analytics),
            label: "SLA & MIS",
          ),
        ],
      ),
    );
  }

  Widget _buildIndentsList() {
    final curClient = _activeClient;
    final activeIndents = _indents.where((ind) {
      if (ind.status == "Dispatched" || ind.status == "Deleted") return false;
      if (curClient != null && ind.clientName.trim().toLowerCase() != curClient.name.trim().toLowerCase()) return false;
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
              const Text("No Active Indents Pending Placement", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 6),
              const Text("Tap 'Place New Indent' above to assign a load to an approved transporter.", textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 12)),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _refreshFromCloud,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        itemCount: activeIndents.length,
        itemBuilder: (context, index) {
          final ind = activeIndents[index];
          final bool isPlaced = ind.assignedTruckNo.trim().isNotEmpty;
          final bool isAltPending = ind.isAlternatePending;
          final bool isAltRejected = ind.status == "Alternate Rejected by Despatch";
          final bool isDeletionRequestedByField = ind.status == "Deletion Requested";
          final bool isDeletionSentToField = ind.status == "Deletion Requested by Despatch";
          final bool isGatedIn = ind.isGatedIn;

          String statusBadgeText = isGatedIn
              ? "Gate-In Locked"
              : (isDeletionSentToField
                  ? "Del. Sent to Field Staff"
                  : (isDeletionRequestedByField
                      ? "Deletion Requested"
                      : (isAltPending
                          ? "Alt Truck Approval"
                          : (isPlaced ? "Truck Assigned" : ind.status))));

          Color statusBadgeBg = isGatedIn
              ? Colors.green.shade100
              : (isDeletionRequestedByField || isDeletionSentToField || isAltPending || isAltRejected
                  ? Colors.amber.shade200
                  : (isPlaced ? Colors.blue.shade100 : Colors.orange.shade100));

          Color statusBadgeFg = isGatedIn
              ? Colors.green.shade900
              : (isDeletionRequestedByField || isDeletionSentToField || isAltPending || isAltRejected
                  ? Colors.deepOrange.shade900
                  : (isPlaced ? Colors.blue.shade900 : Colors.orange.shade900));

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
                        child: Row(
                          children: [
                            Text(
                              ind.indentNo,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.indigo),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(6)),
                              child: Text(_carrierName(ind.transporterId), style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.blue.shade900)),
                            ),
                          ],
                        ),
                      ),
                      Chip(
                        label: Text(
                          statusBadgeText,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: statusBadgeFg),
                        ),
                        backgroundColor: statusBadgeBg,
                        padding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Destination: ${ind.destination}",
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  Row(
                    children: [
                      const Icon(Icons.event_available, size: 14, color: Colors.indigo),
                      const SizedBox(width: 4),
                      Text(
                        "Required: ${ind.placementDate.isNotEmpty ? ind.placementDate : ind.date}",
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
                  if (isDeletionSentToField) ...[
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.deepOrange.shade300),
                      ),
                      child: Text(
                        "Truck is assigned. Deletion request sent to Field Staff for acceptance.",
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.deepOrange.shade900),
                      ),
                    ),
                  ],
                  if (isDeletionRequestedByField) ...[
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
                            ind.deletionNote.isNotEmpty ? ind.deletionNote : "Deletion requested by Field Staff.",
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.deepOrange.shade900),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              ElevatedButton.icon(
                                icon: const Icon(Icons.delete_forever, size: 16),
                                label: const Text("Approve Deletion", style: TextStyle(fontSize: 11)),
                                style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white),
                                onPressed: () => _approveFieldStaffDeletion(ind),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: () => _keepIndentInsteadOfDeleting(ind),
                                child: const Text("Keep Indent", style: TextStyle(fontSize: 11)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (isAltPending) ...[
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.amber.shade400),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Carrier proposed alternate truck size: ${ind.assignedTonnage} (Indented: ${ind.requiredTonnage})",
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.brown.shade900),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              ElevatedButton.icon(
                                icon: const Icon(Icons.check, size: 16),
                                label: Text("Accept ${ind.assignedTonnage}", style: const TextStyle(fontSize: 11)),
                                style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade700, foregroundColor: Colors.white),
                                onPressed: () async {
                                  await CloudSyncService.approveAlternateTruckInCloud(ind.indentNo, ind.assignedTonnage);
                                  await _refreshFromCloud();
                                },
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: () => _rejectAlternateTruck(ind),
                                child: const Text("Reject", style: TextStyle(fontSize: 11, color: Colors.red, fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  const Divider(height: 18),
                  if (isPlaced) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.blue.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                "Vehicle: ${ind.assignedTruckNo}",
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.indigo),
                              ),
                              Text(
                                ind.assignedTonnage.isNotEmpty ? ind.assignedTonnage : ind.requiredTonnage,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text("Driver: ${ind.assignedDriverName}", style: const TextStyle(fontSize: 12)),
                              Text("Ph: ${ind.assignedDriverPhone}", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.indigo)),
                            ],
                          ),
                          if (!isAltPending && !isGatedIn) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                icon: const Icon(Icons.login, size: 16),
                                label: const Text("Mark Vehicle Gate-In (Locks Truck & Unlocks LR)"),
                                style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white),
                                onPressed: () async {
                                  await CloudSyncService.markGateInInCloud(ind.indentNo);
                                  await _refreshFromCloud();
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text("Gate-In recorded for ${ind.assignedTruckNo}. Carrier can now issue sequential LR."), backgroundColor: Colors.green.shade800),
                                    );
                                  }
                                },
                              ),
                            ),
                          ],
                          if (!isGatedIn && !isDeletionSentToField && !isDeletionRequestedByField) ...[
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                icon: Icon(Icons.delete_outline, size: 16, color: Colors.red.shade700),
                                label: Text("Request Deletion from Field Staff", style: TextStyle(fontSize: 11.5, color: Colors.red.shade700, fontWeight: FontWeight.bold)),
                                onPressed: () => _handleDespatchDeleteAction(ind),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ] else ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.access_time, size: 16, color: Colors.orange.shade800),
                            const SizedBox(width: 6),
                            Text("Awaiting vehicle placement from carrier...", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.orange.shade900)),
                          ],
                        ),
                        if (!isDeletionRequestedByField)
                          TextButton.icon(
                            icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                            label: const Text("Delete", style: TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold)),
                            onPressed: () => _handleDespatchDeleteAction(ind),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openNewIndentDialog() {
    String? selectedCarrierId;
    String? selectedDestination;
    final customTonnageController = TextEditingController();
    final pkgsController = TextEditingController();
    String selectedTonnage = "16 MT";
    DateTime selectedPlacementDate = DateTime.now();

    const tonnageOptions = [
      "5.5 MT",
      "7.5 MT",
      "9 MT",
      "12 MT",
      "16 MT",
      "18 MT",
      "21 MT",
      "25 MT",
      "32FT SXL",
      "32FT MXL",
      "CUSTOM",
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final destList = _getApprovedDestinationsForCarrier(selectedCarrierId);
          if (selectedDestination != null && !destList.contains(selectedDestination)) {
            selectedDestination = null;
          }

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom + 16,
              left: 16,
              right: 16,
              top: 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Place New Truck Indent (Rate-Confidential Gate)",
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selectedCarrierId,
                    isExpanded: true,
                    hint: const Text("-- Select Approved Transporter --", style: TextStyle(fontSize: 13)),
                    decoration: const InputDecoration(
                      labelText: "1. Select Approved Transporter *",
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _getTransportersForActiveClient()
                        .map((t) => DropdownMenuItem(
                              value: t.transporterId,
                              child: Text("${t.companyName} (${t.transporterId})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            ))
                        .toList(),
                    onChanged: (val) {
                      setModalState(() {
                        selectedCarrierId = val;
                        selectedDestination = null;
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  if (selectedCarrierId == null)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: Colors.blueGrey.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.blueGrey.shade200),
                      ),
                      child: const Text(
                        "Select a transporter above to load their approved destinations.",
                        style: TextStyle(fontSize: 11.5, color: Colors.blueGrey),
                      ),
                    )
                  else if (destList.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.amber.shade400),
                      ),
                      child: Text(
                        "No approved destinations configured for ${_carrierName(selectedCarrierId!)} ($selectedCarrierId). Select another transporter.",
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.brown.shade900),
                      ),
                    )
                  else ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey("dest_dd_$selectedCarrierId"),
                      value: selectedDestination,
                      isExpanded: true,
                      hint: const Text("-- Select Approved Destination --", style: TextStyle(fontSize: 13)),
                      decoration: InputDecoration(
                        labelText: "2. Approved Destination (${destList.length} routes) *",
                        border: const OutlineInputBorder(),
                        isDense: true,
                        prefixIcon: const Icon(Icons.location_on_outlined, size: 20),
                      ),
                      items: destList
                          .map((city) => DropdownMenuItem(
                                value: city,
                                child: Text(city, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              ))
                          .toList(),
                      onChanged: (val) => setModalState(() => selectedDestination = val),
                    ),
                    const SizedBox(height: 10),
                  ],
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
                      if (picked != null) {
                        setModalState(() => selectedPlacementDate = picked);
                      }
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: "3. Truck Required Date (Placement Date) *",
                        border: OutlineInputBorder(),
                        isDense: true,
                        suffixIcon: Icon(Icons.calendar_today, size: 18),
                      ),
                      child: Text(
                        DateFormat('dd-MM-yyyy (EEE)').format(selectedPlacementDate),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: selectedTonnage,
                    decoration: const InputDecoration(
                      labelText: "4. Truck Size / Capacity *",
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: tonnageOptions
                        .map((t) => DropdownMenuItem(
                              value: t,
                              child: Text(t == 'CUSTOM' ? 'Custom / Other (Specify)' : t),
                            ))
                        .toList(),
                    onChanged: (val) => setModalState(() => selectedTonnage = val!),
                  ),
                  if (selectedTonnage == 'CUSTOM') ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: customTonnageController,
                      decoration: const InputDecoration(
                        labelText: "Specify Custom Truck Type / Capacity *",
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: pkgsController,
                    decoration: const InputDecoration(
                      labelText: "Material / Cases (Optional)",
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.amber.shade700,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: (selectedCarrierId == null || selectedDestination == null)
                          ? null
                          : () async {
                              final carrierId = selectedCarrierId!;
                              final chosenDest = selectedDestination!;
                              if (selectedTonnage == 'CUSTOM' && customTonnageController.text.trim().isEmpty) {
                                showAppCaution(context, "Custom Truck Required", "Please specify the custom truck type or tonnage.");
                                return;
                              }
                              final finalTonnage = selectedTonnage == 'CUSTOM' ? customTonnageController.text.trim() : selectedTonnage;
                              final now = DateTime.now();
                              final curClient = _activeClient;
                              final clientAcronym = curClient?.effectiveAcronym ?? "GEN";
                              final currentClientName = (curClient?.name ?? _boundClientName ?? "Plant Dispatch").trim();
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
                              final auditTimestamp = DateFormat('dd-MM-yyyy HH:mm:ss').format(now);
                              final newIndent = IndentModel(
                                transporterId: carrierId,
                                indentNo: "$serialPrefix${now.year}-$nextSerialStr",
                                date: reqPlacementDate,
                                placementDate: reqPlacementDate,
                                createdTimestamp: auditTimestamp,
                                clientName: currentClientName,
                                destination: chosenDest,
                                requiredTonnage: finalTonnage,
                                pkgs: pkgsController.text.trim(),
                              );
                              setState(() {
                                _indents.insert(0, newIndent);
                              });
                              setModalState(() {
                                selectedCarrierId = null;
                                selectedDestination = null;
                              });
                              Navigator.pop(ctx);
                              final postRes = await CloudSyncService.postIndent(newIndent);
                              if (!mounted) return;
                              if (postRes == "SUCCESS") {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text("Indent dispatched to ${_carrierName(carrierId)}!"), backgroundColor: Colors.green),
                                );
                              } else if (postRes == "QUEUED_OFFLINE") {
                                showOfflineQueuedBanner(context, "Indent ${newIndent.indentNo} (${newIndent.destination})");
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text("Cloud sync alert: $postRes"), backgroundColor: Colors.orange.shade900),
                                );
                              }
                            },
                      child: const Text("Dispatch Indent to Carrier", style: TextStyle(fontWeight: FontWeight.bold)),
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

  Widget _buildGateLRsList() {
    final curClient = _activeClient;
    final visibleLRs = _lrs.where((lr) {
      if (lr.isPrinted || lr.status.trim().toLowerCase() == "printed & dispatched") return false;
      if (curClient != null && lr.consignorName.trim().toLowerCase() != curClient.name.trim().toLowerCase()) return false;
      return true;
    }).toList();

    if (visibleLRs.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text("No LRs generated for this plant yet.", style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.grey)),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: visibleLRs.length,
      itemBuilder: (context, index) {
        final lr = visibleLRs[index];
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
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: hasPod ? Colors.green.shade100 : Colors.amber.shade100,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            hasPod ? "POD PDF (${lr.podPageCount}p)" : "POD Pending",
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10, color: hasPod ? Colors.green.shade900 : Colors.brown.shade900),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(border: Border.all(color: Colors.black), borderRadius: BorderRadius.circular(4)),
                          child: const Text("TO BE BILLED", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10)),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text("Carrier: ${_carrierName(lr.transporterId)} • Vehicle: ${lr.lorryNo} (${lr.tonnage})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                Text("Destination: ${lr.toCity} • Consignee: ${lr.consigneeName}"),
                Text("Cargo: ${lr.pkgs} ${lr.packingType} (${lr.goodsDescription}) • Charged: ${lr.chargedTonnage}"),
                if (lr.clientInvoiceNo.isNotEmpty || lr.exciseTpNo.isNotEmpty)
                  Text("Invoice: ${lr.clientInvoiceNo} • TP/EWB: ${lr.exciseTpNo.isNotEmpty ? lr.exciseTpNo : lr.ewayBillNo}"),
                Text("Driver: ${lr.driverName} (${lr.driverPhone})"),
                const Divider(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.print, size: 16),
                        label: const Text("View / Print LR", style: TextStyle(fontSize: 12)),
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white),
                        onPressed: () => _showMonochromeLRDialog(lr),
                      ),
                    ),
                    if (hasPod) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.picture_as_pdf, size: 16),
                          label: Text("View POD (${lr.podPdfSizeKb} KB)", style: const TextStyle(fontSize: 12)),
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade800, foregroundColor: Colors.white),
                          onPressed: () => _openPodViewer(lr),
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
              _lrs.removeWhere((item) => item.lrNo == lr.lrNo);
            });
            CloudSyncService.markLRAsPrinted(lr.lrNo);
          },
        ),
      ),
    );
  }

  DateTime? _parseFlexTimestamp(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final iso = DateTime.tryParse(s);
    if (iso != null) return iso;
    try {
      final parts = s.split(' ');
      final dParts = parts[0].split(RegExp(r'[-/]'));
      if (dParts.length == 3) {
        int day, month, year;
        if (dParts[0].length == 4) {
          year = int.parse(dParts[0]);
          month = int.parse(dParts[1]);
          day = int.parse(dParts[2]);
        } else {
          day = int.parse(dParts[0]);
          month = int.parse(dParts[1]);
          year = int.parse(dParts[2]);
          if (year < 100) year += 2000;
        }
        int hh = 0, mm = 0, ss = 0;
        if (parts.length > 1) {
          final tParts = parts[1].split(':');
          if (tParts.isNotEmpty) hh = int.tryParse(tParts[0]) ?? 0;
          if (tParts.length > 1) mm = int.tryParse(tParts[1]) ?? 0;
          if (tParts.length > 2) ss = int.tryParse(tParts[2]) ?? 0;
        }
        return DateTime(year, month, day, hh, mm, ss);
      }
    } catch (_) {}
    return null;
  }

  Widget _buildClientSLAMisTab() {
    final curClient = _activeClient;
    final clientIndents = _indents.where((ind) {
      if (curClient != null && ind.clientName.trim().toLowerCase() != curClient.name.trim().toLowerCase()) return false;
      return true;
    }).toList();

    int within24 = 0;
    int within48 = 0;
    int over48 = 0;
    int deletedCount = 0;
    int evaluatedCount = 0;

    for (var ind in clientIndents) {
      if (ind.status == "Deleted") {
        deletedCount++;
        continue;
      }
      final createdDt = _parseFlexTimestamp(ind.createdTimestamp.isNotEmpty ? ind.createdTimestamp : ind.date);
      final acceptedDt = _parseFlexTimestamp(ind.acceptedTimestamp);
      if (createdDt != null) {
        evaluatedCount++;
        final refEnd = acceptedDt ?? DateTime.now();
        final hrs = refEnd.difference(createdDt).inMinutes / 60.0;
        if (acceptedDt != null && hrs <= 24.0) {
          within24++;
        } else if (acceptedDt != null && hrs <= 48.0) {
          within48++;
        } else if (hrs > 48.0) {
          over48++;
        } else if (acceptedDt == null && hrs <= 24.0) {
          within24++;
        } else {
          within48++;
        }
      }
    }

    final int denom = evaluatedCount > 0 ? evaluatedCount : 1;
    final double pct24 = evaluatedCount > 0 ? (within24 * 100.0 / denom) : 0.0;
    final double pct48 = evaluatedCount > 0 ? (within48 * 100.0 / denom) : 0.0;
    final double pctOver48 = evaluatedCount > 0 ? (over48 * 100.0 / denom) : 0.0;

    Widget buildBar(String label, int count, double pct, Color color) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                Text("$count Indents (${pct.toStringAsFixed(1)}%)", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color)),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: (pct / 100.0).clamp(0.0, 1.0),
                minHeight: 10,
                backgroundColor: Colors.grey.shade200,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _refreshFromCloud,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            elevation: 2,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.speed, color: Colors.indigo),
                      SizedBox(width: 8),
                      Text("Multi-Carrier SLA Fulfillment Scorecard", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.indigo)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Total Indents: ${clientIndents.length}  •  Evaluated: $evaluatedCount  •  Deleted/Cancelled: $deletedCount",
                    style: const TextStyle(fontSize: 11, color: Colors.blueGrey, fontWeight: FontWeight.bold),
                  ),
                  const Divider(height: 18),
                  buildBar("Fulfilled Within 24 Hours", within24, pct24, Colors.green.shade700),
                  buildBar("Fulfilled in 24 – 48 Hours", within48, pct48, Colors.amber.shade800),
                  buildBar("Delayed > 48 Hours", over48, pctOver48, Colors.red.shade700),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text("Indent Audit & Lifecycle Trail", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.indigo)),
          const SizedBox(height: 6),
          ...clientIndents.map((ind) {
            final createdDt = _parseFlexTimestamp(ind.createdTimestamp.isNotEmpty ? ind.createdTimestamp : ind.date);
            final acceptedDt = _parseFlexTimestamp(ind.acceptedTimestamp);
            String turnaroundText = "Awaiting Truck";
            Color badgeColor = Colors.orange.shade100;
            Color badgeText = Colors.orange.shade900;

            if (ind.status == "Deleted") {
              turnaroundText = "DELETED";
              badgeColor = Colors.red.shade100;
              badgeText = Colors.red.shade900;
            } else if (createdDt != null && acceptedDt != null) {
              final hrs = acceptedDt.difference(createdDt).inMinutes / 60.0;
              turnaroundText = "${hrs.toStringAsFixed(1)} hrs";
              if (hrs <= 24) {
                badgeColor = Colors.green.shade100;
                badgeText = Colors.green.shade900;
              } else if (hrs <= 48) {
                badgeColor = Colors.amber.shade100;
                badgeText = Colors.brown.shade900;
              } else {
                badgeColor = Colors.red.shade100;
                badgeText = Colors.red.shade900;
              }
            }

            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            "${ind.indentNo} (${_carrierName(ind.transporterId)}) • ${ind.destination} (${ind.requiredTonnage})",
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: badgeColor, borderRadius: BorderRadius.circular(6)),
                          child: Text(turnaroundText, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: badgeText)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text("Created: ${ind.createdTimestamp.isNotEmpty ? ind.createdTimestamp : ind.date}", style: const TextStyle(fontSize: 11)),
                    if (ind.acceptedTimestamp.isNotEmpty)
                      Text("Truck Assigned: ${ind.acceptedTimestamp} (${ind.assignedTruckNo})", style: TextStyle(fontSize: 11, color: Colors.green.shade800, fontWeight: FontWeight.bold)),
                    if (ind.gateInTimestamp.isNotEmpty)
                      Text("Gate-In Marked: ${ind.gateInTimestamp}", style: TextStyle(fontSize: 11, color: Colors.indigo.shade800, fontWeight: FontWeight.bold)),
                    if (ind.status == "Deleted" && ind.deletedTimestamp.isNotEmpty)
                      Text("Deleted: ${ind.deletedTimestamp} • ${ind.deletionNote}", style: TextStyle(fontSize: 11, color: Colors.red.shade800, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            );
          }).toList(),
        ],
      ),
    );
  }
}
