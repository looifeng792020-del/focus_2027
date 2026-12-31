import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';
import 'supabase_config.dart';

const appName = 'Focus.';
const subjects = [
  'Bahasa Melayu', 'English', '华文', 'Mathematics', 'Additional Mathematics',
  'Biology', 'Physics', 'Chemistry', '华文文学', 'Pendidikan Moral', 'Sejarah',
  'Chess', 'Piano', 'Exercise', 'Reading', 'Other'
];

final uuid = const Uuid();
final notifications = FlutterLocalNotificationsPlugin();
SupabaseClient? cloudClient;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tzdata.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Asia/Kuala_Lumpur'));
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
  const ios = DarwinInitializationSettings();
  await notifications.initialize(const InitializationSettings(android: android, iOS: ios));
  await notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
  await notifications.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, badge: true, sound: true);
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
    cloudClient = Supabase.instance.client;
  }
  runApp(const FocusApp());
}

class FocusApp extends StatelessWidget {
  const FocusApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Focus 2027', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff39765b), brightness: Brightness.light), useMaterial3: true, scaffoldBackgroundColor: const Color(0xfff7f8f6)),
    darkTheme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff78b99a), brightness: Brightness.dark), useMaterial3: true),
    home: const HomeShell(),
  );
}

class FocusRecord {
  FocusRecord({required this.id, required this.kind, required this.data, required this.updatedAt, this.deleted = false});
  final String id;
  final String kind;
  Map<String, dynamic> data;
  DateTime updatedAt;
  bool deleted;
  Map<String, dynamic> toJson() => {'id': id, 'kind': kind, 'data': data, 'updated_at': updatedAt.toUtc().toIso8601String(), 'deleted': deleted};
  factory FocusRecord.fromJson(Map<String, dynamic> j) => FocusRecord(id: j['id'].toString(), kind: j['kind'].toString(), data: Map<String, dynamic>.from(j['data'] ?? {}), updatedAt: DateTime.tryParse(j['updated_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(), deleted: j['deleted'] == true);
}

class FocusStore extends ChangeNotifier with WidgetsBindingObserver {
  static const _key = 'focus_records_v1';
  final List<FocusRecord> records = [];
  SharedPreferences? prefs;
  Timer? syncTimer;
  bool syncing = false;
  String syncMessage = '仅保存在本机';
  bool get cloudReady => cloudClient?.auth.currentUser != null;

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    prefs = await SharedPreferences.getInstance();
    final raw = prefs!.getString(_key);
    if (raw != null) {
      try { records.addAll((jsonDecode(raw) as List).map((e) => FocusRecord.fromJson(Map<String, dynamic>.from(e)))); } catch (_) {}
    }
    if (cloudReady) { await sync(); }
    if (!records.any((r) => r.kind == 'schedule' && !r.deleted)) {
      const defaults = [
        [0, '15:30–16:30', '自主学习 · 高级数学', 'Additional Mathematics'], [0, '16:30–17:00', '钢琴练习', 'Piano'], [0, '19:30–20:30', '自主学习 · 生物', 'Biology'],
        [1, '15:30–16:30', '自主学习 · 高级数学', 'Additional Mathematics'], [1, '16:30–17:00', '钢琴练习', 'Piano'], [1, '19:30–20:30', '自主学习 · 历史', 'Sejarah'],
        [2, '15:30–16:30', '自主学习 · 物理', 'Physics'], [2, '16:30–17:00', '钢琴练习', 'Piano'], [2, '19:30–20:30', '自主学习 · 英文', 'English'],
        [3, '15:00–16:00', '自主学习 · 高级数学', 'Additional Mathematics'], [3, '16:00–16:30', '钢琴练习', 'Piano'], [3, '19:30–20:30', '自主学习 · 化学', 'Chemistry'],
        [4, '15:30–17:30', '华文文学网课', '华文文学'], [4, '18:30–19:30', '自主学习 · 华文', '华文'], [4, '20:00–21:00', '自主学习 · 道德教育', 'Pendidikan Moral'],
        [5, '09:00–10:00', '自主学习 · 物理', 'Physics'], [5, '10:30–11:30', '自主学习 · 马来文', 'Bahasa Melayu'], [5, '16:00–18:00', '国际象棋自由对弈', 'Chess'],
        [6, '08:00–10:00', '国际象棋社团', 'Chess'], [6, '10:30–11:30', '自主学习 · 数学', 'Mathematics'], [6, '19:30–20:30', '自主学习 · 华文文学', '华文文学'],
      ];
      for (var i = 0; i < defaults.length; i++) { final item = defaults[i]; records.add(FocusRecord(id: 'default-schedule-$i', kind: 'schedule', data: {'day': item[0], 'time': item[1], 'title': item[2], 'subject': item[3]}, updatedAt: DateTime.now())); }
      await prefs!.setString(_key, jsonEncode(records.map((e) => e.toJson()).toList()));
      if (cloudReady) await sync();
    }
    syncTimer = Timer.periodic(const Duration(seconds: 45), (_) { if (cloudReady) sync(); });
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && cloudReady) sync();
  }

  Future<void> _save() async {
    await prefs?.setString(_key, jsonEncode(records.map((e) => e.toJson()).toList()));
    notifyListeners();
    if (cloudReady) unawaited(sync());
  }

  List<FocusRecord> ofKind(String kind) => records.where((r) => r.kind == kind && !r.deleted).toList();

  Future<void> put(String kind, Map<String, dynamic> data, {String? id}) async {
    final now = DateTime.now();
    final existing = id == null ? null : records.where((r) => r.id == id).firstOrNull;
    if (existing == null) {
      records.add(FocusRecord(id: id ?? uuid.v4(), kind: kind, data: data, updatedAt: now));
    } else {
      existing.data = data; existing.updatedAt = now; existing.deleted = false;
    }
    await _save();
  }

  Future<void> remove(FocusRecord r) async { r.deleted = true; r.updatedAt = DateTime.now(); await _save(); }

  Future<void> sync() async {
    if (syncing || !cloudReady) return;
    syncing = true; syncMessage = '正在同步…'; notifyListeners();
    try {
      final client = cloudClient!;
      final userId = client.auth.currentUser!.id;
      final remote = await client.from('focus_records').select().eq('user_id', userId);
      final remoteRecords = (remote as List).map((e) => FocusRecord.fromJson({'id': e['id'], 'kind': e['kind'], 'data': e['data'], 'updated_at': e['updated_at'], 'deleted': e['deleted']})).toList();
      for (final rr in remoteRecords) {
        final local = records.where((r) => r.id == rr.id).firstOrNull;
        if (local == null) { records.add(rr); }
        else if (rr.updatedAt.isAfter(local.updatedAt)) { local.data = rr.data; local.updatedAt = rr.updatedAt; local.deleted = rr.deleted; }
      }
      final rows = records.map((r) => {'id': r.id, 'user_id': userId, 'kind': r.kind, 'data': r.data, 'deleted': r.deleted, 'updated_at': r.updatedAt.toUtc().toIso8601String()}).toList();
      if (rows.isNotEmpty) await client.from('focus_records').upsert(rows, onConflict: 'id');
      await prefs?.setString(_key, jsonEncode(records.map((e) => e.toJson()).toList()));
      syncMessage = '已同步 · ${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}';
    } catch (e, stackTrace) {
  debugPrint('SUPABASE SYNC ERROR: $e');
  debugPrintStack(stackTrace: stackTrace);
  syncMessage = '同步失败，数据仍保存在本机';
}
    syncing = false; notifyListeners();
  }

  Future<void> signOut() async { await cloudClient?.auth.signOut(); syncMessage = '仅保存在本机'; notifyListeners(); }
  @override
  void dispose() { syncTimer?.cancel(); WidgetsBinding.instance.removeObserver(this); super.dispose(); }
}

extension FirstOrNull<T> on Iterable<T> { T? get firstOrNull => isEmpty ? null : first; }

class HomeShell extends StatefulWidget { const HomeShell({super.key}); @override State<HomeShell> createState() => _HomeShellState(); }
class _HomeShellState extends State<HomeShell> {
  final store = FocusStore(); int tab = 0; bool ready = false;
  @override void initState() { super.initState(); _start(); }
  Future<void> _start() async { await store.init(); if (mounted) setState(() => ready = true); }
  @override void dispose() { store.dispose(); super.dispose(); }

@override
Widget build(BuildContext context) {
  if (!ready) {
    return const Scaffold(
      body: Center(
        child: CircularProgressIndicator(),
      ),
    );
  }

  return AnimatedBuilder(
    animation: store,
    builder: (context, _) {
      // Important: rebuild page widgets whenever store changes.
      final pages = [
        TodayPage(store: store),
        TimerPage(store: store),
        WeekPage(store: store),
        SettingsPage(store: store),
      ];

      return Scaffold(
        body: SafeArea(
          child: pages[tab],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (v) {
            setState(() => tab = v);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.today_outlined),
              selectedIcon: Icon(Icons.today),
              label: 'Today',
            ),
            NavigationDestination(
              icon: Icon(Icons.timer_outlined),
              selectedIcon: Icon(Icons.timer),
              label: 'Focus',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_view_week_outlined),
              selectedIcon: Icon(Icons.calendar_view_week),
              label: 'Week',
            ),
            NavigationDestination(
              icon: Icon(Icons.tune),
              label: 'Settings',
            ),
          ],
        ),
      );
    },
  );
}
}

