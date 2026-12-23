import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'models.dart';

const String supabaseUrl = "https://siddqdihboetrcispccx.supabase.co";
const String supabaseAnonKey = "sb_publishable_R4RdBoguG1Wj1An8pfCjqw_jcsBJxYt";

class CloudSyncService {
  static String get cleanRootUrl {
    return supabaseUrl
        .trim()
        .replaceAll(RegExp(r'/rest/v1/?$', caseSensitive: false), '')
        .replaceAll(RegExp(r'/+$'), '');
  }

  static String get baseUrl => "$cleanRootUrl/rest/v1";

  static Map<String, String> get _headers => {
        "apikey": supabaseAnonKey.trim(),
        if (supabaseAnonKey.trim().startsWith("eyJ"))
          "Authorization": "Bearer ${supabaseAnonKey.trim()}",
        "Content-Type": "application/json",
        "Prefer": "resolution=merge-duplicates,return=representation",
      };

  static TransporterTenantModel? _activeTenant;
  static TransporterTenantModel? get activeTenant => _activeTenant;
  static String get activeTransporterId => _activeTenant?.transporterId ?? 'TRN-01';

  static File _getTenantSessionFile() {
    return File('${_getAppFilesDir().path}/logistic_max_active_tenant.json');
  }

  static Future<TransporterTenantModel?> loadActiveTenant() async {
    if (_activeTenant != null) return _activeTenant;
    try {
      final f = _getTenantSessionFile();
      if (await f.exists()) {
        final decoded = jsonDecode(await f.readAsString());
        if (decoded is Map) {
          _activeTenant = TransporterTenantModel.fromMap(Map<String, dynamic>.from(decoded));
          return _activeTenant;
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<void> saveActiveTenant(TransporterTenantModel? tenant) async {
    _activeTenant = tenant;
    _cachedIndents.clear();
    _cachedLRs.clear();
    _cachedMemos.clear();
    _cachedSheets.clear();
    _cachedBrokers.clear();
    _cachedClients.clear();
    clientTransportersByClientName.clear();
    _cachedInvoices.clear();
    _cachedOwners.clear();
    try {
      final f = _getTenantSessionFile();
      if (tenant == null) {
        if (await f.exists()) await f.delete();
      } else {
        await f.writeAsString(jsonEncode(tenant.toMap()), flush: true);
      }
    } catch (_) {}
  }

  static Future<List<TransporterTenantModel>> fetchActiveTenants() async {
    final url = Uri.parse("$baseUrl/transporter_tenants?is_active=eq.true&select=*&order=transporter_id");
    try {
      final resp = await http.get(url, headers: _headers).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final rows = jsonDecode(resp.body) as List<dynamic>;
        return rows.map((r) => TransporterTenantModel.fromMap(Map<String, dynamic>.from(r as Map))).toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<String> authenticateTenant(String transporterId, String pin) async {
    final tid = transporterId.trim().toUpperCase();
    final url = Uri.parse("$baseUrl/transporter_tenants?transporter_id=eq.${Uri.encodeComponent(tid)}&select=*");
    try {
      final resp = await http.get(url, headers: _headers).timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        return "Cloud Error (HTTP ${resp.statusCode})";
      }
      final rows = jsonDecode(resp.body) as List<dynamic>;
      if (rows.isEmpty) {
        return "Tenant ID '$tid' not found in 4PL Control Tower.";
      }
      final tenant = TransporterTenantModel.fromMap(Map<String, dynamic>.from(rows.first as Map));
      if (tenant.accessPin.trim() != pin.trim()) {
        return "Invalid Access PIN for $tid.";
      }
      if (!tenant.isActive) {
        return "ACCESS SUSPENDED: Tenant $tid (${tenant.companyName}) is paused by the 4PL Super Admin Kill-Switch.";
      }
      await saveActiveTenant(tenant);
      return "SUCCESS";
    } catch (e) {
      return "Network Error: $e";
    }
  }

  static Future<bool> verifyTenantKillSwitch() async {
    if (_activeTenant == null) return false;
    final tid = _activeTenant!.transporterId;
    final url = Uri.parse("$baseUrl/transporter_tenants?transporter_id=eq.${Uri.encodeComponent(tid)}&select=is_active");
    try {
      final resp = await http.get(url, headers: _headers).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final rows = jsonDecode(resp.body) as List<dynamic>;
        if (rows.isNotEmpty) {
          final active = (rows.first as Map)['is_active'] != false;
          if (!active) {
            await saveActiveTenant(null);
            return false;
          }
        }
      }
    } catch (_) {}
    return true;
  }

  static double _parseDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val) ?? 0.0;
    return 0.0;
  }

  static int _parseInt(dynamic val) {
    if (val == null) return 0;
    if (val is num) return val.toInt();
    if (val is String) return int.tryParse(val) ?? double.tryParse(val)?.toInt() ?? 0;
    return 0;
  }

  static String _parseString(dynamic val, [String fallback = '']) {
    if (val == null) return fallback;
    if (val is String) return val;
    if (val is num || val is bool) return val.toString();
    return fallback;
  }

  static final List<IndentModel> _cachedIndents = [];
  static final List<LRModel> _cachedLRs = [];
  static final List<FreightMemoModel> _cachedMemos = [];
  static final List<BalanceSheetModel> _cachedSheets = [];
  static final List<BrokerMasterModel> _cachedBrokers = [];
  static final List<ClientMasterModel> _cachedClients = [];
  static final Map<String, List<Map<String, dynamic>>> clientTransportersByClientName = {};
  static final List<ClientFreightInvoiceModel> _cachedInvoices = [];
  static final List<TransporterOwnerProfileModel> _cachedOwners = [];
  static String? _boundClientName;

  static File _getBindingFile() {
    try {
      final appDir = Directory.systemTemp.parent;
      final filesDir = Directory('${appDir.path}/files');
      if (!filesDir.existsSync()) {
        filesDir.createSync(recursive: true);
      }
      return File('${filesDir.path}/despatch_bound_client.txt');
    } catch (_) {
      return File('${Directory.systemTemp.path}/despatch_bound_client.txt');
    }
  }

  static Future<String?> loadBoundClientName() async {
    if (_boundClientName != null && _boundClientName!.trim().isNotEmpty) {
      return _boundClientName;
    }
    try {
      final f = _getBindingFile();
      if (await f.exists()) {
        final txt = (await f.readAsString()).trim();
        if (txt.isNotEmpty) {
          _boundClientName = txt;
          return txt;
        }
      }
    } catch (_) {}
    return _boundClientName;
  }

  static Future<void> saveBoundClientName(String? val) async {
    _boundClientName = val;
    try {
      final f = _getBindingFile();
      if (val == null || val.trim().isEmpty) {
        if (await f.exists()) await f.delete();
      } else {
        await f.writeAsString(val.trim(), flush: true);
      }
    } catch (_) {}
  }

  static String? get boundClientName => _boundClientName;
  static set boundClientName(String? val) {
    saveBoundClientName(val);
  }

  static bool _isFlushingQueue = false;
  static int pendingOfflineCount = 0;

  static Directory _getAppFilesDir() {
    try {
      final appDir = Directory.systemTemp.parent;
      final filesDir = Directory('${appDir.path}/files');
      if (!filesDir.existsSync()) {
        filesDir.createSync(recursive: true);
      }
      return filesDir;
    } catch (_) {
      return Directory.systemTemp;
    }
  }

  static File _getOfflineQueueFile() => File('${_getAppFilesDir().path}/supabase_offline_sync_queue.json');
  static File _getOfflineMastersFile() => File('${_getAppFilesDir().path}/supabase_offline_masters_cache.json');

  static bool _isNetworkException(Object e) {
    final s = e.toString().toLowerCase();
    return e is SocketException ||
        s.contains('socketexception') ||
        s.contains('failed host lookup') ||
        s.contains('network is unreachable') ||
        s.contains('connection refused') ||
        s.contains('connection reset') ||
        s.contains('timed out') ||
        s.contains('clientexception');
  }

  static Future<List<dynamic>> _readQueue() async {
    try {
      final f = _getOfflineQueueFile();
      if (await f.exists()) {
        final raw = await f.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final list = decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          pendingOfflineCount = list.length;
          return list;
        }
      }
    } catch (_) {}
    pendingOfflineCount = 0;
    return [];
  }

  static Future<void> _writeQueue(List<dynamic> list) async {
    pendingOfflineCount = list.length;
    try {
      final f = _getOfflineQueueFile();
      await f.writeAsString(jsonEncode(list), flush: true);
    } catch (_) {}
  }

  static Future<void> enqueueOfflineOp({
    required String method,
    required String url,
    String? body,
    required String label,
  }) async {
    final q = await _readQueue();
    q.add({
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'method': method,
      'url': url,
      'body': body,
      'label': label,
      'queuedAt': DateTime.now().toIso8601String(),
    });
    await _writeQueue(q);
  }

  static Future<int> flushOfflineQueue() async {
    if (_isFlushingQueue) return 0;
    _isFlushingQueue = true;
    int syncedCount = 0;
    try {
      final q = await _readQueue();
      if (q.isEmpty) return 0;
      var remaining = [];
      bool networkStillDown = false;
      for (final op in q) {
        if (networkStillDown) {
          remaining.add(op);
          continue;
        }
        try {
          final uri = Uri.parse(op['url'] as String);
          final method = (op['method'] as String).toUpperCase();
          final body = op['body'] as String?;
          http.Response resp;
          if (method == 'POST') {
            resp = await http.post(uri, headers: _headers, body: body).timeout(const Duration(seconds: 12));
          } else if (method == 'PATCH') {
            resp = await http.patch(uri, headers: _headers, body: body).timeout(const Duration(seconds: 12));
          } else if (method == 'DELETE') {
            resp = await http.delete(uri, headers: _headers).timeout(const Duration(seconds: 12));
          } else {
            continue;
          }
          if ((resp.statusCode >= 200 && resp.statusCode < 300) || resp.statusCode == 404) {
            syncedCount++;
          } else {
            remaining.add(op);
          }
        } catch (e) {
          if (_isNetworkException(e)) {
            networkStillDown = true;
          }
          remaining.add(op);
        }
      }
      await _writeQueue(remaining);
    } finally {
      _isFlushingQueue = false;
    }
    return syncedCount;
  }

  static Future<void> _saveLocalSnapshot(String key, String rawJsonBody) async {
    try {
      final f = _getOfflineMastersFile();
      Map<String, dynamic> snap = {};
      if (await f.exists()) {
        final existing = jsonDecode(await f.readAsString());
        if (existing is Map) snap = Map<String, dynamic>.from(existing);
      }
      snap[key] = rawJsonBody;
      await f.writeAsString(jsonEncode(snap), flush: true);
    } catch (_) {}
  }

  static Future<String?> _loadLocalSnapshot(String key) async {
    try {
      final f = _getOfflineMastersFile();
      if (await f.exists()) {
        final existing = jsonDecode(await f.readAsString());
        if (existing is Map && existing[key] is String) {
          return existing[key] as String;
        }
      }
    } catch (_) {}
    return null;
  }

  static String _sanitizeDocId(String str) {
    final slug = str.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_');
    return "${activeTransporterId}_$slug";
  }

  static Future<String> postIndent(IndentModel indent) async {
    final tid = indent.transporterId.isNotEmpty ? indent.transporterId : activeTransporterId;
    indent.transporterId = tid;
    _cachedIndents.removeWhere((i) => i.indentNo.trim().toLowerCase() == indent.indentNo.trim().toLowerCase());
    _cachedIndents.insert(0, indent);
    final url = Uri.parse("$baseUrl/indents?on_conflict=indent_no");
    final body = jsonEncode({
      "indent_no": indent.indentNo,
      "transporter_id": tid,
      "date": indent.date,
      "placement_date": indent.placementDate,
      "created_timestamp": indent.createdTimestamp,
      "accepted_timestamp": indent.acceptedTimestamp,
      "gate_in_timestamp": indent.gateInTimestamp,
      "deleted_timestamp": indent.deletedTimestamp,
      "deletion_note": indent.deletionNote,
      "client_name": indent.clientName,
      "destination": indent.destination,
      "required_tonnage": indent.requiredTonnage,
      "pkgs": indent.pkgs,
      "weight": indent.weight,
      "status": indent.status,
      "assigned_truck_no": indent.assignedTruckNo,
      "assigned_tonnage": indent.assignedTonnage,
      "alternate_approved": indent.alternateApproved,
      "assigned_driver_name": indent.assignedDriverName,
      "assigned_driver_phone": indent.assignedDriverPhone,
      "broker_name": indent.brokerName,
      "hire_charge": indent.hireCharge,
      "updated_at": DateTime.now().millisecondsSinceEpoch,
    });
    try {
      final resp = await http.post(url, headers: _headers, body: body).timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      if (_isNetworkException(e)) {
        await enqueueOfflineOp(method: 'POST', url: url.toString(), body: body, label: 'Indent ${indent.indentNo}');
        return "QUEUED_OFFLINE";
      }
      return "Connection Error: $e";
    }
  }

  static Future<List<IndentModel>> fetchIndents({bool allTenantsForClientGate = false}) async {
    final filter = allTenantsForClientGate
        ? "select=*&limit=1000"
        : "select=*&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}&limit=1000";
    final url = Uri.parse("$baseUrl/indents?$filter");
    try {
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final rows = jsonDecode(response.body) as List<dynamic>;
        final list = rows.map((r) {
          final m = r as Map<String, dynamic>;
          return IndentModel(
            transporterId: _parseString(m['transporter_id'], 'TRN-01'),
            indentNo: _parseString(m['indent_no']),
            date: _parseString(m['date']),
            placementDate: _parseString(m['placement_date'], _parseString(m['date'])),
            createdTimestamp: _parseString(m['created_timestamp']),
            acceptedTimestamp: _parseString(m['accepted_timestamp']),
            gateInTimestamp: _parseString(m['gate_in_timestamp']),
            deletedTimestamp: _parseString(m['deleted_timestamp']),
            deletionNote: _parseString(m['deletion_note']),
            clientName: _parseString(m['client_name']),
            destination: _parseString(m['destination']),
            requiredTonnage: _parseString(m['required_tonnage'], '16 MT'),
            pkgs: _parseString(m['pkgs']),
            weight: _parseString(m['weight']),
            status: _parseString(m['status'], 'Pending Placement'),
            assignedTruckNo: _parseString(m['assigned_truck_no']),
            assignedTonnage: _parseString(m['assigned_tonnage']),
            alternateApproved: m['alternate_approved'] != false,
            assignedDriverName: _parseString(m['assigned_driver_name']),
            assignedDriverPhone: _parseString(m['assigned_driver_phone']),
            brokerName: _parseString(m['broker_name']),
            hireCharge: _parseDouble(m['hire_charge']) == 0.0 ? 17000.0 : _parseDouble(m['hire_charge']),
          );
        }).toList();
        _cachedIndents.clear();
        _cachedIndents.addAll(list);
        return list;
      }
    } catch (_) {}
    return List<IndentModel>.from(_cachedIndents);
  }

