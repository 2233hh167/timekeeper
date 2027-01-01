import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'dart:math' as math;
import 'package:alarm/alarm.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try { await Alarm.init(); } catch (_) {}
  runApp(const MyApp());
}

String todayStr() {
  final d = DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

String fmtTime(int mins) =>
    '${(mins ~/ 60).toString().padLeft(2, '0')}:${(mins % 60).toString().padLeft(2, '0')}';
String fmtDone(DateTime? dt) {
  if (dt == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)} 完成';
}
int parseCnNumber(String str) {
  const digits = {'零':0,'一':1,'二':2,'两':2,'三':3,'四':4,'五':5,'六':6,'七':7,'八':8,'九':9};
  final n = int.tryParse(str);
  if (n != null) return n;
  if (str == '十') return 10;
  if (str.contains('十')) {
    final p = str.split('十');
    return (p[0].isEmpty ? 1 : (digits[p[0]] ?? 1)) * 10 + (p[1].isEmpty ? 0 : (digits[p[1]] ?? 0));
  }
  int r = 0;
  for (var c in str.split('')) { r = r * 10 + (digits[c] ?? 0); }
  return r;
}
class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => const MainScreen();
}

class Task {
  String id, title, date;
  int priority, startMin, endMin, lead;
  bool isCompleted;
  int? alarmId;
  DateTime? startedAt;
  DateTime? completedAt;
  int cycleDays;
  Task({
    required this.id,
    required this.title,
    required this.priority,
    required this.date,
    required this.startMin,
    required this.endMin,
    this.isCompleted = false,
    this.alarmId,
    this.lead = 10,
    this.cycleDays = 0,
    this.startedAt,
    this.completedAt,
  });
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'priority': priority,
        'date': date,
        'startMin': startMin,
        'endMin': endMin,
        'isCompleted': isCompleted,
        'alarmId': alarmId,
        'lead': lead,
    'cycleDays': cycleDays,
    'startedAt': startedAt?.toIso8601String(),
  'completedAt': completedAt?.toIso8601String(),
};
  factory Task.fromJson(Map<String, dynamic> m) => Task(
        id: (m['id'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        priority: (m['priority'] is num) ? (m['priority'] as num).toInt() : 2,
        date: (m['date'] ?? todayStr()).toString(),
        startMin: (m['startMin'] is num) ? (m['startMin'] as num).toInt() : 540,
        endMin: (m['endMin'] is num) ? (m['endMin'] as num).toInt() : 600,
        isCompleted: m['isCompleted'] == true,
        alarmId: (m['alarmId'] is num) ? (m['alarmId'] as num).toInt() : null,
        lead: (m['lead'] is num) ? (m['lead'] as num).toInt() : 10,
   cycleDays: (m['cycleDays'] is num) ? (m['cycleDays'] as num).toInt() : 0, 
    startedAt: m['startedAt'] != null
    ? DateTime.tryParse(m['startedAt'].toString())
    : null,
 completedAt: m['completedAt'] != null
 ? DateTime.tryParse(m['completedAt'].toString())
    : null, 
 );
}

class Bill {
  String title, date;
  double amount;
  Bill({required this.title, required this.amount, String? date})
      : date = date ?? todayStr();
  Map<String, dynamic> toJson() => {'title': title, 'amount': amount, 'date': date};
  factory Bill.fromJson(Map<String, dynamic> m) => Bill(
        title: (m['title'] ?? '其他').toString(),
        amount: (m['amount'] is num) ? (m['amount'] as num).toDouble() : 0,
        date: (m['date'] ?? todayStr()).toString(),
      );
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});
  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;
  List<Task> tasks = [];
  List<Bill> bills = [];
  SharedPreferences? _prefs;
  final FlutterTts _tts = FlutterTts();
  Timer? _ttsTimer;
  StreamSubscription? _ringSub;
  int _nextAlarmId = DateTime.now().millisecondsSinceEpoch % 100000;
  bool _isRinging = false;
  String _ringText = '';
  Task? _ringTask;
  final Map<int, Task> _alarmTasks = {};
  final Map<int, String> _alarmTexts = {};
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _initTts();
    _loadData();
    _ringSub = Alarm.ringStream.stream.listen((data) {
      if (data != null && !_isRinging) _handleRing(data);
    });
  }

  Future<void> _initTts() async {
    try {
      await _tts.setLanguage('zh-CN');
      await _tts.setPitch(1.35);
      await _tts.setSpeechRate(0.6);
      await _tts.setVolume(1.0);
    } catch (e) {
      debugPrint('TTS init error: $e');
    }
  }

  Future<void> _loadData() async {
    _prefs = await SharedPreferences.getInstance();
    final ts = _prefs!.getString('tasks_v2');
    final bs = _prefs!.getString('bills_v2');
    if (ts != null) {
      tasks = (jsonDecode(ts) as List)
          .map((e) => Task.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (bs != null) {
      bills = (jsonDecode(bs) as List)
          .map((e) => Bill.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (mounted) setState(() {});
  }

  Future<void> _saveData() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString('tasks_v2', jsonEncode(tasks.map((e) => e.toJson()).toList()));
    await _prefs!.setString('bills_v2', jsonEncode(bills.map((e) => e.toJson()).toList()));
  }

  Future<void> _reqPerms() async {
    try { await Permission.notification.request(); } catch (_) {}
    try { await Permission.scheduleExactAlarm.request(); } catch (_) {}
    try { await Permission.ignoreBatteryOptimizations.request(); } catch (_) {}
  }

  String _minsText(int lead) =>
      lead == 0 ? '现在' : lead == 1 ? '1分钟后' : lead == 5 ? '5分钟后' : lead == 10 ? '十分钟后' : '$lead分钟后';Future<void> _scheduleAlarm(Task task, int lead) async {
    await _reqPerms();
    try {
      final p = task.date.split('-').map(int.parse).toList();
      final start = DateTime(p[0], p[1], p[2], task.startMin ~/ 60, task.startMin % 60);
      var at = start.subtract(Duration(minutes: lead));
      if (at.isBefore(DateTime.now())) {
        if (start.isAfter(DateTime.now())) {
          at = DateTime.now().add(const Duration(seconds: 2));
        } else {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('开始时间已过，未设闹钟')),
            );
          }
          return;
        }
      }
      final id = _nextAlarmId++;
      task.alarmId = id;
      task.lead = lead;
     final isMorning = DateTime.now().hour >= 5 && DateTime.now().hour < 10;
final extra = isMorning ? '今日係元氣滿滿嘅一日喎！' : '今天不要偷懒哦！';
final pri = task.priority == 1 ? '【最重要】' : (task.priority == 2 ? '' : '【可放后面】');
final text = '$pri姐姐${_minsText(lead)}要开始${task.title}了哦，$extra';
      _alarmTasks[id] = task;
      _alarmTexts[id] = text;
      await Alarm.set(
        alarmSettings: AlarmSettings(
          id: id,
          dateTime: at,
          assetAudioPath: 'assets/alarm.wav',
          loopAudio: true,
          vibrate: true,
          androidFullScreenIntent: true,
          notificationSettings: NotificationSettings(
            title: text,
            body: '点我开始任务，不点会一直响哦',
            stopButton: '停止',
          ),
          volumeSettings: VolumeSettings.fade(
            volume: 0.8,
            fadeDuration: const Duration(seconds: 5),
            volumeEnforced: true,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Alarm set error: $e');
    }
  }

  Future<void> _testAlarm() async {
    await _reqPerms();
    final id = _nextAlarmId++;
    final text = '姐姐十分钟后要开始听歌了哦，今天不要偷懒哦';
    final now = DateTime.now();
    final st = (now.hour * 60 + now.minute + 10) % 1440;
    final task = Task(
      id: 'test_${DateTime.now().millisecondsSinceEpoch}',
      title: '听歌',
      priority: 1,
      date: todayStr(),
      startMin: st,
      endMin: (st + 10) % 1440,
      lead: 10,
    );
    _alarmTasks[id] = task;
    _alarmTexts[id] = text;
    try {
      await Alarm.set(
        alarmSettings: AlarmSettings(
          id: id,
          dateTime: DateTime.now().add(const Duration(seconds: 3)),
          assetAudioPath: 'assets/alarm.wav',
          loopAudio: true,
          vibrate: true,
          androidFullScreenIntent: true,
          notificationSettings: NotificationSettings(
            title: text,
            body: '点我开始任务，不点会一直响哦',
            stopButton: '停止',
          ),
          volumeSettings: VolumeSettings.fade(
            volume: 0.8,
            fadeDuration: const Duration(seconds: 5),
            volumeEnforced: true,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Test alarm set error: $e');
    }
  }

  void _handleRing(dynamic data) {
    final int id = (data.id as num).toInt();
    final task = _alarmTasks[id];
    final text = _alarmTexts[id] ?? '姐姐十分钟后要开始任务了哦，今天不要偷懒哦';
    _ringTask = task;
    _ringText = text;
    _isRinging = true;
    _startSpeakLoop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _navKey.currentState?.push(
          MaterialPageRoute(
            builder: (_) => AlarmRingPage(
              text: text,
              onStart: () => _stopAlarm(id),
            ),
          ),
        );
      }
    });
  }

  void _startSpeakLoop() {
    _ttsTimer?.cancel();
    Future<void> speakOnce() async {
      if (!_isRinging) return;
      await Future.delayed(const Duration(seconds: 1));
      try {
        await _tts.stop();
        await _tts.speak(_ringText);
      } catch (e) {
        debugPrint('TTS speak error: $e');
      }
      if (_isRinging) {
        _ttsTimer = Timer(const Duration(seconds: 7), speakOnce);
      }
    }
    speakOnce();
  }

  Future<void> _stopAlarm(int id) async {
    _isRinging = false;
    _ttsTimer?.cancel();
    try { await _tts.stop(); } catch (_) {}
    try { await Alarm.stop(id); } catch (_) {}
   try { await Alarm.stopAll(); } catch (_) {} 
    final task = _ringTask;
    _ringTask = null;
    if (!mounted) return;
    _navKey.currentState?.popUntil((r) => r.isFirst);
    if (task != null && !task.id.startsWith('test_')) {
   task.startedAt = DateTime.now();   
      _navKey.currentState?.push(
        MaterialPageRoute(
          builder: (_) => TimingPage(
            task: task,
    onComplete: () => _onTaskDone(task),
   ), 
        ),
      );
    }
  }

  void _addTask(Task task, int lead) {
    setState(() {
      tasks.add(task);
      tasks.sort((a, b) {
        final c = a.priority.compareTo(b.priority);
        if (c != 0) return c;
        final d = a.date.compareTo(b.date);
        if (d != 0) return d;
        return a.startMin.compareTo(b.startMin);
      });
    });
    _saveData();
    _scheduleAlarm(task, lead);
  }

  Future<void> _updateTask(Task oldTask, Task newTask, int lead) async {
    if (oldTask.alarmId != null) {
      try { await Alarm.stop(oldTask.alarmId!); } catch (_) {}
    }
    setState(() {
      final idx = tasks.indexWhere((t) => t.id == oldTask.id);
      if (idx != -1) tasks[idx] = newTask;
      tasks.sort((a, b) {
        final c = a.priority.compareTo(b.priority);
        if (c != 0) return c;
        final d = a.date.compareTo(b.date);
        if (d != 0) return d;
        return a.startMin.compareTo(b.startMin);
      });
    });
    await _saveData();
    await _scheduleAlarm(newTask, lead);
  }

  Future<void> _deleteTask(Task task) async {
    if (task.alarmId != null) {
      try { await Alarm.stop(task.alarmId!); } catch (_) {}
    }
    setState(() => tasks.removeWhere((t) => t.id == task.id));
    await _saveData();
  }
  
void _completeTask(Task task) {
  _onTaskDone(task);
}

void _onTaskDone(Task task) {
  if (task.isCompleted) return;
  setState(() {
    task.isCompleted = true;
    task.completedAt = DateTime.now();
  });
  if (!task.id.startsWith('test_')) {
    _spawnNextCycle(task);
  }
  _saveData();
}

void _spawnNextCycle(Task task) {
  if (task.cycleDays <= 0) return;
  try {
    var base = DateTime.parse(task.date);
    var next = base.add(Duration(days: task.cycleDays));
    final now = DateTime.now();
    final todayDt = DateTime(now.year, now.month, now.day);
    while (!next.isAfter(todayDt)) {
      next = next.add(Duration(days: task.cycleDays));
    }
    final ds = '${next.year}-${next.month.toString().padLeft(2, '0')}-${next.day.toString().padLeft(2, '0')}';
    final newTask = Task(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: task.title,
      priority: task.priority,
      date: ds,
      startMin: task.startMin,
      endMin: task.endMin,
      lead: task.lead,
      cycleDays: task.cycleDays,
    );
    setState(() {
      tasks.add(newTask);
      tasks.sort((a, b) {
        final c = a.priority.compareTo(b.priority);
        if (c != 0) return c;
        final d = a.date.compareTo(b.date);
        if (d != 0) return d;
        return a.startMin.compareTo(b.startMin);
      });
    });
    _saveData();
    _scheduleAlarm(newTask, newTask.lead);
  } catch (e) {
    debugPrint('Spawn cycle error: $e');
  }
}
  
Task? _findConflictTask(String date, int s, int e, {String? excludeId}) {
  Task? found;
  for (var t in tasks) {
    if (t.id == excludeId) continue;
    if (t.isCompleted) continue;
    if (t.id.startsWith('test_')) continue;
    if (t.date != date) continue;
    final te = t.endMin > t.startMin ? t.endMin : t.endMin + 1440;
    final ee = e > s ? e : e + 1440;
    if (s < te && t.startMin < ee) {
      if (found == null || t.priority < found.priority) {
        found = t;
      }
    }
  }
  return found;
}

Task? _checkConflict(String date, int s, int e, {String? excludeId}) =>
    _findConflictTask(date, s, e, excludeId: excludeId);
  @override
  void dispose() {
    _ttsTimer?.cancel();
    _ringSub?.cancel();
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      TaskPage(
        tasks: tasks,
        onAddTask: _addTask,
        onUpdateTask: _updateTask,
        onDeleteTask: _deleteTask,
        onCompleteTask: _completeTask,
        checkConflict: _checkConflict,
        onTestAlarm: _testAlarm,
      ),
      AccountPage(
        bills: bills,
        onAddBill: (b) {
          setState(() => bills.add(b));
          _saveData();
        },
        onDeleteBill: (i) {
          setState(() => bills.removeAt(i));
          _saveData();
        },
      ),
      ReviewPage(tasks: tasks, bills: bills),
    ];
    return MaterialApp(
      navigatorKey: _navKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: Scaffold(
        body: pages[_currentIndex],
        bottomNavigationBar: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: (i) => setState(() => _currentIndex = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.task), label: '任务'),
            NavigationDestination(icon: Icon(Icons.mic), label: '记账'),
            NavigationDestination(icon: Icon(Icons.history), label: '复盘'),
          ],
        ),
      ),
    );
  }
}
class TaskPage extends StatefulWidget {
  final List<Task> tasks;
  final Function(Task, int) onAddTask;
  final Function(Task, Task, int) onUpdateTask;
  final Function(Task) onDeleteTask;
  final Function(Task) onCompleteTask;
final Task? Function(String, int, int, {String? excludeId}) checkConflict;
  final VoidCallback onTestAlarm;
  const TaskPage({super.key, required this.tasks, required this.onAddTask, required this.onUpdateTask,
    required this.onDeleteTask, required this.onCompleteTask, required this.checkConflict, required this.onTestAlarm});
  @override State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
 Map<String, dynamic> _parseTaskVoice(String input) {
  String work = input.trim();
  int lead = 10;
  final lm = RegExp(r'提前\s*([0-9零一二两三四五六七八九十]+)\s*[分钟分鐘]').firstMatch(work);
  if (lm != null) {
    lead = parseCnNumber(lm.group(1)!);
    work = work.replaceAll(lm.group(0)!, ' ');
  }
  bool pm = work.contains('下午') || work.contains('晚上') || work.contains('今晚');
  final reg = RegExp(
    r'(早上|上午|下午|中午|晚上|今晚|凌晨)?[\s，。,.、]*'
    r'(?:(\d{1,2})|([零一二两三四五六七八九十]{1,3}))\s*[点時时：:][\s，。,.、]*'
    r'(零|半|\d{1,2}|[零一二两三四五六七八九十]{1,3})?[\s，。,.、]*[分分鐘]?',
  );
  final ms = reg.allMatches(work).toList();
  final List<TimeOfDay> ts = [];
  for (final m in ms) {
    int h = m.group(2) != null ? int.parse(m.group(2)!) : parseCnNumber(m.group(3) ?? '0');
    int mi = 0;
    final msStr = m.group(4);
    if (msStr != null && msStr.isNotEmpty) {
      if (msStr == '半') {
        mi = 30;
      } else if (msStr == '零') {
        mi = 0;
      } else {
        mi = parseCnNumber(msStr.replaceAll(RegExp(r'[分分鐘]'), ''));
      }
    }
    if (pm && h < 12 && !(m.group(1) ?? '').contains('早')) h += 12;
    ts.add(TimeOfDay(hour: h.clamp(0, 23).toInt(), minute: mi.clamp(0, 59).toInt()));
    work = work.replaceAll(m.group(0)!, ' ');
  }
  TimeOfDay? start, end;
  if (ts.length >= 2) {
    start = ts[0];
    end = ts[1];
  } else if (ts.length == 1) {
    start = ts[0];
    final em = (start.hour * 60 + start.minute + 30) % 1440;
    end = TimeOfDay(hour: em ~/ 60, minute: em % 60);
  }
  if (start != null && end != null) {
    final sm = start.hour * 60 + start.minute;
    final em = end.hour * 60 + end.minute;
    if (em <= sm) {
      final fixed = (sm + 30) % 1440;
      end = TimeOfDay(hour: fixed ~/ 60, minute: fixed % 60);
    }
  }
  work = work
      .replaceAll(RegExp(r'(在|開始|开始|到|至|結束|结束|提醒我|提醒|我要|去做|任務|任务)'), ' ')
      .replaceAll(RegExp(r'[，。,.!！?？：:]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return {
    'start': start,
    'end': end,
    'title': work.isEmpty ? '任务' : work,
    'lead': lead,
  };
}
  void _showDialog({Task? editTask}) async {
    final ctrl = TextEditingController(text: editTask?.title ?? '');
    int p = editTask?.priority ?? 1;
    int lead = editTask?.lead ?? 10;
    int cycle = editTask?.cycleDays ?? 1;
    DateTime date = editTask != null ? DateTime.parse(editTask.date) : DateTime.now();
    TimeOfDay s = editTask != null ? TimeOfDay(hour: editTask.startMin ~/ 60, minute: editTask.startMin % 60) : TimeOfDay.now();
    TimeOfDay e = editTask != null
        ? TimeOfDay(hour: editTask.endMin ~/ 60, minute: editTask.endMin % 60)
        : TimeOfDay(hour: (TimeOfDay.now().hour + 1) % 24, minute: TimeOfDay.now().minute);
    final SpeechToText speech = SpeechToText();
    bool listening = false;
    await showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setS) => AlertDialog(
      title: Text(editTask == null ? '添加新任务' : '编辑任务'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: ctrl, decoration: InputDecoration(labelText: '任务名称', suffixIcon: IconButton(
          icon: Icon(listening ? Icons.graphic_eq : Icons.mic),
       onPressed: () async {
  try { await Permission.microphone.request(); } catch (_) {}
  final ok = await speech.initialize(
    onStatus: (st) {
      if (st == 'done' || st == 'notListening') {
        setS(() => listening = false);
      }
    },
  );
  if (!ok) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('此手机不支持语音识别，可直接打字')),
    );
    return;
  }
  setS(() => listening = true);
  speech.listen(
    localeId: 'zh_CN',
    onResult: (r) {
  final p = _parseTaskVoice(r.recognizedWords);
  setS(() {
    ctrl.text = p['title'] as String;
    if (p['start'] != null) s = p['start'] as TimeOfDay;
    if (p['end'] != null) e = p['end'] as TimeOfDay;
    lead = p['lead'] as int;
  });
},
    listenFor: const Duration(seconds: 8),
    pauseFor: const Duration(seconds: 3),
  );
},    
          
        ))),
        Row(children: [const Text('日期:'), TextButton(onPressed: () async {
          final d = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime(2020), lastDate: DateTime(2100));
          if (d != null) setS(() => date = d);
        }, child: Text(todayStr() == '${date.year}-${date.month.toString().padLeft(2,'0')}-${date.day.toString().padLeft(2,'0')}' ? '今天' : '${date.year}-${date.month}-${date.day}'))]),
        Row(children: [const Text('开始:'), TextButton(onPressed: () async { final t = await showTimePicker(context: ctx, initialTime: s); if (t != null) setS(() => s = t); }, child: Text(s.format(ctx)))]),
        Row(children: [const Text('结束:'), TextButton(onPressed: () async { final t = await showTimePicker(context: ctx, initialTime: e); if (t != null) setS(() => e = t); }, child: Text(e.format(ctx)))]),
        DropdownButtonFormField<int>(value: p, decoration: const InputDecoration(labelText: '优先级'), items: const [
          DropdownMenuItem(value: 1, child: Text('🔴 最重要')),
          DropdownMenuItem(value: 2, child: Text('🔵 普通')),
          DropdownMenuItem(value: 3, child: Text('⚪ 可放后面')),
        ], onChanged: (v) => setS(() => p = v!)),
        DropdownButtonFormField<int>(value: lead, decoration: const InputDecoration(labelText: '提前语音提醒'), items: const [
          DropdownMenuItem(value: 0, child: Text('准时提醒')),
          DropdownMenuItem(value: 1, child: Text('提前 1 分钟')),
          DropdownMenuItem(value: 5, child: Text('提前 5 分钟')),
          DropdownMenuItem(value: 10, child: Text('提前 10 分钟')),
          DropdownMenuItem(value: 15, child: Text('提前 15 分钟')),
],
      onChanged: (v) => setS(() => lead = v!),
    ),
  DropdownButtonFormField<int>(
  value: cycle,
  decoration: const InputDecoration(labelText: '重复周期'),
  items: const [
    DropdownMenuItem(value: 0, child: Text('不重复（单次）')),
    DropdownMenuItem(value: 1, child: Text('每日必做')),
    DropdownMenuItem(value: 2, child: Text('每 2 日一次')),
    DropdownMenuItem(value: 3, child: Text('每 3 日一次')),
    DropdownMenuItem(value: 7, child: Text('每 7 日一次')),
  ],
  onChanged: (v) => setS(() => cycle = v!),
),      
  ])),