class TodayPage extends StatelessWidget {
  const TodayPage({super.key, required this.store}); final FocusStore store;
  @override Widget build(BuildContext context) {
    final today = DateTime.now(); final dayKey = dateKey(today);
    final tasks = store.ofKind('task').where((r) => r.data['date'] == dayKey).toList()..sort((a,b) => (a.data['time'] ?? '').compareTo(b.data['time'] ?? ''));
    final sessions = store.ofKind('session').where((r) => r.data['date'] == dayKey).toList();
    final minutes = sessions.fold<int>(0, (s,r) => s + ((r.data['minutes'] ?? 0) as num).round());
    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 28), children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Focus.', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -1.5)), IconButton(onPressed: () => store.sync(), icon: const Icon(Icons.cloud_sync_outlined), tooltip: 'Sync now')]),
      Text(longDate(today), style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.secondary)), const SizedBox(height: 20),
      Card(elevation: 0, color: Theme.of(context).colorScheme.primaryContainer, child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('自主学习 · 今日目标'), const SizedBox(height: 8), Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Text('$minutes', style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w700)), const Padding(padding: EdgeInsets.only(bottom: 7), child: Text(' / 120 min'))]), const SizedBox(height: 8), LinearProgressIndicator(value: (minutes / 120).clamp(0, 1), minHeight: 8, borderRadius: BorderRadius.circular(10))]))),
      const SizedBox(height: 18), Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Today’s tasks', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)), FilledButton.tonalIcon(onPressed: () => editTask(context, store), icon: const Icon(Icons.add), label: const Text('Add'))]), const SizedBox(height: 8),
      if (tasks.isEmpty) const EmptyHint(text: '今天还没有任务。添加一个小目标，开始行动。'),
      ...tasks.map((r) => Card(
        elevation: 0,
        child: CheckboxListTile(
          value: r.data['done'] == true,
          onChanged: (v) => store.put('task', {...r.data, 'done': v == true}, id: r.id),
          title: Text(
            r.data['title'] ?? 'Untitled',
            style: TextStyle(
              decoration: r.data['done'] == true ? TextDecoration.lineThrough : null,
            ),
          ),
          subtitle: Text('${r.data['subject'] ?? 'Other'} · ${r.data['time'] ?? 'Any time'}'),
          secondary: IconButton(
            icon: const Icon(Icons.more_horiz),
            onPressed: () => editTask(context, store, record: r),
          ),
        ),
      )),
      const SizedBox(height: 14), Text('Quick actions', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)), const SizedBox(height: 8), Row(children: [Expanded(child: OutlinedButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FullTimerPage(store: store))), icon: const Icon(Icons.play_arrow), label: const Text('Start focus'))), const SizedBox(width: 10), Expanded(child: OutlinedButton.icon(onPressed: () => editTask(context, store), icon: const Icon(Icons.add_task), label: const Text('New task')))]),
      const SizedBox(height: 18), Text(store.syncMessage, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
    ]);
  }
}

