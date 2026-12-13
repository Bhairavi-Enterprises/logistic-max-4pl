import 'package:flutter/material.dart';
import 'despatch_main.dart';
import 'fieldstaff_main.dart';
import 'accounts_main.dart';

void main() {
  runApp(const LogisticMaxUnifiedApp());
}

class LogisticMaxUnifiedApp extends StatelessWidget {
  const LogisticMaxUnifiedApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Logistic_Max 4PL Suite',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.indigo,
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const RoleSelectionScreen(),
    );
  }
}

class RoleSelectionScreen extends StatelessWidget {
  const RoleSelectionScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Logistic_Max 4PL Control Tower", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: Colors.indigo.shade900,
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              "Multi-Tenant 4PL Mobile Suite",
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.indigo),
            ),
            const SizedBox(height: 6),
            const Text(
              "Select a role module below to test live multi-tenant workflows:",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.blueGrey),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              icon: const Icon(Icons.factory),
              label: const Text("Factory Despatch Gate (Multi-Carrier)"),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade900, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16)),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DespatchHomeScreen(isTestingMode: true))),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              icon: const Icon(Icons.local_shipping),
              label: const Text("Carrier Field Staff Ops & POD Upload"),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blueGrey.shade800, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16)),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FieldStaffHomeScreen())),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              icon: const Icon(Icons.account_balance),
              label: const Text("Carrier Accounts & Owner Suite"),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.teal.shade800, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16)),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AccountsHomeScreen())),
            ),
          ],
        ),
      ),
    );
  }
}