actions: [
        if (editTask != null)
          TextButton(onPressed: () { Navigator.pop(ctx); widget.onDeleteTask(editTask); }, child: const Text('删除', style: TextStyle(color: Colors.red))),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(onPressed: () {
          if (ctrl.text.isEmpty) return;
          final sm = s.hour * 60 + s.minute;
          final em = e.hour * 60 + e.minute;
          if (em <= sm) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('结束时间必须晚于开始!'))); return; }
        final ds = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
final conflict = widget.checkConflict(ds, sm, em, excludeId: editTask?.id);
if (conflict != null) {
  final newMoreImportant = p < conflict.priority;
  final oldMoreImportant = p > conflict.priority;
  final msg = newMoreImportant
      ? '同「${conflict.title}」时间冲突（佢优先级较低）。\n保存后会优先提醒你完成「${ctrl.text.trim()}」，并取消对方旧闹钟。'
      : oldMoreImportant
          ? '同更重要嘅任务「${conflict.title}」时间冲突！\n建议改时间或先做重要任务。'
          : '同同等级任务「${conflict.title}」时间冲突。';
  showDialog(
    context: ctx,
    builder: (c) => AlertDialog(
      title: const Text('⚠️ 时间冲突'),
      content: Text(msg),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('改时间')),
        FilledButton(
          onPressed: () {
            Navigator.pop(c);
            if (newMoreImportant && conflict.alarmId != null) {
              try { Alarm.stop(conflict.alarmId!); } catch (_) {}
              conflict.alarmId = null;
            }
            if (editTask == null) {
              final task = Task(id: DateTime.now().millisecondsSinceEpoch.toString(), title: ctrl.text.trim(), priority: p, date: ds, startMin: sm, endMin: em,lead: lead, cycleDays: cycle);
              widget.onAddTask(task, lead);
            } else {
              final newTask = Task(id: editTask.id, title: ctrl.text.trim(), priority: p, date: ds, startMin: sm, endMin: em, isCompleted: editTask.isCompleted, lead: lead,cycleDays: cycle, startedAt: editTask.startedAt, completedAt: editTask.completedAt);
              widget.onUpdateTask(editTask, newTask, lead);
            }
            Navigator.pop(ctx);
          },
          child: Text(newMoreImportant ? '仍添加并优先' : '仍添加'),
        ),
      ],
    ),
  );
} else {
  if (editTask == null) {
    final task = Task(id: DateTime.now().millisecondsSinceEpoch.toString(), title: ctrl.text.trim(), priority: p, date: ds, startMin: sm, endMin: em, lead: lead, cycleDays: cycle);
    widget.onAddTask(task, lead);
  } else {
    final newTask = Task(id: editTask.id, title: ctrl.text.trim(), priority: p, date: ds, startMin: sm, endMin: em, isCompleted: editTask.isCompleted, lead: lead,cycleDays: cycle, startedAt: editTask.startedAt, completedAt: editTask.completedAt);
    widget.onUpdateTask(editTask, newTask, lead);
  }
Navigator.pop(ctx);
    }
  },
  child: const Text('保存'),
),
    ],
      ),
    ),
);
  }
        