class TimerPage extends StatelessWidget { const TimerPage({super.key, required this.store}); final FocusStore store;
  Future<void> customTimer(BuildContext context) async { final c = TextEditingController(text: '35'); final value = await showDialog<int>(context: context, builder: (ctx) => AlertDialog(title: const Text('Custom timer'), content: TextField(controller: c, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minutes', hintText: '1–240')), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () { final n = int.tryParse(c.text); if (n != null && n > 0 && n <= 240) Navigator.pop(ctx, n); }, child: const Text('Start'))])); if (value != null && context.mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => FullTimerPage(store: store, initialMinutes: value))); }
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Focus timer', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('Choose a session length, then keep your phone out of reach.'),
        const SizedBox(height: 24),
        ...[25, 50, 60, 120].map((m) => Card(
          elevation: 0,
          child: ListTile(
            leading: const Icon(Icons.timer_outlined),
            title: Text('$m minutes'),
            subtitle: Text(m == 25 ? 'Short focus' : m == 50 ? 'Deep focus' : m == 60 ? 'One study block' : 'Daily study target'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => FullTimerPage(store: store, initialMinutes: m)),
            ),
          ),
        )),
        Card(
          elevation: 0,
          child: ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Custom duration'),
            subtitle: const Text('Choose 1–240 minutes'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => customTimer(context),
          ),
        ),
      ],
    );
  }
}

