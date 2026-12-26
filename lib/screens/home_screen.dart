import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../main.dart';
import '../router/router_adapter.dart';
import '../storage.dart';
import 'login_screen.dart';

class HomeScreen extends StatefulWidget {
  final RouterAdapter router;
  final AppStorage storage;
  const HomeScreen({super.key, required this.router, required this.storage});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  RouterStatus? _status;
  List<ConnectedDevice> _devices = [];
  Set<String> _blocked = {};
  Set<String> _known = {};
  Map<String, String> _aliases = {};
  Map<String, int> _pauses = {};
  final Set<String> _working = {}; // MACs with a request in progress
  Set<String> _myIps = {};
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  Timer? _timer;

  RouterAdapter get _r => widget.router;
  AppStorage get _s => widget.storage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _aliases = _s.aliases;
    _known = _s.knownMacs;
    _pauses = _s.pauses;
    _loadMyIps();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _refresh(silent: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh(silent: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadMyIps() async {
    try {
      final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final ips = {for (final i in ifaces) for (final a in i.addresses) a.address};
      if (mounted) setState(() => _myIps = ips);
    } catch (_) {}
  }

  // ------------------------------------------------------------- data

  Future<void> _refresh({bool silent = false}) async {
    if (_refreshing) return;
    _refreshing = true;
    if (!silent && mounted) setState(() => _error = null);
    try {
      await _withSession(() async {
        await _restoreExpiredPauses();
        final results = await Future.wait([
          _r.status(),
          _r.devices(),
          _r.blockedMacs(),
        ]);
        final devices = results[1] as List<ConnectedDevice>;
        // First run: everything already on the network counts as known
        if (!_s.hasKnownList) {
          await _s.addKnown(devices.map((d) => d.mac));
          _known = _s.knownMacs;
        }
        if (!mounted) return;
        setState(() {
          _status = results[0] as RouterStatus;
          _devices = devices;
          _blocked = results[2] as Set<String>;
          _error = null;
        });
      });
    } on RouterException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'حصل خطأ: $e');
    } finally {
      _refreshing = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Runs [action]; if the router says the session ended, logs in again once
  /// with the saved password and retries. Never retries a refused login.
  /// Returns false when the user was sent back to the login screen.
  Future<bool> _withSession(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on RouterException catch (e) {
      if (e.kind != RouterErrorKind.notAuthorized) rethrow;
      final pass = await _s.readPassword();
      if (pass == null || pass.isEmpty) {
        _goToLogin('الجلسة انتهت. ادخل تاني.');
        return false;
      }
      await _r.login(_s.username, pass); // throws if refused: shown to the user
      await action();
      return true;
    }
  }

  Future<void> _restoreExpiredPauses() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final entry in Map<String, int>.from(_pauses).entries) {
      if (entry.value <= now) {
        await _r.unblock(entry.key);
        await _s.clearPause(entry.key);
      }
    }
    _pauses = _s.pauses;
  }

