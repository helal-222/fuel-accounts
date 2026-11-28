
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
      home: const MainNavigationScreen(),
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
  int _selectedIndex = 0;

  final List<Widget> _screens = [
    const HomeScreen(),
    const Center(child: Text('شاشة الحسابات (قريباً)')),
    const Center(child: Text('شاشة التقارير (قريباً)')),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _screens[_selectedIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (int index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home),
            label: 'الرئيسية',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet),
            label: 'الحسابات',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart),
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
          'CREATE TABLE transactions(id INTEGER PRIMARY KEY AUTOINCREMENT, quantity REAL, date TEXT, recipient TEXT, station TEXT, type TEXT)',
        );
      },
    );

    final data = await db.query(
      'transactions',
      orderBy: 'id DESC',
    );

    if (mounted) {
      setState(() {
        _transactions = data;
      });
    }
  }

  Future<void> _deleteTransaction(int id) async {
    final dbPath = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dbPath, 'accounts.db'),
    );

    await db.delete(
      'transactions',
      where: 'id = ?',
      whereArgs: [id],
    );

    _loadData();
  }

  // تصدير Excel
  Future<void> _exportToExcel() async {
    if (_transactions.isEmpty) return;

    var excel = Excel.createExcel();
    Sheet sheetObject = excel['تقرير الحسابات'];

    sheetObject.appendRow([
      TextCellValue('التاريخ'),
      TextCellValue('اسم المستلم'),
      TextCellValue('المحطة'),
      TextCellValue('نوع العملية'),
      TextCellValue('الكمية'),
    ]);

    for (var t in _transactions) {
      sheetObject.appendRow([
        TextCellValue(t['date'].toString()),
        TextCellValue(t['recipient'].toString()),
        TextCellValue(t['station'].toString()),
        TextCellValue(t['type'].toString()),
        DoubleCellValue(
          (t['quantity'] as num).toDouble(),
        ),
      ]);
    }

    var fileBytes = excel.save();
    var directory = await getTemporaryDirectory();
    var path = '${directory.path}/تقرير_الحسابات.xlsx';

    File(path).writeAsBytesSync(fileBytes!);

    await Share.shareXFiles(
      [XFile(path)],
      text: 'تقرير الحسابات بصيغة Excel',
    );
  }

  // تصدير PDF
  Future<void> _exportToPdf() async {
    if (_transactions.isEmpty) return;

    final pdf = pw.Document();

    final font = await PdfGoogleFonts.cairoRegular();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        theme: pw.ThemeData.withFont(base: font),
        build: (pw.Context context) {
          return [
            pw.Header(
              level: 0,
              child: pw.Text(
                'تقرير الحسابات',
                textAlign: pw.TextAlign.center,
              ),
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
              data: _transactions.map((t) => [
                t['date'].toString(),
                t['recipient'].toString(),
                t['station'].toString(),
                t['type'].toString(),
                t['quantity'].toString(),
              ]).toList(),
            ),
          ];
        },
      ),
    );

    await Printing.sharePdf(
      bytes: await pdf.save(),
      filename: 'تقرير_الحسابات.pdf',
    );
  }

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat('#,##0.##');

    double total = 0;

    for (var t in _transactions) {
      total += (t['quantity'] as num).toDouble();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('حساباتي'),
        centerTitle: true,
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.share),
            onSelected: (value) {
              if (value == 'excel') {
                _exportToExcel();
              }
              if (value == 'pdf') {
                _exportToPdf();
              }
            },
            itemBuilder: (BuildContext context) {
              return [
                const PopupMenuItem(
                  value: 'excel',
                  child: Text('تصدير Excel ومشاركة'),
                ),
                const PopupMenuItem(
                  value: 'pdf',
                  child: Text('تصدير PDF ومشاركة'),
                ),
              ];
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            color: total < 0
                ? Colors.red.shade50
                : Colors.green.shade50,
            child: Text(
              'الرصيد الإجمالي: ${fmt.format(total)} لتر',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: total < 0 ? Colors.red : Colors.green,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(
            child: _transactions.isEmpty
                ? const Center(
                    child: Text('لا توجد عمليات بعد'),
                  )
                : ListView.separated(
                    itemCount: _transactions.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final t = _transactions[i];
                      final q =
                          (t['quantity'] as num).toDouble();

                      return Dismissible(
                        key: Key(t['id'].toString()),
                        direction:
                            DismissDirection.endToStart,
                        background: Container(
                          color: Colors.red,
                          alignment: Alignment.centerRight,
                          padding:
                              const EdgeInsets.only(right: 20),
                          child: const Icon(
                            Icons.delete,
                            color: Colors.white,
                          ),
                        ),
                        confirmDismiss: (direction) async {
                          return await showDialog(
                            context: context,
                            builder: (BuildContext context) {
                              return AlertDialog(
                                title: const Text('تأكيد الحذف'),
                                content: const Text(
                                  'هل أنت متأكد من حذف هذه العملية؟',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(context)
                                            .pop(false),
                                    child: const Text('إلغاء'),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(context)
                                            .pop(true),
                                    child: const Text(
                                      'حذف',
                                      style: TextStyle(
                                        color: Colors.red,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                        onDismissed: (direction) {
                          _deleteTransaction(t['id']);
                        },
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: q < 0
                                ? Colors.red.shade50
                                : Colors.green.shade50,
                            child: Icon(
                              q < 0
                                  ? Icons.south_west
                                  : Icons.north_east,
                              color: q < 0
                                  ? Colors.red
                                  : Colors.green,
                            ),
                          ),
                          title: Text(t['recipient'].toString()),
                          subtitle: Text(
                            '${t['date']} - ${t['station']}',
                          ),
                          trailing: Text(
                            '${fmt.format(q)} لتر',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: q < 0
                                  ? Colors.red
                                  : Colors.green,
                            ),
                          ),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    AddTransactionScreen(
                                  existingTransaction: t,
                                ),
                              ),
                            );
                            _loadData();
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const AddTransactionScreen(),
            ),
          );
          _loadData();
        },
        icon: const Icon(Icons.add),
        label: const Text('عملية جديدة'),
      ),
    );
  }
}

class AddTransactionScreen extends StatefulWidget {
  final Map<String, dynamic>? existingTransaction;

  const AddTransactionScreen({
    super.key,
    this.existingTransaction,
  });

  @override
  State<AddTransactionScreen> createState() =>
      _AddTransactionScreenState();
}

class _AddTransactionScreenState
    extends State<AddTransactionScreen> {
  final _q = TextEditingController();
  final _recip = TextEditingController();
  final _station = TextEditingController();

  String _type = 'صرف';
  String _date =
      DateFormat('yyyy-MM-dd').format(DateTime.now());

  @override
  void initState() {
    super.initState();

    if (widget.existingTransaction != null) {
      final t = widget.existingTransaction!;

      _q.text =
          (t['quantity'] as num).abs().toString();

      _recip.text = t['recipient'];
      _station.text = t['station'];

      _type = (t['quantity'] as num) < 0
          ? 'صرف'
          : 'وارد';

      _date = t['date'];
    }
  }

  Future<void> _save() async {
    if (_q.text.isEmpty || _recip.text.isEmpty) {
      return;
    }

    final raw = double.tryParse(_q.text) ?? 0;

    final qty = _type == 'صرف'
        ? -raw.abs()
        : raw.abs();

    final dbPath = await getDatabasesPath();

    final db = await openDatabase(
      p.join(dbPath, 'accounts.db'),
    );

    final data = {
      'quantity': qty,
      'date': _date,
      'recipient': _recip.text,
      'station': _station.text,
      'type': _type,
    };

    if (widget.existingTransaction == null) {
      await db.insert('transactions', data);
    } else {
      await db.update(
        'transactions',
        data,
        where: 'id = ?',
        whereArgs: [
          widget.existingTransaction!['id'],
        ],
      );
    }

    if (mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.existingTransaction == null
              ? 'إضافة عملية'
              : 'تعديل عملية',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'صرف',
                label: Text('صرف'),
                icon: Icon(Icons.south_west),
              ),
              ButtonSegment(
                value: 'وارد',
                label: Text('وارد'),
                icon: Icon(Icons.north_east),
              ),
            ],
            selected: {_type},
            onSelectionChanged: (s) {
              setState(() {
                _type = s.first;
              });
            },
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
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}