Widget _buildGroup(String title, int priority, String today, BuildContext ctx) {
  final list = widget.tasks.where((t) => t.priority == priority).toList();
  if (list.isEmpty) return const SizedBox.shrink();
  final color = priority == 1 ? Colors.red : (priority == 2 ? Colors.blue : Colors.grey);
  return Card(
    margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    child: ExpansionTile(
      initiallyExpanded: priority == 1,
      leading: Container(width: 6, height: 36, color: color),
      title: Text('$title (${list.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
      children: list.map((t) {
        final doneInfo = (t.isCompleted && t.completedAt != null) ? ' · ${fmtDone(t.completedAt)}' : '';
        return ListTile(
          title: Text(t.title, style: TextStyle(decoration: t.isCompleted ? TextDecoration.lineThrough : null)),
          subtitle: Text('${t.date == today ? '今天' : t.date} ${fmtTime(t.startMin)}-${fmtTime(t.endMin)}$doneInfo'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (t.isCompleted) const Icon(Icons.check_circle, color: Colors.green) else const Icon(Icons.radio_button_unchecked),
            IconButton(icon: const Icon(Icons.edit, size: 20), onPressed: () => _showDialog(editTask: t)),
          ]),
          onTap: () {
            if (!t.isCompleted) {
              t.startedAt ??= DateTime.now();
              Navigator.push(ctx, MaterialPageRoute(builder: (c) => TimingPage(task: t, onComplete: () => widget.onCompleteTask(t))));
            }
          },
        );
      }).toList(),
    ),
  );
}
  @override Widget build(BuildContext context) {
    final today = todayStr();
    final todayTasks = widget.tasks.where((t) => t.date == today).toList();
    final done = todayTasks.where((t) => t.isCompleted).length;
    final rate = todayTasks.isEmpty ? 0.0 : done / todayTasks.length;
    final completedDays = widget.tasks.where((t) => t.isCompleted && !t.id.startsWith('test_')).map((t) => t.date).toSet();
int streak = 0;
var d = DateTime.now();
if (!completedDays.contains(today)) {
  d = d.subtract(const Duration(days: 1));
}
while (completedDays.contains('${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}')) {
  streak++;
  d = d.subtract(const Duration(days: 1));
}
final todayChecked = done > 0;
    return Scaffold(
      appBar: AppBar(title: const Text('时间管家'), backgroundColor: Colors.blue, foregroundColor: Colors.white, actions: [
        IconButton(tooltip: '测试少年音闹钟(3秒后)', icon: const Icon(Icons.alarm_add), onPressed: widget.onTestAlarm),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Column(children: [
       Row(
  mainAxisAlignment: MainAxisAlignment.spaceBetween,
  children: [
    Text('今日进度 $done / ${todayTasks.length}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
    Text(
      todayChecked ? '🔥 自動打卡 $streak 日 ✅' : '🔥 連續打卡 $streak 日',
      style: const TextStyle(fontSize: 15, color: Colors.deepOrange, fontWeight: FontWeight.bold),
    ),
  ],
),  
          const SizedBox(height: 6),
          LinearProgressIndicator(value: rate, minHeight: 10, borderRadius: BorderRadius.circular(6)),
        ])),
    Expanded(
  child: widget.tasks.isEmpty
      ? const Center(child: Text('暂无任务，点右下角添加'))
      : ListView(children: [
          _buildGroup('🔴 最重要', 1, today, context),
          _buildGroup('🔵 普通', 2, today, context),
          _buildGroup('⚪ 可放后面', 3, today, context),
        ]),
),
    ]),
    floatingActionButton: FloatingActionButton(onPressed: () => _showDialog(), child: const Icon(Icons.add)),
  );
  }
}

