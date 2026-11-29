import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart';
import 'dart:io';
import 'package:excel/excel.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await HilalDatabase.instance.db;
  runApp(const HilalApp());
}

class HilalApp extends StatelessWidget {
  const HilalApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'هلال',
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
          appBarTheme: const AppBarTheme(centerTitle: true),
          visualDensity: VisualDensity.compact,
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            filled: true,
            fillColor: Colors.white,
          ),
        ),
        home: const AppLockGate(),
      );
}

class HilalDatabase {
  HilalDatabase._();
  static final instance = HilalDatabase._();
  Database? _database;

  Future<Database> get db async {
    if (_database != null) return _database!;
    final path = p.join(await getDatabasesPath(), 'accounts.db');
    _database = await openDatabase(
      path,
      version: 4,
      onCreate: (db, version) async {
        await db.execute('''CREATE TABLE transactions(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          quantity REAL, date TEXT, recipient TEXT, station TEXT,
          type TEXT, account TEXT, item TEXT, time TEXT, notes TEXT,
          deleted INTEGER NOT NULL DEFAULT 0)''');
        await _createTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        await _createTables(db);
        if (oldVersion < 4) {
          await _addColumn(db, 'transactions', 'deleted',
              'INTEGER NOT NULL DEFAULT 0');
          await _addColumn(db, 'accounts', 'parent_id', 'INTEGER');
          await _addColumn(db, 'accounts', 'deleted',
              'INTEGER NOT NULL DEFAULT 0');
          await _addColumn(db, 'items', 'sort_order',
              'INTEGER NOT NULL DEFAULT 0');
          await _addColumn(db, 'items', 'deleted',
              'INTEGER NOT NULL DEFAULT 0');
          await _addColumn(db, 'stations', 'deleted',
              'INTEGER NOT NULL DEFAULT 0');
        }
      },
      onOpen: (db) async => _createTables(db),
    );
    return _database!;
  }

