import 'package:flutter/material.dart';

// Top-Level Alert & Caution Utility (Appears directly above active modal/dialog)
void showAppCaution(BuildContext context, String title, String message, {bool isError = true}) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Icon(
            isError ? Icons.error_rounded : Icons.warning_amber_rounded,
            color: isError ? Colors.red.shade700 : Colors.amber.shade800,
            size: 28,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: isError ? Colors.red.shade900 : Colors.brown.shade900,
              ),
            ),
          ),
        ],
      ),
      content: Text(
        message,
        style: const TextStyle(fontSize: 14, height: 1.4),
      ),
      actions: [
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: isError ? Colors.red.shade700 : Colors.amber.shade800,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text("OK", style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    ),
  );
}

// Offline Store-and-Forward 38-Second Alert Utility
void showOfflineQueuedBanner(BuildContext context, String recordLabel) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 38),
      backgroundColor: Colors.deepOrange.shade800,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      content: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "No Wi-Fi / Internet Connection — Saved Offline",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Colors.white),
                ),
                const SizedBox(height: 3),
                Text(
                  "$recordLabel has been stored safely in this phone's offline cache and will automatically transmit & sync to the cloud as soon as Wi-Fi / internet connectivity is restored.",
                  style: const TextStyle(fontSize: 12, color: Colors.white, height: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
      action: SnackBarAction(
        label: "DISMISS",
        textColor: Colors.amberAccent,
        onPressed: () => messenger.hideCurrentSnackBar(),
      ),
    ),
  );
}

// Indian Rupee Amount-in-Words Converter
String amountToIndianWords(double amount) {
  final int whole = amount.round();
  if (whole <= 0) return "Rupees Zero Only";

  const ones = [
    "", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine",
    "Ten", "Eleven", "Twelve", "Thirteen", "Fourteen", "Fifteen", "Sixteen",
    "Seventeen", "Eighteen", "Nineteen"
  ];
  const tens = [
    "", "", "Twenty", "Thirty", "Forty", "Fifty", "Sixty", "Seventy", "Eighty", "Ninety"
  ];

  String twoDigits(int n) {
    if (n < 20) return ones[n];
    final t = tens[n ~/ 10];
    final o = ones[n % 10];
    return o.isEmpty ? t : "$t $o";
  }

  String threeDigits(int n) {
    if (n == 0) return "";
    if (n < 100) return twoDigits(n);
    final h = "${ones[n ~/ 100]} Hundred";
    final rem = n % 100;
    return rem == 0 ? h : "$h ${twoDigits(rem)}";
  }

  final parts = <String>[];
  int rem = whole;
  if (rem >= 10000000) {
    parts.add("${threeDigits(rem ~/ 10000000)} Crore");
    rem %= 10000000;
  }
  if (rem >= 100000) {
    parts.add("${twoDigits(rem ~/ 100000)} Lakh");
    rem %= 100000;
  }
  if (rem >= 1000) {
    parts.add("${twoDigits(rem ~/ 1000)} Thousand");
    rem %= 1000;
  }
  if (rem > 0) {
    parts.add(threeDigits(rem));
  }
  return "Rupees ${parts.join(' ').trim()} Only";
}

// Multi-Tenant SaaS Transporter Registry Model
class TransporterTenantModel {
  String transporterId;
  String companyName;
  String gstin;
  String pan;
  String contactPerson;
  String contactPhone;
  String accessPin;
  String subscriptionTier;
  bool isActive;

  TransporterTenantModel({
    required this.transporterId,
    required this.companyName,
    this.gstin = '',
    this.pan = '',
    this.contactPerson = '',
    this.contactPhone = '',
    this.accessPin = '1111',
    this.subscriptionTier = 'GROWTH',
    this.isActive = true,
  });

  Map<String, dynamic> toMap() => {
    'transporter_id': transporterId,
    'company_name': companyName,
    'gstin': gstin,
    'pan': pan,
    'contact_person': contactPerson,
    'contact_phone': contactPhone,
    'access_pin': accessPin,
    'subscription_tier': subscriptionTier,
    'is_active': isActive,
  };

  factory TransporterTenantModel.fromMap(Map<String, dynamic> map) => TransporterTenantModel(
    transporterId: (map['transporter_id'] ?? map['transporterId'] ?? 'TRN-01').toString(),
    companyName: (map['company_name'] ?? map['companyName'] ?? 'Logistic_Max Carrier').toString(),
    gstin: (map['gstin'] ?? '').toString(),
    pan: (map['pan'] ?? '').toString(),
    contactPerson: (map['contact_person'] ?? '').toString(),
    contactPhone: (map['contact_phone'] ?? '').toString(),
    accessPin: (map['access_pin'] ?? '1111').toString(),
    subscriptionTier: (map['subscription_tier'] ?? 'GROWTH').toString(),
    isActive: map['is_active'] != false,
  );
}

// Tiered Detention Rate Slab Model (by Truck Capacity & Block of Days)
class DetentionSlabModel {
  String truckCapacity;
  int dayFrom;
  int dayTo;
  double ratePerDay;

  DetentionSlabModel({
    this.truckCapacity = 'ALL',
    required this.dayFrom,
    required this.dayTo,
    required this.ratePerDay,
  });

  Map<String, dynamic> toMap() => {
    'truckCapacity': truckCapacity,
    'dayFrom': dayFrom,
    'dayTo': dayTo,
    'ratePerDay': ratePerDay,
  };

  factory DetentionSlabModel.fromMap(Map<String, dynamic> map) => DetentionSlabModel(
    truckCapacity: (map['truckCapacity'] ?? 'ALL').toString(),
    dayFrom: (map['dayFrom'] as num?)?.toInt() ?? 1,
    dayTo: (map['dayTo'] as num?)?.toInt() ?? 999,
    ratePerDay: (map['ratePerDay'] as num?)?.toDouble() ?? 1000.0,
  );
}