class AccountPage extends StatefulWidget {
  final List<Bill> bills;
  final Function(Bill) onAddBill;
  final Function(int) onDeleteBill;
  const AccountPage({super.key, required this.bills, required this.onAddBill, required this.onDeleteBill});
  @override State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final SpeechToText _speech = SpeechToText();
  bool _ready = false, _listening = false;
  String _text = '';

  @override void initState() { super.initState(); _init(); }

  Future<void> _init() async {
    try {
      _ready = await _speech.initialize(onStatus: (s) { if (s == 'done' || s == 'notListening') { if (mounted) setState(() => _listening = false); } });
    } catch (e) { debugPrint('Speech init error: $e'); _ready = false; }
    if (mounted) setState(() {});
  }

  Future<void> _voice() async {
    if (!_ready) await _init();
    if (!_ready) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('此手机不支持语音识别，请点右上角手动记账'))); return; }
    if (_listening) { await _speech.stop(); setState(() => _listening = false); return; }
    try { await Permission.microphone.request(); } catch (_) {}
    setState(() { _text = ''; _listening = true; });
    await _speech.listen(localeId: 'zh_CN', onResult: (r) {
      setState(() => _text = r.recognizedWords);
      if (r.finalResult) { _parseAndAdd(_text); _speech.stop(); if (mounted) setState(() => _listening = false); }
    }, listenFor: const Duration(seconds: 10), pauseFor: const Duration(seconds: 3));
  }

  void _parseAndAdd(String text) {
    if (text.trim().isEmpty) return;
    final match = RegExp(r'(\d+(\.\d+)?)').firstMatch(text);
    if (match == null) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('没听清金额，请再说一次或手动输入'))); return; }
    final amount = double.tryParse(match.group(1)!) ?? 0;
    if (amount <= 0) return;
    String title = text.replaceAll(RegExp(r'花了?\s*\d+(\.\d+)?\s*(元|块|块钱)?'), '').trim();
    if (title.isEmpty) title = '其他';
    widget.onAddBill(Bill(title: title, amount: amount));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('🎤 已记账：$title ¥${amount.toStringAsFixed(1)}')));
  }

  Future<void> _manual() async {
    final ctrl = TextEditingController();
    await showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text('手动记账'),
      content: TextField(controller: ctrl, decoration: const InputDecoration(labelText: '例如：买菜 20')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(onPressed: () { final txt = ctrl.text.trim(); if (txt.isNotEmpty) { _parseAndAdd(txt); Navigator.pop(ctx); } }, child: const Text('保存')),
      ],
    ));
  }

  @override Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('语音记账'), backgroundColor: Colors.green, foregroundColor: Colors.white, actions: [
        IconButton(onPressed: _manual, icon: const Icon(Icons.edit)),
      ]),
      body: Column(children: [
        if (_text.isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('“$_text”', style: const TextStyle(fontSize: 16, color: Colors.black54))),
        Expanded(child: widget.bills.isEmpty ? const Center(child: Text('点下面麦克风说“买菜花了20块”')) : ListView.builder(
          itemCount: widget.bills.length,
          itemBuilder: (c, i) => ListTile(
            leading: const Icon(Icons.money, color: Colors.green),
            title: Text(widget.bills[i].title),
            subtitle: Text(widget.bills[i].date),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('- ¥${widget.bills[i].amount.toStringAsFixed(1)}', style: const TextStyle(color: Colors.red)),
              IconButton(icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => widget.onDeleteBill(i)),
            ]),
          ),
        )),
        Padding(padding: const EdgeInsets.all(24), child: FloatingActionButton.large(
          backgroundColor: _listening ? Colors.red : Colors.green,
          onPressed: _voice,
          child: Icon(_listening ? Icons.graphic_eq : Icons.mic, color: Colors.white),
        )),
      ]),
    );
  }
}
class ReviewPage extends StatefulWidget {
  final List<Task> tasks;
  final List<Bill> bills;
  const ReviewPage({super.key, required this.tasks, required this.bills});
  @override State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  String mode = '本月';

