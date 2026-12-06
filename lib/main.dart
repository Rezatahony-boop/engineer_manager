import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

const navy = Color(0xFF0A2342), teal = Color(0xFF14B8B0), bg = Color(0xFFF2F6F9);
const months = ['فروردین','اردیبهشت','خرداد','تیر','مرداد','شهریور','مهر','آبان','آذر','دی','بهمن','اسفند'];

// ───────── Database ─────────
class DB {
  static Database? _d;
  static Future<Database> get d async => _d ??= await _open();
  static Future<String> get path async => p.join(await getDatabasesPath(), 'engineer.db');
  static Future<Database> _open() async => openDatabase(await path, version: 1, onCreate: (db, v) async {
        await db.execute('CREATE TABLE projects(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,address TEXT,start_date TEXT)');
        await db.execute('CREATE TABLE invoices(id INTEGER PRIMARY KEY AUTOINCREMENT,project_id INTEGER,kind TEXT,code INTEGER,date TEXT,desc TEXT,status TEXT,total INTEGER)');
        await db.execute('CREATE TABLE items(id INTEGER PRIMARY KEY AUTOINCREMENT,invoice_id INTEGER,name TEXT,qty REAL,price INTEGER)');
        await db.execute('CREATE TABLE reports(id INTEGER PRIMARY KEY AUTOINCREMENT,project_id INTEGER,date TEXT,desc TEXT)');
        await db.execute('CREATE TABLE petty(id INTEGER PRIMARY KEY AUTOINCREMENT,project_id INTEGER,amount INTEGER,date TEXT,from_acc TEXT,to_acc TEXT,images TEXT)');
      });
  static Future<void> close() async { await _d?.close(); _d = null; }
}

// ───────── Helpers ─────────
String jfmt(Jalali j) => '${j.year}/${j.month.toString().padLeft(2, '0')}/${j.day.toString().padLeft(2, '0')}';
String today() => jfmt(Jalali.now());
String money(num n) {
  final s = n.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) { if (i > 0 && (s.length - i) % 3 == 0) b.write(','); b.write(s[i]); }
  return b.toString();
}
int toInt(String s) => int.tryParse(s.replaceAll(RegExp(r'[,\s]'), '')) ?? 0;
void toast(BuildContext c, String m) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));

Future<String?> pickJ(BuildContext c, [String? init]) {
  final n = Jalali.now();
  int y = n.year, m = n.month, d = n.day;
  if (init != null && init.length == 10) { final s = init.split('/'); y = int.parse(s[0]); m = int.parse(s[1]); d = int.parse(s[2]); }
  y = y.clamp(1400, 1420);
  return showDialog<String>(context: c, builder: (_) => StatefulBuilder(builder: (ctx, st) {
        final maxD = m <= 6 ? 31 : (m <= 11 ? 30 : 29);
        if (d > maxD) d = maxD;
        Widget dd(int v, List<int> vals, String Function(int) lab, void Function(int) on) => Expanded(
            child: DropdownButton<int>(isExpanded: true, value: v, items: [for (final x in vals) DropdownMenuItem(value: x, child: Text(lab(x)))], onChanged: (x) => st(() => on(x!))));
        return AlertDialog(
          title: const Text('انتخاب تاریخ'),
          content: Row(children: [
            dd(d, [for (var i = 1; i <= maxD; i++) i], (x) => '$x', (x) => d = x),
            const SizedBox(width: 8),
            dd(m, [for (var i = 1; i <= 12; i++) i], (x) => months[x - 1], (x) => m = x),
            const SizedBox(width: 8),
            dd(y, [for (var i = 1400; i <= 1420; i++) i], (x) => '$x', (x) => y = x),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
            FilledButton(onPressed: () => Navigator.pop(ctx, jfmt(Jalali(y, m, d))), child: const Text('تأیید')),
          ],
        );
      }));
}

Future<bool> confirm(BuildContext c, String msg) async =>
    await showDialog<bool>(context: c, builder: (ctx) => AlertDialog(title: Text(msg), actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('خیر')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('بله')),
        ])) ?? false;

Future<String> saveImage(XFile f) async {
  final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'images'));
  await dir.create(recursive: true);
  final dest = p.join(dir.path, '${DateTime.now().microsecondsSinceEpoch}${p.extension(f.path)}');
  await File(f.path).copy(dest);
  return dest;
}

