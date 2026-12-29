
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BaluApp());
}

class BaluApp extends StatelessWidget {
  const BaluApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Balu Mass Smart AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.cyan,
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int selected = 0;
  Map<String, List<dynamic>> records = {
    'money': [],
    'emi': [],
    'office': [],
    'reminders': [],
  };

  @override
  void initState() {
    super.initState();
    loadData();
  }

  Future<void> loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('balu_smart_data');
    if (saved != null) {
      final decoded = jsonDecode(saved);
      setState(() {
        records = Map<String, List<dynamic>>.from(
          decoded.map((k, v) => MapEntry(k, List<dynamic>.from(v)),
        ));
      });
    }
  }

  Future<void> saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('balu_smart_data', jsonEncode(records));
    setState(() {});
  }

  void addRecord(String type) {
    final name = TextEditingController();
    final amount = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Add $type'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(
                labelText: 'Name / Details',
              ),
            ),
            TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Amount (₹)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              records[type]!.add({
                'name': name.text,
                'amount': amount.text,
                'date': DateTime.now().toIso8601String(),
              });
              saveData();
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      dashboard(),
      modulePage('Money Management', 'money'),
      modulePage('EMI & Bills', 'emi'),
      modulePage('Office Management', 'office'),
      modulePage('Reminders', 'reminders'),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('✦ Balu Mass Smart AI'),
      ),
      body: pages[selected],
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (value) {
          setState(() => selected = value);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet), label: 'Money'),
          NavigationDestination(
            icon: Icon(Icons.calendar_month), label: 'EMI'),
          NavigationDestination(
            icon: Icon(Icons.business), label: 'Office'),
          NavigationDestination(
            icon: Icon(Icons.notifications), label: 'Alerts'),
        ],
      ),
    );
  }

  Widget dashboard() {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'வணக்கம் Balu! 👋',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text('Your Personal Smart Assistant'),
        const SizedBox(height: 20),
        ...[
          ['Money Management', Icons.wallet, 1],
          ['EMI & Bills', Icons.calendar_month, 2],
          ['Office Management', Icons.business, 3],
          ['Reminders', Icons.notifications, 4],
        ].map((item) => Card(
          child: ListTile(
            leading: Icon(item[1] as IconData, color: Colors.cyan),
            title: Text(item[0] as String),
            trailing: const Icon(Icons.arrow_forward_ios),
            onTap: () => setState(
              () => selected = item[2] as int,
            ),
          ),
        )),
        const SizedBox(height: 15),
        const Card(
          child: ListTile(
            leading: Icon(Icons.mic, color: Colors.cyan),
            title: Text('Balu Voice Assistant'),
            subtitle: Text('Tamil Voice – Next development stage'),
          ),
        ),
      ],
    );
  }

  Widget modulePage(String title, String key) {
    final items = records[key] ?? [];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(title, style: const TextStyle(
          fontSize: 23, fontWeight: FontWeight.bold)),
        const SizedBox(height: 15),
        FilledButton.icon(
          onPressed: () => addRecord(key),
          icon: const Icon(Icons.add),
          label: const Text('Add New'),
        ),
        const SizedBox(height: 15),
        ...items.map((item) => Card(
          child: ListTile(
            title: Text(item['name'] ?? ''),
            subtitle: Text(item['amount'] ?? ''),
            leading: const Icon(Icons.receipt_long),
          ),
        )),
      ],
    );
  }
}