  static Future<String> assignTruckInCloud({
    required String indentNo,
    required String truckNo,
    required String driverName,
    required String driverPhone,
    required String tonnage,
    String requiredTonnage = '',
    String brokerName = '',
    double hireCharge = 17000.0,
  }) async {
    final encodedNo = Uri.encodeComponent(indentNo);
    final url = Uri.parse("$baseUrl/indents?indent_no=eq.$encodedNo&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}");
    final bool isAlt = requiredTonnage.isNotEmpty && tonnage.trim().toLowerCase() != requiredTonnage.trim().toLowerCase();
    final body = jsonEncode({
      "status": isAlt ? "Alternate Pending Approval" : "Fulfilled",
      "assigned_truck_no": truckNo,
      "assigned_driver_name": driverName,
      "assigned_driver_phone": driverPhone,
      "assigned_tonnage": tonnage,
      "alternate_approved": !isAlt,
      "broker_name": brokerName,
      "hire_charge": hireCharge.toDouble(),
      "accepted_timestamp": DateTime.now().toIso8601String(),
      "updated_at": DateTime.now().millisecondsSinceEpoch,
    });
    try {
      final resp = await http.patch(url, headers: _headers, body: body).timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      if (_isNetworkException(e)) {
        await enqueueOfflineOp(method: 'PATCH', url: url.toString(), body: body, label: 'Truck Assignment ($indentNo)');
        return "QUEUED_OFFLINE";
      }
      return "Connection Error: $e";
    }
  }

  static Future<void> markGateInInCloud(String indentNo) async {
    final url = Uri.parse("$baseUrl/indents?indent_no=eq.${Uri.encodeComponent(indentNo)}");
    try {
      await http.patch(url, headers: _headers, body: jsonEncode({
        "gate_in_timestamp": DateTime.now().toIso8601String(),
        "status": "Gate-In",
        "updated_at": DateTime.now().millisecondsSinceEpoch,
      }));
    } catch (_) {}
  }

  static Future<void> approveAlternateTruckInCloud(String indentNo, String approvedTonnage) async {
    final url = Uri.parse("$baseUrl/indents?indent_no=eq.${Uri.encodeComponent(indentNo)}");
    try {
      await http.patch(url, headers: _headers, body: jsonEncode({
        "required_tonnage": approvedTonnage,
        "alternate_approved": true,
        "status": "Fulfilled",
        "updated_at": DateTime.now().millisecondsSinceEpoch,
      }));
    } catch (_) {}
  }

  static Future<void> updateIndentStatus(String indentNo, String newStatus) async {
    final url = Uri.parse("$baseUrl/indents?indent_no=eq.${Uri.encodeComponent(indentNo)}");
    try {
      await http.patch(url, headers: _headers, body: jsonEncode({
        "status": newStatus,
        "updated_at": DateTime.now().millisecondsSinceEpoch,
      }));
    } catch (_) {}
  }

  static Future<void> updateIndentStatusWithNote(String indentNo, String newStatus, {String deletionNote = '', String deletedTimestamp = ''}) async {
    final url = Uri.parse("$baseUrl/indents?indent_no=eq.${Uri.encodeComponent(indentNo)}");
    try {
      await http.patch(url, headers: _headers, body: jsonEncode({
        "status": newStatus,
        "deletion_note": deletionNote,
        "deleted_timestamp": deletedTimestamp,
        "updated_at": DateTime.now().millisecondsSinceEpoch,
      }));
    } catch (_) {}
  }

  static Future<bool> deleteIndentFromCloud(String indentNo, {String deletionNote = 'Deleted directly by Despatch', String deletedTimestamp = ''}) async {
    final ts = deletedTimestamp.isNotEmpty ? deletedTimestamp : DateTime.now().toIso8601String();
    await updateIndentStatusWithNote(indentNo, "Deleted", deletionNote: deletionNote, deletedTimestamp: ts);
    return true;
  }