  bool _inRange(String date, String today, String prefix) {
    if (mode == '今日') return date == today;
    if (mode == '本月') return date.startsWith(prefix);
    return true;
  }

  @override Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = todayStr();
    final prefix = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final allDone = widget.tasks.where((t) => t.isCompleted).toList();
    List<Task> done;
    int total;
    if (mode == '今日') {
      done = allDone.where((t) => t.date == today).toList();
      total = widget.tasks.where((t) => t.date == today).length;
    } else if (mode == '本月') {
      done = allDone.where((t) => t.date.startsWith(prefix)).toList();
      total = widget.tasks.where((t) => t.date.startsWith(prefix)).length;
    } else {
      done = allDone;
      total = widget.tasks.length;
    }
    done.sort((a, b) => b.date.compareTo(a.date));
    final rate = total == 0 ? 0.0 : done.length / total;
    final filteredBills = widget.bills.where((b) => _inRange(b.date, today, prefix)).toList();
    double totalExpense = 0;
    for (var b in filteredBills) { totalExpense += b.amount; }
int streak = 0;
final days = allDone
    .where((t) => !t.id.startsWith('test_'))
    .map((t) => t.date)
    .toSet();
var d = DateTime.now();
if (!days.contains(today)) {
  d = d.subtract(const Duration(days: 1));
}
while (days.contains(
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}')) {
  streak++;
  d = d.subtract(const Duration(days: 1));
}
    return Scaffold(
    appBar: AppBar(
  title: const Text('复盘'),
  backgroundColor: Colors.orange,
  foregroundColor: Colors.white,
  actions: [
    IconButton(
      icon: const Icon(Icons.park),
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LifeTreePage(tasks: widget.tasks))),
    ),
  ],
),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          ChoiceChip(label: const Text('今日'), selected: mode == '今日', onSelected: (_) => setState(() => mode = '今日')),
          const SizedBox(width: 8),
          ChoiceChip(label: const Text('本月'), selected: mode == '本月', onSelected: (_) => setState(() => mode = '本月')),
          const SizedBox(width: 8),
          ChoiceChip(label: const Text('全部'), selected: mode == '全部', onSelected: (_) => setState(() => mode = '全部')),
        ])),
        Expanded(child: ListView(children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Column(children: [
            Text('完成 ${done.length} / $total', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: rate, minHeight: 10, borderRadius: BorderRadius.circular(6)),
          ])),
          const SizedBox(height: 8),
Text(
  days.contains(today) ? '🔥 今日已自動打卡 · 連續 $streak 日' : '🔥 連續打卡 $streak 日（完成任務自動識別）',
  style: const TextStyle(fontSize: 16, color: Colors.deepOrange),
),
          const SizedBox(height: 16),
          if (done.isNotEmpty) ...[
            const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Text('已完成任务', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            ...done.map((t) => ListTile(
              leading: const Icon(Icons.check_circle, color: Colors.green),
              title: Text(t.title),
             subtitle: Text('${t.date} ${fmtTime(t.startMin)}-${fmtTime(t.endMin)}${t.completedAt != null ? '\n${fmtDone(t.completedAt)}' : ''}'),
            )),
          ],
          const Divider(height: 32),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('记账复盘', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('共 ${filteredBills.length} 笔，总支出：¥${totalExpense.toStringAsFixed(1)}', style: const TextStyle(fontSize: 15)),
          ])),
          if (filteredBills.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('这个范围还没有记账'))
          else
            ...filteredBills.map((b) => ListTile(
              leading: const Icon(Icons.money, color: Colors.green),
              title: Text(b.title),
              subtitle: Text(b.date),
              trailing: Text('- ¥${b.amount.toStringAsFixed(1)}', style: const TextStyle(color: Colors.red)),
            )),
        ])),
      ]),
    );
  }
}

