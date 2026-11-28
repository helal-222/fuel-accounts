import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart';
import 'package:excel/excel.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF087F72),
        scaffoldBackgroundColor: const Color(0xFFF4F7F8),
        appBarTheme: const AppBarTheme(
          centerTitle: true,
          backgroundColor: Color(0xFFF4F7F8),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
        ),
      ),
      home: const MainNavigationScreen(),
    );
  }
}

// قاعدة البيانات والترقية مع الحفاظ على العمليات القديمة
class AppDatabase {
  static Future<Database> open() async {
    final path = await getDatabasesPath();

    return openDatabase(
      p.join(path, 'accounts.db'),
      version: 3,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE transactions(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            quantity REAL,
            date TEXT,
            recipient TEXT,
            station TEXT,
            type TEXT,
            account TEXT,
            item TEXT,
            time TEXT,
            notes TEXT
          )
        ''');

        await createExtraTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS stations(
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT UNIQUE
            )
          ''');

          await db.execute('''
            CREATE TABLE IF NOT EXISTS recipients(
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT UNIQUE
            )
          ''');
        }

        if (oldVersion < 3) {
          await addColumn(db, 'account', 'TEXT');
          await addColumn(db, 'item', 'TEXT');
          await addColumn(db, 'time', 'TEXT');
          await addColumn(db, 'notes', 'TEXT');

          await db.execute('''
            UPDATE transactions
            SET account = station
            WHERE account IS NULL OR account = ''
          ''');

          await createExtraTables(db);

          await db.execute('''
            INSERT OR IGNORE INTO accounts(name)
            SELECT DISTINCT station FROM transactions
            WHERE station IS NOT NULL AND station != ''
          ''');
        }
      },
    );
  }

  static Future<void> addColumn(
    DatabaseExecutor db,
    String name,
    String type,
  ) async {
    final columns = await db.rawQuery('PRAGMA table_info(transactions)');
    final exists = columns.any((c) => c['name'] == name);

    if (!exists) {
      await db.execute('ALTER TABLE transactions ADD COLUMN $name $type');
    }
  }

  static Future<void> createExtraTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS accounts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT UNIQUE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT UNIQUE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS stations(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT UNIQUE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS recipients(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT UNIQUE
      )
    ''');

    await db.insert(
      'items',
      {'name': 'بترول'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    await db.insert(
      'items',
      {'name': 'ديزل'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }
}

// التنقل الرئيسي
class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() =>
      _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int selected = 0;

  final pages = const [
    HomeScreen(),
    AccountsScreen(),
    ReportsScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: selected,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (i) {
          setState(() => selected = i);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'الرئيسية',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            label: 'الحسابات',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            label: 'التقارير',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            label: 'الإعدادات',
          ),
        ],
      ),
    );
  }
}
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> transactions = [];
  bool loading = true;

  double get balance => transactions.fold(
        0,
        (s, t) => s + (t['quantity'] as num).toDouble(),
      );

  double get incoming => transactions
      .where((t) => (t['quantity'] as num) > 0)
      .fold(0, (s, t) => s + (t['quantity'] as num).toDouble());

  double get outgoing => transactions
      .where((t) => (t['quantity'] as num) < 0)
      .fold(0, (s, t) => s + (t['quantity'] as num).abs().toDouble());

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final db = await AppDatabase.open();
    final rows = await db.query(
      'transactions',
      orderBy: 'id DESC',
    );

    if (!mounted) return;
    setState(() {
      transactions = rows;
      loading = false;
    });
  }

  Future<void> deleteTransaction(int id) async {
    final db = await AppDatabase.open();
    await db.delete(
      'transactions',
      where: 'id = ?',
      whereArgs: [id],
    );
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat('#,##0.##');

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'حساباتي',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFF087F72),
                          Color(0xFF075B55),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'الرصيد الإجمالي',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${fmt.format(balance)} لتر',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: summaryCard(
                          'الوارد',
                          incoming,
                          Colors.green,
                          Icons.south_west,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: summaryCard(
                          'الصرف',
                          outgoing,
                          Colors.red,
                          Icons.north_east,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'آخر العمليات',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text('${transactions.length} عملية'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (transactions.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(35),
                      child: Center(
                        child: Text('لا توجد عمليات مسجلة'),
                      ),
                    ),
                  ...transactions.map((t) {
                    final q = (t['quantity'] as num).toDouble();

                    return Card(
                      margin: const EdgeInsets.only(bottom: 9),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: q >= 0
                              ? Colors.green.shade50
                              : Colors.red.shade50,
                          child: Icon(
                            q >= 0
                                ? Icons.arrow_downward
                                : Icons.arrow_upward,
                            color: q >= 0 ? Colors.green : Colors.red,
                          ),
                        ),
                        title: Text('${t['recipient']}'),
                        subtitle: Text(
                          '${t['account'] ?? t['station']} • ${t['date']}',
                        ),
                        trailing: Text(
                          '${fmt.format(q)} لتر',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: q >= 0 ? Colors.green : Colors.red,
                          ),
                        ),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AddTransactionScreen(
                                existing: t,
                              ),
                            ),
                          );
                          load();
                        },
                        onLongPress: () async {
                          final yes = await showDialog<bool>(
                            context: context,
                            builder: (_) => AlertDialog(
                              title: const Text('حذف العملية'),
                              content: const Text(
                                'هل تريد حذف هذه العملية؟',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('إلغاء'),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, true),
                                  child: const Text('حذف'),
                                ),
                              ],
                            ),
                          );

                          if (yes == true) {
                            await deleteTransaction(t['id'] as int);
                          }
                        },
                      ),
                    );
                  }),
                  const SizedBox(height: 80),
                ],
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const AddTransactionScreen(),
            ),
          );
          load();
        },
        icon: const Icon(Icons.add),
        label: const Text('عملية جديدة'),
      ),
    );
  }
}

Widget summaryCard(
  String title,
  double value,
  Color color,
  IconData icon,
) {
  return Card(
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        children: [
          Icon(icon, color: color, size: 27),
          const SizedBox(height: 8),
          Text(title),
          const SizedBox(height: 5),
          Text(
            NumberFormat('#,##0.##').format(value),
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          const Text('لتر'),
        ],
      ),
    ),
  );
}

// شاشة الحسابات والمحطات
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  List<Map<String, dynamic>> accounts = [];
  String filter = 'الحسابات';
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final db = await AppDatabase.open();
    final table = filter == 'الحسابات' ? 'accounts' : 'stations';
    final rows = await db.query(table, orderBy: 'name');

    if (!mounted) return;
    setState(() {
      accounts = rows;
      loading = false;
    });
  }

  Future<void> addAccount() async {
    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('إضافة $filter جديد'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'اسم الحساب',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, controller.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || name.isEmpty) return;

    final db = await AppDatabase.open();
    final table = filter == 'الحسابات' ? 'accounts' : 'stations';

    await db.insert(
      table,
      {'name': name},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    await load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الحسابات')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'الحسابات',
                  label: Text('الحسابات'),
                  icon: Icon(Icons.account_balance_wallet),
                ),
                ButtonSegment(
                  value: 'المحطات',
                  label: Text('المحطات'),
                  icon: Icon(Icons.local_gas_station),
                ),
              ],
              selected: {filter},
              onSelectionChanged: (s) {
                setState(() {
                  filter = s.first;
                  loading = true;
                });
                load();
              },
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : accounts.isEmpty
                    ? const Center(
                        child: Text('لا توجد حسابات بعد'),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: accounts.length,
                        itemBuilder: (context, i) {
                          final account = accounts[i];
                          final name = account['name'].toString();

                          return Card(
                            child: ListTile(
                              leading: const CircleAvatar(
                                child: Icon(Icons.account_balance),
                              ),
                              title: Text(
                                name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              trailing: const Icon(Icons.chevron_left),
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => AccountDetailsScreen(
                                      name: name,
                                      isStation: filter == 'المحطات',
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addAccount,
        icon: const Icon(Icons.add),
        label: const Text('إضافة حساب'),
      ),
    );
  }
}
class AccountDetailsScreen extends StatelessWidget {
  final String name;
  final bool isStation;

  const AccountDetailsScreen({
    super.key,
    required this.name,
    required this.isStation,
  });

  Future<List<Map<String, dynamic>>> getRows() async {
    final db = await AppDatabase.open();
    return db.query(
      'transactions',
      where: '${isStation ? 'station' : 'account'} = ?',
      whereArgs: [name],
      orderBy: 'date DESC, id DESC',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: getRows(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final rows = snapshot.data!;
          final total = rows.fold<double>(
            0,
            (s, t) => s + (t['quantity'] as num).toDouble(),
          );

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const Text('رصيد الحساب'),
                      const SizedBox(height: 8),
                      Text(
                        '${NumberFormat('#,##0.##').format(total)} لتر',
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 15),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'العمليات',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    tooltip: 'مشاركة كشف الحساب',
                    onPressed: () async {
                      await shareAccount(context, name, rows);
                    },
                    icon: const Icon(Icons.share),
                  ),
                ],
              ),
              if (rows.isEmpty)
                const Center(child: Text('لا توجد عمليات')),
              ...rows.map((t) {
                final q = (t['quantity'] as num).toDouble();

                return Card(
                  child: ListTile(
                    title: Text('${t['recipient']}'),
                    subtitle: Text(
                      '${t['date']} ${t['time'] ?? ''}\n'
                      '${t['item'] ?? ''} • ${t['notes'] ?? ''}',
                    ),
                    isThreeLine: true,
                    trailing: Text(
                      '${NumberFormat('#,##0.##').format(q)} لتر',
                      style: TextStyle(
                        color: q < 0 ? Colors.red : Colors.green,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onLongPress: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AddTransactionScreen(
                            existing: t,
                          ),
                        ),
                      );
                      (context as Element).markNeedsBuild();
                    },
                  ),
                );
              }),
            ],
          );
        },
      ),
    );
  }
}

// إضافة وتعديل العمليات
class AddTransactionScreen extends StatefulWidget {
  final Map<String, dynamic>? existing;

  const AddTransactionScreen({super.key, this.existing});

  @override
  State<AddTransactionScreen> createState() =>
      _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  final quantityController = TextEditingController();
  final recipientController = TextEditingController();
  final notesController = TextEditingController();

  String type = 'صرف';
  String? account;
  String? station;
  String item = 'بترول';

  DateTime selectedDate = DateTime.now();
  TimeOfDay selectedTime = TimeOfDay.now();

  List<String> accounts = [];
  List<String> stations = [];
  List<String> items = [];
  List<String> suggestions = [];

  bool loading = true;

  @override
  void initState() {
    super.initState();

    final t = widget.existing;

    if (t != null) {
      quantityController.text =
          (t['quantity'] as num).abs().toString();
      recipientController.text = '${t['recipient'] ?? ''}';
      notesController.text = '${t['notes'] ?? ''}';
      type = (t['quantity'] as num) < 0 ? 'صرف' : 'وارد';
      account = t['account']?.toString();
      station = t['station']?.toString();
      item = t['item']?.toString() ?? 'بترول';

      try {
        selectedDate = DateTime.parse('${t['date']}');
      } catch (_) {}

      try {
        final parts = '${t['time'] ?? ''}'.split(':');
        if (parts.length == 2) {
          selectedTime = TimeOfDay(
            hour: int.parse(parts[0]),
            minute: int.parse(parts[1]),
          );
        }
      } catch (_) {}
    }

    loadLists();
  }

  Future<void> loadLists() async {
    final db = await AppDatabase.open();

    final a = await db.query('accounts', orderBy: 'name');
    final s = await db.query('stations', orderBy: 'name');
    final i = await db.query('items', orderBy: 'name');
    final r = await db.query('transactions', columns: ['recipient']);

    if (!mounted) return;

    setState(() {
      accounts = a.map((e) => e['name'].toString()).toList();
      stations = s.map((e) => e['name'].toString()).toList();
      items = i.map((e) => e['name'].toString()).toList();

      suggestions = r
          .map((e) => e['recipient'].toString())
          .where((e) => e.trim().isNotEmpty)
          .toSet()
          .toList();

      if (items.isEmpty) {
        items = ['بترول', 'ديزل'];
      }

      loading = false;
    });
  }

  Future<void> addNewName(String table, String title) async {
    final controller = TextEditingController();

    final value = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'الاسم'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, controller.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (value == null || value.isEmpty) return;

    final db = await AppDatabase.open();

    await db.insert(
      table,
      {'name': value},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    await loadLists();

    if (!mounted) return;

    setState(() {
      if (table == 'accounts') account = value;
      if (table == 'stations') station = value;
      if (table == 'items') item = value;
    });
  }

  Future<void> chooseDate() async {
    final result = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      locale: const Locale('ar'),
    );

    if (result != null) {
      setState(() => selectedDate = result);
    }
  }

  Future<void> chooseTime() async {
    final result = await showTimePicker(
      context: context,
      initialTime: selectedTime,
    );

    if (result != null) {
      setState(() => selectedTime = result);
    }
  }

  Future<void> save() async {
    final raw = double.tryParse(
      quantityController.text.trim().replaceAll(',', '.'),
    );

    if (raw == null || raw <= 0) {
      showMessage('أدخل كمية صحيحة');
      return;
    }

    if (account == null || account!.isEmpty) {
      showMessage('اختر الحساب');
      return;
    }

    if (station == null || station!.isEmpty) {
      showMessage('اختر المحطة');
      return;
    }

    final quantity = type == 'صرف' ? -raw.abs() : raw.abs();

    final db = await AppDatabase.open();

    final data = {
      'quantity': quantity,
      'date': DateFormat('yyyy-MM-dd').format(selectedDate),
      'time':
          '${selectedTime.hour.toString().padLeft(2, '0')}:'
          '${selectedTime.minute.toString().padLeft(2, '0')}',
      'recipient': recipientController.text.trim(),
      'station': station,
      'account': account,
      'item': item,
      'type': type,
      'notes': notesController.text.trim(),
    };

    if (widget.existing == null) {
      await db.insert('transactions', data);
    } else {
      await db.update(
        'transactions',
        data,
        where: 'id = ?',
        whereArgs: [widget.existing!['id']],
      );
    }

    if (!mounted) return;
    Navigator.pop(context);
  }

  void showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  @override
  void dispose() {
    quantityController.dispose();
    recipientController.dispose();
    notesController.dispose();
    super.dispose();
  }

  Widget nameDropdown({
    required String label,
    required String? value,
    required List<String> values,
    required ValueChanged<String?> onChanged,
    required VoidCallback onAdd,
    required IconData icon,
  }) {
    return Column(
      children: [
        DropdownButtonFormField<String>(
          value: values.contains(value) ? value : null,
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: Icon(icon),
          ),
          items: values.map((v) {
            return DropdownMenuItem(
              value: v,
              child: Text(v),
            );
          }).toList(),
          onChanged: onChanged,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: Text('إضافة $label'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'عملية جديدة' : 'تعديل عملية'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'صرف',
                      label: Text('صرف'),
                      icon: Icon(Icons.north_east),
                    ),
                    ButtonSegment(
                      value: 'وارد',
                      label: Text('وارد'),
                      icon: Icon(Icons.south_west),
                    ),
                  ],
                  selected: {type},
                  onSelectionChanged: (s) {
                    setState(() => type = s.first);
                  },
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: quantityController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'الكمية باللتر',
                    prefixIcon: Icon(Icons.local_gas_station),
                  ),
                ),
                const SizedBox(height: 15),
                nameDropdown(
                  label: 'الحساب',
                  value: account,
                  values: accounts,
                  icon: Icons.account_balance_wallet,
                  onChanged: (v) => setState(() => account = v),
                  onAdd: () => addNewName('accounts', 'إضافة حساب'),
                ),
                nameDropdown(
                  label: 'المحطة',
                  value: station,
                  values: stations,
                  icon: Icons.local_gas_station,
                  onChanged: (v) => setState(() => station = v),
                  onAdd: () => addNewName('stations', 'إضافة محطة'),
                ),
                DropdownButtonFormField<String>(
                  value: items.contains(item) ? item : items.first,
                  decoration: const InputDecoration(
                    labelText: 'الصنف',
                    prefixIcon: Icon(Icons.category),
                  ),
                  items: items.map((v) {
                    return DropdownMenuItem(
                      value: v,
                      child: Text(v),
                    );
                  }).toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => item = v);
                  },
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => addNewName('items', 'إضافة صنف'),
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة صنف جديد'),
                  ),
                ),
                Autocomplete<String>(
                  initialValue: TextEditingValue(
                    text: recipientController.text,
                  ),
                  optionsBuilder: (value) {
                    if (value.text.isEmpty) return suggestions;
                    return suggestions.where(
                      (s) => s.contains(value.text),
                    );
                  },
                  onSelected: (value) {
                    recipientController.text = value;
                  },
                  fieldViewBuilder: (
                    context,
                    controller,
                    focusNode,
                    onSubmit,
                  ) {
                    controller.text = recipientController.text;
                    return TextField(
                      controller: controller,
                      focusNode: focusNode,
                      decoration: const InputDecoration(
                        labelText: 'اسم المستلم',
                        prefixIcon: Icon(Icons.person),
                      ),
                      onChanged: (v) {
                        recipientController.text = v;
                      },
                    );
                  },
                ),
                const SizedBox(height: 15),
                TextField(
                  controller: notesController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'التفاصيل والملاحظات',
                    alignLabelWithHint: true,
                    prefixIcon: Icon(Icons.notes),
                  ),
                ),
                const SizedBox(height: 15),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.calendar_month),
                    title: const Text('التاريخ'),
                    subtitle: Text(
                      DateFormat('yyyy-MM-dd').format(selectedDate),
                    ),
                    onTap: chooseDate,
                  ),
                ),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.access_time),
                    title: const Text('الوقت'),
                    subtitle: Text(selectedTime.format(context)),
                    onTap: chooseTime,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: save,
                  icon: const Icon(Icons.save),
                  label: const Text('حفظ العملية'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                  ),
                ),
              ],
            ),
    );
  }
}
// التقارير اليومية والأسبوعية والشهرية والسنوية
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String period = 'يومي';
  List<Map<String, dynamic>> transactions = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final db = await AppDatabase.open();
    final rows = await db.query(
      'transactions',
      orderBy: 'date DESC, id DESC',
    );

    if (!mounted) return;
    setState(() {
      transactions = rows;
      loading = false;
    });
  }

  DateTime dateOf(dynamic value) {
    try {
      return DateTime.parse(value.toString());
    } catch (_) {
      return DateTime(2000);
    }
  }

  List<Map<String, dynamic>> get grouped {
    final now = DateTime.now();
    final result = <String, Map<String, dynamic>>{};

    for (final t in transactions) {
      final d = dateOf(t['date']);
      String key;

      if (period == 'يومي') {
        if (d.year != now.year || d.month != now.month) continue;
        key = DateFormat('yyyy-MM-dd').format(d);
      } else if (period == 'أسبوعي') {
        final monday = d.subtract(Duration(days: d.weekday - 1));
        final start = DateTime(monday.year, monday.month, monday.day);
        if (start.isAfter(now)) continue;
        if (start.isBefore(DateTime(now.year, now.month, 1))) continue;
        key = DateFormat('yyyy-MM-dd').format(start);
      } else if (period == 'شهري') {
        if (d.year != now.year) continue;
        key = DateFormat('yyyy-MM').format(d);
      } else {
        key = '${d.year}';
      }

      result.putIfAbsent(key, () => {
            'key': key,
            'incoming': 0.0,
            'outgoing': 0.0,
            'rows': <Map<String, dynamic>>[],
          });

      final q = (t['quantity'] as num).toDouble();

      if (q >= 0) {
        result[key]!['incoming'] =
            (result[key]!['incoming'] as double) + q;
      } else {
        result[key]!['outgoing'] =
            (result[key]!['outgoing'] as double) + q.abs();
      }

      (result[key]!['rows'] as List).add(t);
    }

    final list = result.values.toList()
      ..sort((a, b) => b['key'].compareTo(a['key']));

    return list;
  }

  String periodTitle(String key) {
    if (period == 'يومي') return key;
    if (period == 'أسبوعي') {
      final start = DateTime.parse(key);
      final end = start.add(const Duration(days: 6));
      return '${DateFormat('yyyy-MM-dd').format(start)} إلى '
          '${DateFormat('yyyy-MM-dd').format(end)}';
    }
    if (period == 'شهري') return key;
    return 'السنة $key';
  }

  void openGroup(Map<String, dynamic> group) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReportDetailsScreen(
          title: periodTitle(group['key']),
          rows: List<Map<String, dynamic>>.from(group['rows']),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat('#,##0.##');

    return Scaffold(
      appBar: AppBar(
        title: const Text('التقارير'),
        actions: [
          IconButton(
            onPressed: load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'اختر نوع التقرير',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: ['يومي', 'أسبوعي', 'شهري', 'سنوي']
                      .map((v) => ChoiceChip(
                            label: Text(v),
                            selected: period == v,
                            onSelected: (_) {
                              setState(() => period = v);
                            },
                          ))
                      .toList(),
                ),
                const SizedBox(height: 18),
                if (grouped.isEmpty)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(30),
                      child: Text('لا توجد تقارير لهذه الفترة'),
                    ),
                  ),
                ...grouped.map((g) {
                  final incoming = g['incoming'] as double;
                  final outgoing = g['outgoing'] as double;

                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => openGroup(g),
                      child: Padding(
                        padding: const EdgeInsets.all(15),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    periodTitle(g['key']),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                                const Icon(Icons.chevron_left),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'الوارد: ${fmt.format(incoming)} لتر',
                                    style: const TextStyle(
                                      color: Colors.green,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    'الصرف: ${fmt.format(outgoing)} لتر',
                                    style: const TextStyle(
                                      color: Colors.red,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'الصافي: ${fmt.format(incoming - outgoing)} لتر',
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
    );
  }
}

class ReportDetailsScreen extends StatelessWidget {
  final String title;
  final List<Map<String, dynamic>> rows;

  const ReportDetailsScreen({
    super.key,
    required this.title,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            tooltip: 'مشاركة التقرير',
            icon: const Icon(Icons.share),
            onPressed: () async {
              await shareAccount(context, title, rows);
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: rows.map((t) {
          final q = (t['quantity'] as num).toDouble();

          return Card(
            child: ListTile(
              title: Text('${t['recipient']}'),
              subtitle: Text(
                '${t['date']} • ${t['time'] ?? ''}\n'
                '${t['account'] ?? ''} • ${t['item'] ?? ''}\n'
                '${t['notes'] ?? ''}',
              ),
              isThreeLine: true,
              trailing: Text(
                '${NumberFormat('#,##0.##').format(q)} لتر',
                style: TextStyle(
                  color: q < 0 ? Colors.red : Colors.green,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// الإعدادات وكشف حساب المستلم خلال فترة
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final nameController = TextEditingController();
  List<String> recipients = [];
  String? selectedRecipient;
  DateTime from = DateTime.now().subtract(const Duration(days: 30));
  DateTime to = DateTime.now();

  @override
  void initState() {
    super.initState();
    loadRecipients();
  }

  Future<void> loadRecipients() async {
    final db = await AppDatabase.open();
    final rows = await db.query('transactions', columns: ['recipient']);

    if (!mounted) return;

    setState(() {
      recipients = rows
          .map((e) => e['recipient'].toString())
          .where((e) => e.trim().isNotEmpty)
          .toSet()
          .toList()
        ..sort();
    });
  }

  Future<void> chooseRange() async {
    final result = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: DateTimeRange(start: from, end: to),
      locale: const Locale('ar'),
    );

    if (result != null) {
      setState(() {
        from = result.start;
        to = result.end;
      });
    }
  }

  Future<void> showStatement() async {
    if (selectedRecipient == null) return;

    final db = await AppDatabase.open();
    final all = await db.query(
      'transactions',
      where: 'recipient = ?',
      whereArgs: [selectedRecipient],
      orderBy: 'date DESC',
    );

    final rows = all.where((t) {
      try {
        final d = DateTime.parse('${t['date']}');
        final start = DateTime(from.year, from.month, from.day);
        final end = DateTime(to.year, to.month, to.day, 23, 59, 59);
        return !d.isBefore(start) && !d.isAfter(end);
      } catch (_) {
        return false;
      }
    }).toList();

    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReportDetailsScreen(
          title: 'كشف ${selectedRecipient!}',
          rows: rows,
        ),
      ),
    );
  }

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'كشف حساب المستلم',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 15),
          DropdownButtonFormField<String>(
            value: selectedRecipient,
            decoration: const InputDecoration(
              labelText: 'اختر اسم المستلم',
              prefixIcon: Icon(Icons.person_search),
            ),
            items: recipients.map((r) {
              return DropdownMenuItem(
                value: r,
                child: Text(r),
              );
            }).toList(),
            onChanged: (v) {
              setState(() => selectedRecipient = v);
            },
          ),
          const SizedBox(height: 15),
          OutlinedButton.icon(
            onPressed: chooseRange,
            icon: const Icon(Icons.date_range),
            label: Text(
              '${DateFormat('yyyy-MM-dd').format(from)} إلى '
              '${DateFormat('yyyy-MM-dd').format(to)}',
            ),
          ),
          const SizedBox(height: 15),
          FilledButton.icon(
            onPressed: showStatement,
            icon: const Icon(Icons.search),
            label: const Text('عرض كشف الحساب'),
          ),
          const Divider(height: 35),
          const Text(
            'إدارة الأصناف',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: () async {
              final controller = TextEditingController();

              final value = await showDialog<String>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('إضافة صنف جديد'),
                  content: TextField(
                    controller: controller,
                    decoration: const InputDecoration(
                      labelText: 'اسم الصنف',
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('إلغاء'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(
                        context,
                        controller.text.trim(),
                      ),
                      child: const Text('حفظ'),
                    ),
                  ],
                ),
              );

              controller.dispose();

              if (value == null || value.isEmpty) return;

              final db = await AppDatabase.open();
              await db.insert(
                'items',
                {'name': value},
                conflictAlgorithm: ConflictAlgorithm.ignore,
              );

              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تمت إضافة الصنف')),
                );
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('إضافة صنف'),
          ),
        ],
      ),
    );
  }
}

// مشاركة حساب محدد PDF أو Excel
Future<void> shareAccount(
  BuildContext context,
  String accountName,
  List<Map<String, dynamic>> rows,
) async {
  if (rows.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('لا توجد عمليات للمشاركة')),
    );
    return;
  }

  final format = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.picture_as_pdf),
            title: const Text('مشاركة PDF'),
            onTap: () => Navigator.pop(context, 'pdf'),
          ),
          ListTile(
            leading: const Icon(Icons.table_chart),
            title: const Text('مشاركة Excel'),
            onTap: () => Navigator.pop(context, 'excel'),
          ),
        ],
      ),
    ),
  );

  if (format == null) return;

  final safeName = accountName.replaceAll(
    RegExp(r'[\\/:*?"<>|]'),
    '_',
  );

  if (format == 'excel') {
    final excel = Excel.createExcel();
    final sheet = excel['$safeName'];

    sheet.appendRow([
      TextCellValue('التاريخ'),
      TextCellValue('الوقت'),
      TextCellValue('الحساب'),
      TextCellValue('المستلم'),
      TextCellValue('المحطة'),
      TextCellValue('الصنف'),
      TextCellValue('النوع'),
      TextCellValue('التفاصيل والملاحظات'),
      TextCellValue('الكمية'),
    ]);

    for (final t in rows) {
      sheet.appendRow([
        TextCellValue('${t['date'] ?? ''}'),
        TextCellValue('${t['time'] ?? ''}'),
        TextCellValue('${t['account'] ?? ''}'),
        TextCellValue('${t['recipient'] ?? ''}'),
        TextCellValue('${t['station'] ?? ''}'),
        TextCellValue('${t['item'] ?? ''}'),
        TextCellValue('${t['type'] ?? ''}'),
        TextCellValue('${t['notes'] ?? ''}'),
        DoubleCellValue(
          (t['quantity'] as num).toDouble(),
        ),
      ]);
    }

    final bytes = excel.save();
    if (bytes == null) return;

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/كشف_$safeName.xlsx');
    await file.writeAsBytes(bytes);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'كشف حساب $accountName',
    );
  } else {
    final pdf = pw.Document();
    final font = await PdfGoogleFonts.cairoRegular();

    final incoming = rows
        .where((t) => (t['quantity'] as num) > 0)
        .fold<double>(
          0,
          (s, t) => s + (t['quantity'] as num).toDouble(),
        );

    final outgoing = rows
        .where((t) => (t['quantity'] as num) < 0)
        .fold<double>(
          0,
          (s, t) => s + (t['quantity'] as num).abs().toDouble(),
        );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        theme: pw.ThemeData.withFont(base: font),
        build: (context) => [
          pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text(
                  'كشف حساب $accountName',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 15),
                pw.Text('إجمالي الوارد: ${incoming.toStringAsFixed(2)} لتر'),
                pw.Text('إجمالي الصرف: ${outgoing.toStringAsFixed(2)} لتر'),
                pw.Text(
                  'الصافي: ${(incoming - outgoing).toStringAsFixed(2)} لتر',
                ),
                pw.SizedBox(height: 15),
                pw.Table.fromTextArray(
                  headers: [
                    'التاريخ',
                    'الوقت',
                    'المستلم',
                    'المحطة',
                    'الصنف',
                    'النوع',
                    'الكمية',
                    'الملاحظات',
                  ],
                  data: rows.map((t) => [
                    '${t['date'] ?? ''}',
                    '${t['time'] ?? ''}',
                    '${t['recipient'] ?? ''}',
                    '${t['station'] ?? ''}',
                    '${t['item'] ?? ''}',
                    '${t['type'] ?? ''}',
                    '${t['quantity'] ?? ''}',
                    '${t['notes'] ?? ''}',
                  ]).toList(),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    await Printing.sharePdf(
      bytes: await pdf.save(),
      filename: 'كشف_$safeName.pdf',
    );
  }
}