  static Future<bool> hardDeleteIndentFromCloud(String indentNo) async {
    final url = Uri.parse("$baseUrl/indents?indent_no=eq.${Uri.encodeComponent(indentNo)}");
    try {
      final resp = await http.delete(url, headers: _headers);
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<String> postLR(LRModel lr) async {
    final tid = lr.transporterId.isNotEmpty ? lr.transporterId : activeTransporterId;
    lr.transporterId = tid;
    _cachedLRs.removeWhere((l) => l.lrNo.trim().toLowerCase() == lr.lrNo.trim().toLowerCase());
    _cachedLRs.insert(0, lr);
    final url = Uri.parse("$baseUrl/lrs?on_conflict=lr_no");
    final body = jsonEncode({
      "lr_no": lr.lrNo,
      "transporter_id": tid,
      "indent_no": lr.indentNo,
      "date": lr.date,
      "lorry_no": lr.lorryNo,
      "tonnage": lr.tonnage,
      "consignor_name": lr.consignorName,
      "consignor_address": lr.consignorAddress,
      "consignor_gst": lr.consignorGst,
      "consignee_name": lr.consigneeName,
      "consignee_address": lr.consigneeAddress,
      "consignee_gst": lr.consigneeGst,
      "from_city": lr.fromCity,
      "to_city": lr.toCity,
      "pkgs": lr.pkgs,
      "packing_type": lr.packingType,
      "goods_description": lr.goodsDescription,
      "client_invoice_no": lr.clientInvoiceNo,
      "excise_tp_no": lr.exciseTpNo,
      "eway_bill_no": lr.ewayBillNo,
      "permit_valid_until": lr.permitValidUntil,
      "charged_tonnage": lr.chargedTonnage,
      "driver_name": lr.driverName,
      "driver_phone": lr.driverPhone,
      "transporter_name": lr.transporterName,
      "broker_name": lr.brokerName,
      "gst_mode": lr.gstMode,
      "status": lr.status,
      "is_printed": lr.isPrinted,
      "pod_status": lr.podStatus,
      "pod_pdf_url": lr.podPdfUrl,
      "pod_pdf_size_kb": lr.podPdfSizeKb,
      "pod_page_count": lr.podPageCount,
      "attached_doc_types": lr.attachedDocTypes,
      "pod_uploaded_at": lr.podUploadedAt,
      "updated_at": DateTime.now().millisecondsSinceEpoch,
    });
    try {
      final resp = await http.post(url, headers: _headers, body: body).timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      if (_isNetworkException(e)) {
        await enqueueOfflineOp(method: 'POST', url: url.toString(), body: body, label: 'Lorry Receipt ${lr.lrNo}');
        return "QUEUED_OFFLINE";
      }
      return "Connection Error: $e";
    }
  }

  static Future<String> uploadPodPdfBytes({
    required String lrNo,
    required Uint8List pdfBytes,
    required int pageCount,
    required String attachedDocTypes,
  }) async {
    final tid = activeTransporterId;
    final safeLr = lrNo.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final storagePath = "$tid/${safeLr}_POD_${DateTime.now().millisecondsSinceEpoch}.pdf";
    final uploadUri = Uri.parse("$cleanRootUrl/storage/v1/object/pod-lrs/$storagePath");

    try {
      final upResp = await http.post(
        uploadUri,
        headers: {
          "apikey": supabaseAnonKey.trim(),
          if (supabaseAnonKey.trim().startsWith("eyJ"))
            "Authorization": "Bearer ${supabaseAnonKey.trim()}",
          "Content-Type": "application/pdf",
          "x-upsert": "true",
        },
        body: pdfBytes,
      ).timeout(const Duration(seconds: 25));

      if (upResp.statusCode < 200 || upResp.statusCode >= 300) {
        return "Storage Upload Failed (HTTP ${upResp.statusCode}): ${upResp.body}";
      }

      final publicUrl = "$cleanRootUrl/storage/v1/object/public/pod-lrs/$storagePath";
      final sizeKb = (pdfBytes.lengthInBytes / 1024).ceil();

      final patchUri = Uri.parse("$baseUrl/lrs?lr_no=eq.${Uri.encodeComponent(lrNo)}&transporter_id=eq.${Uri.encodeComponent(tid)}");
      await http.patch(
        patchUri,
        headers: _headers,
        body: jsonEncode({
          "pod_status": "UPLOADED_CLEAN",
          "pod_pdf_url": publicUrl,
          "pod_pdf_size_kb": sizeKb,
          "pod_page_count": pageCount,
          "attached_doc_types": attachedDocTypes,
          "pod_uploaded_at": DateTime.now().toIso8601String(),
          "updated_at": DateTime.now().millisecondsSinceEpoch,
        }),
      ).timeout(const Duration(seconds: 12));

      return "SUCCESS";
    } catch (e) {
      return "POD Upload Error: $e";
    }
  }

  static Future<List<LRModel>> fetchLRs({bool allTenantsForClientGate = false}) async {
    final filter = allTenantsForClientGate
        ? "select=*&limit=1000"
        : "select=*&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}&limit=1000";
    final url = Uri.parse("$baseUrl/lrs?$filter");
    try {
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final rows = jsonDecode(response.body) as List<dynamic>;
        final list = rows.map((r) {
          final m = r as Map<String, dynamic>;
          return LRModel(
            transporterId: _parseString(m['transporter_id'], 'TRN-01'),
            lrNo: _parseString(m['lr_no']),
            indentNo: _parseString(m['indent_no']),
            date: _parseString(m['date']),
            lorryNo: _parseString(m['lorry_no']),
            tonnage: _parseString(m['tonnage'], '16 MT'),
            consignorName: _parseString(m['consignor_name']),
            consignorAddress: _parseString(m['consignor_address']),
            consignorGst: _parseString(m['consignor_gst']),
            consigneeName: _parseString(m['consignee_name']),
            consigneeAddress: _parseString(m['consignee_address']),
            consigneeGst: _parseString(m['consignee_gst']),
            fromCity: _parseString(m['from_city']),
            toCity: _parseString(m['to_city']),
            pkgs: _parseString(m['pkgs'], '0'),
            packingType: _parseString(m['packing_type'], 'Carton'),
            goodsDescription: _parseString(m['goods_description'], 'Finished Goods / IMFL (Packed in Carton)'),
            clientInvoiceNo: _parseString(m['client_invoice_no']),
            exciseTpNo: _parseString(m['excise_tp_no']),
            ewayBillNo: _parseString(m['eway_bill_no']),
            permitValidUntil: _parseString(m['permit_valid_until']),
            chargedTonnage: _parseString(m['charged_tonnage'], '16 MT'),
            driverName: _parseString(m['driver_name']),
            driverPhone: _parseString(m['driver_phone']),
            transporterName: _parseString(m['transporter_name'], 'LOGISTIC_MAX CARRIER'),
            brokerName: _parseString(m['broker_name']),
            gstMode: _parseString(m['gst_mode'], 'RCM'),
            status: _parseString(m['status'], 'Loaded & Dispatched'),
            isPrinted: m['is_printed'] == true,
            podStatus: _parseString(m['pod_status'], 'PENDING'),
            podPdfUrl: _parseString(m['pod_pdf_url']),
            podPdfSizeKb: _parseInt(m['pod_pdf_size_kb']),
            podPageCount: _parseInt(m['pod_page_count']),
            attachedDocTypes: _parseString(m['attached_doc_types']),
            podUploadedAt: _parseString(m['pod_uploaded_at']),
          );
        }).toList();
        _cachedLRs.clear();
        _cachedLRs.addAll(list);
        return list;
      }
    } catch (_) {}
    return List<LRModel>.from(_cachedLRs);
  }

  static Future<void> markLRAsPrinted(String lrNo) async {
    final url = Uri.parse("$baseUrl/lrs?lr_no=eq.${Uri.encodeComponent(lrNo)}&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}");
    try {
      await http.patch(url, headers: _headers, body: jsonEncode({
        "is_printed": true,
        "status": "Printed & Dispatched",
        "updated_at": DateTime.now().millisecondsSinceEpoch,
      }));
    } catch (_) {}
  }

  static Future<String> postFreightMemo(FreightMemoModel memo) async {
    final tid = memo.transporterId.isNotEmpty ? memo.transporterId : activeTransporterId;
    memo.transporterId = tid;
    _cachedMemos.removeWhere((m) => m.memoNo.trim().toLowerCase() == memo.memoNo.trim().toLowerCase());
    _cachedMemos.insert(0, memo);
    final url = Uri.parse("$baseUrl/freight_memos?on_conflict=memo_no");
    final body = jsonEncode({
      "memo_no": memo.memoNo,
      "transporter_id": tid,
      "lr_no": memo.lrNo,
      "indent_no": memo.indentNo,
      "date": memo.date,
      "lorry_no": memo.lorryNo,
      "tonnage": memo.tonnage,
      "broker_name": memo.brokerName,
      "broker_pan": memo.brokerPan,
      "hire_charge": memo.hireCharge,
      "advance_amount": memo.advanceAmount,
      "advance_payee_role": memo.advancePayeeRole,
      "advance_payee_name": memo.advancePayeeName,
      "advance_account_no": memo.advanceAccountNo,
      "advance_ifsc": memo.advanceIfsc,
      "actual_advance_paid": memo.actualAdvancePaid,
      "advance_utr": memo.advanceUtr,
      "advance_date": memo.advanceDate,
      "balance_amount": memo.balanceAmount,
      "balance_payee_role": memo.balancePayeeRole,
      "balance_payee_name": memo.balancePayeeName,
      "balance_account_no": memo.balanceAccountNo,
      "balance_ifsc": memo.balanceIfsc,
      "status": memo.status,
      "updated_at": DateTime.now().millisecondsSinceEpoch,
    });
    try {
      final resp = await http.post(url, headers: _headers, body: body).timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      if (_isNetworkException(e)) {
        await enqueueOfflineOp(method: 'POST', url: url.toString(), body: body, label: 'Freight Memo ${memo.memoNo}');
        return "QUEUED_OFFLINE";
      }
      return "Connection Error: $e";
    }
  }

  static Future<List<FreightMemoModel>> fetchFreightMemos() async {
    final url = Uri.parse("$baseUrl/freight_memos?select=*&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}&limit=1000");
    try {
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final rows = jsonDecode(response.body) as List<dynamic>;
        final list = rows.map((r) {
          final m = r as Map<String, dynamic>;
          return FreightMemoModel(
            transporterId: _parseString(m['transporter_id'], 'TRN-01'),
            memoNo: _parseString(m['memo_no']),
            lrNo: _parseString(m['lr_no']),
            indentNo: _parseString(m['indent_no']),
            date: _parseString(m['date']),
            lorryNo: _parseString(m['lorry_no']),
            tonnage: _parseString(m['tonnage'], '16 MT'),
            brokerName: _parseString(m['broker_name']),
            brokerPan: _parseString(m['broker_pan']),
            hireCharge: _parseDouble(m['hire_charge']),
            advanceAmount: _parseDouble(m['advance_amount']),
            advancePayeeRole: _parseString(m['advance_payee_role']),
            advancePayeeName: _parseString(m['advance_payee_name']),
            advanceAccountNo: _parseString(m['advance_account_no']),
            advanceIfsc: _parseString(m['advance_ifsc']),
            actualAdvancePaid: _parseDouble(m['actual_advance_paid']),
            advanceUtr: _parseString(m['advance_utr']),
            advanceDate: _parseString(m['advance_date']),
            balanceAmount: _parseDouble(m['balance_amount']),
            balancePayeeRole: _parseString(m['balance_payee_role']),
            balancePayeeName: _parseString(m['balance_payee_name']),
            balanceAccountNo: _parseString(m['balance_account_no']),
            balanceIfsc: _parseString(m['balance_ifsc']),
            status: _parseString(m['status'], 'Pending Accounts Advance'),
          );
        }).toList();
        _cachedMemos.clear();
        _cachedMemos.addAll(list);
        return list;
      }
    } catch (_) {}
    return List<FreightMemoModel>.from(_cachedMemos);
  }