// ───────── UI kit ─────────
Widget box(Widget child, {EdgeInsets pad = const EdgeInsets.all(16), VoidCallback? onTap}) => Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), boxShadow: [BoxShadow(color: navy.withOpacity(.07), blurRadius: 14, offset: const Offset(0, 5))]),
      child: Material(color: Colors.transparent, child: InkWell(borderRadius: BorderRadius.circular(18), onTap: onTap, child: Padding(padding: pad, child: child))),
    );

Widget tf(TextEditingController c, String label, {TextInputType? kb, int lines = 1, IconData? icon, ValueChanged<String>? onChanged}) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(controller: c, keyboardType: kb, maxLines: lines, onChanged: onChanged, decoration: InputDecoration(labelText: label, prefixIcon: icon == null ? null : Icon(icon, color: teal))),
    );

Widget dateField(BuildContext ctx, String value, ValueChanged<String> on, {String label = 'تاریخ'}) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () async { final r = await pickJ(ctx, value); if (r != null) on(r); },
        child: InputDecorator(decoration: InputDecoration(labelText: label, prefixIcon: const Icon(Icons.calendar_month, color: teal)), child: Text(value.isEmpty ? 'انتخاب تاریخ' : value)),
      ),
    );

Widget bigBtn(String t, VoidCallback f, {IconData icon = Icons.check_circle}) => SizedBox(
      width: double.infinity, height: 54,
      child: FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: teal, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))), onPressed: f, icon: Icon(icon), label: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
    );

Widget header(String title, String sub, IconData icon) => Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      decoration: const BoxDecoration(gradient: LinearGradient(colors: [navy, Color(0xFF134E6F)], begin: Alignment.topRight, end: Alignment.bottomLeft), borderRadius: BorderRadius.vertical(bottom: Radius.circular(28))),
      child: Row(children: [
        CircleAvatar(radius: 26, backgroundColor: teal.withOpacity(.2), child: Icon(icon, color: teal, size: 28)),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
          if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: Colors.white70)),
        ])),
      ]),
    );

Scaffold pg(String title, Widget body, {Widget? fab}) => Scaffold(appBar: AppBar(title: Text(title)), body: body, floatingActionButton: fab);

class Tile { final String t; final IconData i; final Widget Function() page; Tile(this.t, this.i, this.page); }

Widget grid(BuildContext c, List<Tile> tiles, VoidCallback after) => GridView.count(
      shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.1,
      children: [
        for (final t in tiles)
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () async { await Navigator.push(c, MaterialPageRoute(builder: (_) => t.page())); after(); },
            child: Container(
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: navy.withOpacity(.08), blurRadius: 14, offset: const Offset(0, 6))]),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(shape: BoxShape.circle, gradient: const LinearGradient(colors: [navy, teal])), child: Icon(t.i, color: Colors.white, size: 28)),
                const SizedBox(height: 10),
                Text(t.t, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, color: navy)),
              ]),
            ),
          ),
      ],
    );

// ───────── App ─────────
void main() { WidgetsFlutterBinding.ensureInitialized(); runApp(const App()); }

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'سامانه مدیریت پروژه',
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: teal, primary: navy, secondary: teal),
          scaffoldBackgroundColor: bg,
          appBarTheme: const AppBarTheme(backgroundColor: navy, foregroundColor: Colors.white, centerTitle: true),
          inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: teal, width: 2))),
        ),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: const Home(),
      );
}