// Master Client Data Model
class ClientMasterModel {
  String docId;
  String transporterId;
  String name;
  String acronym;
  String portalCode;
  String address;
  String gst;
  String phone;
  double detentionRate;
  List<DetentionSlabModel> detentionSlabs;
  List<DestinationRateModel> destinations;

  ClientMasterModel({
    this.docId = '',
    this.transporterId = 'TRN-01',
    required this.name,
    this.acronym = '',
    this.portalCode = '',
    required this.address,
    required this.gst,
    required this.phone,
    this.detentionRate = 1000.0,
    List<DetentionSlabModel>? detentionSlabs,
    required this.destinations,
  }) : detentionSlabs = detentionSlabs ?? [];

  double calculateDetentionAmount(int days, String truckTonnage) {
    if (days <= 0) return 0.0;
    if (detentionSlabs.isEmpty) {
      return days * (detentionRate > 0 ? detentionRate : 1000.0);
    }
    final normCap = truckTonnage.trim().toUpperCase().replaceAll(' ', '');
    final capDigits = RegExp(r'\d+').firstMatch(normCap)?.group(0) ?? '';
    var applicable = detentionSlabs.where((s) {
      final tokens = s.truckCapacity
          .toUpperCase()
          .replaceAll(' ', '')
          .split('/')
          .where((t) => t.isNotEmpty)
          .toList();
      if (tokens.contains(normCap)) return true;
      if (capDigits.isNotEmpty) {
        for (final tok in tokens) {
          final tokDigits = RegExp(r'\d+').firstMatch(tok)?.group(0) ?? '';
          if (tokDigits == capDigits) return true;
        }
      }
      return false;
    }).toList();
    if (applicable.isEmpty) {
      applicable = detentionSlabs.where((s) => s.truckCapacity.trim().toUpperCase() == 'ALL').toList();
    }
    if (applicable.isEmpty) {
      return days * (detentionRate > 0 ? detentionRate : 1000.0);
    }
    applicable.sort((a, b) => a.dayFrom.compareTo(b.dayFrom));
    double total = 0.0;
    for (int d = 1; d <= days; d++) {
      DetentionSlabModel? matched;
      for (final slab in applicable) {
        if (d >= slab.dayFrom && d <= slab.dayTo) {
          matched = slab;
          break;
        }
      }
      matched ??= applicable.last;
      total += matched.ratePerDay;
    }
    return total;
  }

  String get effectivePortalCode {
    final c = portalCode.trim().toUpperCase();
    if (c.isNotEmpty) return c;
    return "${effectiveAcronym}-9321";
  }

  String get effectiveAcronym {
    final clean = acronym.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.isNotEmpty) return clean;
    final words = name.trim().toUpperCase().split(RegExp(r'[^A-Z0-9]+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return 'GEN';
    if (words.length == 1) return words.first.length >= 3 ? words.first.substring(0, 3) : words.first;
    return words.take(4).map((w) => w[0]).join();
  }
}

class DestinationRateModel {
  String city;
  int km;
  int annualTrips;
  double rate9MT;
  double rate12MT;
  double rate16MT;
  double rate18MT;
  double rate21MT;
  double rate25MT;

  DestinationRateModel({
    required this.city,
    this.km = 0,
    this.annualTrips = 0,
    required this.rate9MT,
    this.rate12MT = 0.0,
    required this.rate16MT,
    this.rate18MT = 0.0,
    this.rate21MT = 0.0,
    this.rate25MT = 0.0,
  });

  Map<String, dynamic> toMap() {
    return {
      'city': city,
      'km': km,
      'annualTrips': annualTrips,
      'rate9MT': rate9MT,
      'rate12MT': rate12MT,
      'rate16MT': rate16MT,
      'rate18MT': rate18MT,
      'rate21MT': rate21MT,
      'rate25MT': rate25MT,
    };
  }