  static Future<String> updateFreightMemo(FreightMemoModel memo) async {
    final url = Uri.parse("$baseUrl/freight_memos?memo_no=eq.${Uri.encodeComponent(memo.memoNo)}&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}");
    try {
      final resp = await http.patch(url, headers: _headers, body: jsonEncode({
        "broker_name": memo.brokerName,
        "hire_charge": memo.hireCharge,
        "advance_amount": memo.advanceAmount,
        "advance_payee_role": memo.advancePayeeRole,
        "advance_payee_name": memo.advancePayeeName,
        "balance_amount": memo.balanceAmount,
        "updated_at": DateTime.now().millisecondsSinceEpoch,
      }));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      return "Error: $e";
    }
  }

  static Future<String> disburseAdvanceAndPostMaster({
    required FreightMemoModel memo,
    required String utrNo,
    required String paymentDate,
    required MasterBookingRecord bookingRecord,
    double? actualPaidAmount,
  }) async {
    final tid = activeTransporterId;
    final double actualPaid = actualPaidAmount ?? memo.advanceAmount;
    final double newBal = (memo.hireCharge - actualPaid) > 0 ? (memo.hireCharge - actualPaid) : 0.0;
    final memoPatchUrl = Uri.parse("$baseUrl/freight_memos?memo_no=eq.${Uri.encodeComponent(memo.memoNo)}&transporter_id=eq.${Uri.encodeComponent(tid)}");
    final bookingUrl = Uri.parse("$baseUrl/master_bookings?on_conflict=cn_no");
    final bookingBody = jsonEncode({
      "cn_no": bookingRecord.cnNo,
      "transporter_id": tid,
      "date": bookingRecord.date,
      "pkgs": bookingRecord.pkgs,
      "weight": bookingRecord.weight,
      "consignor": bookingRecord.consignor,
      "consignee": bookingRecord.consignee,
      "from_city": bookingRecord.from,
      "to_city": bookingRecord.to,
      "lorry_no": bookingRecord.lorryNo,
      "rate": bookingRecord.rate,
      "labour": bookingRecord.labour,
      "detention": bookingRecord.detention,
      "total_amount": bookingRecord.totalAmount,
      "broker_hire": bookingRecord.brokerHire,
      "advance": bookingRecord.advance,
      "advance_payee_name": bookingRecord.advancePayeeName,
      "advance_payee_role": bookingRecord.advancePayeeRole,
      "advance_utr": utrNo,
      "advance_date": paymentDate,
      "tds": bookingRecord.tds,
      "balance": bookingRecord.balance,
      "balance_payee_name": bookingRecord.balancePayeeName,
      "balance_payee_role": bookingRecord.balancePayeeRole,
      "bal_paid_dt": bookingRecord.balPaidDt,
      "bill_no": bookingRecord.billNo,
      "bill_amt": bookingRecord.billAmt,
      "recd_amount": bookingRecord.recdAmount,
      "transport_name": bookingRecord.transportName,
      "pan_no": bookingRecord.panNo,
      "remarks": bookingRecord.remarks,
      "client_invoice_no": bookingRecord.clientInvoiceNo,
      "tp_no": bookingRecord.tpNo,
      "status": "Advance Paid / In Transit",
      "updated_at": DateTime.now().millisecondsSinceEpoch,
    });
    try {
      await http.patch(memoPatchUrl, headers: _headers, body: jsonEncode({
        "status": "Advance Paid",
        "advance_utr": utrNo,
        "advance_date": paymentDate,
        "actual_advance_paid": actualPaid,
        "balance_amount": newBal,
        "updated_at": DateTime.now().millisecondsSinceEpoch,
      })).timeout(const Duration(seconds: 12));

      final bResp = await http.post(bookingUrl, headers: _headers, body: bookingBody).timeout(const Duration(seconds: 12));
      if (bResp.statusCode >= 200 && bResp.statusCode < 300) return "SUCCESS";
      return "HTTP ${bResp.statusCode}: ${bResp.body}";
    } catch (e) {
      if (_isNetworkException(e)) {
        await enqueueOfflineOp(method: 'POST', url: bookingUrl.toString(), body: bookingBody, label: 'Advance Remittance (${memo.lrNo})');
        return "QUEUED_OFFLINE";
      }
      return "Disbursement Error: $e";
    }
  }

  static Future<String> settleBalanceInCloud({
    required String cnNo,
    required double balanceAmount,
    required String balPaidDt,
    required String utrNo,
    required String payRole,
    required String payeeName,
  }) async {
    final url = Uri.parse("$baseUrl/master_bookings?cn_no=eq.${Uri.encodeComponent(cnNo)}&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}");
    try {
      final resp = await http.patch(url, headers: _headers, body: jsonEncode({
        "status": "Settled",
        "bal_paid_dt": balPaidDt,
        "remarks": "Bal Paid Rs.${balanceAmount.toInt()} on $balPaidDt (Ref: $utrNo)",
        "updated_at": DateTime.now().millisecondsSinceEpoch,
      }));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      return "Connection Error: $e";
    }
  }

