import 'dart:async';
import 'package:flutter/material.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '时间管理',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue), useMaterial3: true),
      home: const MainScreen(),
    );
  }
}

class Task {
  String title; int priority; TimeOfDay startTime; TimeOfDay endTime; bool isCompleted;
  Task({required this.title, required this.priority, required this.startTime, required this.endTime, this.isCompleted = false});
}
class Bill {
  String title; double amount;
  Bill({required this.title, required this.amount});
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

  void _addTask(Task task) => setState(() { tasks.add(task); tasks.sort((a, b) => a.priority.compareTo(b.priority)); });
  void _completeTask(Task task) => setState(() => task.isCompleted = true);
  bool _checkConflict(TimeOfDay nS, TimeOfDay nE) {
    for (var t in tasks) {
      if (nS.hour * 60 + nS.minute < t.endTime.hour * 60 + t.endTime.minute && t.startTime.hour * 60 + t.startTime.minute < nE.hour * 60 + nE.minute) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      TaskPage(tasks: tasks, onAddTask: _addTask, onCompleteTask: _completeTask, checkConflict: _checkConflict),
      AccountPage(bills: bills, onAddBill: (b) => setState(() => bills.add(b))),
      ReviewPage(tasks: tasks),
    ];
    return Scaffold(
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
    );
  }
}

class TaskPage extends StatefulWidget {
  final List<Task> tasks; final Function(Task) onAddTask; final Function(Task) onCompleteTask; final Function(TimeOfDay, TimeOfDay) checkConflict;
  const TaskPage({super.key, required this.tasks, required this.onAddTask, required this.onCompleteTask, required this.checkConflict});
  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  void _showDialog() async {
    TextEditingController ctrl = TextEditingController(); int p = 1; TimeOfDay s = TimeOfDay.now(); TimeOfDay e = TimeOfDay(hour: s.hour + 1, minute: s.minute);
    await showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setS) => AlertDialog(
      title: const Text('添加新任务'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: ctrl, decoration: const InputDecoration(labelText: '任务名称')),
        Row(children: [const Text('开始:'), TextButton(onPressed: () async { final t = await showTimePicker(context: ctx, initialTime: s); if(t!=null) setS(()=>s=t); }, child: Text(s.format(ctx)))]),
        Row(children: [const Text('结束:'), TextButton(onPressed: () async { final t = await showTimePicker(context: ctx, initialTime: e); if(t!=null) setS(()=>e=t); }, child: Text(e.format(ctx)))]),
        DropdownButtonFormField<int>(value: p, items: const [DropdownMenuItem(value: 1, child: Text('🔴 最重要')), DropdownMenuItem(value: 2, child: Text('🔵 普通')), DropdownMenuItem(value: 3, child: Text('⚪ 可放后面'))], onChanged: (v) => setS(() => p = v!)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(onPressed: () {
          if (ctrl.text.isEmpty) return;
          if (e.hour * 60 + e.minute <= s.hour * 60 + s.minute) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('结束时间必须晚于开始!'))); return; }
          if (widget.checkConflict(s, e)) {
            showDialog(context: ctx, builder: (c) => AlertDialog(title: const Text('⚠️ 时间冲突'), content: const Text('时间重叠，强行添加？'), actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('改时间')),
              FilledButton(onPressed: () { Navigator.pop(c); widget.onAddTask(Task(title: ctrl.text, priority: p, startTime: s, endTime: e)); Navigator.pop(ctx); }, child: const Text('仍添加'))
            ]));
          } else { widget.onAddTask(Task(title: ctrl.text, priority: p, startTime: s, endTime: e)); Navigator.pop(ctx); }
        }, child: const Text('保存'))
      ],
    )));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('我的时间管理'), backgroundColor: Colors.blue, foregroundColor: Colors.white),
      body: widget.tasks.isEmpty ? const Center(child: Text('暂无任务，点右下角添加')) : ListView.builder(
        itemCount: widget.tasks.length,
        itemBuilder: (ctx, i) {
          final t = widget.tasks[i];
          return Card(child: ListTile(
            leading: Container(width: 6, height: 40, color: t.priority == 1 ? Colors.red : (t.priority == 2 ? Colors.blue : Colors.grey)),
            title: Text(t.title, style: TextStyle(decoration: t.isCompleted ? TextDecoration.lineThrough : null)),
            subtitle: Text('${t.startTime.format(ctx)} - ${t.endTime.format(ctx)}'),
            trailing: t.isCompleted ? const Icon(Icons.check_circle, color: Colors.green) : null,
            onTap: () { if (!t.isCompleted) Navigator.push(ctx, MaterialPageRoute(builder: (c) => TimingPage(task: t, onComplete: () => widget.onCompleteTask(t)))); },
          ));
        },
      ),
      floatingActionButton: FloatingActionButton(onPressed: _showDialog, child: const Icon(Icons.add)),
    );
  }
}