  Future<void> _createTables(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS accounts(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT UNIQUE, parent_id INTEGER,
      deleted INTEGER NOT NULL DEFAULT 0)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS items(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT UNIQUE, sort_order INTEGER NOT NULL DEFAULT 0,
      deleted INTEGER NOT NULL DEFAULT 0)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS stations(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT UNIQUE, deleted INTEGER NOT NULL DEFAULT 0)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS recipients(
      id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT UNIQUE)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS app_settings(
      key TEXT PRIMARY KEY, value TEXT)''');
    await db.insert('items', {'name': 'بترول', 'sort_order': 0},
        conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> _addColumn(
      DatabaseExecutor db, String table, String column, String definition) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    if (!columns.any((row) => row['name'] == column)) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }
}

String nfmt(num value) => NumberFormat('#,##0.#').format(value);

double signedAmount(Map<String, Object?> row) {
  final q = (row['quantity'] as num? ?? 0).toDouble();
  final type = row['type']?.toString() ?? '';
  if (q < 0) return q;
  return type == 'صرف' || type == 'صادر' ? -q : q;
}

Future<bool> ask(BuildContext context, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('تأكيد')),
        ],
      ),
    ) ??
    false;


Future<List<Map<String, Object?>>> _accountRows(String account) async {
  final db = await HilalDatabase.instance.db;
  return db.query('transactions',
      where: 'account=? AND COALESCE(deleted,0)=0',
      whereArgs: [account], orderBy: 'date,time,id');
}

Future<void> exportAccountExcel(String account) async {
  final rows = await _accountRows(account);
  final excel = Excel.createExcel();
  final sheet = excel['كشف الحساب'];
  sheet.appendRow([
    TextCellValue('التاريخ'), TextCellValue('الوقت'),
    TextCellValue('النوع'), TextCellValue('الصنف'),
    TextCellValue('المستلم'), TextCellValue('المحطة'),
    TextCellValue('الكمية'), TextCellValue('الملاحظات')
  ]);
  double incoming = 0, outgoing = 0;
  for (final r in rows) {
    final amount = signedAmount(r);
    if (amount >= 0) { incoming += amount; } else { outgoing += -amount; }
    sheet.appendRow([
      TextCellValue('${r['date'] ?? ''}'),
      TextCellValue('${r['time'] ?? ''}'),
      TextCellValue('${r['type'] ?? ''}'),
      TextCellValue('${r['item'] ?? ''}'),
      TextCellValue('${r['recipient'] ?? ''}'),
      TextCellValue('${r['station'] ?? ''}'),
      DoubleCellValue((r['quantity'] as num? ?? 0).toDouble().abs()),
      TextCellValue('${r['notes'] ?? ''}')
    ]);
  }
  sheet.appendRow([]);
  sheet.appendRow([
    TextCellValue('إجمالي الوارد'), TextCellValue(incoming.toStringAsFixed(1))
  ]);
  sheet.appendRow([
    TextCellValue('إجمالي الصرف'), TextCellValue(outgoing.toStringAsFixed(1))
  ]);
  sheet.appendRow([
    TextCellValue('الرصيد'), TextCellValue((incoming-outgoing).toStringAsFixed(1))
  ]);
  final bytes = excel.encode();
  if (bytes == null) throw Exception('تعذر إنشاء ملف Excel');
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/كشف_${account}_${DateTime.now().millisecondsSinceEpoch}.xlsx');
  await file.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles([XFile(file.path)], text: 'كشف حساب $account');
}

Future<void> exportAccountPdf(String account) async {
  final rows = await _accountRows(account);
  double incoming = 0, outgoing = 0;
  final tableRows = <List<String>>[
    ['التاريخ', 'النوع', 'المستلم', 'الصنف', 'الكمية']
  ];
  for (final r in rows) {
    final amount = signedAmount(r);
    if (amount >= 0) { incoming += amount; } else { outgoing += -amount; }
    tableRows.add([
      '${r['date'] ?? ''}', '${r['type'] ?? ''}',
      '${r['recipient'] ?? ''}', '${r['item'] ?? ''}',
      nfmt((r['quantity'] as num? ?? 0).abs())
    ]);
  }
  final doc = pw.Document();
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    build: (_) => [
      pw.Header(level: 0, child: pw.Text('كشف حساب: $account')),
      pw.Text('تاريخ التقرير: ${DateFormat('yyyy-MM-dd').format(DateTime.now())}'),
      pw.SizedBox(height: 12),
      pw.Table.fromTextArray(data: tableRows),
      pw.SizedBox(height: 16),
      pw.Text('إجمالي الوارد: ${nfmt(incoming)}'),
      pw.Text('إجمالي الصرف: ${nfmt(outgoing)}'),
      pw.Text('الرصيد: ${nfmt(incoming-outgoing)}'),
    ],
  ));
  final bytes = await doc.save();
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/كشف_${account}_${DateTime.now().millisecondsSinceEpoch}.pdf');
  await file.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles([XFile(file.path)], text: 'كشف حساب $account');
}


class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key});
  @override
  State<AppLockGate> createState() => _AppLockGateState();
}
class _AppLockGateState extends State<AppLockGate> {
  final pin = TextEditingController();
  bool ready = false;
  bool hasPin = false;
  String? error;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await HilalDatabase.instance.db;
    final rows = await db.query('app_settings', where: 'key=?', whereArgs: ['app_pin']);
    if (mounted) setState(() { hasPin = rows.isNotEmpty && (rows.first['value']?.toString().isNotEmpty ?? false); ready = true; });
  }
  Future<void> _enter() async {
    final db = await HilalDatabase.instance.db;
    final rows = await db.query('app_settings', where: 'key=?', whereArgs: ['app_pin']);
    final saved = rows.isEmpty ? '' : '${rows.first['value'] ?? ''}';
    if (pin.text == saved) {
      if (mounted) setState(() => error = null);
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const HilalHome()));
    } else {
      setState(() => error = 'الرمز غير صحيح');
    }
  }
  @override
  void dispose() { pin.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    if (!ready) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (!hasPin) return const HilalHome();
    return Scaffold(
      body: Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.lock, size: 54),
          const SizedBox(height: 12),
          const Text('أدخل رمز قفل هلال', style: TextStyle(fontSize: 20)),
          const SizedBox(height: 12),
          TextField(controller: pin, obscureText: true, keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: 'الرمز السري', errorText: error)),
          const SizedBox(height: 12),
          FilledButton(onPressed: _enter, child: const Text('فتح التطبيق'))
        ]),
      )),
    );
  }
}

class HilalHome extends StatefulWidget {
  const HilalHome({super.key});
  @override
  State<HilalHome> createState() => _HilalHomeState();
}

class _HilalHomeState extends State<HilalHome> {
  int tab = 0;
  int revision = 0;
  void refreshAll() => setState(() => revision++);
  @override
  Widget build(BuildContext context) {
    final pages = [
      Dashboard(key: ValueKey('d$revision'), changed: refreshAll),
      AccountsPage(key: ValueKey('a$revision'), changed: refreshAll),
      ReportsPage(key: ValueKey('r$revision')),
      TrashPage(key: ValueKey('t$revision'), changed: refreshAll),
      SettingsPage(key: ValueKey('s$revision')),
    ];
    return Scaffold(
      body: IndexedStack(index: tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined), label: 'الرئيسية'),
          NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined),
              label: 'الحسابات'),
          NavigationDestination(
              icon: Icon(Icons.bar_chart_outlined), label: 'التقارير'),
          NavigationDestination(
              icon: Icon(Icons.delete_outline), label: 'المحذوفات'),
          NavigationDestination(
              icon: Icon(Icons.settings_outlined), label: 'الإعدادات'),
        ],
      ),
    );
  }
}

class Dashboard extends StatefulWidget {
  final VoidCallback changed;
  const Dashboard({super.key, required this.changed});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  List<Map<String, Object?>> rows = [];
  Set<String> mainAccountNames = {};
  Set<String> branchAccountNames = {};
  bool loading = true;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final db = await HilalDatabase.instance.db;
    final data = await db.query('transactions',
        where: 'COALESCE(deleted,0)=0', orderBy: 'id DESC');
    final mainAccounts = await db.query('accounts',
        columns: ['name', 'id'],
        where: 'COALESCE(deleted,0)=0 AND parent_id IS NULL');
    final branchAccounts = await db.query('accounts',
        columns: ['name'],
        where: 'COALESCE(deleted,0)=0 AND parent_id IS NOT NULL');
    if (mounted) {
      setState(() {
        rows = data;
        mainAccountNames =
            mainAccounts.map((e) => e['name'].toString()).toSet();
        branchAccountNames =
            branchAccounts.map((e) => e['name'].toString()).toSet();
        loading = false;
      });
    }
  }

  Future<void> addTransaction() async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => const TransactionEditor()));
    await load();
    widget.changed();
  }

  @override
  Widget build(BuildContext context) {
    // الصفحة الرئيسية تعرض حسابات المستوى الرئيسي فقط.
    // وارد الفروع يعتبر تحويلاً من رصيد اللواء، ولا يضاف إلى وارد اللواء.
    final mainRows = rows
        .where((r) => mainAccountNames.contains(r['account']?.toString()))
        .toList();
    final branchTransfers = rows.where((r) =>
        branchAccountNames.contains(r['account']?.toString()) &&
        signedAmount(r) > 0 &&
        r['type']?.toString() == 'وارد').toList();

    final incoming = mainRows.fold<double>(
        0, (s, r) => s + (signedAmount(r) > 0 ? signedAmount(r) : 0));
    final directOutgoing = mainRows.fold<double>(
        0, (s, r) => s + (signedAmount(r) < 0 ? -signedAmount(r) : 0));
    final transfersToBranches =
        branchTransfers.fold<double>(0, (s, r) => s + signedAmount(r));
    final outgoing = directOutgoing + transfersToBranches;
    final balance = incoming - outgoing;

    return Scaffold(
      appBar: AppBar(title: const Text('هلال')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addTransaction,
        icon: const Icon(Icons.add),
        label: const Text('عملية جديدة'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(padding: const EdgeInsets.all(10), children: [
                Card(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(children: [
                      const Text('رصيد الحساب الرئيسي المتبقي'),
                      const SizedBox(height: 8),
                      Text('${nfmt(balance)} لتر',
                          style: const TextStyle(
                              fontSize: 30, fontWeight: FontWeight.bold)),
                    ]),
                  ),
                ),
                Row(children: [
                  Expanded(child: _metric('وارد اللواء', incoming, Colors.green)),
                  Expanded(child: _metric('المحوّل للسرايا', transfersToBranches, Colors.orange)),
                ]),
                _metric('صرف مباشر من اللواء', directOutgoing, Colors.red),
                const SizedBox(height: 14),
                const Text('آخر العمليات',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                if (rows.isEmpty)
                  const Padding(
                      padding: EdgeInsets.all(30),
                      child: Center(child: Text('لا توجد عمليات مسجلة'))),
                ...rows.map((r) => Card(
                      child: ListTile(
                        title: Text((r['recipient'] ?? 'بدون اسم').toString()),
                        subtitle: Text(
                            '${r['account'] ?? 'بدون حساب'} • ${r['item'] ?? ''} • ${r['date'] ?? ''}'),
                        trailing: Text(
                          '${signedAmount(r) >= 0 ? '+' : ''}${nfmt(signedAmount(r))}',
                          style: TextStyle(
                              color: signedAmount(r) >= 0
                                  ? Colors.green
                                  : Colors.red,
                              fontWeight: FontWeight.bold),
                        ),
                        onTap: () async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => TransactionEditor(existing: r)));
                          await load();
                          widget.changed();
                        },
                        onLongPress: () async {
                          if (await ask(context, 'نقل العملية إلى المحذوفات؟')) {
                            final db = await HilalDatabase.instance.db;
                            await db.update('transactions', {'deleted': 1},
                                where: 'id=?', whereArgs: [r['id']]);
                            await load();
                            widget.changed();
                          }
                        },
                      ),
                    )),
                const SizedBox(height: 80),
              ]),
            ),
    );
  }
}

Widget _metric(String title, double value, Color color) => Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(children: [
          Text(title),
          const SizedBox(height: 6),
          Text('${nfmt(value)} لتر',
              style: TextStyle(
                  color: color, fontSize: 19, fontWeight: FontWeight.bold)),
        ]),
      ),
    );

class AccountsPage extends StatefulWidget {
  final VoidCallback changed;
  const AccountsPage({super.key, required this.changed});
  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  List<Map<String, Object?>> accounts = [], items = [], stations = [];
  int mode = 0;
  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    final db = await HilalDatabase.instance.db;
    final a = await db.query('accounts',
        where: 'COALESCE(deleted,0)=0 AND parent_id IS NULL',
        orderBy: 'name');
    final i = await db.query('items',
        where: 'COALESCE(deleted,0)=0', orderBy: 'sort_order,name');
    final s = await db.query('stations',
        where: 'COALESCE(deleted,0)=0', orderBy: 'name');
    if (mounted) setState(() { accounts = a; items = i; stations = s; });
  }

  Future<void> addEntry(String table, String title, {int? parentId}) async {
    final c = TextEditingController();
    final value = await showDialog<String>(
        context: context,
        builder: (_) => AlertDialog(
              title: Text(title),
              content: TextField(
                  controller: c,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'الاسم')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('إلغاء')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, c.text.trim()),
                    child: const Text('حفظ')),
              ],
            ));
    c.dispose();
    if (value == null || value.isEmpty) return;
    final db = await HilalDatabase.instance.db;
    if (table == 'accounts') {
      await db.insert('accounts', {'name': value, 'parent_id': parentId},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    } else if (table == 'items') {
      await db.insert('items', {'name': value, 'sort_order': items.length},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    } else {
      await db.insert('stations', {'name': value},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('إدارة الحسابات')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('الحسابات')),
                ButtonSegment(value: 1, label: Text('الأصناف')),
                ButtonSegment(value: 2, label: Text('المحطات')),
              ],
              selected: {mode},
              onSelectionChanged: (v) => setState(() => mode = v.first),
            ),
          ),
          Expanded(
            child: mode == 0
                ? ListView(children: [
                    ...accounts.map((a) => Card(
                          child: ListTile(
                            leading: const Icon(Icons.account_balance_wallet),
                            title: Text(a['name'].toString()),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => AccountDetails(account: a)))
                                .then((_) { load(); widget.changed(); }),
                          ),
                        )),
                    ListTile(
                        leading: const Icon(Icons.add),
                        title: const Text('إضافة حساب رئيسي'),
                        onTap: () => addEntry('accounts', 'حساب رئيسي جديد')),
                  ])
                : ListView(children: [
                    ...(mode == 1 ? items : stations).map((e) => ListTile(
                          leading: Icon(mode == 1
                              ? Icons.category
                              : Icons.local_gas_station),
                          title: Text(e['name'].toString()),
                        )),
                    ListTile(
                        leading: const Icon(Icons.add),
                        title: Text(mode == 1 ? 'إضافة صنف' : 'إضافة محطة'),
                        onTap: () => addEntry(
                            mode == 1 ? 'items' : 'stations',
                            mode == 1 ? 'صنف جديد' : 'محطة جديدة')),
                  ]),
          ),
        ]),
        floatingActionButton: mode == 0
            ? FloatingActionButton(
                onPressed: () => addEntry('accounts', 'حساب رئيسي جديد'),
                child: const Icon(Icons.add))
            : null,
      );
}

class AccountDetails extends StatefulWidget {
  final Map<String, Object?> account;
  const AccountDetails({super.key, required this.account});
  @override
  State<AccountDetails> createState() => _AccountDetailsState();
}

class _AccountDetailsState extends State<AccountDetails> {
  List<Map<String, Object?>> children = [], transactions = [];
  double transfersToChildren = 0;
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final db = await HilalDatabase.instance.db;
    final name = widget.account['name'];
    final c = await db.query('accounts',
        where: 'parent_id=? AND COALESCE(deleted,0)=0',
        whereArgs: [widget.account['id']]);
    final t = await db.query('transactions',
        where: 'account=? AND COALESCE(deleted,0)=0',
        whereArgs: [name], orderBy: 'id DESC');
    final childNames = c.map((e) => e['name'].toString()).toList();
    double transfers = 0;
    if (childNames.isNotEmpty) {
      final childRows = await db.query('transactions',
          where: 'COALESCE(deleted,0)=0 AND account IN (${List.filled(childNames.length, '?').join(',')}) AND type=?',
          whereArgs: [...childNames, 'وارد']);
      transfers = childRows.fold<double>(
          0, (sum, row) => sum + signedAmount(row).abs());
    }
    if (mounted) setState(() {
      children = c;
      transactions = t;
      transfersToChildren = transfers;
    });
  }

  @override
  Widget build(BuildContext context) {
    final directBalance =
        transactions.fold<double>(0, (s, r) => s + signedAmount(r));
    final isMainAccount = widget.account['parent_id'] == null;
    final balance = directBalance - (isMainAccount ? transfersToChildren : 0);
    return Scaffold(
      appBar: AppBar(title: Text(widget.account['name'].toString())),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(
              builder: (_) => TransactionEditor(
                  initialAccount: widget.account['name'].toString())));
          await load();
        },
        icon: const Icon(Icons.add),
        label: const Text('عملية جديدة'),
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(child: Column(children: [
          ListTile(
            title: const Text('الرصيد المتبقي'),
            subtitle: Text('${nfmt(balance)} لتر',
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold))),
          if (isMainAccount)
            ListTile(
              title: const Text('المحوّل إلى الحسابات الفرعية'),
              trailing: Text('${nfmt(transfersToChildren)} لتر',
                  style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold))),
        ])),
        const Text('الحسابات الفرعية',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        ...children.map((c) => ListTile(
              leading: const Icon(Icons.subdirectory_arrow_right),
              title: Text(c['name'].toString()),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => AccountDetails(account: c)))
                  .then((_) => load()),
            )),
        ListTile(
          leading: const Icon(Icons.add),
          title: const Text('إضافة حساب فرعي'),
          onTap: () async {
            final c = TextEditingController();
            final value = await showDialog<String>(
                context: context,
                builder: (_) => AlertDialog(
                      title: const Text('حساب فرعي جديد'),
                      content: TextField(controller: c),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('إلغاء')),
                        FilledButton(
                            onPressed: () => Navigator.pop(context, c.text.trim()),
                            child: const Text('حفظ')),
                      ],
                    ));
            c.dispose();
            if (value == null || value.isEmpty) return;
            final db = await HilalDatabase.instance.db;
            await db.insert('accounts',
                {'name': value, 'parent_id': widget.account['id']},
                conflictAlgorithm: ConflictAlgorithm.ignore);
            await load();
          },
        ),
        Wrap(spacing: 8, runSpacing: 6, children: [
          OutlinedButton.icon(
            onPressed: () async {
              try { await exportAccountPdf(widget.account['name'].toString()); }
              catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر تصدير PDF: $e'))); }
            },
            icon: const Icon(Icons.picture_as_pdf), label: const Text('PDF'),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              try { await exportAccountExcel(widget.account['name'].toString()); }
              catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر تصدير Excel: $e'))); }
            },
            icon: const Icon(Icons.table_chart), label: const Text('Excel'),
          ),
        ]),
        const Divider(),
        const Text('العمليات',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        ...transactions.map((r) => ListTile(
              title: Text((r['recipient'] ?? 'بدون اسم').toString()),
              subtitle: Text('${r['item'] ?? ''} • ${r['date'] ?? ''}'),
              trailing: Text('${r['type']} ${nfmt(r['quantity'] as num)}'),
              onTap: () async {
                await Navigator.push(context,
                    MaterialPageRoute(builder: (_) => TransactionEditor(existing: r)));
                await load();
              },
            )),
        const SizedBox(height: 80),
      ]),
    );
  }
}

class TransactionEditor extends StatefulWidget {
  final Map<String, Object?>? existing;
  final String? initialAccount;
  const TransactionEditor({super.key, this.existing, this.initialAccount});
  @override
  State<TransactionEditor> createState() => _TransactionEditorState();
}

class _TransactionEditorState extends State<TransactionEditor> {
  final formKey = GlobalKey<FormState>();
  final quantity = TextEditingController();
  final recipient = TextEditingController();
  final notes = TextEditingController();
  List<String> accounts = [], items = [], stations = [];
  String? account, item, station;
  String type = 'وارد';
  DateTime date = DateTime.now();
  bool saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      final q = (e['quantity'] as num).toDouble();
      quantity.text = q.abs().toString();
      recipient.text = (e['recipient'] ?? '').toString();
      notes.text = (e['notes'] ?? '').toString();
      type = q < 0 ? 'صرف' : (e['type']?.toString() == 'صرف' ? 'صرف' : 'وارد');
      account = e['account']?.toString();
      item = e['item']?.toString();
      station = e['station']?.toString();
      date = DateTime.tryParse(e['date']?.toString() ?? '') ?? DateTime.now();
    } else {
      account = widget.initialAccount;
    }
    loadChoices();
  }

  Future<void> loadChoices() async {
    final db = await HilalDatabase.instance.db;
    final a = await db.query('accounts',
        columns: ['name'], where: 'COALESCE(deleted,0)=0', orderBy: 'name');
    final i = await db.query('items',
        columns: ['name'], where: 'COALESCE(deleted,0)=0', orderBy: 'sort_order,name');
    final s = await db.query('stations',
        columns: ['name'], where: 'COALESCE(deleted,0)=0', orderBy: 'name');
    if (mounted) setState(() {
      accounts = a.map((e) => e['name'].toString()).toList();
      items = i.map((e) => e['name'].toString()).toList();
      stations = s.map((e) => e['name'].toString()).toList();
      if (account != null && !accounts.contains(account)) account = null;
      if (item != null && !items.contains(item)) item = null;
      if (station != null && !stations.contains(station)) station = null;
    });
  }

  @override
  void dispose() {
    quantity.dispose();
    recipient.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => saving = true);
    final q = double.parse(quantity.text.trim());
    final db = await HilalDatabase.instance.db;
    final data = <String, Object?>{
      'quantity': type == 'صرف' ? -q : q,
      'date': DateFormat('yyyy-MM-dd').format(date),
      'recipient': recipient.text.trim(),
      'station': station,
      'type': type,
      'account': account,
      'item': item,
      'notes': notes.text.trim(),
    };
    if (widget.existing == null) {
      data['deleted'] = 0;
      data['time'] = DateFormat('HH:mm').format(DateTime.now());
      await db.insert('transactions', data);
    } else {
      await db.update('transactions', data,
          where: 'id=?', whereArgs: [widget.existing!['id']]);
    }
    if (mounted) Navigator.pop(context);
  }

  Widget dropdown(String label, String? value, List<String> values,
      ValueChanged<String?> onChanged, {bool required = false}) =>
      DropdownButtonFormField<String>(
        value: values.contains(value) ? value : null,
        decoration: InputDecoration(labelText: label),
        items: values
            .map((v) => DropdownMenuItem(value: v, child: Text(v)))
            .toList(),
        onChanged: onChanged,
        validator: required ? (v) => v == null ? 'اختر $label' : null : null,
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(widget.existing == null ? 'عملية جديدة' : 'تعديل العملية')),
        body: Form(
          key: formKey,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Center(child: Text('وارد')),
                    selected: type == 'وارد',
                    onSelected: (_) => setState(() => type = 'وارد'),
                    showCheckmark: false,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    label: const Center(child: Text('صرف')),
                    selected: type == 'صرف',
                    onSelected: (_) => setState(() => type = 'صرف'),
                    showCheckmark: false,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            dropdown('الحساب', account, accounts,
                (v) => setState(() => account = v), required: true),
            const SizedBox(height: 7),
            dropdown('الصنف', item, items, (v) => setState(() => item = v)),
            const SizedBox(height: 7),
            dropdown('المحطة', station, stations,
                (v) => setState(() => station = v)),
            const SizedBox(height: 7),
            TextFormField(
              controller: quantity,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'الكمية باللتر'),
              validator: (v) {
                final n = double.tryParse((v ?? '').trim());
                if (n == null ||
                    n < 0.1 ||
                    (n * 10 - (n * 10).round()).abs() > 0.00001) {
                  return 'أدخل 0.1 لتر أو أكثر بزيادة 0.1';
                }
                return null;
              },
            ),
            const SizedBox(height: 7),
            TextFormField(
                controller: recipient,
                decoration: const InputDecoration(labelText: 'المستلم / الجهة')),
            const SizedBox(height: 7),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('التاريخ'),
              subtitle: Text(DateFormat('yyyy-MM-dd').format(date)),
              trailing: const Icon(Icons.calendar_month),
              onTap: () async {
                final d = await showDatePicker(
                    context: context,
                    initialDate: date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100));
                if (d != null) setState(() => date = d);
              },
            ),
            TextFormField(
                controller: notes,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'ملاحظات')),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: saving ? null : save,
                child: const Text('حفظ العملية')),
          ]),
        ),
      );
}

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}
class _ReportsPageState extends State<ReportsPage> {
  List<Map<String, Object?>> rows = [];
  DateTimeRange? range;
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final db = await HilalDatabase.instance.db;
    final r = await db.query('transactions',
        where: 'COALESCE(deleted,0)=0', orderBy: 'date DESC');
    if (mounted) setState(() => rows = r);
  }
  @override
  Widget build(BuildContext context) {
    final list = rows.where((e) {
      if (range == null) return true;
      final d = DateTime.tryParse(e['date']?.toString() ?? '');
      return d != null &&
          !d.isBefore(range!.start) &&
          !d.isAfter(range!.end.add(const Duration(days: 1)));
    }).toList();
    final inc = list.fold<double>(0, (s, e) => s + (signedAmount(e) > 0 ? signedAmount(e) : 0));
    final out = list.fold<double>(0, (s, e) => s + (signedAmount(e) < 0 ? -signedAmount(e) : 0));
    return Scaffold(
      appBar: AppBar(title: const Text('التقارير')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        OutlinedButton.icon(
          onPressed: () async {
            final r = await showDateRangePicker(
                context: context,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100));
            if (r != null) setState(() => range = r);
          },
          icon: const Icon(Icons.date_range),
          label: Text(range == null ? 'تحديد فترة' : 'تغيير الفترة'),
        ),
        if (range != null)
          TextButton(
              onPressed: () => setState(() => range = null),
              child: const Text('إلغاء التصفية')),
        ListTile(title: const Text('إجمالي الوارد'), trailing: Text('${nfmt(inc)} لتر')),
        ListTile(title: const Text('إجمالي الصرف'), trailing: Text('${nfmt(out)} لتر')),
        ListTile(title: const Text('الرصيد'), trailing: Text('${nfmt(inc-out)} لتر')),
        const Divider(),
        ...list.map((e) => ListTile(
              title: Text((e['recipient'] ?? 'بدون اسم').toString()),
              subtitle: Text('${e['account'] ?? ''} • ${e['date'] ?? ''}'),
              trailing: Text('${e['type'] ?? ''} ${nfmt((e['quantity'] as num?) ?? 0)}'),
            )),
      ]),
    );
  }
}

class TrashPage extends StatefulWidget {
  final VoidCallback changed;
  const TrashPage({super.key, required this.changed});
  @override
  State<TrashPage> createState() => _TrashPageState();
}
class _TrashPageState extends State<TrashPage> {
  List<Map<String, Object?>> rows = [];
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final db = await HilalDatabase.instance.db;
    final r = await db.query('transactions',
        where: 'deleted=1', orderBy: 'id DESC');
    if (mounted) setState(() => rows = r);
  }
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('سلة المحذوفات'), actions: [
          TextButton(
            onPressed: rows.isEmpty ? null : () async {
              if (await ask(context, 'حذف جميع العمليات نهائياً؟')) {
                final db = await HilalDatabase.instance.db;
                await db.delete('transactions', where: 'deleted=1');
                await load();
                widget.changed();
              }
            },
            child: const Text('إفراغ'),
          ),
        ]),
        body: rows.isEmpty
            ? const Center(child: Text('سلة المحذوفات فارغة'))
            : ListView(children: rows.map((e) => ListTile(
                title: Text((e['recipient'] ?? 'عملية').toString()),
                subtitle: Text('${e['account'] ?? ''} • ${e['date'] ?? ''}'),
                trailing: IconButton(
                  icon: const Icon(Icons.restore),
                  tooltip: 'استعادة',
                  onPressed: () async {
                    final db = await HilalDatabase.instance.db;
                    await db.update('transactions', {'deleted': 0},
                        where: 'id=?', whereArgs: [e['id']]);
                    await load();
                    widget.changed();
                  },
                ),
                onLongPress: () async {
                  if (await ask(context, 'حذف العملية نهائياً؟')) {
                    final db = await HilalDatabase.instance.db;
                    await db.delete('transactions',
                        where: 'id=?', whereArgs: [e['id']]);
                    await load();
                  }
                },
              )).toList()),
      );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}
class _SettingsPageState extends State<SettingsPage> {
  Future<void> setPin() async {
    final c = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('تعيين رمز قفل التطبيق'),
        content: TextField(
          controller: c, autofocus: true, obscureText: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'أدخل رمزاً من 4 أرقام أو أكثر'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    c.dispose();
    if (value == null) return;
    if (value.length < 4) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الرمز يجب أن يكون 4 خانات على الأقل')));
      return;
    }
    final db = await HilalDatabase.instance.db;
    await db.insert('app_settings', {'key': 'app_pin', 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حفظ رمز القفل')));
  }
  Future<void> removePin() async {
    final db = await HilalDatabase.instance.db;
    await db.delete('app_settings', where: 'key=?', whereArgs: ['app_pin']);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إلغاء رمز القفل')));
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('الإعدادات')),
    body: ListView(children: [
      const ListTile(leading: Icon(Icons.info_outline), title: Text('هلال'),
        subtitle: Text('إدارة حسابات اللواء والسرايا والعمليات')),
      const Divider(height: 1),
      ListTile(leading: const Icon(Icons.lock_outline), title: const Text('تعيين أو تغيير رمز القفل'),
        onTap: setPin),
      ListTile(leading: const Icon(Icons.lock_open), title: const Text('إلغاء رمز القفل'),
        onTap: removePin),
      const ListTile(leading: Icon(Icons.picture_as_pdf), title: Text('تصدير PDF'),
        subtitle: Text('من صفحة تفاصيل الحساب')),
      const ListTile(leading: Icon(Icons.table_chart), title: Text('تصدير Excel'),
        subtitle: Text('من صفحة تفاصيل الحساب')),
      const ListTile(leading: Icon(Icons.palette_outlined), title: Text('المظهر'),
        subtitle: Text('التحكم التفصيلي بالألوان والخطوط سيضاف لاحقاً')),
    ]),
  );
}