// ───────── Dashboard ─────────
class Home extends StatefulWidget { const Home({super.key}); @override State<Home> createState() => _HomeState(); }
class _HomeState extends State<Home> {
  String name = 'کاربر'; String? photo;
  Future<List<num>> stats() async {
    final d = await DB.d;
    final a = Sqflite.firstIntValue(await d.rawQuery('SELECT COUNT(*) FROM projects')) ?? 0;
    final b = (await d.rawQuery('SELECT COALESCE(SUM(total),0) t FROM invoices')).first['t'] as num;
    final c = (await d.rawQuery('SELECT COALESCE(SUM(amount),0) t FROM petty')).first['t'] as num;
    return [a, b, c];
  }
  Future<void> load() async { final s = await SharedPreferences.getInstance(); setState(() { name = s.getString('name') ?? 'کاربر'; photo = s.getString('photo'); }); }
  @override void initState() { super.initState(); load(); }
  Widget stat(String t, String v, IconData i) => Expanded(child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4), padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white.withOpacity(.12), borderRadius: BorderRadius.circular(16)),
        child: Column(children: [Icon(i, color: teal), const SizedBox(height: 6), Text(v, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)), Text(t, style: const TextStyle(color: Colors.white70, fontSize: 11))]),
      ));
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(padding: EdgeInsets.zero, children: [
        Container(
          padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 16, 20, 24),
          decoration: const BoxDecoration(gradient: LinearGradient(colors: [navy, Color(0xFF134E6F)], begin: Alignment.topRight, end: Alignment.bottomLeft), borderRadius: BorderRadius.vertical(bottom: Radius.circular(32))),
          child: Column(children: [
            Row(children: [
              Container(padding: const EdgeInsets.all(3), decoration: const BoxDecoration(shape: BoxShape.circle, color: teal), child: CircleAvatar(radius: 28, backgroundColor: Colors.white, backgroundImage: photo != null ? FileImage(File(photo!)) : null, child: photo == null ? const Icon(Icons.person, color: navy, size: 30) : null)),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('خوش آمدید', style: TextStyle(color: Colors.white70)),
                Text(name, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
              ])),
              IconButton(icon: const Icon(Icons.settings, color: Colors.white), onPressed: () async { await Navigator.push(context, MaterialPageRoute(builder: (_) => const Settings())); load(); }),
            ]),
            const SizedBox(height: 18),
            FutureBuilder<List<num>>(future: stats(), builder: (c, s) {
              final v = s.data ?? [0, 0, 0];
              return Row(children: [stat('پروژه', '${v[0]}', Icons.apartment), stat('جمع فاکتورها', money(v[1]), Icons.receipt_long), stat('جمع تنخواه', money(v[2]), Icons.account_balance_wallet)]);
            }),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: grid(context, [
            Tile('ثبت پروژه جدید', Icons.add_business, () => const ProjectForm()),
            Tile('پروژه‌ها', Icons.folder_copy, () => const Projects()),
          ], () => setState(() {})),
        ),
      ]),
    );
  }
}

// ───────── Projects ─────────
class ProjectForm extends StatefulWidget { const ProjectForm({super.key}); @override State<ProjectForm> createState() => _PFState(); }
class _PFState extends State<ProjectForm> {
  final n = TextEditingController(), a = TextEditingController(); String date = today();
  @override
  Widget build(BuildContext context) => pg('ثبت پروژه جدید', ListView(padding: const EdgeInsets.all(16), children: [
        tf(n, 'نام پروژه', icon: Icons.apartment),
        tf(a, 'آدرس پروژه', icon: Icons.location_on, lines: 2),
        dateField(context, date, (v) => setState(() => date = v), label: 'تاریخ شروع پروژه'),
        const SizedBox(height: 8),
        bigBtn('ثبت پروژه', () async {
          if (n.text.trim().isEmpty) return toast(context, 'نام پروژه را وارد کنید');
          await (await DB.d).insert('projects', {'name': n.text.trim(), 'address': a.text.trim(), 'start_date': date});
          if (mounted) { toast(context, 'پروژه ثبت شد'); Navigator.pop(context); }
        }),
      ]));
}

class Projects extends StatefulWidget { const Projects({super.key}); @override State<Projects> createState() => _PState(); }
class _PState extends State<Projects> {
  @override
  Widget build(BuildContext context) => pg('پروژه‌ها', FutureBuilder<List<Map>>(
        future: DB.d.then((d) => d.query('projects', orderBy: 'id DESC')),
        builder: (c, s) {
          final l = s.data ?? [];
          if (l.isEmpty) return const Center(child: Text('هنوز پروژه‌ای ثبت نشده'));
          return ListView(padding: const EdgeInsets.all(16), children: [
            for (final r in l)
              box(Row(children: [
                const CircleAvatar(backgroundColor: navy, child: Icon(Icons.apartment, color: teal)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r['name'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: navy)),
                  if ((r['address'] as String).isNotEmpty) Text(r['address'], style: const TextStyle(color: Colors.black54)),
                  Text('شروع: ${r['start_date']}', style: const TextStyle(color: teal, fontSize: 12)),
                ])),
                IconButton(icon: const Icon(Icons.delete_outline, color: Colors.redAccent), onPressed: () async {
                  if (!await confirm(context, 'پروژه و تمام اطلاعاتش حذف شود؟')) return;
                  final d = await DB.d, id = r['id'];
                  await d.rawDelete('DELETE FROM items WHERE invoice_id IN (SELECT id FROM invoices WHERE project_id=?)', [id]);
                  for (final t in ['invoices', 'reports', 'petty']) { await d.delete(t, where: 'project_id=?', whereArgs: [id]); }
                  await d.delete('projects', where: 'id=?', whereArgs: [id]);
                  setState(() {});
                }),
              ]), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProjectPage(r)))),
          ]);
        },
      ));
}