class FullTimerPage extends StatefulWidget { const FullTimerPage({super.key, required this.store, this.initialMinutes = 50}); final FocusStore store; final int initialMinutes; @override State<FullTimerPage> createState() => _FullTimerPageState(); }
class _FullTimerPageState extends State<FullTimerPage> {
  late int remaining; late int total; Timer? ticker; bool running = false; bool finished = false; String subject = 'Additional Mathematics'; DateTime? started; DateTime? endsAt;
  @override void initState() { super.initState(); total = widget.initialMinutes * 60; remaining = total; }
  void start() { if (finished) return; started ??= DateTime.now(); endsAt = DateTime.now().add(Duration(seconds: remaining)); ticker?.cancel(); setState(() => running = true); ticker = Timer.periodic(const Duration(seconds: 1), (_) { final left = endsAt!.difference(DateTime.now()).inSeconds; if (left <= 0) { ticker?.cancel(); setState(() { remaining = 0; running = false; finished = true; }); _complete(); } else { setState(() => remaining = left); } }); _scheduleNotification(); }
  Future<void> _scheduleNotification() async { const details = NotificationDetails(android: AndroidNotificationDetails('focus_timer', 'Focus timer', channelDescription: 'Timer completion alerts', importance: Importance.max, priority: Priority.high, playSound: true), iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true)); await notifications.zonedSchedule(77, 'Focus session finished', 'Take a short break and record what you learned.', tz.TZDateTime.now(tz.local).add(Duration(seconds: remaining)), details, uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime, androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle); }
  Future<void> _complete() async { await notifications.cancel(77); await notifications.show(78, 'Focus session finished', 'Take a short break and record what you learned.', const NotificationDetails(android: AndroidNotificationDetails('focus_timer', 'Focus timer', importance: Importance.max, priority: Priority.high), iOS: DarwinNotificationDetails())); final elapsed = (total - remaining) ~/ 60; if (elapsed > 0) await widget.store.put('session', {'date': dateKey(DateTime.now()), 'minutes': elapsed, 'subject': subject, 'started_at': (started ?? DateTime.now()).toIso8601String()}); }
  void pause() { if (endsAt != null) remaining = endsAt!.difference(DateTime.now()).inSeconds.clamp(0, total).toInt(); ticker?.cancel(); notifications.cancel(77); setState(() => running = false); }
  void reset() { ticker?.cancel(); notifications.cancel(77); setState(() { remaining = total; running = false; finished = false; started = null; endsAt = null; }); }
  @override void dispose() { ticker?.cancel(); super.dispose(); }
  @override Widget build(BuildContext context) { final m = (remaining ~/ 60).toString().padLeft(2, '0'), s = (remaining % 60).toString().padLeft(2, '0'); return Scaffold(appBar: AppBar(title: const Text('Focus session')), body: Padding(padding: const EdgeInsets.all(24), child: Column(children: [const Spacer(), DropdownButtonFormField<String>(value: subject, decoration: const InputDecoration(labelText: 'Subject', border: OutlineInputBorder()), items: subjects.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(), onChanged: (v) => setState(() => subject = v ?? subject)), const Spacer(), Text('$m:$s', style: const TextStyle(fontSize: 68, fontWeight: FontWeight.w300, fontFeatures: [])), Text(finished ? 'Session complete' : running ? 'Stay focused.' : 'Ready when you are.', style: Theme.of(context).textTheme.titleMedium), const Spacer(), Row(children: [Expanded(child: FilledButton.icon(onPressed: running ? pause : start, icon: Icon(running ? Icons.pause : Icons.play_arrow), label: Text(running ? 'Pause' : finished ? 'Finished' : 'Start'))), const SizedBox(width: 12), OutlinedButton(onPressed: reset, child: const Text('Reset'))]), const SizedBox(height: 20)]))); }
}