  static Future<List<MasterBookingRecord>> fetchMasterBookings() async {
    final url = Uri.parse("$baseUrl/master_bookings?select=*&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}&limit=1000");
    try {
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final rows = jsonDecode(response.body) as List<dynamic>;
        return rows.map((r) {
          final m = r as Map<String, dynamic>;
          return MasterBookingRecord(
            transporterId: _parseString(m['transporter_id'], 'TRN-01'),
            lrNo: _parseString(m['cn_no']),
            cnNo: _parseString(m['cn_no']),
            date: _parseString(m['date']),
            pkgs: _parseString(m['pkgs']),
            weight: _parseString(m['weight']),
            consignor: _parseString(m['consignor']),
            consignee: _parseString(m['consignee']),
            from: _parseString(m['from_city']),
            to: _parseString(m['to_city']),
            lorryNo: _parseString(m['lorry_no']),
            rate: _parseDouble(m['rate']),
            labour: _parseDouble(m['labour']),
            detention: _parseDouble(m['detention']),
            totalAmount: _parseDouble(m['total_amount']),
            brokerHire: _parseDouble(m['broker_hire']),
            advance: _parseDouble(m['advance']),
            advancePayeeName: _parseString(m['advance_payee_name']),
            advancePayeeRole: _parseString(m['advance_payee_role']),
            advanceUtr: _parseString(m['advance_utr']),
            advanceDate: _parseString(m['advance_date']),
            tds: _parseDouble(m['tds']),
            balance: _parseDouble(m['balance']),
            balancePayeeName: _parseString(m['balance_payee_name']),
            balancePayeeRole: _parseString(m['balance_payee_role']),
            balPaidDt: _parseString(m['bal_paid_dt']),
            billNo: _parseString(m['bill_no']),
            billAmt: _parseDouble(m['bill_amt']),
            recdAmount: _parseDouble(m['recd_amount']),
            transportName: _parseString(m['transport_name']),
            panNo: _parseString(m['pan_no']),
            remarks: _parseString(m['remarks']),
            clientInvoiceNo: _parseString(m['client_invoice_no']),
            tpNo: _parseString(m['tp_no']),
            podStatus: _parseString(m['pod_status'], 'PENDING'),
            podPdfUrl: _parseString(m['pod_pdf_url']),
            status: _parseString(m['status'], 'In Transit'),
          );
        }).toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<String> postBalanceSheet(BalanceSheetModel sheet) async {
    final tid = sheet.transporterId.isNotEmpty ? sheet.transporterId : activeTransporterId;
    sheet.transporterId = tid;
    _cachedSheets.removeWhere((s) => s.sheetNo.trim().toLowerCase() == sheet.sheetNo.trim().toLowerCase());
    _cachedSheets.insert(0, sheet);
    final url = Uri.parse("$baseUrl/balance_sheets?on_conflict=sheet_no");
    final body = jsonEncode({
      "sheet_no": sheet.sheetNo,
      "transporter_id": tid,
      "date": sheet.date,
      "lr_no": sheet.lrNo,
      "lorry_no": sheet.lorryNo,
      "broker_name": sheet.brokerName,
      "destination": sheet.destination,
      "reporting_date": sheet.reportingDate,
      "unloading_date": sheet.unloadingDate,
      "detention_days": sheet.detentionDays,
      "detention_charges": sheet.detentionCharges,
      "unloading_varai_charges": sheet.unloadingVaraiCharges,
      "shortage_breakage_charges": sheet.shortageBreakageCharges,
      "pending_balance_amount": sheet.pendingBalanceAmount,
      "mamul_commission": sheet.mamulCommission,
      "net_payable_to_broker": sheet.netPayableToBroker,
      "balance_beneficiary": sheet.balanceBeneficiary,
      "balance_account_no": sheet.balanceAccountNo,
      "balance_ifsc": sheet.balanceIfsc,
      "actual_balance_paid": sheet.actualBalancePaid,
      "status": sheet.status,
      "payment_utr": sheet.paymentUtr,
      "payment_date": sheet.paymentDate,
      "remarks": sheet.remarks,
      "updated_at": DateTime.now().millisecondsSinceEpoch,
    });
    try {
      final resp = await http.post(url, headers: _headers, body: body).timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      if (_isNetworkException(e)) {
        await enqueueOfflineOp(method: 'POST', url: url.toString(), body: body, label: 'Balance Sheet ${sheet.sheetNo}');
        return "QUEUED_OFFLINE";
      }
      return "Connection Error: $e";
    }
  }

  static Future<List<BalanceSheetModel>> fetchBalanceSheets({bool allTenantsForClientGate = false}) async {
    final filter = allTenantsForClientGate
        ? "select=*&limit=1000"
        : "select=*&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}&limit=1000";
    final url = Uri.parse("$baseUrl/balance_sheets?$filter");
    try {
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final rows = jsonDecode(response.body) as List<dynamic>;
        final list = rows.map((r) {
          final m = r as Map<String, dynamic>;
          return BalanceSheetModel(
            transporterId: _parseString(m['transporter_id'], 'TRN-01'),
            sheetNo: _parseString(m['sheet_no']),
            date: _parseString(m['date']),
            lrNo: _parseString(m['lr_no']),
            lorryNo: _parseString(m['lorry_no']),
            brokerName: _parseString(m['broker_name']),
            destination: _parseString(m['destination']),
            reportingDate: _parseString(m['reporting_date']),
            unloadingDate: _parseString(m['unloading_date']),
            detentionDays: _parseInt(m['detention_days']),
            detentionCharges: _parseDouble(m['detention_charges']),
            unloadingVaraiCharges: _parseDouble(m['unloading_varai_charges']),
            shortageBreakageCharges: _parseDouble(m['shortage_breakage_charges']),
            pendingBalanceAmount: _parseDouble(m['pending_balance_amount']),
            mamulCommission: _parseDouble(m['mamul_commission']) == 0.0 ? 30.0 : _parseDouble(m['mamul_commission']),
            netPayableToBroker: _parseDouble(m['net_payable_to_broker']),
            balanceBeneficiary: _parseString(m['balance_beneficiary']),
            balanceAccountNo: _parseString(m['balance_account_no']),
            balanceIfsc: _parseString(m['balance_ifsc']),
            actualBalancePaid: _parseDouble(m['actual_balance_paid']),
            status: _parseString(m['status'], 'Submitted to Accounts'),
            paymentUtr: _parseString(m['payment_utr']),
            paymentDate: _parseString(m['payment_date']),
            remarks: _parseString(m['remarks']),
          );
        }).toList();
        _cachedSheets.clear();
        _cachedSheets.addAll(list);
        return list;
      }
    } catch (_) {}
    return List<BalanceSheetModel>.from(_cachedSheets);
  }

  static Future<String> updateBalanceSheet(BalanceSheetModel sheet) async {
    final url = Uri.parse("$baseUrl/balance_sheets?sheet_no=eq.${Uri.encodeComponent(sheet.sheetNo)}&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}");
    try {
      final resp = await http.patch(url, headers: _headers, body: jsonEncode({
        "reporting_date": sheet.reportingDate,
        "unloading_date": sheet.unloadingDate,
        "detention_days": sheet.detentionDays,
        "detention_charges": sheet.detentionCharges,
        "unloading_varai_charges": sheet.unloadingVaraiCharges,
        "shortage_breakage_charges": sheet.shortageBreakageCharges,
        "pending_balance_amount": sheet.pendingBalanceAmount,
        "mamul_commission": sheet.mamulCommission,
        "net_payable_to_broker": sheet.netPayableToBroker,
        "updated_at": DateTime.now().millisecondsSinceEpoch,
      }));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      return "Error: $e";
    }
  }

  static Future<void> approveBalanceSheetInCloud(String sheetNo, String utr, String pDate, [double? actualBalancePaid]) async {
    final url = Uri.parse("$baseUrl/balance_sheets?sheet_no=eq.${Uri.encodeComponent(sheetNo)}&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}");
    try {
      await http.patch(url, headers: _headers, body: jsonEncode({
        "status": "Approved & Paid",
        "payment_utr": utr,
        "payment_date": pDate,
        "actual_balance_paid": actualBalancePaid ?? 0.0,
        "updated_at": DateTime.now().millisecondsSinceEpoch,
      }));
    } catch (_) {}
  }

  static Future<String> postClientInvoice(ClientFreightInvoiceModel inv) async {
    final tid = inv.transporterId.isNotEmpty ? inv.transporterId : activeTransporterId;
    inv.transporterId = tid;
    _cachedInvoices.removeWhere((i) => i.invoiceNo.trim().toLowerCase() == inv.invoiceNo.trim().toLowerCase());
    _cachedInvoices.insert(0, inv);
    final url = Uri.parse("$baseUrl/client_invoices?on_conflict=invoice_no");
    final itemsList = inv.items.map((it) => {
      "lrNo": it.lrNo,
      "lrDate": it.lrDate,
      "clientInvoiceRef": it.clientInvoiceRef,
      "lorryNo": it.lorryNo,
      "destination": it.destination,
      "weight": it.weight,
      "freightRate": it.freightRate,
      "labourCharges": it.labourCharges,
      "detentionDays": it.detentionDays,
      "detentionCharges": it.detentionCharges,
      "otherChargesNarration": it.otherChargesNarration,
      "otherChargesAmount": it.otherChargesAmount,
      "totalAmount": it.totalAmount,
    }).toList();

    final body = jsonEncode({
      "invoice_no": inv.invoiceNo,
      "transporter_id": tid,
      "invoice_date": inv.invoiceDate,
      "client_name": inv.clientName,
      "client_address": inv.clientAddress,
      "client_gst": inv.clientGst,
      "billing_owner_name": inv.billingOwnerName,
      "items": itemsList,
      "total_freight": inv.totalFreight,
      "total_labour": inv.totalLabour,
      "total_detention": inv.totalDetention,
      "total_others": inv.totalOthers,
      "grand_total": inv.grandTotal,
      "payment_status": inv.paymentStatus,
      "payment_received": inv.paymentReceived,
      "tds_deducted": inv.tdsDeducted,
      "payment_utr": inv.paymentUtr,
      "payment_date": inv.paymentDate,
      "remarks": inv.remarks,
      "updated_at": DateTime.now().millisecondsSinceEpoch,
    });
    try {
      final resp = await http.post(url, headers: _headers, body: body).timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      if (_isNetworkException(e)) {
        await enqueueOfflineOp(method: 'POST', url: url.toString(), body: body, label: 'Freight Tax Invoice ${inv.invoiceNo}');
        return "QUEUED_OFFLINE";
      }
      return "Connection Error: $e";
    }
  }

  static Future<List<ClientFreightInvoiceModel>> fetchClientInvoices({bool allTenantsForClientGate = false}) async {
    final filter = allTenantsForClientGate
        ? "select=*&limit=1000"
        : "select=*&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}&limit=1000";
    final url = Uri.parse("$baseUrl/client_invoices?$filter");
    try {
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final rows = jsonDecode(response.body) as List<dynamic>;
        final list = rows.map((r) {
          final m = r as Map<String, dynamic>;
          final itemsRaw = (m['items'] is List) ? (m['items'] as List<dynamic>) : <dynamic>[];
          final itemList = itemsRaw.map((rawIt) {
            final itF = rawIt as Map<String, dynamic>;
            return FreightInvoiceItemModel(
              lrNo: _parseString(itF['lrNo']),
              lrDate: _parseString(itF['lrDate']),
              clientInvoiceRef: _parseString(itF['clientInvoiceRef']),
              lorryNo: _parseString(itF['lorryNo']),
              destination: _parseString(itF['destination']),
              weight: _parseString(itF['weight'], '16 MT'),
              freightRate: _parseDouble(itF['freightRate']),
              labourCharges: _parseDouble(itF['labourCharges']),
              detentionDays: _parseInt(itF['detentionDays']),
              detentionCharges: _parseDouble(itF['detentionCharges']),
              otherChargesNarration: _parseString(itF['otherChargesNarration']),
              otherChargesAmount: _parseDouble(itF['otherChargesAmount']),
              totalAmount: _parseDouble(itF['totalAmount']),
            );
          }).toList();

          return ClientFreightInvoiceModel(
            transporterId: _parseString(m['transporter_id'], 'TRN-01'),
            invoiceNo: _parseString(m['invoice_no']),
            invoiceDate: _parseString(m['invoice_date']),
            clientName: _parseString(m['client_name']),
            clientAddress: _parseString(m['client_address']),
            clientGst: _parseString(m['client_gst']),
            billingOwnerName: _parseString(m['billing_owner_name'], 'LOGISTIC_MAX CARRIER'),
            items: itemList,
            totalFreight: _parseDouble(m['total_freight']),
            totalLabour: _parseDouble(m['total_labour']),
            totalDetention: _parseDouble(m['total_detention']),
            totalOthers: _parseDouble(m['total_others']),
            grandTotal: _parseDouble(m['grand_total']),
            paymentStatus: _parseString(m['payment_status'], 'Pending Client Remittance'),
            paymentReceived: _parseDouble(m['payment_received']),
            tdsDeducted: _parseDouble(m['tds_deducted']),
            paymentUtr: _parseString(m['payment_utr']),
            paymentDate: _parseString(m['payment_date']),
            remarks: _parseString(m['remarks']),
          );
        }).toList();

        int sNum(String code) {
          final m = RegExp(r'(\d+)\s*$').firstMatch(code.trim());
          return m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
        }
        DateTime pDt(String raw) {
          final p = raw.trim().split(RegExp(r'[/\-]'));
          if (p.length == 3) {
            int y = int.tryParse(p[2]) ?? 2026;
            if (y < 100) y += 2000;
            return DateTime(y, int.tryParse(p[1]) ?? 1, int.tryParse(p[0]) ?? 1);
          }
          return DateTime.tryParse(raw.trim()) ?? DateTime(2099, 12, 31);
        }
        for (var inv in list) {
          inv.items.sort((a, b) {
            final c = pDt(a.lrDate).compareTo(pDt(b.lrDate));
            return c != 0 ? c : sNum(a.lrNo).compareTo(sNum(b.lrNo));
          });
        }
        list.sort((a, b) {
          final c = pDt(a.invoiceDate).compareTo(pDt(b.invoiceDate));
          return c != 0 ? c : sNum(a.invoiceNo).compareTo(sNum(b.invoiceNo));
        });
        _cachedInvoices.clear();
        _cachedInvoices.addAll(list);
        return list;
      }
    } catch (_) {}
    return List<ClientFreightInvoiceModel>.from(_cachedInvoices);
  }