  void _goToLogin(String message) {
    if (!mounted) return;
    _timer?.cancel();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => LoginScreen(storage: _s)),
    );
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------- actions

  String _name(String mac, [String? hostname]) {
    final alias = _aliases[mac];
    if (alias != null && alias.isNotEmpty) return alias;
    if (hostname != null && hostname.isNotEmpty && hostname != '*') return hostname;
    return 'جهاز غير معروف';
  }

  bool _isMine(ConnectedDevice d) => _myIps.contains(d.ip);

  Future<void> _setBlocked(String mac, bool block, {Duration? pauseFor, bool isMine = false}) async {
    if (block && isMine) {
      final ok = await _confirm(
        'ده موبايلك',
        'لو قطعت النت عن الجهاز ده، التطبيق مش هيقدر يوصل للراوتر تاني غير من جهاز تاني. متأكد؟',
      );
      if (ok != true) return;
    }
    setState(() => _working.add(mac));
    try {
      final ok = await _withSession(() async {
        if (block) {
          await _r.block(mac);
          if (pauseFor != null) {
            await _s.setPause(mac, DateTime.now().add(pauseFor));
          }
        } else {
          await _r.unblock(mac);
          await _s.clearPause(mac);
        }
      });
      if (!ok) return;
      _pauses = _s.pauses;
      _snack(block
          ? (pauseFor != null ? 'النت موقوف لمدة ${_fmtDuration(pauseFor)}' : 'تم قطع النت')
          : 'النت رجع');
      await _refresh(silent: true);
    } on RouterException catch (e) {
      _snack(e.message, error: true);
    } catch (e) {
      _snack('حصل خطأ: $e', error: true);
    } finally {
      if (mounted) setState(() => _working.remove(mac));
    }
  }

  Future<bool?> _confirm(String title, String body) => showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لأ')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('أيوه')),
          ],
        ),
      );

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? AppColors.danger : null,
    ));
  }

  static String _fmtDuration(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes} دقيقة';
    final h = d.inHours;
    return h == 1 ? 'ساعة' : (h == 2 ? 'ساعتين' : '$h ساعات');
  }

  static String _fmtTime(int ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m ${t.hour < 12 ? 'ص' : 'م'}';
  }

  Future<void> _logout() async {
    _timer?.cancel();
    await _r.logout();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => LoginScreen(storage: _s)),
    );
  }

  // --------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final online = _devices;
    final blockedMacs = _blocked.toList()..sort();
    final newCount = online.where((d) => !_known.contains(d.mac)).length;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('راوتري', style: TextStyle(fontWeight: FontWeight.bold)),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              icon: const Icon(Icons.refresh),
              onPressed: () => _refresh(),
            ),
            IconButton(
              tooltip: 'خروج',
              icon: const Icon(Icons.logout),
              onPressed: _logout,
            ),
          ],
          bottom: TabBar(
            indicatorColor: AppColors.accent,
            labelColor: AppColors.accent,
            tabs: [
              Tab(text: 'المتصلة (${online.length})'),
              Tab(text: 'المحظورة (${blockedMacs.length})'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  _statusCard(online.length, newCount),
                  if (_error != null) _errorBanner(_error!),
                  Expanded(
                    child: TabBarView(children: [
                      RefreshIndicator(
                        onRefresh: () => _refresh(),
                        child: online.isEmpty
                            ? _empty('مفيش أجهزة متصلة دلوقتي')
                            : ListView(
                                padding: const EdgeInsets.only(bottom: 24),
                                children: [for (final d in online) _deviceCard(d)],
                              ),
                      ),
                      RefreshIndicator(
                        onRefresh: () => _refresh(),
                        child: blockedMacs.isEmpty
                            ? _empty('مفيش أجهزة محظورة')
                            : ListView(
                                padding: const EdgeInsets.only(bottom: 24),
                                children: [for (final m in blockedMacs) _blockedCard(m)],
                              ),
                      ),
                    ]),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _empty(String text) => ListView(children: [
        const SizedBox(height: 80),
        Center(child: Text(text, style: const TextStyle(color: AppColors.muted))),
      ]);

  Widget _statusCard(int count, int newCount) {
    final s = _status;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF2E6B60), Color(0xFF3E8A7B)]),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.circle, size: 12, color: (s?.simReady ?? false) ? Colors.lightGreenAccent : AppColors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              s == null ? 'جاري التحميل...' : 'النت شغال • ${s.networkType}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          _signalBars(s?.signalLevel ?? 0),
        ]),
        const SizedBox(height: 6),
        Text('${s?.operatorName ?? ''} • ${_r.modelName}', style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 12),
        Row(children: [
          const Icon(Icons.devices_other, size: 20),
          const SizedBox(width: 6),
          Text('$count أجهزة متصلة'),
          if (newCount > 0) ...[
            const SizedBox(width: 10),
            _badge('$newCount جديد', AppColors.warning),
          ],
        ]),
      ]),
    );
  }

  Widget _signalBars(int level) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 1; i <= 5; i++)
            Container(
              width: 5,
              height: 4.0 + i * 3,
              margin: const EdgeInsets.only(left: 2),
              decoration: BoxDecoration(
                color: i <= level ? Colors.white : Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      );

  Widget _errorBanner(String msg) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.danger.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.danger),
          const SizedBox(width: 8),
          Expanded(child: Text(msg)),
          TextButton(onPressed: () => _refresh(), child: const Text('حاول تاني')),
        ]),
      );

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(text, style: TextStyle(color: color, fontSize: 12)),
      );

  Widget _deviceCard(ConnectedDevice d) {
    final blocked = _blocked.contains(d.mac);
    final mine = _isMine(d);
    final isNew = !_known.contains(d.mac);
    final pausedUntil = _pauses[d.mac];
    final busy = _working.contains(d.mac);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openDevice(d.mac, d.hostname, ip: d.ip, mine: mine),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: (blocked ? AppColors.danger : AppColors.accent).withValues(alpha: 0.18),
              child: Icon(
                d.interface == 'lan' ? Icons.computer : Icons.smartphone,
                color: blocked ? AppColors.danger : AppColors.accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(_name(d.mac, d.hostname),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  if (mine) _badge('جهازك', AppColors.accent),
                  if (isNew) _badge('جديد', AppColors.warning),
                  if (pausedUntil != null) _badge('موقوف لحد ${_fmtTime(pausedUntil)}', AppColors.danger),
                ]),
                const SizedBox(height: 4),
                Text('${d.ip}  •  ${d.mac}',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              ]),
            ),
            busy
                ? const SizedBox(width: 40, height: 24, child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                : Switch(
                    value: !blocked,
                    onChanged: (allow) => _setBlocked(d.mac, !allow, isMine: mine),
                  ),
          ]),
        ),
      ),
    );
  }

  Widget _blockedCard(String mac) {
    ConnectedDevice? d;
    for (final x in _devices) {
      if (x.mac == mac) d = x;
    }
    final pausedUntil = _pauses[mac];
    final busy = _working.contains(mac);
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: AppColors.danger.withValues(alpha: 0.18),
          child: const Icon(Icons.block, color: AppColors.danger),
        ),
        title: Text(_name(mac, d?.hostname)),
        subtitle: Text(
          pausedUntil != null ? 'هيرجع ${_fmtTime(pausedUntil)}  •  $mac' : mac,
          style: const TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        onTap: () => _openDevice(mac, d?.hostname ?? '', ip: d?.ip),
        trailing: busy
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
            : TextButton(onPressed: () => _setBlocked(mac, false), child: const Text('رجّع النت')),
      ),
    );
  }

  // ----------------------------------------------------- device sheet

  Future<void> _openDevice(String mac, String hostname, {String? ip, bool mine = false}) async {
    final nameCtl = TextEditingController(text: _aliases[mac] ?? '');
    final blocked = _blocked.contains(mac);
    final isNew = !_known.contains(mac);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(c).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(_name(mac, hostname),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text([if (ip != null) ip, mac, if (hostname.isNotEmpty && hostname != '*') hostname].join('  •  '),
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          const SizedBox(height: 18),
          TextField(
            controller: nameCtl,
            decoration: InputDecoration(
              labelText: 'سمّي الجهاز (مثلاً: موبايل أحمد)',
              filled: true,
              fillColor: AppColors.bg,
              suffixIcon: IconButton(
                icon: const Icon(Icons.check),
                onPressed: () async {
                  await _s.setAlias(mac, nameCtl.text);
                  await _s.addKnown([mac]);
                  setState(() {
                    _aliases = _s.aliases;
                    _known = _s.knownMacs;
                  });
                  if (c.mounted) Navigator.pop(c);
                },
              ),
            ),
          ),
          const SizedBox(height: 18),
          if (!blocked) ...[
            const Text('إيقاف مؤقت', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final d in const [
                Duration(minutes: 15),
                Duration(minutes: 30),
                Duration(hours: 1),
                Duration(hours: 2),
              ])
                ActionChip(
                  label: Text(_fmtDuration(d)),
                  avatar: const Icon(Icons.timer_outlined, size: 18),
                  onPressed: () {
                    Navigator.pop(c);
                    _setBlocked(mac, true, pauseFor: d, isMine: mine);
                  },
                ),
            ]),
            const SizedBox(height: 6),
            const Text(
              'النت بيرجع تلقائياً لما التطبيق يكون مفتوح وانت على نفس الشبكة. '
              'تقدر ترجّعه بإيدك في أي وقت.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 18),
          ],
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: blocked ? AppColors.accent : AppColors.danger,
              minimumSize: const Size.fromHeight(50),
            ),
            icon: Icon(blocked ? Icons.wifi : Icons.block),
            label: Text(blocked ? 'رجّع النت' : 'اقطع النت'),
            onPressed: () {
              Navigator.pop(c);
              _setBlocked(mac, !blocked, isMine: mine);
            },
          ),
          if (isNew) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () async {
                await _s.addKnown([mac]);
                setState(() => _known = _s.knownMacs);
                if (c.mounted) Navigator.pop(c);
              },
              child: const Text('ده جهاز معروف'),
            ),
          ],
        ]),
      ),
    );
    // nameCtl is not disposed here on purpose: the sheet may still be animating out.
  }
}