class WeekPage extends StatelessWidget {
  const WeekPage({super.key, required this.store}); final FocusStore store;
  static const days = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
  @override Widget build(BuildContext context) { final entries = store.ofKind('schedule'); return ListView(padding: const EdgeInsets.all(20), children: [Text('Your week', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)), const Text('Sunday → Saturday · Tap an item to edit it.'), const SizedBox(height: 16), ...List.generate(7, (i) { final dayEntries = entries.where((r) => r.data['day'] == i).toList()..sort((a,b) => (a.data['time'] ?? '').compareTo(b.data['time'] ?? '')); return Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(days[i], style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)), IconButton(onPressed: () => editSchedule(context, store, i), icon: const Icon(Icons.add_circle_outline))]), if (dayEntries.isEmpty) const Text('No planned activities'), ...dayEntries.map((r) => ListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text('${r.data['time']}  ${r.data['title']}'), subtitle: Text(r.data['subject'] ?? ''), onTap: () => editSchedule(context, store, i, record: r), trailing: IconButton(icon: const Icon(Icons.delete_outline, size: 18), onPressed: () => store.remove(r))))]))); })]); }
}

class SettingsPage extends StatefulWidget { const SettingsPage({super.key, required this.store}); final FocusStore store; @override State<SettingsPage> createState() => _SettingsPageState(); }
class _SettingsPageState extends State<SettingsPage> {
  final url = TextEditingController(); final key = TextEditingController(); final email = TextEditingController(); final password = TextEditingController(); bool busy = false;
  @override void dispose() { url.dispose(); key.dispose(); email.dispose(); password.dispose(); super.dispose(); }
  Future<void> connect() async { setState(() => busy = true); try { if (cloudClient == null) throw Exception('Add your Supabase URL and anon key in lib/supabase_config.dart first.'); if (cloudClient!.auth.currentSession == null) { await cloudClient!.auth.signInWithPassword(email: email.text.trim(), password: password.text); } await widget.store.sync(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cloud sync connected.'))); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Connection failed: $e'))); } finally { if (mounted) setState(() => busy = false); } }
  Future<void> register() async { setState(() => busy = true); try { if (cloudClient == null) throw Exception('Add your Supabase URL and anon key in lib/supabase_config.dart first.'); final response = await cloudClient!.auth.signUp(email: email.text.trim(), password: password.text); if (response.session != null) await widget.store.sync(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(response.session == null ? 'Account request sent. Check your email if confirmation is enabled, then sign in.' : 'Account created and sync connected.'))); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sign-up failed: $e'))); } finally { if (mounted) setState(() => busy = false); } }
  @override
  Widget build(BuildContext context) {
    final user = cloudClient?.auth.currentUser;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Settings', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 18),
        Card(
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Cloud sync', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 6),
                Text(user == null
                    ? 'Sign in with the same account on iPad and Android to sync your data.'
                    : 'Signed in as ${user.email ?? 'your account'}'),
                const SizedBox(height: 12),
                if (user == null) ...[
                  TextField(controller: email, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
                  const SizedBox(height: 8),
                  TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  FilledButton(onPressed: busy ? null : connect, child: Text(busy ? 'Connecting…' : 'Sign in and sync')),
                  TextButton(onPressed: busy ? null : register, child: const Text('Create account')),
                ] else
                  OutlinedButton(
                    onPressed: () async {
                      await widget.store.signOut();
                      if (mounted) setState(() {});
                    },
                    child: const Text('Sign out'),
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => widget.store.sync(),
                  icon: const Icon(Icons.sync),
                  label: const Text('Sync now'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Card(
          elevation: 0,
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Data & privacy', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                SizedBox(height: 8),
                Text('Your records are stored locally first. Cloud sync uses your private Supabase account and row-level security. Do not share your account password.'),
                SizedBox(height: 8),
                Text('Conflict rule: the most recently updated version wins. Deleted items are retained as tombstones so deletions sync across devices.'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          child: ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('Focus 2027 · Version 1.0'),
            subtitle: const Text('A calm workspace for SPM, chess and piano.'),
          ),
        ),
      ],
    );
  }
}

class EmptyHint extends StatelessWidget { const EmptyHint({super.key, required this.text}); final String text; @override Widget build(BuildContext context) => Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(.55), borderRadius: BorderRadius.circular(16)), child: Text(text, style: TextStyle(color: Theme.of(context).hintColor))); }