  static Future<String> recordClientInvoicePayment({
    required String invoiceNo,
    required double paymentReceived,
    required double tdsDeducted,
    required String paymentUtr,
    required String paymentDate,
  }) async {
    final url = Uri.parse("$baseUrl/client_invoices?invoice_no=eq.${Uri.encodeComponent(invoiceNo)}&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}");
    try {
      final resp = await http.patch(url, headers: _headers, body: jsonEncode({
        "payment_status": "Payment Received",
        "payment_received": paymentReceived,
        "tds_deducted": tdsDeducted,
        "payment_utr": paymentUtr,
        "payment_date": paymentDate,
        "updated_at": DateTime.now().millisecondsSinceEpoch,
      }));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      return "Error: $e";
    }
  }

  static Future<String> postClient(ClientMasterModel client) async {
    final tid = client.transporterId.isNotEmpty ? client.transporterId : activeTransporterId;
    client.transporterId = tid;
    _cachedClients.removeWhere((c) => c.name.trim().toLowerCase() == client.name.trim().toLowerCase());
    _cachedClients.insert(0, client);
    final docId = client.docId.trim().isNotEmpty ? client.docId.trim() : _sanitizeDocId(client.name);
    client.docId = docId;
    final url = Uri.parse("$baseUrl/clients?on_conflict=id");
    final body = jsonEncode({
      "id": docId,
      "transporter_id": tid,
      "name": client.name,
      "acronym": client.acronym,
      "portal_code": client.portalCode,
      "address": client.address,
      "gst": client.gst,
      "phone": client.phone,
      "detention_rate": client.detentionRate,
      "detention_slabs": client.detentionSlabs.map((s) => s.toMap()).toList(),
      "destinations": client.destinations.map((d) => d.toMap()).toList(),
      "updated_at": DateTime.now().millisecondsSinceEpoch,
    });
    try {
      final resp = await http.post(url, headers: _headers, body: body).timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      return "Error: $e";
    }
  }

