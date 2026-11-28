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
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF087F72),
        ),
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

// قاعدة البيانات مع الحفاظ على العمليات القديمة
class AppDatabase {
  static Future<Database> open() async {
    final path = await getDatabasesPath();

    return openDatabase(
      p.join(path, 'accounts.db'),
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE transactions(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            quantity REAL,
            date TEXT,
            recipient TEXT,
            station TEXT,
            type TEXT
          )
        ''');

        await db.execute('''
          CREATE TABLE stations(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT UNIQUE
          )
        ''');

        await db.execute('''
          CREATE TABLE recipients(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT UNIQUE
          )
        ''');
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
      },
    );
  }
}
class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() =>
      _MainNavigationScreenState();
}

class _MainNavigationScreenState
    extends State<MainNavigationScreen> {
  int selected = 0;

  final pages = const [
    HomeScreen(),
    AccountsScreen(),
    ReportsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: pages[selected],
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
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'الحسابات',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: 'التقارير',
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
        (sum, t) => sum + (t['quantity'] as num).toDouble(),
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
      orderBy: 'date DESC, id DESC',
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

  Future<void> exportExcel() async {
    if (transactions.isEmpty) {
      message('لا توجد عمليات للتصدير');
      return;
    }

    final excel = Excel.createExcel();
    final sheet = excel['تقرير الحسابات'];

    sheet.appendRow([
      TextCellValue('التاريخ'),
      TextCellValue('المستلم'),
      TextCellValue('المحطة'),
      TextCellValue('النوع'),
      TextCellValue('الكمية'),
    ]);

    for (final t in transactions) {
      sheet.appendRow([
        TextCellValue('${t['date']}'),
        TextCellValue('${t['recipient']}'),
        TextCellValue('${t['station']}'),
        TextCellValue('${t['type']}'),
        DoubleCellValue((t['quantity'] as num).toDouble()),
      ]);
    }

    final bytes = excel.save();
    if (bytes == null) return;

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/fuel_accounts.xlsx');
    await file.writeAsBytes(bytes);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'تقرير حساباتي',
    );
  }

  void message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(value)),
    );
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
        actions: [
          IconButton(
            tooltip: 'تصدير Excel',
            onPressed: exportExcel,
            icon: const Icon(Icons.file_download_outlined),
          ),
        ],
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
                          fmt,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: summaryCard(
                          'الصرف',
                          outgoing,
                          Colors.red,
                          Icons.north_east,
                          fmt,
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
                    final positive = q >= 0;

                    return Card(
                      margin: const EdgeInsets.only(bottom: 9),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: positive
                              ? Colors.green.shade50
                              : Colors.red.shade50,
                          child: Icon(
                            positive
                                ? Icons.arrow_downward
                                : Icons.arrow_upward,
                            color: positive
                                ? Colors.green
                                : Colors.red,
                          ),
                        ),
                        title: Text(
                          '${t['recipient']}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: Text(
                          '${t['station']} • ${t['date']}',
                        ),
                        trailing: Text(
                          '${fmt.format(q)} لتر',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: positive ? Colors.green : Colors.red,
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
  NumberFormat fmt,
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
            fmt.format(value),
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
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  List<Map<String, dynamic>> transactions = [];
  String filter = 'المحطات';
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
      orderBy: 'date DESC',
    );

    if (!mounted) return;
    setState(() {
      transactions = rows;
      loading = false;
    });
  }

  Future<void> addAccount() async {
    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('إضافة ${filter == 'المحطات' ? 'محطة' : 'مستلم'}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'الاسم',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context, controller.text.trim());
            },
            child: const Text('إضافة'),
          ),
        ],
      ),
    );

    if (name == null || name.isEmpty) return;

    final db = await AppDatabase.open();
    final table = filter == 'المحطات' ? 'stations' : 'recipients';

    try {
      await db.insert(
        table,
        {'name': name},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تمت إضافة الاسم')),
        );
      }
    } catch (_) {}

    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final names = <String>{};

    for (final t in transactions) {
      final value = filter == 'المحطات'
          ? t['station']
          : t['recipient'];

      if (value != null && value.toString().trim().isNotEmpty) {
        names.add(value.toString());
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('الحسابات')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'المحطات',
                        label: Text('المحطات'),
                        icon: Icon(Icons.local_gas_station),
                      ),
                      ButtonSegment(
                        value: 'المستلمون',
                        label: Text('المستلمون'),
                        icon: Icon(Icons.people),
                      ),
                    ],
                    selected: {filter},
                    onSelectionChanged: (s) {
                      setState(() => filter = s.first);
                    },
                  ),
                ),
                Expanded(
                  child: names.isEmpty
                      ? const Center(
                          child: Text('لا توجد حسابات مسجلة بعد'),
                        )
                      : ListView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                          ),
                          children: names.map((name) {
                            final related = transactions.where((t) {
                              final value = filter == 'المحطات'
                                  ? t['station']
                                  : t['recipient'];
                              return value.toString() == name;
                            }).toList();

                            final total = related.fold<double>(
                              0,
                              (sum, t) =>
                                  sum +
                                  (t['quantity'] as num).toDouble(),
                            );

                            return Card(
                              child: ListTile(
                                leading: CircleAvatar(
                                  child: Icon(
                                    filter == 'المحطات'
                                        ? Icons.local_gas_station
                                        : Icons.person,
                                  ),
                                ),
                                title: Text(
                                  name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  '${related.length} عملية',
                                ),
                                trailing: Text(
                                  '${NumberFormat('#,##0.##').format(total)} لتر',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: total < 0
                                        ? Colors.red
                                        : Colors.green,
                                  ),
                                ),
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
                          }).toList(),
                        ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addAccount,
        icon: const Icon(Icons.add),
        label: const Text('إضافة اسم'),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: FutureBuilder<Database>(
        future: AppDatabase.open(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          return FutureBuilder<List<Map<String, dynamic>>>(
            future: snapshot.data!.query(
              'transactions',
              where: '${isStation ? 'station' : 'recipient'} = ?',
              whereArgs: [name],
              orderBy: 'date DESC, id DESC',
            ),
            builder: (context, data) {
              if (!data.hasData) {
                return const Center(
                  child: CircularProgressIndicator(),
                );
              }

              final rows = data.data!;
              final total = rows.fold<double>(
                0,
                (sum, t) =>
                    sum + (t['quantity'] as num).toDouble(),
              );

              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          const Text('الرصيد'),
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
                  const SizedBox(height: 12),
                  ...rows.map((t) {
                    final q = (t['quantity'] as num).toDouble();

                    return Card(
                      child: ListTile(
                        title: Text('${t['type']}'),
                        subtitle: Text('${t['date']}'),
                        trailing: Text(
                          '${NumberFormat('#,##0.##').format(q)} لتر',
                          style: TextStyle(
                            color: q < 0 ? Colors.red : Colors.green,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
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
  final stationController = TextEditingController();

  String type = 'صرف';
  late DateTime selectedDate;

  List<String> stations = [];
  List<String> recipients = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();

    selectedDate = DateTime.now();

    if (widget.existing != null) {
      final t = widget.existing!;
      quantityController.text =
          (t['quantity'] as num).abs().toString();
      recipientController.text = '${t['recipient']}';
      stationController.text = '${t['station']}';
      type = (t['quantity'] as num) < 0 ? 'صرف' : 'وارد';

      try {
        selectedDate = DateTime.parse('${t['date']}');
      } catch (_) {}
    }

    loadNames();
  }

  Future<void> loadNames() async {
    final db = await AppDatabase.open();

    final stationRows = await db.query('stations');
    final recipientRows = await db.query('recipients');

    if (!mounted) return;

    setState(() {
      stations = stationRows
          .map((e) => e['name'].toString())
          .toList();

      recipients = recipientRows
          .map((e) => e['name'].toString())
          .toList();

      loading = false;
    });
  }

  Future<void> addName(bool isStation) async {
    final controller = TextEditingController();

    final value = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(isStation ? 'إضافة محطة جديدة' : 'إضافة مستلم جديد'),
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

    if (value == null || value.isEmpty) {
      controller.dispose();
      return;
    }

    final db = await AppDatabase.open();
    final table = isStation ? 'stations' : 'recipients';

    await db.insert(
      table,
      {'name': value},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    if (!mounted) return;

    setState(() {
      if (isStation && !stations.contains(value)) {
        stations.add(value);
      }
      if (!isStation && !recipients.contains(value)) {
        recipients.add(value);
      }

      if (isStation) {
        stationController.text = value;
      } else {
        recipientController.text = value;
      }
    });

    controller.dispose();
  }

  Future<void> chooseDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      locale: const Locale('ar'),
    );

    if (date != null) {
      setState(() => selectedDate = date);
    }
  }

  Future<void> save() async {
    final raw = double.tryParse(
      quantityController.text.trim().replaceAll(',', '.'),
    );

    if (raw == null || raw <= 0) {
      showMessage('أدخل كمية صحيحة أكبر من صفر');
      return;
    }

    if (recipientController.text.trim().isEmpty ||
        stationController.text.trim().isEmpty) {
      showMessage('أدخل اسم المستلم والمحطة');
      return;
    }

    final quantity = type == 'صرف' ? -raw.abs() : raw.abs();

    final db = await AppDatabase.open();

    final data = {
      'quantity': quantity,
      'date': DateFormat('yyyy-MM-dd').format(selectedDate),
      'recipient': recipientController.text.trim(),
      'station': stationController.text.trim(),
      'type': type,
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
    stationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'عملية جديدة' : 'تعديل العملية'),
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
                  onSelectionChanged: (value) {
                    setState(() => type = value.first);
                  },
                ),
                const SizedBox(height: 20),

                const Text(
                  'بيانات العملية',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),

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
                const SizedBox(height: 14),

                DropdownMenu<String>(
                  controller: recipientController,
                  expandedInsets: EdgeInsets.zero,
                  label: const Text('اسم المستلم'),
                  leadingIcon: const Icon(Icons.person),
                  dropdownMenuEntries: recipients
                      .map((name) => DropdownMenuEntry(
                            value: name,
                            label: name,
                          ))
                      .toList(),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => addName(false),
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة مستلم جديد'),
                  ),
                ),

                DropdownMenu<String>(
                  controller: stationController,
                  expandedInsets: EdgeInsets.zero,
                  label: const Text('المحطة'),
                  leadingIcon: const Icon(Icons.location_on),
                  dropdownMenuEntries: stations
                      .map((name) => DropdownMenuEntry(
                            value: name,
                            label: name,
                          ))
                      .toList(),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => addName(true),
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة محطة جديدة'),
                  ),
                ),

                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.calendar_month),
                    title: const Text('تاريخ العملية'),
                    subtitle: Text(
                      DateFormat('yyyy-MM-dd').format(selectedDate),
                    ),
                    trailing: const Icon(Icons.edit_calendar),
                    onTap: chooseDate,
                  ),
                ),

                const SizedBox(height: 24),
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
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  List<Map<String, dynamic>> transactions = [];
  String period = 'اليوم';
  DateTime from = DateTime.now();
  DateTime to = DateTime.now();
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final db = await AppDatabase.open();
    final rows = await db.query('transactions');

    if (!mounted) return;
    setState(() {
      transactions = rows;
      loading = false;
    });
  }

  DateTime parseDate(dynamic value) {
    try {
      return DateTime.parse(value.toString());
    } catch (_) {
      return DateTime(2000);
    }
  }

  List<Map<String, dynamic>> get filtered {
    final now = DateTime.now();
    DateTime start;
    DateTime end = DateTime(now.year, now.month, now.day, 23, 59, 59);

    if (period == 'اليوم') {
      start = DateTime(now.year, now.month, now.day);
    } else if (period == 'الأسبوع') {
      start = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: now.weekday - 1));
    } else if (period == 'الشهر') {
      start = DateTime(now.year, now.month, 1);
    } else {
      start = DateTime(from.year, from.month, from.day);
      end = DateTime(to.year, to.month, to.day, 23, 59, 59);
    }

    return transactions.where((t) {
      final d = parseDate(t['date']);
      return !d.isBefore(start) && !d.isAfter(end);
    }).toList();
  }

  double get incoming => filtered
      .where((t) => (t['quantity'] as num) > 0)
      .fold(0, (s, t) => s + (t['quantity'] as num).toDouble());

  double get outgoing => filtered
      .where((t) => (t['quantity'] as num) < 0)
      .fold(0, (s, t) => s + (t['quantity'] as num).abs().toDouble());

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
        period = 'فترة مخصصة';
        from = result.start;
        to = result.end;
      });
    }
  }

  Future<void> exportPdf() async {
    if (filtered.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد عمليات في هذه الفترة')),
      );
      return;
    }

    final pdf = pw.Document();
    final font = await PdfGoogleFonts.cairoRegular();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        theme: pw.ThemeData.withFont(base: font),
        build: (context) => [
          pw.Header(
            level: 0,
            child: pw.Text(
              'تقرير حساباتي',
              textAlign: pw.TextAlign.center,
            ),
          ),
          pw.Text('الفترة: $period'),
          pw.SizedBox(height: 12),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
            children: [
              pw.Text('الوارد: ${incoming.toStringAsFixed(2)} لتر'),
              pw.Text('الصرف: ${outgoing.toStringAsFixed(2)} لتر'),
              pw.Text(
                'الصافي: ${(incoming - outgoing).toStringAsFixed(2)} لتر',
              ),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.Table.fromTextArray(
            headers: [
              'التاريخ',
              'المستلم',
              'المحطة',
              'النوع',
              'الكمية',
            ],
            data: filtered.map((t) => [
              '${t['date']}',
              '${t['recipient']}',
              '${t['station']}',
              '${t['type']}',
              '${t['quantity']}',
            ]).toList(),
          ),
        ],
      ),
    );

    await Printing.sharePdf(
      bytes: await pdf.save(),
      filename: 'تقرير_حساباتي.pdf',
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
            onPressed: exportPdf,
            icon: const Icon(Icons.picture_as_pdf),
            tooltip: 'تصدير PDF',
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'اختر فترة التقرير',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      'اليوم',
                      'الأسبوع',
                      'الشهر',
                    ].map((value) {
                      return ChoiceChip(
                        label: Text(value),
                        selected: period == value,
                        onSelected: (_) {
                          setState(() => period = value);
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: chooseRange,
                    icon: const Icon(Icons.date_range),
                    label: Text(
                      period == 'فترة مخصصة'
                          ? '${DateFormat('yyyy-MM-dd').format(from)} إلى ${DateFormat('yyyy-MM-dd').format(to)}'
                          : 'اختيار فترة من تاريخ إلى تاريخ',
                    ),
                  ),
                  const SizedBox(height: 20),
                  reportCard(
                    'إجمالي الوارد',
                    fmt.format(incoming),
                    Colors.green,
                    Icons.south_west,
                  ),
                  reportCard(
                    'إجمالي الصرف',
                    fmt.format(outgoing),
                    Colors.red,
                    Icons.north_east,
                  ),
                  reportCard(
                    'صافي الفترة',
                    fmt.format(incoming - outgoing),
                    Colors.teal,
                    Icons.account_balance,
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'تفاصيل العمليات',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (filtered.isEmpty)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(25),
                        child: Text('لا توجد عمليات في هذه الفترة'),
                      ),
                    ),
                  ...filtered.map((t) {
                    final q = (t['quantity'] as num).toDouble();

                    return Card(
                      child: ListTile(
                        title: Text('${t['recipient']}'),
                        subtitle: Text(
                          '${t['station']} • ${t['date']}',
                        ),
                        trailing: Text(
                          '${fmt.format(q)} لتر',
                          style: TextStyle(
                            color: q < 0 ? Colors.red : Colors.green,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
    );
  }
}

Widget reportCard(
  String title,
  String value,
  Color color,
  IconData icon,
) {
  return Card(
    margin: const EdgeInsets.only(bottom: 10),
    child: ListTile(
      leading: CircleAvatar(
        backgroundColor: color.withOpacity(0.12),
        child: Icon(icon, color: color),
      ),
      title: Text(title),
      trailing: Text(
        '$value لتر',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 17,
        ),
      ),
    ),
  );
}