class AccountPage extends StatefulWidget {
  final List<Bill> bills; final Function(Bill) onAddBill;
  const AccountPage({super.key, required this.bills, required this.onAddBill});
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  bool _l = false;
  void _voice() {
    setState(() => _l = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() => _l = false);
      final b = Bill(title: ['午饭', '打车', '咖啡'][DateTime.now().millisecond % 3], amount: 15.0 + (DateTime.now().millisecond % 20));
      widget.onAddBill(b);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('🎤 识别成功：${b.title} ${b.amount}元')));
    });
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('语音记账'), backgroundColor: Colors.green, foregroundColor: Colors.white),
      body: Column(children: [
        Expanded(child: widget.bills.isEmpty ? const Center(child: Text('暂无账单')) : ListView.builder(itemCount: widget.bills.length, itemBuilder: (c, i) => ListTile(leading: const Icon(Icons.money, color: Colors.green), title: Text(widget.bills[i].title), trailing: Text('- ¥${widget.bills[i].amount.toStringAsFixed(1)}', style: const TextStyle(color: Colors.red))))),
        Padding(padding: const EdgeInsets.all(30), child: FloatingActionButton.large(backgroundColor: _l ? Colors.red : Colors.green, onPressed: _l ? null : _voice, child: Icon(_l ? Icons.graphic_eq : Icons.mic, color: Colors.white))),
      ]),
    );
  }
}

class ReviewPage extends StatelessWidget {
  final List<Task> tasks;
  const ReviewPage({super.key, required this.tasks});
  @override
  Widget build(BuildContext context) {
    final done = tasks.where((t) => t.isCompleted).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('每日复盘'), backgroundColor: Colors.orange, foregroundColor: Colors.white),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(20), child: Text('共 ${tasks.length} 项，完成 ${done.length} 项', style: const TextStyle(fontSize: 20))),
        Expanded(child: done.isEmpty ? const Center(child: Text('还没完成任务哦')) : ListView.builder(itemCount: done.length, itemBuilder: (c, i) => ListTile(leading: const Icon(Icons.check_circle, color: Colors.green), title: Text(done[i].title)))),
      ]),
    );
  }
}

class TimingPage extends StatefulWidget {
  final Task task; final VoidCallback onComplete;
  const TimingPage({super.key, required this.task, required this.onComplete});
  @override
  State<TimingPage> createState() => _TimingPageState();
}

class _TimingPageState extends State<TimingPage> {
  double _p = 0.0;
  @override
  void initState() {
    super.initState();
    Timer.periodic(const Duration(milliseconds: 100), (t) {
      if (_p >= 1.0) { t.cancel(); widget.onComplete(); _show(); return; }
      setState(() => _p += 0.01);
    });
  }
  void _show() => showDialog(context: context, barrierDismissible: false, builder: (c) => AlertDialog(title: const Text('🎉 恭喜完成'), actions: [FilledButton(onPressed: () { Navigator.pop(c); Navigator.pop(context); }, child: const Text('好的'))]));
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.task.title)),
      body: Padding(padding: const EdgeInsets.all(30), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Text('进行中...', style: TextStyle(fontSize: 24)), const SizedBox(height: 30),
        LinearProgressIndicator(value: _p, minHeight: 20, borderRadius: BorderRadius.circular(10)),
        const SizedBox(height: 20), Text('${(_p * 100).toInt()}%', style: const TextStyle(fontSize: 30)),
      ])),
    );
  }
}