class ProjectPage extends StatelessWidget {
  final Map pr; const ProjectPage(this.pr, {super.key});
  @override
  Widget build(BuildContext context) {
    final id = pr['id'] as int;
    return pg(pr['name'], ListView(children: [
      header(pr['name'], pr['address'] ?? '', Icons.apartment),
      Padding(padding: const EdgeInsets.all(16), child: grid(context, [
        Tile('فاکتور جدید', Icons.note_add, () => InvoiceForm(id, 'inv')),
        Tile('گزارش صورت وضعیت', Icons.assignment, () => SubMenu('گزارش صورت وضعیت', [Tile('ثبت گزارش جدید', Icons.edit_note, () => ReportForm(id)), Tile('مشاهده گزارش‌ها', Icons.manage_search, () => RecordList('گزارش‌های صورت وضعیت', 'reports', id))])),
        Tile('فاکتور گیری', Icons.date_range, () => InvoiceRange(id)),
        Tile('تنخواه', Icons.account_balance_wallet, () => SubMenu('تنخواه', [Tile('ثبت تنخواه', Icons.add_card, () => PettyForm(id)), Tile('گزارش تنخواه', Icons.manage_search, () => RecordList('گزارش تنخواه', 'petty', id))])),
        Tile('فاکتور جزع', Icons.receipt, () => InvoiceForm(id, 'joz')),
      ], () {})),
    ]));
  }
}

class SubMenu extends StatelessWidget {
  final String title; final List<Tile> tiles; const SubMenu(this.title, this.tiles, {super.key});
  @override
  Widget build(BuildContext context) => pg(title, ListView(children: [header(title, '', Icons.folder_open), Padding(padding: const EdgeInsets.all(16), child: grid(context, tiles, () {}))]));
}

// ───────── Invoice ─────────
class _Row { final n = TextEditingController(), q = TextEditingController(text: '1'), pr = TextEditingController();
  int get total => ((double.tryParse(q.text) ?? 0) * toInt(pr.text)).round(); }

