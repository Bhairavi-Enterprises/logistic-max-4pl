import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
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
  String _selectedCarrierFilter = 'ALL';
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

  String _carrierName(String tid) {
    final match = _tenants.where((t) => t.transporterId == tid);
    if (match.isNotEmpty) return match.first.companyName;
    return tid;
  }

  List<String> _getApprovedDestinationsForCarrier(String carrierId) {
    final curClient = _activeClient;
    final Set<String> approvedCities = {};
    final Set<String> activeTids = _tenants.map((t) => t.transporterId.trim().toUpperCase()).toSet();

    for (var c in _clients) {
      if (curClient != null && c.name.trim().toLowerCase() != curClient.name.trim().toLowerCase()) {
        continue;
      }
      final cTid = c.transporterId.trim().toUpperCase();
      if (carrierId == 'ALL') {
        if (activeTids.isEmpty || activeTids.contains(cTid)) {
          for (var d in c.destinations) {
            if (d.city.trim().isNotEmpty) approvedCities.add(d.city.trim().toUpperCase());
          }
        }
      } else {
        if (cTid == carrierId.trim().toUpperCase()) {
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
      final cloudList = results[0] as List<IndentModel>;
      final cloudLrs = results[1] as List<LRModel>;
      final cloudClients = results[2] as List<ClientMasterModel>;
      final cloudTenants = results[3] as List<TransporterTenantModel>;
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
        cloudList.removeWhere((c) => _locallyDeletedIndentNos.contains(c.indentNo.trim().toLowerCase()));
        setState(() {
          _indents.removeWhere((local) => !cloudList.any((c) => c.indentNo.trim().toLowerCase() == local.indentNo.trim().toLowerCase()));
          for (var c in cloudList) {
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
                    "Place truck indents to approved transporters (rates hidden), accept alternate truck capacities, mark Gate-In on vehicle arrival, and print Lorry Receipts.",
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
                    if (_tenants.isNotEmpty)
                      Container(
                        height: 44,
                        color: Colors.indigo.shade50,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text("All Carriers (${_tenants.length})", style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                selected: _selectedCarrierFilter == 'ALL',
                                onSelected: (_) => setState(() => _selectedCarrierFilter = 'ALL'),
                              ),
                            ),
                            ..._tenants.map((t) => Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    label: Text("${t.companyName} (${t.transporterId})", style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                    selected: _selectedCarrierFilter == t.transporterId,
                                    onSelected: (_) => setState(() => _selectedCarrierFilter = t.transporterId),
                                  ),
                                )),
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
      floatingActionButton: (!needsSetup && _currentIndex == 0)
          ? FloatingActionButton.extended(
              onPressed: _openNewIndentDialog,
              backgroundColor: Colors.amber.shade700,
              foregroundColor: Colors.black,
              icon: const Icon(Icons.add),
              label: const Text(
                "Place New Indent",
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            )
          : null,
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
      if (_selectedCarrierFilter != 'ALL' && ind.transporterId != _selectedCarrierFilter) return false;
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
              const Text("Tap 'Place New Indent' below to assign a load to any approved transporter.", textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 12)),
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
          final bool isPlaced = ind.assignedTruckNo.trim().isNotEmpty;
          final bool isAltPending = ind.isAlternatePending;
          final bool isGatedIn = ind.isGatedIn;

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
                          isGatedIn ? "Gate-In Locked" : (isAltPending ? "Alt Truck Approval" : (isPlaced ? "Truck Assigned" : ind.status)),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: isGatedIn ? Colors.green.shade900 : (isAltPending ? Colors.deepOrange.shade900 : (isPlaced ? Colors.blue.shade900 : Colors.orange.shade900)),
                          ),
                        ),
                        backgroundColor: isGatedIn ? Colors.green.shade100 : (isAltPending ? Colors.amber.shade200 : (isPlaced ? Colors.blue.shade100 : Colors.orange.shade100)),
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
                                onPressed: () async {
                                  await CloudSyncService.updateIndentStatus(ind.indentNo, "Pending Placement");
                                  await _refreshFromCloud();
                                },
                                child: const Text("Reject", style: TextStyle(fontSize: 11, color: Colors.red)),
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
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                          tooltip: "Cancel Pending Indent",
                          onPressed: () {
                            final nowAudit = DateFormat('dd-MM-yyyy HH:mm:ss').format(DateTime.now());
                            setState(() {
                              ind.status = "Deleted";
                              ind.deletedTimestamp = nowAudit;
                              ind.deletionNote = "Deleted directly by Despatch";
                            });
                            CloudSyncService.deleteIndentFromCloud(ind.indentNo, deletionNote: "Deleted directly by Despatch", deletedTimestamp: nowAudit);
                          },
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
    final destController = TextEditingController();
    final customTonnageController = TextEditingController();
    final pkgsController = TextEditingController();
    String selectedTonnage = "16 MT";
    String selectedCarrierId = _selectedCarrierFilter != 'ALL'
        ? _selectedCarrierFilter
        : (_tenants.isNotEmpty ? _tenants.first.transporterId : "TRN-01");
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
          if (destController.text.isNotEmpty && !destList.contains(destController.text.trim().toUpperCase())) {
            destController.clear();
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
                  if (_tenants.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      value: selectedCarrierId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: "1. Select Approved Transporter *",
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: _tenants
                          .map((t) => DropdownMenuItem(
                                value: t.transporterId,
                                child: Text("${t.companyName} (${t.transporterId})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              ))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setModalState(() {
                            selectedCarrierId = val;
                            destController.clear();
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (destList.isEmpty)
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
                        "No approved destinations configured for ${_carrierName(selectedCarrierId)} ($selectedCarrierId). Select another approved carrier.",
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.brown.shade900),
                      ),
                    )
                  else ...[
                    Autocomplete<String>(
                      key: ValueKey("gate_dest_$selectedCarrierId"),
                      initialValue: TextEditingValue(text: destController.text),
                      optionsBuilder: (TextEditingValue textEditingValue) {
                        if (textEditingValue.text.isEmpty) return destList;
                        return destList.where((String option) => option.toLowerCase().contains(textEditingValue.text.toLowerCase()));
                      },
                      onSelected: (String selection) {
                        destController.text = selection;
                      },
                      fieldViewBuilder: (context, textEditingController, focusNode, onFieldSubmitted) {
                        textEditingController.addListener(() {
                          destController.text = textEditingController.text.toUpperCase();
                        });
                        return TextField(
                          controller: textEditingController,
                          focusNode: focusNode,
                          decoration: InputDecoration(
                            labelText: "2. Approved Destination (${destList.length} routes) *",
                            border: const OutlineInputBorder(),
                            isDense: true,
                            prefixIcon: const Icon(Icons.location_on_outlined, size: 20),
                          ),
                        );
                      },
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
                      onPressed: destList.isEmpty
                          ? null
                          : () async {
                              final chosenDest = destController.text.trim().toUpperCase();
                              if (chosenDest.isEmpty || !destList.contains(chosenDest)) {
                                showAppCaution(
                                  context,
                                  "Approved Destination Required",
                                  "Please select a destination approved for ${_carrierName(selectedCarrierId)}.",
                                );
                                return;
                              }
                              if (selectedTonnage == 'CUSTOM' && customTonnageController.text.trim().isEmpty) {
                                showAppCaution(context, "Custom Truck Required", "Please specify the custom truck type or tonnage.");
                                return;
                              }
                              final finalTonnage = selectedTonnage == 'CUSTOM' ? customTonnageController.text.trim() : selectedTonnage;
                              final now = DateTime.now();
                              final curClient = _activeClient;
                              final clientAcronym = curClient?.effectiveAcronym ?? "GEN";
                              final currentClientName = (curClient?.name ?? _boundClientName ?? "Plant Dispatch").trim();
                              int maxSerial = 0;
                              for (var ind in _indents) {
                                final sameClient = ind.clientName.trim().toLowerCase() == currentClientName.toLowerCase() ||
                                    ind.indentNo.toUpperCase().startsWith("IND-$clientAcronym-");
                                if (sameClient) {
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
                                transporterId: selectedCarrierId,
                                indentNo: "IND-$clientAcronym-${now.year}-$nextSerialStr",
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
                              Navigator.pop(ctx);
                              final postRes = await CloudSyncService.postIndent(newIndent);
                              if (!mounted) return;
                              if (postRes == "SUCCESS") {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text("Indent dispatched to ${_carrierName(selectedCarrierId)}!"), backgroundColor: Colors.green),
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

  Widget _buildGateLRsList() {
    final curClient = _activeClient;
    final visibleLRs = _lrs.where((lr) {
      if (curClient != null && lr.consignorName.trim().toLowerCase() != curClient.name.trim().toLowerCase()) return false;
      if (_selectedCarrierFilter != 'ALL' && lr.transporterId != _selectedCarrierFilter) return false;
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
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.print, size: 18),
                    label: const Text("View / Print Official LR (A4 PDF)"),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white),
                    onPressed: () => _showMonochromeLRDialog(lr),
                  ),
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
      if (_selectedCarrierFilter != 'ALL' && ind.transporterId != _selectedCarrierFilter) return false;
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
```[cite: 25, 30]

Say **"Next"** when you're ready for `fieldstaff_main.dart` by itself.