  factory DestinationRateModel.fromMap(Map<String, dynamic> map) {
    return DestinationRateModel(
      city: map['city'] ?? '',
      km: map['km'] ?? 0,
      annualTrips: map['annualTrips'] ?? 0,
      rate9MT: (map['rate9MT'] as num?)?.toDouble() ?? 0.0,
      rate12MT: (map['rate12MT'] as num?)?.toDouble() ?? 0.0,
      rate16MT: (map['rate16MT'] as num?)?.toDouble() ?? 0.0,
      rate18MT: (map['rate18MT'] as num?)?.toDouble() ?? 0.0,
      rate21MT: (map['rate21MT'] as num?)?.toDouble() ?? 0.0,
      rate25MT: (map['rate25MT'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class BrokerMasterModel {
  String transporterId;
  String name;
  String ownerName;
  String phone;
  String address;
  String beneficiaryName;
  String bankName;
  String accountNo;
  String accountType;
  String ifsc;
  String chequeStatus;
  String pan;
  String panCopyStatus;
  String tdsApplicable;
  String declarationDate;

  BrokerMasterModel({
    this.transporterId = 'TRN-01',
    required this.name,
    this.ownerName = '',
    required this.phone,
    required this.address,
    this.beneficiaryName = '',
    required this.bankName,
    required this.accountNo,
    this.accountType = 'Current',
    required this.ifsc,
    this.chequeStatus = 'Verified',
    this.pan = '',
    this.panCopyStatus = 'Verified',
    this.tdsApplicable = 'NO',
    this.declarationDate = '',
  }) {
    if (beneficiaryName.isEmpty) beneficiaryName = ownerName.isNotEmpty ? ownerName : name;
  }

  Map<String, dynamic> toMap() {
    return {
      'transporter_id': transporterId,
      'name': name,
      'ownerName': ownerName,
      'phone': phone,
      'address': address,
      'beneficiaryName': beneficiaryName,
      'bankName': bankName,
      'accountNo': accountNo,
      'accountType': accountType,
      'ifsc': ifsc,
      'chequeStatus': chequeStatus,
      'pan': pan,
      'panCopyStatus': panCopyStatus,
      'tdsApplicable': tdsApplicable,
      'declarationDate': declarationDate,
    };
  }

  factory BrokerMasterModel.fromMap(Map<String, dynamic> map) {
    return BrokerMasterModel(
      transporterId: map['transporter_id'] ?? 'TRN-01',
      name: map['name'] ?? '',
      ownerName: map['ownerName'] ?? map['owner_name'] ?? '',
      phone: map['phone'] ?? '',
      address: map['address'] ?? '',
      beneficiaryName: map['beneficiaryName'] ?? map['name'] ?? '',
      bankName: map['bankName'] ?? '',
      accountNo: map['accountNo'] ?? '',
      accountType: map['accountType'] ?? 'Current',
      ifsc: map['ifsc'] ?? '',
      chequeStatus: map['chequeStatus'] ?? 'Verified',
      pan: map['pan'] ?? '',
      panCopyStatus: map['panCopyStatus'] ?? 'Verified',
      tdsApplicable: map['tdsApplicable'] ?? 'NO',
      declarationDate: map['declarationDate'] ?? '',
    );
  }
}

// Relational Master Register Record
class MasterBookingRecord {
  String transporterId;
  String indentNo;
  String indentDate;
  String placementDate;

  String lorryNo;
  String lrNo;
  String lrDate;
  String pkgs;
  String weight;
  String consignor;
  String consignorAddress;
  String consignee;
  String consigneeAddress;
  String customerMaterialInvoiceNo;
  String from;
  String to;

  String brokerName;
  String driverName;
  String driverMobile;

  String fmNo;
  String fmDate;
  double agreedHire;
  double advanceAmount;
  String advanceBeneficiary;
  String advanceAccountNo;
  String advanceIfsc;
  double actualAdvancePaid;
  String advancePaymentDate;
  String advanceUtr;
  double pendingBalance;

  double varai;
  double detentionFactory;
  double detentionDestination;
  double otherCharges;
  double breakage;
  double mamul;
  String balanceSheetNo;
  String balanceSheetDate;
  String balanceBeneficiary;
  String balanceAccountNo;
  String balanceIfsc;
  double actualBalancePaid;
  String balancePaymentDate;
  String balanceUtr;

  String clientInvoiceNo;
  String clientInvoiceDate;
  double clientInvoiceAmount;
  double clientPaymentReceived;
  double clientDeductions;

  double clientRate;
  double clientLabour;
  double totalClientBilled;
  double grossMargin;
  String transporterOwnerName;
  String status;
  String remarks;
  String tpNo;
  String podStatus;
  String podPdfUrl;

  MasterBookingRecord({
    this.transporterId = 'TRN-01',
    this.indentNo = '',
    this.indentDate = '',
    this.placementDate = '',
    this.lorryNo = '',
    this.lrNo = '',
    this.lrDate = '',
    this.pkgs = '750',
    this.weight = '16 MT',
    this.consignor = '',
    this.consignorAddress = '',
    this.consignee = '',
    this.consigneeAddress = '',
    this.customerMaterialInvoiceNo = '',
    this.from = '',
    this.to = '',
    this.brokerName = '',
    this.driverName = 'Driver',
    this.driverMobile = '',
    this.fmNo = '',
    this.fmDate = '',
    this.agreedHire = 17000.0,
    this.advanceAmount = 16500.0,
    this.advanceBeneficiary = 'Driver',
    this.advanceAccountNo = '',
    this.advanceIfsc = '',
    this.actualAdvancePaid = 0.0,
    this.advancePaymentDate = '',
    this.advanceUtr = '',
    this.pendingBalance = 500.0,
    this.varai = 0.0,
    this.detentionFactory = 0.0,
    this.detentionDestination = 0.0,
    this.otherCharges = 0.0,
    this.breakage = 0.0,
    this.mamul = 300.0,
    this.balanceSheetNo = '',
    this.balanceSheetDate = '',
    this.balanceBeneficiary = 'Broker',
    this.balanceAccountNo = '',
    this.balanceIfsc = '',
    this.actualBalancePaid = 0.0,
    this.balancePaymentDate = '',
    this.balanceUtr = '',
    this.clientInvoiceNo = '',
    this.clientInvoiceDate = '',
    this.clientInvoiceAmount = 21500.0,
    this.clientPaymentReceived = 21500.0,
    this.clientDeductions = 0.0,
    this.clientRate = 21000.0,
    this.clientLabour = 500.0,
    this.totalClientBilled = 21500.0,
    this.grossMargin = 4500.0,
    this.transporterOwnerName = 'LOGISTIC_MAX CARRIER',
    this.status = 'In Transit',
    this.remarks = '',
    this.tpNo = '',
    this.podStatus = 'PENDING',
    this.podPdfUrl = '',
    String? cnNo,
    String? date,
    double? rate,
    double? labour,
    double? detention,
    double? totalAmount,
    double? brokerHire,
    double? advance,
    String? advancePayeeRole,
    String? advancePayeeName,
    String? advanceDate,
    double? tds,
    double? balance,
    String? balancePayeeRole,
    String? balancePayeeName,
    String? balPaidDt,
    String? billNo,
    double? billAmt,
    double? recdAmount,
    String? transportName,
    String? panNo,
    String? tonnage,
  }) {
    if (cnNo != null && cnNo.isNotEmpty) lrNo = cnNo;
    if (date != null && date.isNotEmpty) {
      if (indentDate.isEmpty) indentDate = date;
      if (placementDate.isEmpty) placementDate = date;
    }
    if (rate != null) clientRate = rate;
    if (labour != null) clientLabour = labour;
    if (detention != null) detentionDestination = detention;
    if (totalAmount != null) totalClientBilled = totalAmount;
    if (brokerHire != null) agreedHire = brokerHire;
    if (advance != null) {
      advanceAmount = advance;
      if (actualAdvancePaid == 0.0) actualAdvancePaid = advance;
    }
    if (advancePayeeName != null && advancePayeeName.isNotEmpty) advanceBeneficiary = advancePayeeName;
    if (advanceDate != null && advanceDate.isNotEmpty) advancePaymentDate = advanceDate;
    if (balance != null) pendingBalance = balance;
    if (balancePayeeName != null && balancePayeeName.isNotEmpty) balanceBeneficiary = balancePayeeName;
    if (balPaidDt != null && balPaidDt.isNotEmpty) balancePaymentDate = balPaidDt;
    if (billNo != null && billNo.isNotEmpty) clientInvoiceNo = billNo;
    if (billAmt != null && billAmt > 0) clientInvoiceAmount = billAmt;
    if (recdAmount != null && recdAmount > 0) clientPaymentReceived = recdAmount;
    if (transportName != null && transportName.isNotEmpty) brokerName = transportName;
    if (tds != null) clientDeductions = tds;
    if (tonnage != null && tonnage.isNotEmpty) weight = tonnage;
  }

  String get cnNo => lrNo;
  set cnNo(String v) => lrNo = v;
  String get date => indentDate.isNotEmpty ? indentDate : placementDate;
  set date(String v) => indentDate = v;
  double get rate => clientRate;
  set rate(double v) => clientRate = v;
  double get labour => clientLabour;
  set labour(double v) => clientLabour = v;
  double get detention => detentionDestination;
  set detention(double v) => detentionDestination = v;
  double get totalAmount => totalClientBilled;
  set totalAmount(double v) => totalClientBilled = v;
  double get brokerHire => agreedHire;
  set brokerHire(double v) => agreedHire = v;
  double get advance => actualAdvancePaid > 0 ? actualAdvancePaid : advanceAmount;
  set advance(double v) => actualAdvancePaid = v;
  String get advancePayeeRole => 'Driver/Broker';
  set advancePayeeRole(String v) {}
  String get advancePayeeName => advanceBeneficiary;
  set advancePayeeName(String v) => advanceBeneficiary = v;
  String get advanceDate => advancePaymentDate;
  set advanceDate(String v) => advancePaymentDate = v;
  double get tds => clientDeductions;
  set tds(double v) => clientDeductions = v;
  double get balance => pendingBalance;
  set balance(double v) => pendingBalance = v;
  String get balancePayeeRole => 'Broker';
  set balancePayeeRole(String v) {}
  String get balancePayeeName => balanceBeneficiary;
  set balancePayeeName(String v) => balanceBeneficiary = v;
  String get balPaidDt => balancePaymentDate;
  set balPaidDt(String v) => balancePaymentDate = v;
  String get billNo => clientInvoiceNo;
  set billNo(String v) => clientInvoiceNo = v;
  double get billAmt => clientInvoiceAmount;
  set billAmt(double v) => clientInvoiceAmount = v;
  double get recdAmount => clientPaymentReceived;
  set recdAmount(double v) => clientPaymentReceived = v;
  String get transportName => brokerName;
  set transportName(String v) => brokerName = v;
  String get panNo => '';
  set panNo(String v) {}
  String get tonnage => weight;
  set tonnage(String v) => weight = v;
}

class IndentModel {
  int? id;
  String transporterId;
  String indentNo;
  String date;
  String placementDate;
  String createdTimestamp;
  String acceptedTimestamp;
  String gateInTimestamp;
  String deletedTimestamp;
  String deletionNote;
  String clientName;
  String destination;
  String requiredTonnage;
  String pkgs;
  String weight;
  String status;

  String assignedTruckNo;
  String assignedTonnage;
  bool alternateApproved;
  String assignedDriverName;
  String assignedDriverPhone;

  String brokerName;
  double hireCharge;

  IndentModel({
    this.id,
    this.transporterId = 'TRN-01',
    this.indentNo = '',
    this.date = '',
    this.placementDate = '',
    this.createdTimestamp = '',
    this.acceptedTimestamp = '',
    this.gateInTimestamp = '',
    this.deletedTimestamp = '',
    this.deletionNote = '',
    this.clientName = '',
    this.destination = '',
    this.requiredTonnage = '16 MT',
    this.pkgs = '',
    this.weight = '',
    this.status = 'Pending Placement',
    this.assignedTruckNo = '',
    this.assignedTonnage = '',
    this.alternateApproved = true,
    this.assignedDriverName = '',
    this.assignedDriverPhone = '',
    this.brokerName = '',
    this.hireCharge = 0.0,
  }) {
    if (placementDate.isEmpty) placementDate = date;
  }

  bool get isGatedIn => gateInTimestamp.trim().isNotEmpty || status == 'Gate-In' || status == 'Dispatched';
  bool get isAlternatePending => status == 'Alternate Pending Approval' || (assignedTruckNo.isNotEmpty && !alternateApproved);

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'transporter_id': transporterId,
      'indentNo': indentNo,
      'date': date,
      'placementDate': placementDate,
      'createdTimestamp': createdTimestamp,
      'gateInTimestamp': gateInTimestamp,
      'clientName': clientName,
      'destination': destination,
      'requiredTonnage': requiredTonnage,
      'pkgs': pkgs,
      'weight': weight,
      'status': status,
      'assignedTruckNo': assignedTruckNo,
      'assignedTonnage': assignedTonnage,
      'alternateApproved': alternateApproved,
      'assignedDriverName': assignedDriverName,
      'assignedDriverPhone': assignedDriverPhone,
      'brokerName': brokerName,
      'hireCharge': hireCharge,
    };
  }

  factory IndentModel.fromMap(Map<String, dynamic> map) {
    return IndentModel(
      id: map['id'],
      transporterId: map['transporter_id'] ?? 'TRN-01',
      indentNo: map['indentNo'] ?? '',
      date: map['date'] ?? '',
      placementDate: map['placementDate'] ?? map['date'] ?? '',
      createdTimestamp: map['createdTimestamp'] ?? '',
      gateInTimestamp: map['gateInTimestamp'] ?? map['gate_in_timestamp'] ?? '',
      clientName: map['clientName'] ?? '',
      destination: map['destination'] ?? '',
      requiredTonnage: map['requiredTonnage'] ?? '16 MT',
      pkgs: map['pkgs'] ?? '',
      weight: map['weight'] ?? '',
      status: map['status'] ?? 'Pending Placement',
      assignedTruckNo: map['assignedTruckNo'] ?? '',
      assignedTonnage: map['assignedTonnage'] ?? '',
      alternateApproved: map['alternateApproved'] != false && map['alternate_approved'] != false,
      assignedDriverName: map['assignedDriverName'] ?? '',
      assignedDriverPhone: map['assignedDriverPhone'] ?? '',
      brokerName: map['brokerName'] ?? '',
      hireCharge: (map['hireCharge'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class LRModel {
  String transporterId;
  String lrNo;
  String indentNo;
  String date;
  String lorryNo;
  String tonnage;
  String consignorName;
  String consignorAddress;
  String consignorGst;
  String consigneeName;
  String consigneeAddress;
  String consigneeGst;
  String fromCity;
  String toCity;
  String pkgs;
  String packingType;
  String goodsDescription;
  String clientInvoiceNo;
  String exciseTpNo;
  String ewayBillNo;
  String permitValidUntil;
  String chargedTonnage;
  String driverName;
  String driverPhone;
  String transporterName;
  String brokerName;
  String gstMode;
  String status;
  bool isPrinted;
  String podStatus;
  String podPdfUrl;
  int podPdfSizeKb;
  int podPageCount;
  String attachedDocTypes;
  String podUploadedAt;

  LRModel({
    this.transporterId = 'TRN-01',
    this.lrNo = '',
    this.indentNo = '',
    this.date = '',
    this.lorryNo = '',
    this.tonnage = '16 MT',
    this.consignorName = '',
    this.consignorAddress = '',
    this.consignorGst = '',
    this.consigneeName = '',
    this.consigneeAddress = '',
    this.consigneeGst = '',
    this.fromCity = '',
    this.toCity = '',
    this.pkgs = '0',
    this.packingType = 'Carton',
    this.goodsDescription = 'Finished Goods / IMFL (Packed in Carton)',
    this.clientInvoiceNo = '',
    this.exciseTpNo = '',
    this.ewayBillNo = '',
    this.permitValidUntil = '',
    this.chargedTonnage = '16 MT',
    this.driverName = '',
    this.driverPhone = '',
    this.transporterName = 'LOGISTIC_MAX CARRIER',
    this.brokerName = '',
    this.gstMode = 'RCM',
    this.status = 'Loaded & Dispatched',
    this.isPrinted = false,
    this.podStatus = 'PENDING',
    this.podPdfUrl = '',
    this.podPdfSizeKb = 0,
    this.podPageCount = 0,
    this.attachedDocTypes = '',
    this.podUploadedAt = '',
  });
}

class FreightMemoModel {
  String transporterId;
  String memoNo;
  String lrNo;
  String indentNo;
  String date;
  String lorryNo;
  String tonnage;
  String brokerName;
  String brokerPan;
  double hireCharge;
  double advanceAmount;
  String advancePayeeRole;
  String advancePayeeName;
  String advanceAccountNo;
  String advanceIfsc;
  double actualAdvancePaid;
  String advanceUtr;
  String advanceDate;
  double balanceAmount;
  String balancePayeeRole;
  String balancePayeeName;
  String balanceAccountNo;
  String balanceIfsc;
  String status;

  FreightMemoModel({
    this.transporterId = 'TRN-01',
    this.memoNo = '',
    this.lrNo = '',
    this.indentNo = '',
    this.date = '',
    this.lorryNo = '',
    this.tonnage = '16 MT',
    this.brokerName = '',
    this.brokerPan = '',
    this.hireCharge = 0.0,
    this.advanceAmount = 0.0,
    this.advancePayeeRole = '',
    this.advancePayeeName = '',
    this.advanceAccountNo = '',
    this.advanceIfsc = '',
    this.actualAdvancePaid = 0.0,
    this.advanceUtr = '',
    this.advanceDate = '',
    this.balanceAmount = 0.0,
    this.balancePayeeRole = '',
    this.balancePayeeName = '',
    this.balanceAccountNo = '',
    this.balanceIfsc = '',
    this.status = 'Pending Accounts Advance',
  });
}

class BalanceSheetModel {
  String transporterId;
  String sheetNo;
  String date;
  String lrNo;
  String lorryNo;
  String brokerName;
  String destination;
  String reportingDate;
  String unloadingDate;
  int detentionDays;
  double detentionCharges;
  double unloadingVaraiCharges;
  double shortageBreakageCharges;
  double pendingBalanceAmount;
  double mamulCommission;
  double netPayableToBroker;
  String balanceBeneficiary;
  String balanceAccountNo;
  String balanceIfsc;
  double actualBalancePaid;
  String status;
  String paymentUtr;
  String paymentDate;
  String remarks;

  BalanceSheetModel({
    this.transporterId = 'TRN-01',
    this.sheetNo = '',
    this.date = '',
    this.lrNo = '',
    this.lorryNo = '',
    this.brokerName = '',
    this.destination = '',
    this.reportingDate = '',
    this.unloadingDate = '',
    this.detentionDays = 0,
    this.detentionCharges = 0.0,
    this.unloadingVaraiCharges = 0.0,
    this.shortageBreakageCharges = 0.0,
    this.pendingBalanceAmount = 0.0,
    this.mamulCommission = 30.0,
    this.netPayableToBroker = 0.0,
    this.balanceBeneficiary = '',
    this.balanceAccountNo = '',
    this.balanceIfsc = '',
    this.actualBalancePaid = 0.0,
    this.status = 'Submitted to Accounts',
    this.paymentUtr = '',
    this.paymentDate = '',
    this.remarks = '',
  });
}

// Relational Database Engine for Master Register Synthesizer
class RelationalMasterDatabase {
  static List<MasterBookingRecord> buildJoinedRegister({
    required List<IndentModel> indents,
    required List<LRModel> lrs,
    required List<FreightMemoModel> memos,
    required List<BalanceSheetModel> balanceSheets,
    List<ClientFreightInvoiceModel> invoices = const [],
  }) {
    final invoiceItemByLr = <String, MapEntry<ClientFreightInvoiceModel, FreightInvoiceItemModel>>{};
    for (var inv in invoices) {
      for (var it in inv.items) {
        invoiceItemByLr[it.lrNo.trim().toLowerCase()] = MapEntry(inv, it);
      }
    }
    List<MasterBookingRecord> records = [];

    final indentMap = {for (var ind in indents) ind.indentNo.trim().toLowerCase(): ind};
    final memoByLr = {for (var m in memos) m.lrNo.trim().toLowerCase(): m};
    final sheetByLr = {for (var s in balanceSheets) s.lrNo.trim().toLowerCase(): s};

    for (var lr in lrs) {
      final lrKey = lr.lrNo.trim().toLowerCase();
      final ind = indentMap[lr.indentNo.trim().toLowerCase()];
      final memo = memoByLr[lrKey];
      final sheet = sheetByLr[lrKey];

      double clientFreight = 21000.0;
      final tUpper = (lr.chargedTonnage.isNotEmpty ? lr.chargedTonnage : lr.tonnage).toUpperCase();
      if (tUpper.contains("9")) clientFreight = 21000.0;
      else if (tUpper.contains("12")) clientFreight = 25500.0;
      else if (tUpper.contains("16")) clientFreight = 29000.0;
      else if (tUpper.contains("18")) clientFreight = 33000.0;
      else if (tUpper.contains("21")) clientFreight = 38000.0;
      else if (tUpper.contains("25")) clientFreight = 44000.0;

      double labour = 500.0;
      double detFactory = 0.0;
      double detDest = sheet?.detentionCharges ?? 0.0;
      double varai = sheet?.unloadingVaraiCharges ?? 0.0;
      double other = 0.0;
      double shortage = sheet?.shortageBreakageCharges ?? 0.0;
      double mamul = sheet?.mamulCommission ?? 300.0;
      double totalBilled = clientFreight + labour + detFactory;

      double agreedHire = memo?.hireCharge ?? (ind?.hireCharge ?? 17000.0);
      double advAmt = memo?.advanceAmount ?? 16500.0;
      double actualAdv = (memo != null && memo.actualAdvancePaid > 0)
          ? memo.actualAdvancePaid
          : (memo?.advanceUtr.isNotEmpty == true ? advAmt : 0.0);

      double pendingBal = memo?.balanceAmount ?? (agreedHire - advAmt);
      if (sheet != null && sheet.pendingBalanceAmount > 0) {
        pendingBal = sheet.pendingBalanceAmount;
      }

      double actualBal = (sheet != null && sheet.actualBalancePaid > 0)
          ? sheet.actualBalancePaid
          : (sheet?.paymentUtr.isNotEmpty == true ? sheet!.netPayableToBroker : 0.0);

      final invEntry = invoiceItemByLr[lrKey];
      final String freightBillNumber = invEntry?.key.invoiceNo ?? '';
      final String freightBillDt = invEntry?.key.invoiceDate ?? '';
      final double freightBillAmt = invEntry?.value.totalAmount ?? 0.0;
      final double clientPaymentRecd = invEntry?.key.paymentReceived ?? 0.0;
      final double clientDeds = invEntry?.key.tdsDeducted ?? 0.0;
      final double totalDirectCost = agreedHire + varai + detDest + other - shortage;
      final double calculatedMargin = freightBillAmt > 0 ? (freightBillAmt - totalDirectCost) : 0.0;

      String tripLifecycleStatus = 'In Transit';
      if (freightBillNumber.isNotEmpty && (invEntry?.key.paymentStatus == 'Payment Received' || clientPaymentRecd > 0) && (sheet?.status == 'Approved & Paid')) {
        tripLifecycleStatus = 'Settled';
      } else if (freightBillNumber.isNotEmpty && (invEntry?.key.paymentStatus == 'Payment Received' || clientPaymentRecd > 0)) {
        tripLifecycleStatus = 'Client Paid / Balance Pending';
      } else if (freightBillNumber.isNotEmpty) {
        tripLifecycleStatus = 'Freight Bill Raised / Pending Payment';
      } else if (sheet?.status == 'Approved & Paid' || sheet?.paymentUtr.isNotEmpty == true) {
        tripLifecycleStatus = 'Balance Paid / Unbilled';
      } else if (sheet != null) {
        tripLifecycleStatus = 'Balance Sheet Submitted / Unbilled';
      } else if (memo?.status == 'Advance Paid' || memo?.advanceUtr.isNotEmpty == true) {
        tripLifecycleStatus = 'In Transit (Advance Remitted)';
      } else if (memo != null) {
        tripLifecycleStatus = 'Advance Pending Accounts';
      } else if (lr.isPrinted) {
        tripLifecycleStatus = 'LR Printed & Dispatched';
      }

      records.add(MasterBookingRecord(
        transporterId: lr.transporterId,
        indentNo: lr.indentNo.isNotEmpty ? lr.indentNo : (ind?.indentNo ?? ''),
        indentDate: ind?.date ?? lr.date,
        placementDate: ind?.placementDate ?? lr.date,
        lorryNo: lr.lorryNo,
        lrNo: lr.lrNo,
        lrDate: lr.date,
        pkgs: lr.pkgs.isNotEmpty ? lr.pkgs : (ind?.pkgs ?? '750'),
        weight: lr.chargedTonnage.trim().isNotEmpty
            ? lr.chargedTonnage.trim()
            : (lr.tonnage.trim().isNotEmpty
                ? lr.tonnage.trim()
                : (ind?.assignedTonnage.trim().isNotEmpty == true ? ind!.assignedTonnage.trim() : (ind?.requiredTonnage ?? '16 MT'))),
        consignor: lr.consignorName,
        consignorAddress: lr.consignorAddress,
        consignee: lr.consigneeName,
        consigneeAddress: lr.consigneeAddress,
        customerMaterialInvoiceNo: lr.clientInvoiceNo.isNotEmpty ? lr.clientInvoiceNo : (lr.exciseTpNo.isNotEmpty ? lr.exciseTpNo : ''),
        from: lr.fromCity,
        to: lr.toCity,
        brokerName: memo?.brokerName.isNotEmpty == true ? memo!.brokerName : (lr.brokerName.isNotEmpty ? lr.brokerName : (ind?.brokerName ?? '')),
        driverName: lr.driverName.isNotEmpty ? lr.driverName : (ind?.assignedDriverName ?? 'Driver'),
        driverMobile: lr.driverPhone.isNotEmpty ? lr.driverPhone : (ind?.assignedDriverPhone ?? ''),
        fmNo: memo?.memoNo ?? '',
        fmDate: memo?.date ?? '',
        agreedHire: agreedHire,
        advanceAmount: advAmt,
        advanceBeneficiary: memo?.advancePayeeName ?? (lr.driverName.isNotEmpty ? lr.driverName : 'Driver'),
        advanceAccountNo: memo?.advanceAccountNo ?? '',
        advanceIfsc: memo?.advanceIfsc ?? '',
        actualAdvancePaid: actualAdv,
        advancePaymentDate: memo?.advanceDate ?? '',
        advanceUtr: memo?.advanceUtr ?? '',
        pendingBalance: pendingBal,
        varai: varai,
        detentionFactory: detFactory,
        detentionDestination: detDest,
        otherCharges: other,
        breakage: shortage,
        mamul: mamul,
        balanceSheetNo: sheet?.sheetNo ?? '',
        balanceSheetDate: sheet?.date ?? '',
        balanceBeneficiary: sheet?.balanceBeneficiary.isNotEmpty == true ? sheet!.balanceBeneficiary : (memo?.balancePayeeName ?? 'Broker Bank Account'),
        balanceAccountNo: sheet?.balanceAccountNo.isNotEmpty == true ? sheet!.balanceAccountNo : (memo?.balanceAccountNo ?? ''),
        balanceIfsc: sheet?.balanceIfsc.isNotEmpty == true ? sheet!.balanceIfsc : (memo?.balanceIfsc ?? ''),
        actualBalancePaid: actualBal,
        balancePaymentDate: sheet?.paymentDate ?? '',
        balanceUtr: sheet?.paymentUtr ?? '',
        clientInvoiceNo: freightBillNumber,
        clientInvoiceDate: freightBillDt,
        clientInvoiceAmount: freightBillAmt,
        clientPaymentReceived: clientPaymentRecd,
        clientDeductions: clientDeds,
        clientRate: clientFreight,
        clientLabour: labour,
        totalClientBilled: freightBillAmt > 0 ? freightBillAmt : totalBilled,
        grossMargin: calculatedMargin,
        transporterOwnerName: lr.transporterName.trim().isNotEmpty ? lr.transporterName.trim() : 'LOGISTIC_MAX CARRIER',
        status: tripLifecycleStatus,
        remarks: sheet?.remarks ?? '',
        tpNo: lr.exciseTpNo,
        podStatus: lr.podStatus,
        podPdfUrl: lr.podPdfUrl,
      ));
    }

    DateTime parseSortDt(String raw) {
      final s = raw.trim();
      if (s.isEmpty) return DateTime(2099, 12, 31);
      final iso = DateTime.tryParse(s);
      if (iso != null) return DateTime(iso.year, iso.month, iso.day);
      final parts = s.split(RegExp(r'[/\-]'));
      if (parts.length == 3) {
        final d = int.tryParse(parts[0]) ?? 1;
        final m = int.tryParse(parts[1]) ?? 1;
        int y = int.tryParse(parts[2]) ?? 2026;
        if (y < 100) y += 2000;
        return DateTime(y, m, d);
      }
      return DateTime(2099, 12, 31);
    }

    int extractSerialNum(String code) {
      final m = RegExp(r'(\d+)\s*$').firstMatch(code.trim());
      return m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
    }

    records.sort((a, b) {
      final da = parseSortDt(a.lrDate.isNotEmpty ? a.lrDate : a.indentDate);
      final db = parseSortDt(b.lrDate.isNotEmpty ? b.lrDate : b.indentDate);
      final cmp = da.compareTo(db);
      if (cmp != 0) return cmp;
      final sa = extractSerialNum(a.lrNo);
      final sb = extractSerialNum(b.lrNo);
      if (sa != sb) return sa.compareTo(sb);
      return a.lrNo.compareTo(b.lrNo);
    });

    return records;
  }
}

// Client Freight Invoice with Multi-LR Support
class ClientFreightInvoiceModel {
  String transporterId;
  String invoiceNo;
  String invoiceDate;
  String clientName;
  String clientAddress;
  String clientGst;
  String billingOwnerName;
  List<FreightInvoiceItemModel> items;
  double totalFreight;
  double totalLabour;
  double totalDetention;
  double totalOthers;
  double grandTotal;
  String paymentStatus;
  double paymentReceived;
  double tdsDeducted;
  String paymentUtr;
  String paymentDate;
  String remarks;

  ClientFreightInvoiceModel({
    this.transporterId = 'TRN-01',
    required this.invoiceNo,
    required this.invoiceDate,
    required this.clientName,
    required this.clientAddress,
    this.clientGst = '',
    this.billingOwnerName = 'LOGISTIC_MAX CARRIER',
    required this.items,
    required this.totalFreight,
    this.totalLabour = 0.0,
    this.totalDetention = 0.0,
    this.totalOthers = 0.0,
    required this.grandTotal,
    this.paymentStatus = 'Pending Client Remittance',
    this.paymentReceived = 0.0,
    this.tdsDeducted = 0.0,
    this.paymentUtr = '',
    this.paymentDate = '',
    this.remarks = '',
  });
}

class FreightInvoiceItemModel {
  String lrNo;
  String lrDate;
  String clientInvoiceRef;
  String lorryNo;
  String weight;
  String destination;
  double freightRate;
  double labourCharges;
  int detentionDays;
  double detentionCharges;
  String otherChargesNarration;
  double otherChargesAmount;
  double totalAmount;

  FreightInvoiceItemModel({
    required this.lrNo,
    required this.lrDate,
    this.clientInvoiceRef = '',
    required this.lorryNo,
    required this.destination,
    required this.weight,
    required this.freightRate,
    this.labourCharges = 0.0,
    this.detentionDays = 0,
    this.detentionCharges = 0.0,
    this.otherChargesNarration = '',
    this.otherChargesAmount = 0.0,
    required this.totalAmount,
  });

  Map<String, dynamic> toMap() {
    return {
      'lrNo': lrNo,
      'lrDate': lrDate,
      'clientInvoiceRef': clientInvoiceRef,
      'lorryNo': lorryNo,
      'destination': destination,
      'weight': weight,
      'freightRate': freightRate,
      'labourCharges': labourCharges,
      'detentionDays': detentionDays,
      'detentionCharges': detentionCharges,
      'otherChargesNarration': otherChargesNarration,
      'otherChargesAmount': otherChargesAmount,
      'totalAmount': totalAmount,
    };
  }

  factory FreightInvoiceItemModel.fromMap(Map<String, dynamic> map) {
    return FreightInvoiceItemModel(
      lrNo: map['lrNo'] ?? '',
      lrDate: map['lrDate'] ?? '',
      clientInvoiceRef: map['clientInvoiceRef'] ?? '',
      lorryNo: map['lorryNo'] ?? '',
      destination: map['destination'] ?? '',
      weight: map['weight'] ?? '16 MT',
      freightRate: (map['freightRate'] as num?)?.toDouble() ?? 0.0,
      labourCharges: (map['labourCharges'] as num?)?.toDouble() ?? 0.0,
      detentionDays: (map['detentionDays'] as num?)?.toInt() ?? 0,
      detentionCharges: (map['detentionCharges'] as num?)?.toDouble() ?? 0.0,
      otherChargesNarration: map['otherChargesNarration'] ?? '',
      otherChargesAmount: (map['otherChargesAmount'] as num?)?.toDouble() ?? 0.0,
      totalAmount: (map['totalAmount'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

// Transporter Company Master (Owner Profile for Tax Invoices and LRs)
class TransporterOwnerProfileModel {
  String id;
  String transporterId;
  String companyName;
  String narration;
  String address;
  String gstin;
  String pan;
  String phone;
  String bankName;
  String bankAccountNo;
  String bankIfsc;
  String bankBranch;
  String lrPrefix;
  String customLrTerms;
  bool isPrimary;
  String setupPin;

  TransporterOwnerProfileModel({
    this.id = '',
    this.transporterId = 'TRN-01',
    this.companyName = 'LOGISTIC_MAX CARRIER',
    this.narration = 'Logistics & Industrial Freight Operators',
    this.address = 'MIDC Transport Nagar, Chhatrapati Sambhajinagar',
    this.gstin = '',
    this.pan = '',
    this.phone = '',
    this.bankName = 'HDFC Bank Ltd',
    this.bankAccountNo = '',
    this.bankIfsc = '',
    this.bankBranch = '',
    this.lrPrefix = 'LMX',
    this.customLrTerms = '',
    this.isPrimary = true,
    this.setupPin = '1111',
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'transporter_id': transporterId,
      'companyName': companyName,
      'narration': narration,
      'address': address,
      'gstin': gstin,
      'pan': pan,
      'phone': phone,
      'bankName': bankName,
      'bankAccountNo': bankAccountNo,
      'bankIfsc': bankIfsc,
      'bankBranch': bankBranch,
      'lrPrefix': lrPrefix,
      'customLrTerms': customLrTerms,
      'isPrimary': isPrimary,
      'setupPin': setupPin,
    };
  }

  factory TransporterOwnerProfileModel.fromMap(Map<String, dynamic> map) {
    return TransporterOwnerProfileModel(
      id: map['id'] ?? '',
      transporterId: map['transporter_id'] ?? 'TRN-01',
      companyName: map['companyName'] ?? map['company_name'] ?? 'LOGISTIC_MAX CARRIER',
      narration: map['narration'] ?? 'Logistics & Industrial Freight Operators',
      address: map['address'] ?? '',
      gstin: map['gstin'] ?? '',
      pan: map['pan'] ?? '',
      phone: map['phone'] ?? '',
      bankName: map['bankName'] ?? map['bank_name'] ?? 'HDFC Bank Ltd',
      bankAccountNo: map['bankAccountNo'] ?? map['bank_account_no'] ?? '',
      bankIfsc: map['bankIfsc'] ?? map['bank_ifsc'] ?? '',
      bankBranch: map['bankBranch'] ?? map['bank_branch'] ?? '',
      lrPrefix: map['lrPrefix'] ?? map['lr_prefix'] ?? 'LMX',
      customLrTerms: map['customLrTerms'] ?? map['custom_lr_terms'] ?? '',
      isPrimary: map['isPrimary'] ?? map['is_primary'] ?? false,
      setupPin: map['setupPin'] ?? map['setup_pin'] ?? '1111',
    );
  }
}