class InvoiceForm extends StatefulWidget { final int pid; final String kind; const InvoiceForm(this.pid, this.kind, {super.key}); @override State<InvoiceForm> createState() => _IFState(); }
class _IFState extends State<InvoiceForm> {
  final desc = TextEditingController(); String date = today(), status = 'پرداخت شده'; int code = 0;
  final rows = [_Row()];
  int get sum => rows.fold(0, (a, r) => a + r.total);
  @override
  void initState() { super.initState(); DB.d.then((d) async {
    final m = Sqflite.firstIntValue(await d.rawQuery('SELECT MAX(code) FROM invoices WHERE kind=?', [widget.kind]));
    setState(() => code = (m ?? 109) + 1); }); }
  Widget cell(TextEditingController c, {int flex = 1, TextInputType? kb, String? hint}) => Expanded(flex: flex, child: Padding(padding: const EdgeInsets.all(2), child: TextField(controller: c, keyboardType: kb, onChanged: (_) => setState(() {}), textAlign: TextAlign.center, style: const TextStyle(fontSize: 13), decoration: InputDecoration(hintText: hint, isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4)))));
  Widget head(String t, int f) => Expanded(flex: f, child: Center(child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))));
  @override
  Widget build(BuildContext context) => pg(widget.kind == 'inv' ? 'فاکتور جدید' : 'فاکتور جزع', ListView(padding: const EdgeInsets.all(16), children: [
        box(Row(children: [
          const Icon(Icons.tag, color: teal), const SizedBox(width: 8),
          const Text('کد فاکتور', style: TextStyle(color: Colors.black54)), const Spacer(),
          Container(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8), decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(12)), child: Text('$code', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold))),
        ])),
        tf(desc, 'شرح', icon: Icons.notes, lines: 2),
        dateField(context, date, (v) => setState(() => date = v)),
        Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: Colors.white, border: Border.all(color: navy.withOpacity(.15))),
          child: Column(children: [
            Container(padding: const EdgeInsets.symmetric(vertical: 10), decoration: const BoxDecoration(color: navy, borderRadius: BorderRadius.vertical(top: Radius.circular(15))), child: Row(children: [head('نام کالا', 4), head('تعداد', 2), head('قیمت واحد', 3), head('قیمت کل', 3), const SizedBox(width: 36)])),
            for (var i = 0; i < rows.length; i++)
              Container(color: i.isOdd ? bg : Colors.white, padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
                cell(rows[i].n, flex: 4, hint: 'کالا'),
                cell(rows[i].q, flex: 2, kb: TextInputType.number),
                cell(rows[i].pr, flex: 3, kb: TextInputType.number),
                Expanded(flex: 3, child: Center(child: Text(money(rows[i].total), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: navy)))),
                SizedBox(width: 36, child: IconButton(padding: EdgeInsets.zero, icon: const Icon(Icons.close, size: 18, color: Colors.redAccent), onPressed: () => setState(() { if (rows.length > 1) rows.removeAt(i); }))),
              ])),
            TextButton.icon(onPressed: () => setState(() => rows.add(_Row())), icon: const Icon(Icons.add, color: teal), label: const Text('افزودن ردیف', style: TextStyle(color: teal))),
          ]),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(value: status, decoration: const InputDecoration(labelText: 'وضعیت پرداخت', prefixIcon: Icon(Icons.payments, color: teal)), items: ['پرداخت شده', 'پرداخت نشده', 'چک', 'نسیه'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(), onChanged: (v) => setState(() => status = v!)),
        const SizedBox(height: 12),
        Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(gradient: const LinearGradient(colors: [navy, Color(0xFF134E6F)]), borderRadius: BorderRadius.circular(16)), child: Row(children: [
          const Text('جمع کل فاکتور', style: TextStyle(color: Colors.white70)), const Spacer(),
          Text('${money(sum)} تومان', style: const TextStyle(color: teal, fontSize: 20, fontWeight: FontWeight.bold)),
        ])),
        const SizedBox(height: 16),
        bigBtn('ثبت', () async {
          final valid = rows.where((r) => r.n.text.trim().isNotEmpty).toList();
          if (valid.isEmpty) return toast(context, 'حداقل یک کالا وارد کنید');
          final d = await DB.d;
          final m = Sqflite.firstIntValue(await d.rawQuery('SELECT MAX(code) FROM invoices WHERE kind=?', [widget.kind]));
          final id = await d.insert('invoices', {'project_id': widget.pid, 'kind': widget.kind, 'code': (m ?? 109) + 1, 'date': date, 'desc': desc.text.trim(), 'status': status, 'total': valid.fold<int>(0, (a, r) => a + r.total)});
          for (final r in valid) { await d.insert('items', {'invoice_id': id, 'name': r.n.text.trim(), 'qty': double.tryParse(r.q.text) ?? 0, 'price': toInt(r.pr.text)}); }
          if (mounted) { toast(context, 'فاکتور ${(m ?? 109) + 1} ثبت شد'); Navigator.pop(context); }
        }),
      ]));
}

class InvoiceRange extends StatefulWidget { final int pid; const InvoiceRange(this.pid, {super.key}); @override State<InvoiceRange> createState() => _IRState(); }
class _IRState extends State<InvoiceRange> {
  String from = '', to = ''; List<Map>? res;
  @override
  Widget build(BuildContext context) => pg('فاکتور گیری', ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: dateField(context, from, (v) => setState(() => from = v), label: 'از تاریخ')), const SizedBox(width: 10),
          Expanded(child: dateField(context, to, (v) => setState(() => to = v), label: 'تا تاریخ')),
        ]),
        bigBtn('نمایش فاکتورها', () async {
          if (from.isEmpty || to.isEmpty) return toast(context, 'هر دو تاریخ را انتخاب کنید');
          final r = await (await DB.d).query('invoices', where: 'project_id=? AND date>=? AND date<=?', whereArgs: [widget.pid, from, to], orderBy: 'date, code');
          setState(() => res = r);
        }, icon: Icons.search),
        const SizedBox(height: 16),
        if (res != null && res!.isEmpty) const Center(child: Text('فاکتوری در این بازه نیست')),
        if (res != null && res!.isNotEmpty) ...[
          box(Row(children: [const Text('جمع کل بازه'), const Spacer(), Text('${money(res!.fold<int>(0, (a, r) => a + (r['total'] as int)))} تومان', style: const TextStyle(color: teal, fontWeight: FontWeight.bold))])),
          for (final r in res!)
            box(Row(children: [
              Container(width: 52, padding: const EdgeInsets.symmetric(vertical: 10), decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(12)), child: Text('${r['code']}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r['kind'] == 'joz' ? 'فاکتور جزع' : 'فاکتور'} • ${r['date']}', style: const TextStyle(fontWeight: FontWeight.bold, color: navy)),
                Text('${r['desc']}'.isEmpty ? r['status'] : '${r['desc']} • ${r['status']}', style: const TextStyle(color: Colors.black54, fontSize: 12)),
              ])),
              Text(money(r['total']), style: const TextStyle(fontWeight: FontWeight.bold)),
            ]), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceView(r)))),
        ],
      ]));
}