Future<void> editTask(BuildContext context, FocusStore store, {FocusRecord? record}) async {
  final title = TextEditingController(text: record?.data['title'] ?? ''); String subject = record?.data['subject'] ?? 'Additional Mathematics'; final date = TextEditingController(text: record?.data['date'] ?? dateKey(DateTime.now())); final time = TextEditingController(text: record?.data['time'] ?? '');
  await showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, set) => AlertDialog(title: Text(record == null ? 'New task' : 'Edit task'), content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: title, decoration: const InputDecoration(labelText: 'Task name')), const SizedBox(height: 8), DropdownButtonFormField<String>(value: subject, decoration: const InputDecoration(labelText: 'Subject'), items: subjects.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(), onChanged: (v) => set(() => subject = v ?? subject)), TextField(controller: date, decoration: const InputDecoration(labelText: 'Date · YYYY-MM-DD')), TextField(controller: time, decoration: const InputDecoration(labelText: 'Time · optional, e.g. 19:30'))])), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), if (record != null) TextButton(onPressed: () { store.remove(record); Navigator.pop(ctx); }, child: const Text('Delete')), FilledButton(onPressed: () { if (title.text.trim().isNotEmpty) store.put('task', {'title': title.text.trim(), 'subject': subject, 'date': date.text.trim(), 'time': time.text.trim(), 'done': record?.data['done'] == true}, id: record?.id); Navigator.pop(ctx); }, child: const Text('Save'))])));
}

Future<void> editSchedule(BuildContext context, FocusStore store, int day, {FocusRecord? record}) async {
  final title = TextEditingController(text: record?.data['title'] ?? ''); final time = TextEditingController(text: record?.data['time'] ?? ''); String subject = record?.data['subject'] ?? 'Other';
  await showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, set) => AlertDialog(title: Text(record == null ? 'Add ${WeekPage.days[day]} item' : 'Edit schedule item'), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: title, decoration: const InputDecoration(labelText: 'Activity')), TextField(controller: time, decoration: const InputDecoration(labelText: 'Time, e.g. 15:30–16:30')), DropdownButtonFormField<String>(value: subject, decoration: const InputDecoration(labelText: 'Category'), items: subjects.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(), onChanged: (v) => set(() => subject = v ?? subject))]), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), if (record != null) TextButton(onPressed: () { store.remove(record); Navigator.pop(ctx); }, child: const Text('Delete')), FilledButton(onPressed: () { if (title.text.trim().isNotEmpty) store.put('schedule', {'day': day, 'title': title.text.trim(), 'time': time.text.trim(), 'subject': subject}, id: record?.id); Navigator.pop(ctx); }, child: const Text('Save'))])));
}

String dateKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String longDate(DateTime d) => '${['Mon','Tue','Wed','Thu','Fri','Sat','Sun'][d.weekday-1]}, ${d.day}/${d.month}/${d.year}';
