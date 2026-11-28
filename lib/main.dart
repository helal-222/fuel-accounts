import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'حساباتي',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        useMaterial3: true,
        fontFamily: 'Cairo',
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> _transactions = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final dbPath = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dbPath, 'accounts.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute(
            'CREATE TABLE transactions(id INTEGER PRIMARY KEY AUTOINCREMENT, quantity REAL, date TEXT, recipient TEXT, station TEXT, type TEXT)');
      },
    );
    final data = await db.query('transactions', orderBy: 'id DESC');
    setState(() {
      _transactions = data;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat('#,##0.##');
    double total = 0;
    for (var t in _transactions) {
      total += (t['quantity'] as num).toDouble();
    }

    return Scaffold(
      appBar: AppBar(title: const Text('حساباتي'), centerTitle: true),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            color: total < 0 ? Colors.red.shade50 : Colors.green.shade50,
            child: Text(
              'الرصيد الإجمالي: ${fmt.format(total)} لتر',
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: total < 0 ? Colors.red : Colors.green),
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(
            child: _transactions.isEmpty
                ? const Center(child: Text('لا توجد عمليات بعد'))
                : ListView.separated(
                    itemCount: _transactions.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final t = _transactions[i];
                      final q = (t['quantity'] as num).toDouble();
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor:
                              q < 0 ? Colors.red.shade50 : Colors.green.shade50,
                          child: Icon(q < 0 ? Icons.south_west : Icons.north_east,
                              color: q < 0 ? Colors.red : Colors.green),
                        ),
                        title: Text(t['recipient']),
                        subtitle: Text('${t['date']} - ${t['station']}'),
                        trailing: Text(
                          '${fmt.format(q)} لتر',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: q < 0 ? Colors.red : Colors.green,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.push(context,
              MaterialPageRoute(builder: (_) => const AddTransactionScreen()));
          _loadData();
        },
        icon: const Icon(Icons.add),
        label: const Text('عملية جديدة'),
      ),
    );
  }
}

class AddTransactionScreen extends StatefulWidget {
  const AddTransactionScreen({super.key});

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  final _q = TextEditingController();
  final _recip = TextEditingController();
  final _station = TextEditingController();
  String _type = 'صرف';
  String _date = DateFormat('yyyy-MM-dd').format(DateTime.now());

  Future<void> _save() async {
    if (_q.text.isEmpty || _recip.text.isEmpty) return;
    final raw = double.tryParse(_q.text) ?? 0;
    final qty = _type == 'صرف' ? -raw.abs() : raw.abs();

    final dbPath = await getDatabasesPath();
    final db = await openDatabase(p.join(dbPath, 'accounts.db'));
    await db.insert('transactions', {
      'quantity': qty,
      'date': _date,
      'recipient': _recip.text,
      'station': _station.text,
      'type': _type,
    });

    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إضافة عملية')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'صرف', label: Text('صرف')),
              ButtonSegment(value: 'وارد', label: Text('وارد')),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _recip,
            decoration: const InputDecoration(
              labelText: 'اسم المستلم',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _station,
            decoration: const InputDecoration(
              labelText: 'المحطة',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _q,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'الكمية',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _save,
            child: const Text('حفظ'),
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50)),
          ),
        ],
      ),
    );
  }
}