class TimingPage extends StatefulWidget {
  final Task task;
  final VoidCallback onComplete;
  const TimingPage({super.key, required this.task, required this.onComplete});
  @override State<TimingPage> createState() => _TimingPageState();
}
class _TimingPageState extends State<TimingPage> {
  double _p = 0.0;
  Timer? _timer;
  bool _done = false;
  bool _warned2Min = false;
  bool _warned59 = false;
  bool _warned10 = false;
final FlutterTts _tts = FlutterTts();
bool _ttsReady = false;
@override
void initState() {
  super.initState();
  _initTts();
  _update();
  _timer = Timer.periodic(const Duration(seconds: 1), (_) => _update());
}

Future<void> _initTts() async {
  try {
    await _tts.setLanguage('zh-CN');
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.2);
    await _tts.setSpeechRate(0.6);
    await _tts.awaitSpeakCompletion(true);
    _ttsReady = true;
  } catch (e) {
    debugPrint('Timing TTS init error: $e');
  }
}

Future<void> _ttsSpeak(String text) async {
  try {
    if (!_ttsReady) await _initTts();
    await _tts.stop();
    await _tts.speak(text);
  } catch (e) {
    debugPrint('Timing TTS speak error: $e');
  }
}

  void _update() {
    final started = widget.task.startedAt;
    if (started == null) {
      if (mounted) setState(() => _p = 0.0);
      return;
    }
    final elapsedSec = DateTime.now().difference(started).inSeconds;
    final totalSec = ((widget.task.endMin - widget.task.startMin) * 60).clamp(1, 86400);
    final remainSec = (totalSec - elapsedSec).clamp(0, totalSec);
    final p = (elapsedSec / totalSec).clamp(0.0, 1.0);

    if (remainSec <= 120 && remainSec > 60 && !_warned2Min) {
      _warned2Min = true;
      _ttsSpeak('仲有兩分鐘就結束喇喎');
    }
    if (remainSec <= 59 && remainSec > 10 && !_warned59) {
      _warned59 = true;
      _ttsSpeak('仲有五十九秒就要結束喇喎');
    }
    if (remainSec <= 10 && remainSec > 0 && !_warned10) {
      _warned10 = true;
      _ttsSpeak('最後十秒啦');
      SystemSound.play(SystemSoundType.click);
    }

    if (mounted) setState(() => _p = p);
    if (p >= 1.0 && !_done) {
      _done = true;
      _timer?.cancel();
      widget.onComplete();
     SystemSound.play(SystemSoundType.click);
      _ttsSpeak('任務完成啦，好叻喎！');
      _show();
    }
  }

  void _show() => showDialog(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: const Text('🎉 恭喜完成'),
          content: Text('已完成：${widget.task.title}'),
          actions: [
            FilledButton(
              onPressed: () {
                Navigator.pop(c);
                Navigator.pop(context);
              },
              child: const Text('好的'),
            ),
          ],
        ),
      );

