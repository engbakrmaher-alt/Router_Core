import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../storage.dart';
import '../ui.dart';
import 'diagnostics_screen.dart';
import 'login_screen.dart';
import 'tools_screen.dart';
import '../session.dart';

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
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          titleSpacing: 16,
          title: const Row(mainAxisSize: MainAxisSize.min, children: [
            RouterCoreLogo(size: 34),
            SizedBox(width: 8),
            GoldText('Router Core', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          ]),
          actions: [
            IconButton(
              tooltip: 'الأدوات',
              icon: const Icon(Icons.grid_view_rounded, color: AppColors.gold),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ToolsScreen(guard: SessionGuard(_r, _s)),
              )),
            ),
            IconButton(
              tooltip: 'تحديث',
              icon: const Icon(Icons.refresh_rounded, color: AppColors.gold),
              onPressed: () => _refresh(),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, color: AppColors.text),
              color: AppColors.cardHi,
              onSelected: (v) {
                if (v == 'diag') {
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DiagnosticsScreen()));
                } else if (v == 'logout') {
                  _logout();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'diag', child: Text('سجل التشخيص')),
                PopupMenuItem(value: 'logout', child: Text('خروج')),
              ],
            ),
          ],
        ),
        body: LuxBackground(
          child: SafeArea(
            bottom: false,
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: AppColors.gold))
                : Column(children: [
                    _statusCard(online.length, blockedMacs.length, newCount),
                    if (_error != null) _errorBanner(_error!),
                    _tabs(online.length, blockedMacs.length),
                    Expanded(
                      child: TabBarView(children: [
                        RefreshIndicator(
                          color: AppColors.gold,
                          backgroundColor: AppColors.cardHi,
                          onRefresh: () => _refresh(),
                          child: online.isEmpty
                              ? _empty(Icons.wifi_off_rounded, 'مفيش أجهزة متصلة دلوقتي')
                              : ListView(
                                  padding: const EdgeInsets.only(top: 6, bottom: 28),
                                  children: [for (final d in online) _deviceCard(d)],
                                ),
                        ),
                        RefreshIndicator(
                          color: AppColors.gold,
                          backgroundColor: AppColors.cardHi,
                          onRefresh: () => _refresh(),
                          child: blockedMacs.isEmpty
                              ? _empty(Icons.verified_user_outlined, 'مفيش أجهزة محظورة')
                              : ListView(
                                  padding: const EdgeInsets.only(top: 6, bottom: 28),
                                  children: [for (final m in blockedMacs) _blockedCard(m)],
                                ),
                        ),
                      ]),
                    ),
                  ]),
          ),
        ),
      ),
    );
  }

  Widget _tabs(int online, int blocked) => Container(
        margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.gold.withValues(alpha: 0.14)),
        ),
        child: TabBar(
          indicatorSize: TabBarIndicatorSize.tab,
          indicator: BoxDecoration(
            gradient: AppColors.goldGradient,
            borderRadius: BorderRadius.circular(14),
          ),
          tabs: [
            Tab(height: 42, text: 'المتصلة  $online'),
            Tab(height: 42, text: 'المحظورة  $blocked'),
          ],
        ),
      );

  Widget _empty(IconData icon, String text) => ListView(children: [
        const SizedBox(height: 70),
        Icon(icon, size: 54, color: AppColors.gold.withValues(alpha: 0.5)),
        const SizedBox(height: 12),
        Center(child: Text(text, style: const TextStyle(color: AppColors.muted, fontSize: 15))),
      ]);

  Widget _statusCard(int count, int blocked, int newCount) {
    final s = _status;
    final ok = s?.simReady ?? false;
    return GlassCard(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(20),
      borderColor: AppColors.gold.withValues(alpha: 0.35),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1E2840), Color(0xFF121A2C)],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: ok ? AppColors.success : AppColors.warning,
              boxShadow: [BoxShadow(color: (ok ? AppColors.success : AppColors.warning).withValues(alpha: 0.6), blurRadius: 10)],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              s == null ? 'جاري التحميل...' : (ok ? 'النت شغال' : 'مفيش شريحة / شبكة'),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
          ),
          SignalBars(s?.signalLevel ?? 0),
        ]),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 20),
          child: Text(
            [if (s != null && s.networkType.isNotEmpty) s.networkType, if (s != null && s.operatorName.isNotEmpty) s.operatorName, _r.modelName]
                .join('  •  '),
            style: const TextStyle(color: AppColors.muted, fontSize: 13),
          ),
        ),
        const SizedBox(height: 16),
        Row(children: [
          _stat('$count', 'متصل', AppColors.gold),
          _divider(),
          _stat('$blocked', 'محظور', AppColors.danger),
          _divider(),
          _stat('$newCount', 'جديد', newCount > 0 ? AppColors.warning : AppColors.muted),
        ]),
      ]),
    );
  }

  Widget _stat(String value, String label, Color color) => Expanded(
        child: Column(children: [
          Text(value, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: color)),
          Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
        ]),
      );

  Widget _divider() => Container(width: 1, height: 34, color: AppColors.gold.withValues(alpha: 0.15));

  Widget _errorBanner(String msg) => GlassCard(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        borderColor: AppColors.danger.withValues(alpha: 0.45),
        child: Row(children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.danger),
          const SizedBox(width: 10),
          Expanded(child: Text(msg, style: const TextStyle(fontSize: 13.5, height: 1.4))),
          TextButton(onPressed: () => _refresh(), child: const Text('حاول تاني')),
        ]),
      );

  Widget _deviceIcon(String mac, String iface, bool blocked) {
    final color = blocked ? AppColors.danger : AppColors.gold;
    return Container(
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: color.withValues(alpha: 0.10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Icon(
        blocked ? Icons.block_rounded : (iface == 'lan' ? Icons.computer_rounded : Icons.smartphone_rounded),
        color: color,
      ),
    );
  }

  Widget _deviceCard(ConnectedDevice d) {
    final blocked = _blocked.contains(d.mac);
    final mine = _isMine(d);
    final isNew = !_known.contains(d.mac);
    final pausedUntil = _pauses[d.mac];
    final busy = _working.contains(d.mac);

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
      borderColor: blocked ? AppColors.danger.withValues(alpha: 0.35) : null,
      onTap: () => _openDevice(d.mac, d.hostname, ip: d.ip, mine: mine),
      child: Row(children: [
        _deviceIcon(d.mac, d.interface, blocked),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_name(d.mac, d.hostname),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(d.ip,
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
            if (mine || isNew || pausedUntil != null) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 4, children: [
                if (mine) const Pill('جهازك', AppColors.gold, icon: Icons.star_rounded),
                if (isNew) const Pill('جديد', AppColors.warning, icon: Icons.fiber_new_rounded),
                if (pausedUntil != null)
                  Pill('موقوف لحد ${_fmtTime(pausedUntil)}', AppColors.danger, icon: Icons.timer_rounded),
              ]),
            ],
          ]),
        ),
        busy
            ? const SizedBox(
                width: 48, height: 24, child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.gold)))
            : Switch(
                value: !blocked,
                onChanged: (allow) => _setBlocked(d.mac, !allow, isMine: mine),
              ),
      ]),
    );
  }

  Widget _blockedCard(String mac) {
    ConnectedDevice? d;
    for (final x in _devices) {
      if (x.mac == mac) d = x;
    }
    final pausedUntil = _pauses[mac];
    final busy = _working.contains(mac);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      borderColor: AppColors.danger.withValues(alpha: 0.3),
      onTap: () => _openDevice(mac, d?.hostname ?? '', ip: d?.ip),
      child: Row(children: [
        _deviceIcon(mac, d?.interface ?? '', true),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_name(mac, d?.hostname), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              pausedUntil != null ? 'هيرجع الساعة ${_fmtTime(pausedUntil)}' : (d == null ? 'مش متصل دلوقتي' : d.ip),
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
          ]),
        ),
        busy
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.gold))
            : TextButton.icon(
                onPressed: () => _setBlocked(mac, false),
                icon: const Icon(Icons.wifi_rounded, size: 18, color: AppColors.success),
                label: const Text('رجّع النت', style: TextStyle(color: AppColors.success, fontWeight: FontWeight.w700)),
              ),
      ]),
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
      backgroundColor: Colors.transparent,
      builder: (c) => Container(
        decoration: BoxDecoration(
          color: AppColors.cardHi,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          border: Border(top: BorderSide(color: AppColors.gold.withValues(alpha: 0.4))),
        ),
        padding: EdgeInsets.fromLTRB(22, 12, 22, 22 + MediaQuery.of(c).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(color: AppColors.muted.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(4)),
            ),
          ),
          Center(child: _deviceIcon(mac, '', blocked)),
          const SizedBox(height: 10),
          Text(_name(mac, hostname),
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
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
              prefixIcon: const Icon(Icons.edit_rounded),
              fillColor: AppColors.bg2,
              suffixIcon: IconButton(
                icon: const Icon(Icons.check_rounded, color: AppColors.gold),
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
            const Text('إيقاف مؤقت', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final d in const [
                Duration(minutes: 15),
                Duration(minutes: 30),
                Duration(hours: 1),
                Duration(hours: 2),
              ])
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    Navigator.pop(c);
                    _setBlocked(mac, true, pauseFor: d, isMine: mine);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: AppColors.gold.withValues(alpha: 0.08),
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.timer_outlined, size: 17, color: AppColors.gold),
                      const SizedBox(width: 6),
                      Text(_fmtDuration(d), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            const Text(
              'النت بيرجع لوحده طول ما التطبيق مفتوح وانت على نفس الشبكة، وتقدر ترجّعه بإيدك في أي وقت.',
              style: TextStyle(color: AppColors.muted, fontSize: 12, height: 1.5),
            ),
            const SizedBox(height: 18),
          ],
          GoldButton(
            label: blocked ? 'رجّع النت' : 'اقطع النت',
            icon: blocked ? Icons.wifi_rounded : Icons.block_rounded,
            danger: !blocked,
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
              child: const Text('ده جهاز معروف', style: TextStyle(color: AppColors.gold)),
            ),
          ],
        ]),
      ),
    );
    // nameCtl is not disposed here on purpose: the sheet may still be animating out.
  }
}