class InvoiceView extends StatelessWidget {
  final Map inv; const InvoiceView(this.inv, {super.key});
  @override
  Widget build(BuildContext context) => pg('فاکتور ${inv['code']}', FutureBuilder<List<Map>>(
        future: DB.d.then((d) => d.query('items', where: 'invoice_id=?', whereArgs: [inv['id']])),
        builder: (c, s) {
          final it = s.data ?? [];
          Widget cellT(String t, {bool b = false, int f = 1}) => Expanded(flex: f, child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(t, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: b ? FontWeight.bold : null, color: b ? Colors.white : null))));
          return ListView(padding: const EdgeInsets.all(16), children: [
            box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('کد فاکتور: ${inv['code']}', style: const TextStyle(fontWeight: FontWeight.bold, color: navy, fontSize: 17)),
              Text('تاریخ: ${inv['date']}'), if ('${inv['desc']}'.isNotEmpty) Text('شرح: ${inv['desc']}'), Text('وضعیت پرداخت: ${inv['status']}'),
            ])),
            ClipRRect(borderRadius: BorderRadius.circular(14), child: Column(children: [
              Container(color: navy, child: Row(children: [cellT('نام کالا', b: true, f: 4), cellT('تعداد', b: true, f: 2), cellT('قیمت واحد', b: true, f: 3), cellT('قیمت کل', b: true, f: 3)])),
              for (var i = 0; i < it.length; i++)
                Container(color: i.isOdd ? bg : Colors.white, child: Row(children: [
                  cellT('${it[i]['name']}', f: 4), cellT('${it[i]['qty']}'.replaceAll('.0', ''), f: 2), cellT(money(it[i]['price']), f: 3), cellT(money((it[i]['qty'] as num) * (it[i]['price'] as int)), f: 3),
                ])),
              Container(color: teal, padding: const EdgeInsets.all(14), child: Row(children: [const Text('جمع کل', style: TextStyle(color: Colors.white)), const Spacer(), Text('${money(inv['total'])} تومان', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))])),
            ])),
            const SizedBox(height: 16),
            OutlinedButton.icon(style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent), onPressed: () async {
              if (!await confirm(context, 'این فاکتور حذف شود؟')) return;
              final d = await DB.d; await d.delete('items', where: 'invoice_id=?', whereArgs: [inv['id']]); await d.delete('invoices', where: 'id=?', whereArgs: [inv['id']]);
              if (context.mounted) Navigator.pop(context);
            }, icon: const Icon(Icons.delete_outline), label: const Text('حذف فاکتور')),
          ]);
        },
      ));
}

// ───────── Reports / Petty ─────────
class ReportForm extends StatefulWidget { final int pid; const ReportForm(this.pid, {super.key}); @override State<ReportForm> createState() => _RFState(); }
class _RFState extends State<ReportForm> {
  final desc = TextEditingController(); String date = today();
  @override
  Widget build(BuildContext context) => pg('ثبت گزارش جدید', ListView(padding: const EdgeInsets.all(16), children: [
        dateField(context, date, (v) => setState(() => date = v)),
        tf(desc, 'شرح گزارش', lines: 10, icon: Icons.notes),
        bigBtn('ثبت گزارش', () async {
          if (desc.text.trim().isEmpty) return toast(context, 'شرح را وارد کنید');
          await (await DB.d).insert('reports', {'project_id': widget.pid, 'date': date, 'desc': desc.text.trim()});
          if (mounted) { toast(context, 'گزارش ثبت شد'); Navigator.pop(context); }
        }),
      ]));
}