@override
void dispose() {
  _timer?.cancel();
  _tts.stop();
  super.dispose();
}

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.task.title)),
      body: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('任务进度', style: TextStyle(fontSize: 24)),
            const SizedBox(height: 30),
            LinearProgressIndicator(
              value: _p,
              minHeight: 20,
              borderRadius: BorderRadius.circular(10),
            ),
            const SizedBox(height: 20),
            Text('${(_p * 100).toInt()}%', style: const TextStyle(fontSize: 30)),
          ],
        ),
      ),
    );
  }
}

class AlarmRingPage extends StatelessWidget {
  final String text;
  final VoidCallback onStart;
  const AlarmRingPage({super.key, required this.text, required this.onStart});
  @override Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFFFFF3E0),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.alarm, size: 80, color: Colors.deepOrange),
              const SizedBox(height: 20),
              Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              const SizedBox(height: 40),
              FilledButton.icon(
                onPressed: onStart,
                icon: const Icon(Icons.play_arrow),
                label: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12, horizontal: 20),
                  child: Text('开始任务', style: TextStyle(fontSize: 20)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
class LifeTreePage extends StatelessWidget {
  final List<Task> tasks;
  const LifeTreePage({super.key, required this.tasks});
  @override
  Widget build(BuildContext context) {
    final done = tasks.where((t) => t.isCompleted && !t.id.startsWith('test_')).toList();
    final Map<String, Set<String>> map = {};
    for (var t in done) {
      map.putIfAbsent(t.title, () => <String>{}).add(t.date);
    }
    final fruits = map.entries.map((e) {
      final d = e.value.length;
      final radius = 8.0 + 48.0 * (d / (d + 25.0));
      return _Fruit(e.key, d, radius);
    }).toList();
    final totalDays = done.map((t) => t.date).toSet().length;
    return Scaffold(
      appBar: AppBar(title: const Text('生命树'), backgroundColor: Colors.green, foregroundColor: Colors.white),
      body: Column(children: [
        const SizedBox(height: 10),
        Text('🌳 总打卡 $totalDays 日', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.green)),
        Text('🍎 已结出 ${fruits.length} 粒果子（完成越久越大）', style: const TextStyle(fontSize: 15)),
        Expanded(child: CustomPaint(painter: _TreePainter(fruits, totalDays), child: const SizedBox.expand())),
        SizedBox(
          height: 90,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            children: fruits.map((f) => Chip(label: Text('${f.title}：${f.days}日'))).toList(),
          ),
        ),
      ]),
    );
  }
}