  static Future<List<ClientMasterModel>> fetchClients({bool allTenantsForClientGate = false}) async {
    // Always fetch all client rows so multi-transporter assignments stored in the
    // `transporters` JSONB array are visible to each assigned tenant (e.g. TRN-03).
    const filter = "select=*&limit=500";
    final url = Uri.parse("$baseUrl/clients?$filter");
    final snapKey = allTenantsForClientGate ? 'clients_all' : 'clients_$activeTransporterId';
    String? bodyText;
    try {
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        bodyText = response.body;
        await _saveLocalSnapshot(snapKey, bodyText);
      }
    } catch (_) {
      bodyText = await _loadLocalSnapshot(snapKey);
    }
    try {
      if (bodyText != null) {
        final rows = jsonDecode(bodyText) as List<dynamic>;
        if (rows.isEmpty) {
          _cachedClients.clear();
          return [];
        }
        final Map<String, List<Map<String, dynamic>>> trnByClientKey = {};
        final rawList = rows.map((r) {
          final m = r as Map<String, dynamic>;
          final destRaw = (m['destinations'] is List) ? (m['destinations'] as List<dynamic>) : <dynamic>[];
          final dList = destRaw
              .map((d) => DestinationRateModel.fromMap(Map<String, dynamic>.from(d as Map)))
              .where((d) => d.city.trim().isNotEmpty)
              .toList();
          final slabRaw = (m['detention_slabs'] is List) ? (m['detention_slabs'] as List<dynamic>) : <dynamic>[];
          final sList = slabRaw
              .map((s) => DetentionSlabModel.fromMap(Map<String, dynamic>.from(s as Map)))
              .toList();
          final trnRaw = (m['transporters'] is List) ? (m['transporters'] as List<dynamic>) : <dynamic>[];
          final trnList = trnRaw
              .whereType<Map>()
              .map((t) => Map<String, dynamic>.from(t))
              .toList();
          final cName = _parseString(m['name']).trim();
          final primaryTid = _parseString(m['transporter_id'], 'TRN-01').trim().toUpperCase();
          final targetTid = activeTransporterId.trim().toUpperCase();
          final bool assignedInJsonb = trnList.any((t) {
            final tId = (t['id'] ?? t['transporter_id'] ?? '').toString().trim().toUpperCase();
            return tId == targetTid && t['active'] != false;
          });
          if (!allTenantsForClientGate && primaryTid != targetTid && !assignedInJsonb) {
            return ClientMasterModel(name: '', address: '', gst: '', phone: '', destinations: []);
          }
          if (cName.isNotEmpty && trnList.isNotEmpty) {
            trnByClientKey[cName.toLowerCase()] = trnList;
          }
          return ClientMasterModel(
            docId: _parseString(m['id']),
            transporterId: _parseString(m['transporter_id'], 'TRN-01'),
            name: cName,
            acronym: _parseString(m['acronym']).trim(),
            portalCode: _parseString(m['portal_code']).trim(),
            address: _parseString(m['address']).trim(),
            gst: _parseString(m['gst']).trim(),
            phone: _parseString(m['phone']).trim(),
            detentionRate: _parseDouble(m['detention_rate']) == 0.0 ? 1000.0 : _parseDouble(m['detention_rate']),
            detentionSlabs: sList,
            destinations: dList,
          );
        }).where((c) => c.name.isNotEmpty).toList();

        final Map<String, Set<String>> nameAddrs = {};
        for (var c in rawList) {
          final baseName = c.name.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '').trim().toLowerCase();
          nameAddrs.putIfAbsent(baseName, () => <String>{}).add(c.address.trim().toLowerCase());
        }
        for (var c in rawList) {
          final baseName = c.name.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '').trim().toLowerCase();
          final distinctAddrs = (nameAddrs[baseName] ?? {}).where((a) => a.isNotEmpty).toSet();
          if (distinctAddrs.length > 1 && c.address.isNotEmpty && !c.name.toLowerCase().contains("(${c.address.trim().toLowerCase()})")) {
            c.name = "${c.name} (${c.address})";
          }
        }
        final Map<String, ClientMasterModel> dedup = {};
        for (var c in rawList) {
          final k = c.name.trim().toLowerCase();
          if (!dedup.containsKey(k)) {
            dedup[k] = c;
          } else {
            final ex = dedup[k]!;
            if (c.destinations.length * 10 + c.detentionSlabs.length >= ex.destinations.length * 10 + ex.detentionSlabs.length) {
              dedup[k] = c;
            }
          }
        }
        final resList = dedup.values.toList();
        clientTransportersByClientName.clear();
        clientTransportersByClientName.addAll(trnByClientKey);
        _cachedClients.clear();
        _cachedClients.addAll(resList);
        return resList;
      }
    } catch (_) {}
    return List<ClientMasterModel>.from(_cachedClients);
  }


  static List<Map<String, dynamic>> getClientTransporters(String clientName) {
    final key = clientName.trim().toLowerCase();
    if (clientTransportersByClientName.containsKey(key)) {
      return List<Map<String, dynamic>>.from(clientTransportersByClientName[key]!);
    }
    final baseKey = key.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '').trim();
    if (clientTransportersByClientName.containsKey(baseKey)) {
      return List<Map<String, dynamic>>.from(clientTransportersByClientName[baseKey]!);
    }
    return const [];
  }

  static Future<bool> deleteClientFromCloud(String clientName) async {
    final url = Uri.parse("$baseUrl/clients?name=eq.${Uri.encodeComponent(clientName)}&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}");
    try {
      final resp = await http.delete(url, headers: _headers);
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<String> postBroker(BrokerMasterModel broker, {String? previousName}) async {
    final tid = activeTransporterId;
    broker.transporterId = tid;
    final targetNorm = broker.name.trim().toLowerCase();
    final prevNorm = (previousName ?? broker.name).trim().toLowerCase();
    _cachedBrokers.removeWhere((b) {
      final bn = b.name.trim().toLowerCase();
      return bn == targetNorm || bn == prevNorm;
    });
    _cachedBrokers.insert(0, broker);
    final docId = _sanitizeDocId(broker.name);
    if (previousName != null && _sanitizeDocId(previousName) != docId) {
      await deleteBrokerFromCloud(previousName);
    }
    final url = Uri.parse("$baseUrl/brokers?on_conflict=id");
    final body = jsonEncode({
      "id": docId,
      "transporter_id": tid,
      "name": broker.name,
      "owner_name": broker.ownerName,
      "phone": broker.phone,
      "address": broker.address,
      "beneficiary_name": broker.beneficiaryName,
      "bank_name": broker.bankName,
      "account_no": broker.accountNo,
      "account_type": broker.accountType,
      "ifsc": broker.ifsc,
      "cheque_status": broker.chequeStatus,
      "pan": broker.pan,
      "pan_copy_status": broker.panCopyStatus,
      "tds_applicable": broker.tdsApplicable,
      "declaration_date": broker.declarationDate,
      "updated_at": DateTime.now().millisecondsSinceEpoch,
    });
    try {
      final resp = await http.post(url, headers: _headers, body: body).timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      return "Error: $e";
    }
  }

  static Future<List<BrokerMasterModel>> fetchBrokers() async {
    final url = Uri.parse("$baseUrl/brokers?select=*&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}&limit=500");
    try {
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final rows = jsonDecode(response.body) as List<dynamic>;
        final list = rows.map((r) {
          final m = r as Map<String, dynamic>;
          final bName = _parseString(m['name']).trim();
          return BrokerMasterModel(
            transporterId: _parseString(m['transporter_id'], 'TRN-01'),
            name: bName,
            ownerName: _parseString(m['owner_name']),
            phone: _parseString(m['phone']),
            address: _parseString(m['address']),
            beneficiaryName: _parseString(m['beneficiary_name'], bName),
            bankName: _parseString(m['bank_name']),
            accountNo: _parseString(m['account_no']),
            accountType: _parseString(m['account_type'], 'Current'),
            ifsc: _parseString(m['ifsc']),
            chequeStatus: _parseString(m['cheque_status'], 'Verified'),
            pan: _parseString(m['pan']),
            panCopyStatus: _parseString(m['pan_copy_status'], 'Verified'),
            tdsApplicable: _parseString(m['tds_applicable'], 'NO'),
            declarationDate: _parseString(m['declaration_date']),
          );
        }).where((b) => b.name.isNotEmpty).toList();
        _cachedBrokers.clear();
        _cachedBrokers.addAll(list);
        return list;
      }
    } catch (_) {}
    return List<BrokerMasterModel>.from(_cachedBrokers);
  }


  static final Map<String, List<Map<String, String>>> _brokerTrucksCache = {};
  static final Map<String, List<Map<String, String>>> _destConsigneesCache = {};

  static String _brokerTruckKey(String tid, String brokerName) =>
      "${tid.trim().toUpperCase()}::${brokerName.trim().toLowerCase()}";

  static String _destConsigneeKey(String tid, String clientName, String destination) =>
      "${tid.trim().toUpperCase()}::${clientName.trim().toLowerCase()}::${destination.trim().toUpperCase()}";

  static Future<Map<String, List<Map<String, String>>>> fetchBrokerTrucks() async {
    final tid = activeTransporterId.trim().toUpperCase();
    final snapKey = 'broker_trucks_$tid';
    try {
      final uri = Uri.parse("$baseUrl/broker_trucks?transporter_id=eq.${Uri.encodeComponent(tid)}&select=*");
      final resp = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final rows = jsonDecode(resp.body) as List<dynamic>;
        final Map<String, List<Map<String, String>>> map = {};
        for (final r in rows) {
          final m = r as Map<String, dynamic>;
          final bName = _parseString(m['broker_name']).trim();
          final truckNo = _parseString(m['truck_no']).trim().toUpperCase();
          if (bName.isEmpty || truckNo.isEmpty) continue;
          final key = _brokerTruckKey(tid, bName);
          map.putIfAbsent(key, () => []);
          map[key]!.removeWhere((x) => x['truck_no'] == truckNo);
          map[key]!.add({
            'truck_no': truckNo,
            'driver_name': _parseString(m['driver_name']).trim(),
            'driver_phone': _parseString(m['driver_phone']).trim(),
          });
        }
        _brokerTrucksCache
          ..clear()
          ..addAll(map);
        await _saveLocalSnapshot(snapKey, jsonEncode(map));
        return map;
      }
    } catch (_) {}
    final cached = await _loadLocalSnapshot(snapKey);
    if (cached != null) {
      try {
        final decoded = jsonDecode(cached) as Map<String, dynamic>;
        final Map<String, List<Map<String, String>>> map = {};
        decoded.forEach((k, v) {
          if (v is List) {
            map[k] = v.whereType<Map>().map((item) => {
              'truck_no': (item['truck_no'] ?? '').toString(),
              'driver_name': (item['driver_name'] ?? '').toString(),
              'driver_phone': (item['driver_phone'] ?? '').toString(),
            }).toList();
          }
        });
        _brokerTrucksCache
          ..clear()
          ..addAll(map);
        return map;
      } catch (_) {}
    }
    return Map<String, List<Map<String, String>>>.from(_brokerTrucksCache);
  }

  static List<Map<String, String>> getTrucksForBroker(String brokerName) {
    final tid = activeTransporterId.trim().toUpperCase();
    return List<Map<String, String>>.from(_brokerTrucksCache[_brokerTruckKey(tid, brokerName)] ?? const []);
  }

  static Future<void> upsertBrokerTruck({
    required String brokerName,
    required String truckNo,
    required String driverName,
    required String driverPhone,
  }) async {
    final bClean = brokerName.trim();
    final tClean = truckNo.trim().toUpperCase();
    if (bClean.isEmpty || tClean.isEmpty) return;
    final tid = activeTransporterId.trim().toUpperCase();
    final key = _brokerTruckKey(tid, bClean);
    final list = List<Map<String, String>>.from(_brokerTrucksCache[key] ?? const []);
    list.removeWhere((x) => x['truck_no'] == tClean);
    list.add({
      'truck_no': tClean,
      'driver_name': driverName.trim(),
      'driver_phone': driverPhone.trim(),
    });
    _brokerTrucksCache[key] = list;
    await _saveLocalSnapshot('broker_trucks_$tid', jsonEncode(_brokerTrucksCache));

    try {
      final id = "${tid}_${bClean.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}_${tClean.replaceAll(RegExp(r'[^A-Z0-9]'), '')}";
      final uri = Uri.parse("$baseUrl/broker_trucks?on_conflict=id");
      await http.post(
        uri,
        headers: _headers,
        body: jsonEncode([{
          'id': id,
          'transporter_id': tid,
          'broker_name': bClean,
          'truck_no': tClean,
          'driver_name': driverName.trim(),
          'driver_phone': driverPhone.trim(),
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        }]),
      ).timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  static Future<Map<String, List<Map<String, String>>>> fetchDestinationConsignees() async {
    final tid = activeTransporterId.trim().toUpperCase();
    final snapKey = 'dest_consignees_$tid';
    try {
      final uri = Uri.parse("$baseUrl/destination_consignees?transporter_id=eq.${Uri.encodeComponent(tid)}&select=*");
      final resp = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final rows = jsonDecode(resp.body) as List<dynamic>;
        final Map<String, List<Map<String, String>>> map = {};
        for (final r in rows) {
          final m = r as Map<String, dynamic>;
          final cName = _parseString(m['client_name']).trim();
          final dest = _parseString(m['destination']).trim().toUpperCase();
          final consName = _parseString(m['consignee_name']).trim();
          if (cName.isEmpty || dest.isEmpty || consName.isEmpty) continue;
          final key = _destConsigneeKey(tid, cName, dest);
          map.putIfAbsent(key, () => []);
          map[key]!.removeWhere((x) => (x['name'] ?? '').toLowerCase() == consName.toLowerCase());
          map[key]!.add({
            'id': _parseString(m['id']),
            'name': consName,
            'address': _parseString(m['consignee_address']).trim(),
          });
        }
        _destConsigneesCache
          ..clear()
          ..addAll(map);
        await _saveLocalSnapshot(snapKey, jsonEncode(map));
        return map;
      }
    } catch (_) {}
    final cached = await _loadLocalSnapshot(snapKey);
    if (cached != null) {
      try {
        final decoded = jsonDecode(cached) as Map<String, dynamic>;
        final Map<String, List<Map<String, String>>> map = {};
        decoded.forEach((k, v) {
          if (v is List) {
            map[k] = v.whereType<Map>().map((item) => {
              'id': (item['id'] ?? '').toString(),
              'name': (item['name'] ?? '').toString(),
              'address': (item['address'] ?? '').toString(),
            }).toList();
          }
        });
        _destConsigneesCache
          ..clear()
          ..addAll(map);
        return map;
      } catch (_) {}
    }
    return Map<String, List<Map<String, String>>>.from(_destConsigneesCache);
  }

  static List<Map<String, String>> getConsigneesForDestination(String clientName, String destination) {
    final tid = activeTransporterId.trim().toUpperCase();
    return List<Map<String, String>>.from(
      _destConsigneesCache[_destConsigneeKey(tid, clientName, destination)] ?? const [],
    );
  }

  static Future<void> upsertDestinationConsignee({
    String? existingId,
    required String clientName,
    required String destination,
    required String consigneeName,
    required String consigneeAddress,
  }) async {
    final cClean = clientName.trim();
    final dClean = destination.trim().toUpperCase();
    final consClean = consigneeName.trim();
    if (cClean.isEmpty || dClean.isEmpty || consClean.isEmpty) return;
    final tid = activeTransporterId.trim().toUpperCase();
    final key = _destConsigneeKey(tid, cClean, dClean);
    final id = (existingId != null && existingId.isNotEmpty)
        ? existingId
        : "${tid}_${cClean.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}_${dClean.replaceAll(RegExp(r'[^A-Z0-9]'), '')}_${consClean.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}";

    final list = List<Map<String, String>>.from(_destConsigneesCache[key] ?? const []);
    list.removeWhere((x) => x['id'] == id || (x['name'] ?? '').toLowerCase() == consClean.toLowerCase());
    list.add({
      'id': id,
      'name': consClean,
      'address': consigneeAddress.trim(),
    });
    _destConsigneesCache[key] = list;
    await _saveLocalSnapshot('dest_consignees_$tid', jsonEncode(_destConsigneesCache));

    try {
      final uri = Uri.parse("$baseUrl/destination_consignees?on_conflict=id");
      await http.post(
        uri,
        headers: _headers,
        body: jsonEncode([{
          'id': id,
          'transporter_id': tid,
          'client_name': cClean,
          'destination': dClean,
          'consignee_name': consClean,
          'consignee_address': consigneeAddress.trim(),
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        }]),
      ).timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  static Future<void> deleteDestinationConsignee(String id, String clientName, String destination) async {
    final tid = activeTransporterId.trim().toUpperCase();
    final key = _destConsigneeKey(tid, clientName, destination);
    final list = List<Map<String, String>>.from(_destConsigneesCache[key] ?? const []);
    list.removeWhere((x) => x['id'] == id);
    _destConsigneesCache[key] = list;
    await _saveLocalSnapshot('dest_consignees_$tid', jsonEncode(_destConsigneesCache));
    try {
      await http.delete(Uri.parse("$baseUrl/destination_consignees?id=eq.${Uri.encodeComponent(id)}"), headers: _headers);
    } catch (_) {}
  }

  static Future<bool> deleteBrokerFromCloud(String brokerName) async {
    _cachedBrokers.removeWhere((b) => b.name.trim().toLowerCase() == brokerName.trim().toLowerCase());
    final docId = _sanitizeDocId(brokerName);
    try {
      await http.delete(Uri.parse("$baseUrl/brokers?id=eq.$docId&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}"), headers: _headers);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<String> saveOwnerProfile(TransporterOwnerProfileModel p) async {
    final tid = activeTransporterId;
    p.transporterId = tid;
    final docId = p.id.isNotEmpty ? p.id : _sanitizeDocId(p.companyName);
    p.id = docId;
    _cachedOwners.removeWhere((o) => o.id == docId || o.companyName.trim().toLowerCase() == p.companyName.trim().toLowerCase());
    if (p.isPrimary) {
      for (var o in _cachedOwners) {
        o.isPrimary = false;
      }
    }
    _cachedOwners.insert(0, p);

    final url = Uri.parse("$baseUrl/transporter_owners?on_conflict=id");
    final body = jsonEncode({
      "id": docId,
      "transporter_id": tid,
      "company_name": p.companyName,
      "narration": p.narration,
      "address": p.address,
      "gstin": p.gstin,
      "pan": p.pan,
      "phone": p.phone,
      "bank_name": p.bankName,
      "bank_account_no": p.bankAccountNo,
      "bank_ifsc": p.bankIfsc,
      "bank_branch": p.bankBranch,
      "lr_prefix": p.lrPrefix,
      "custom_lr_terms": p.customLrTerms,
      "is_primary": p.isPrimary,
      "setup_pin": p.setupPin.isNotEmpty ? p.setupPin : "1111",
      "updated_at": DateTime.now().millisecondsSinceEpoch,
    });
    try {
      final resp = await http.post(url, headers: _headers, body: body).timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return "SUCCESS";
      return "HTTP ${resp.statusCode}: ${resp.body}";
    } catch (e) {
      return "Error: $e";
    }
  }

  static Future<List<TransporterOwnerProfileModel>> fetchAllOwnerProfiles() async {
    final tid = activeTransporterId;
    try {
      final response = await http.get(Uri.parse("$baseUrl/transporter_owners?select=*&transporter_id=eq.${Uri.encodeComponent(tid)}&limit=100"), headers: _headers).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final rows = jsonDecode(response.body) as List<dynamic>;
        final owners = rows.map((r) {
          final m = r as Map<String, dynamic>;
          return TransporterOwnerProfileModel(
            id: _parseString(m['id']),
            transporterId: _parseString(m['transporter_id'], tid),
            companyName: _parseString(m['company_name'], _activeTenant?.companyName ?? 'LOGISTIC_MAX CARRIER'),
            narration: _parseString(m['narration']),
            address: _parseString(m['address']),
            gstin: _parseString(m['gstin'], _activeTenant?.gstin ?? ''),
            pan: _parseString(m['pan'], _activeTenant?.pan ?? ''),
            phone: _parseString(m['phone'], _activeTenant?.contactPhone ?? ''),
            bankName: _parseString(m['bank_name']),
            bankAccountNo: _parseString(m['bank_account_no']),
            bankIfsc: _parseString(m['bank_ifsc']),
            bankBranch: _parseString(m['bank_branch']),
            lrPrefix: _parseString(m['lr_prefix'], tid.replaceAll(RegExp(r'[^A-Z0-9]'), '')),
            customLrTerms: _parseString(m['custom_lr_terms']),
            isPrimary: m['is_primary'] == true,
            setupPin: _parseString(m['setup_pin'], _activeTenant?.accessPin ?? '1111'),
          );
        }).toList();
        if (owners.isNotEmpty) {
          _cachedOwners.clear();
          _cachedOwners.addAll(owners);
          return owners;
        }
      }
    } catch (_) {}
    if (_cachedOwners.isNotEmpty) return List<TransporterOwnerProfileModel>.from(_cachedOwners);
    return [
      TransporterOwnerProfileModel(
        id: "${tid}_primary",
        transporterId: tid,
        companyName: _activeTenant?.companyName ?? 'LOGISTIC_MAX CARRIER',
        gstin: _activeTenant?.gstin ?? '',
        pan: _activeTenant?.pan ?? '',
        phone: _activeTenant?.contactPhone ?? '',
        lrPrefix: tid.replaceAll(RegExp(r'[^A-Z0-9]'), ''),
        setupPin: _activeTenant?.accessPin ?? '1111',
      )
    ];
  }

  static Future<bool> deleteOwnerProfileFromCloud(String id) async {
    _cachedOwners.removeWhere((o) => o.id == id);
    try {
      await http.delete(Uri.parse("$baseUrl/transporter_owners?id=eq.${Uri.encodeComponent(id)}&transporter_id=eq.${Uri.encodeComponent(activeTransporterId)}"), headers: _headers);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<TransporterOwnerProfileModel> fetchOwnerProfile() async {
    final all = await fetchAllOwnerProfiles();
    return all.firstWhere((o) => o.isPrimary, orElse: () => all.first);
  }
}