class PettyForm extends StatefulWidget { final int pid; const PettyForm(this.pid, {super.key}); @override State<PettyForm> createState() => _PTState(); }
class _PTState extends State<PettyForm> {
  final amt = TextEditingController(), from = TextEditingController(), to = TextEditingController(); String date = today(); final imgs = <String>[];
  Future<void> add(ImageSource s) async {
    final f = await ImagePicker().pickImage(source: s, imageQuality: 80);
    if (f != null) { final path = await saveImage(f); setState(() => imgs.add(path)); }
  }
  @override
  Widget build(BuildContext context) => pg('ثبت تنخواه', ListView(padding: const EdgeInsets.all(16), children: [
        tf(amt, 'مبلغ (تومان)', kb: TextInputType.number, icon: Icons.payments),
        dateField(context, date, (v) => setState(() => date = v)),
        tf(from, 'از شماره حساب پرداخت شده', kb: TextInputType.number, icon: Icons.call_made),
        tf(to, 'به شماره حساب پرداخت شده', kb: TextInputType.number, icon: Icons.call_received),
        box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('مستندات', style: TextStyle(fontWeight: FontWeight.bold, color: navy)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final i in imgs) Stack(children: [
              ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(File(i), width: 78, height: 78, fit: BoxFit.cover)),
              Positioned(top: 0, left: 0, child: InkWell(onTap: () => setState(() => imgs.remove(i)), child: const CircleAvatar(radius: 11, backgroundColor: Colors.redAccent, child: Icon(Icons.close, size: 14, color: Colors.white)))),
            ]),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () => add(ImageSource.gallery), icon: const Icon(Icons.photo_library), label: const Text('گالری'))), const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(onPressed: () => add(ImageSource.camera), icon: const Icon(Icons.photo_camera), label: const Text('دوربین'))),
          ]),
        ])),
        bigBtn('ثبت تنخواه', () async {
          if (toInt(amt.text) == 0) return toast(context, 'مبلغ را وارد کنید');
          await (await DB.d).insert('petty', {'project_id': widget.pid, 'amount': toInt(amt.text), 'date': date, 'from_acc': from.text.trim(), 'to_acc': to.text.trim(), 'images': jsonEncode(imgs)});
          if (mounted) { toast(context, 'تنخواه ثبت شد'); Navigator.pop(context); }
        }),
      ]));
}

class RecordList extends StatefulWidget { final String title, table; final int pid; const RecordList(this.title, this.table, this.pid, {super.key}); @override State<RecordList> createState() => _RLState(); }
class _RLState extends State<RecordList> {
  int year = Jalali.now().year.clamp(1400, 1420); int? month; String date = '';
  String get prefix => date.isNotEmpty ? date : (month == null ? '$year/' : '$year/${month.toString().padLeft(2, '0')}/');
  void viewImg(String path) => showDialog(context: context, builder: (_) => Dialog(child: InteractiveViewer(child: Image.file(File(path)))));
  @override
  Widget build(BuildContext context) => pg(widget.title, Column(children: [
        Container(
          padding: const EdgeInsets.all(12), color: Colors.white,
          child: Column(children: [
            Row(children: [
              Expanded(child: DropdownButtonFormField<int?>(value: month, decoration: const InputDecoration(labelText: 'ماه', isDense: true), items: [const DropdownMenuItem(value: null, child: Text('همه ماه‌ها')), for (var i = 1; i <= 12; i++) DropdownMenuItem(value: i, child: Text(months[i - 1]))], onChanged: (v) => setState(() { month = v; date = ''; }))),
              const SizedBox(width: 10),
              Expanded(child: DropdownButtonFormField<int>(value: year, decoration: const InputDecoration(labelText: 'سال', isDense: true), items: [for (var i = 1400; i <= 1420; i++) DropdownMenuItem(value: i, child: Text('$i'))], onChanged: (v) => setState(() { year = v!; date = ''; }))),
            ]),
            const SizedBox(height: 10),
            InkWell(onTap: () async { final r = await pickJ(context, date); if (r != null) setState(() => date = r); }, child: InputDecorator(decoration: InputDecoration(labelText: 'جستجو با تاریخ', isDense: true, prefixIcon: const Icon(Icons.search, color: teal), suffixIcon: date.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => date = ''))), child: Text(date.isEmpty ? 'انتخاب تاریخ' : date))),
          ]),
        ),
        Expanded(child: FutureBuilder<List<Map>>(
          future: DB.d.then((d) => d.query(widget.table, where: 'project_id=? AND date LIKE ?', whereArgs: [widget.pid, '$prefix%'], orderBy: 'date DESC, id DESC')),
          builder: (c, s) {
            final l = s.data ?? [];
            if (l.isEmpty) return const Center(child: Text('موردی یافت نشد'));
            return ListView(padding: const EdgeInsets.all(16), children: [
              for (final r in l)
                box(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: widget.table == 'reports'
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(r['date'], style: const TextStyle(color: teal, fontWeight: FontWeight.bold)), const SizedBox(height: 6), Text(r['desc'])])
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [Text('${money(r['amount'])} تومان', style: const TextStyle(fontWeight: FontWeight.bold, color: navy, fontSize: 16)), const Spacer(), Text(r['date'], style: const TextStyle(color: teal))]),
                          if ('${r['from_acc']}'.isNotEmpty) Text('از حساب: ${r['from_acc']}', style: const TextStyle(fontSize: 12)),
                          if ('${r['to_acc']}'.isNotEmpty) Text('به حساب: ${r['to_acc']}', style: const TextStyle(fontSize: 12)),
                          Wrap(spacing: 6, runSpacing: 6, children: [for (final i in (jsonDecode(r['images'] ?? '[]') as List)) InkWell(onTap: () => viewImg(i), child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(File(i), width: 56, height: 56, fit: BoxFit.cover)))]),
                        ])),
                  IconButton(icon: const Icon(Icons.delete_outline, color: Colors.redAccent), onPressed: () async {
                    if (!await confirm(context, 'حذف شود؟')) return;
                    await (await DB.d).delete(widget.table, where: 'id=?', whereArgs: [r['id']]);
                    setState(() {});
                  }),
                ])),
            ]);
          },
        )),
      ]));
}