class _Fruit {
  final String title;
  final int days;
  final double radius;
  _Fruit(this.title, this.days, this.radius);
}

class _TreePainter extends CustomPainter {
  final List<_Fruit> fruits;
  final int totalDays;
  _TreePainter(this.fruits, this.totalDays);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final gy = size.height * 0.86;

    // 1. 草地小山丘
    final hillPath = Path()
      ..moveTo(0, gy + 30)
      ..quadraticBezierTo(size.width * 0.25, gy - 10, cx, gy + 5)
      ..quadraticBezierTo(size.width * 0.75, gy + 20, size.width, gy)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    final hillPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFA5D6A7), Color(0xFF66BB6A)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(Rect.fromLTWH(0, gy - 20, size.width, size.height - gy + 20));
    canvas.drawPath(hillPath, hillPaint);

    // 2. 樹影
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, gy + 8), width: 120, height: 24),
      Paint()..color = Colors.black.withOpacity(0.12),
    );

    // 3. 樹幹（上窄下闊）
    final trunkH = (120 + totalDays * 2.0).clamp(120.0, 240.0).toDouble();
    final trunkW = (24 + totalDays * 0.12).clamp(24.0, 42.0).toDouble();
    final trunkPath = Path()
      ..moveTo(cx - trunkW * 0.5, gy + 8)
      ..quadraticBezierTo(cx - trunkW * 0.35, gy - trunkH * 0.5, cx - trunkW * 0.25, gy - trunkH)
      ..lineTo(cx + trunkW * 0.25, gy - trunkH)
      ..quadraticBezierTo(cx + trunkW * 0.35, gy - trunkH * 0.5, cx + trunkW * 0.5, gy + 8)
      ..close();
    final trunkPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF8D6E63), Color(0xFF5D4037)],
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
      ).createShader(Rect.fromLTWH(cx - trunkW, gy - trunkH, trunkW * 2, trunkH + 8));
    canvas.drawPath(trunkPath, trunkPaint);

    // 4. 樹枝
    final branchPaint = Paint()
      ..color = const Color(0xFF5D4037)
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final branchY = gy - trunkH * 0.72;
    canvas.drawLine(Offset(cx, branchY), Offset(cx - 55, branchY - 35), branchPaint..strokeWidth = 9);
    canvas.drawLine(Offset(cx, branchY - 15), Offset(cx + 60, branchY - 45), branchPaint..strokeWidth = 8);

    // 5. 多層次樹冠
    final cy = gy - trunkH - 30;
    final scale = (75 + totalDays * 0.6).clamp(75.0, 125.0).toDouble();

    final darkLeaf = Paint()..color = const Color(0xFF2E7D32);
    final midLeaf = Paint()..color = const Color(0xFF388E3C);
    final lightLeaf = Paint()..color = const Color(0xFF4CAF50);
    final highlightLeaf = Paint()..color = const Color(0xFF81C784);

    // 底層深綠
    canvas.drawCircle(Offset(cx - scale * 0.55, cy + 20), scale * 0.62, darkLeaf);
    canvas.drawCircle(Offset(cx + scale * 0.55, cy + 18), scale * 0.62, darkLeaf);
    canvas.drawCircle(Offset(cx, cy + 30), scale * 0.7, darkLeaf);

    // 中層主綠
    canvas.drawCircle(Offset(cx, cy - scale * 0.15), scale * 0.85, midLeaf);
    canvas.drawCircle(Offset(cx - scale * 0.6, cy - 5), scale * 0.58, midLeaf);
    canvas.drawCircle(Offset(cx + scale * 0.62, cy - 8), scale * 0.6, midLeaf);

    // 上層淺綠受光
    canvas.drawCircle(Offset(cx - scale * 0.25, cy - scale * 0.35), scale * 0.45, lightLeaf);
    canvas.drawCircle(Offset(cx + scale * 0.3, cy - scale * 0.28), scale * 0.4, lightLeaf);
    canvas.drawCircle(Offset(cx - scale * 0.45, cy - scale * 0.1), scale * 0.32, highlightLeaf);
    canvas.drawCircle(Offset(cx + scale * 0.42, cy - scale * 0.18), scale * 0.28, highlightLeaf);

    // 6. 果子
    for (var i = 0; i < fruits.length; i++) {
      final f = fruits[i];
      final angle = i * 2.39996 + 0.5;
      final dist = scale * (0.25 + (i % 5) * 0.12);
      final pos = Offset(cx + dist * math.cos(angle), cy + dist * math.sin(angle) * 0.85);

      final color = f.days >= 100
          ? const Color(0xFF9C27B0)
          : f.days >= 30
              ? const Color(0xFFFFC107)
              : f.days >= 7
                  ? const Color(0xFFFF7043)
                  : const Color(0xFFE53935);

      // 果蒂
      canvas.drawLine(
        pos - Offset(0, f.radius * 0.8),
        pos - Offset(f.radius * 0.2, f.radius * 1.25),
        Paint()..color = const Color(0xFF5D4037)..strokeWidth = 2.5..strokeCap = StrokeCap.round,
      );
      // 果子本體
      canvas.drawCircle(pos, f.radius, Paint()..color = color);
      // 果子陰影
      canvas.drawCircle(pos + Offset(f.radius * 0.15, f.radius * 0.18), f.radius * 0.75, Paint()..color = Colors.black.withOpacity(0.12));
      // 高光
      canvas.drawCircle(pos - Offset(f.radius * 0.32, f.radius * 0.32), f.radius * 0.28, Paint()..color = Colors.white.withOpacity(0.75));
    }
  }

  @override
  bool shouldRepaint(covariant _TreePainter old) =>
      old.totalDays != totalDays || old.fruits.length != fruits.length;
}