// ───────── Settings / Backup ─────────
class Settings extends StatefulWidget { const Settings({super.key}); @override State<Settings> createState() => _SState(); }
class _SState extends State<Settings> {
  final n = TextEditingController(); String? photo;
  @override
  void initState() { super.initState(); SharedPreferences.getInstance().then((s) => setState(() { n.text = s.getString('name') ?? ''; photo = s.getString('photo'); })); }
  @override
  Widget build(BuildContext context) => pg('تنظیمات', ListView(padding: const EdgeInsets.all(16), children: [
        Center(child: InkWell(onTap: () async {
          final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 80);
          if (f == null) return;
          final path = await saveImage(f); (await SharedPreferences.getInstance()).setString('photo', path); setState(() => photo = path);
        }, child: CircleAvatar(radius: 52, backgroundColor: teal, child: CircleAvatar(radius: 49, backgroundColor: Colors.white, backgroundImage: photo != null ? FileImage(File(photo!)) : null, child: photo == null ? const Icon(Icons.add_a_photo, color: navy, size: 30) : null)))),
        const SizedBox(height: 18),
        tf(n, 'نام کاربری', icon: Icons.person),
        bigBtn('ذخیره نام', () async { (await SharedPreferences.getInstance()).setString('name', n.text.trim()); if (mounted) toast(context, 'ذخیره شد'); }),
        const SizedBox(height: 24),
        const Text('پشتیبان‌گیری', style: TextStyle(fontWeight: FontWeight.bold, color: navy, fontSize: 16)),
        const SizedBox(height: 10),
        box(ListTile(leading: const Icon(Icons.cloud_upload, color: teal), title: const Text('گرفتن نسخه پشتیبان'), subtitle: const Text('ارسال فایل پشتیبان (واتساپ، تلگرام، ذخیره در فایل‌ها)'), onTap: () async {
          final d = await DB.d; await d.rawQuery('PRAGMA wal_checkpoint(FULL)');
          final tmp = p.join((await getTemporaryDirectory()).path, 'backup_${today().replaceAll('/', '-')}.db');
          await File(await DB.path).copy(tmp);
          await Share.shareXFiles([XFile(tmp)], text: 'پشتیبان سامانه مدیریت پروژه');
        }), pad: EdgeInsets.zero),
        box(ListTile(leading: const Icon(Icons.restore, color: Colors.orange), title: const Text('بازیابی از فایل پشتیبان'), subtitle: const Text('اطلاعات فعلی با فایل انتخابی جایگزین می‌شود'), onTap: () async {
          final r = await FilePicker.platform.pickFiles();
          if (r == null || r.files.single.path == null) return;
          if (!await confirm(context, 'اطلاعات فعلی جایگزین شود؟')) return;
          await DB.close();
          await File(r.files.single.path!).copy(await DB.path);
          if (mounted) toast(context, 'بازیابی انجام شد');
        }), pad: EdgeInsets.zero),
        const Text('توجه: عکس رسیدها داخل فایل پشتیبان نیست؛ فقط اطلاعات ثبت‌شده منتقل می‌شود.', style: TextStyle(color: Colors.black54, fontSize: 12)),
      ]));
}
