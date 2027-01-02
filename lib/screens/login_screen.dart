import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../router/zlt_adapter.dart';
import '../router/zte_adapter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../prefs.dart';
import '../router/demo_adapter.dart';
import '../services/discovery.dart';
import '../services/toolkit.dart';
import '../storage.dart';
import '../ui.dart';
import 'diagnostics_screen.dart';
import 'shell.dart';

class LoginScreen extends StatefulWidget {
  final AppStorage storage;
  final bool autoLogin;
  const LoginScreen({super.key, required this.storage, this.autoLogin = true});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _host;
  late final TextEditingController _user;
  final _pass = TextEditingController();
  bool _remember = true;
  bool _busy = false;
  bool _scanning = false;
  FoundRouter? _found;

  Future<void> _discover() async {
    setState(() {
      _scanning = true;
      _found = null;
    });
    final list = await Discovery.scan();
    if (!mounted) return;
    setState(() => _scanning = false);
    if (list.isEmpty) {
      setState(() => _error = L('ملقيناش راوتر. اتأكد إنك متصل بالواي فاي.', 'No router found. Make sure you are on its Wi-Fi.'));
      return;
    }
    list.sort((a, b) => (b.supported ? 1 : 0) - (a.supported ? 1 : 0));
    final pick = list.first;
    setState(() {
      _found = pick;
      _host.text = pick.host;
      _error = null;
    });
  }
  bool _showPass = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _host = TextEditingController(text: widget.storage.host);
    _user = TextEditingController(text: widget.storage.username);
    _remember = widget.storage.rememberPassword;
    if (widget.autoLogin) _tryAutoLogin();
    if (widget.storage.routers.isEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _discover());
  }

  Future<void> _tryAutoLogin() async {
    final saved = await widget.storage.readPassword();
    if (saved == null || saved.isEmpty || !mounted) return;
    _pass.text = saved;
    // Only one automatic try: a refused login counts against the router's limit.
    await _login(auto: true);
  }

  Future<void> _login({bool auto = false}) async {
    if (_busy) return;
    final host = _host.text.trim();
    final user = _user.text.trim();
    final pass = _pass.text;
    if (host.isEmpty || user.isEmpty || pass.isEmpty) {
      setState(() => _error = tr('اكتب عنوان الراوتر واسم المستخدم والباسورد.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    RouterAdapter router = ZltAdapter(host: host);
    try {
      // Fiber routers from WE (ZTE F679L and similar) speak a different language.
      if (await ZteAdapter.probe(host)) router = ZteAdapter(host: host);
      // Make sure this is the same router as last time before sending the password.
      final saved = '${widget.storage.readObject('fingerprints')['fp@$host'] ?? ''}';
      if (saved.isNotEmpty && !auto) {
        final found = await Discovery.probe(host);
        final maker = saved.split('|').first.toLowerCase();
        if (found != null && found.maker.toLowerCase() != maker && mounted) {
          final go = await showDialog<bool>(
            context: context,
            builder: (d) => AlertDialog(
              title: Text(L('راوتر مختلف؟', 'Different router?')),
              content: Text(L('الجهاز على $host شكله ${found.maker} مش نفس الراوتر المحفوظ. متأكد إنك عايز تبعتله الباسورد؟',
                  'The device at $host looks like ${found.maker}, not the saved router. Send the password anyway?')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: Text(L('لأ', 'No'))),
                FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(L('أيوه', 'Yes'))),
              ],
            ),
          );
          if (go != true) return;
        }
      }
      await router.login(user, pass);
      await widget.storage.writeObject('adminWeak', {'host': host, 'weak': kDefaultPasswords.contains(pass.trim().toLowerCase()) || pass.length < 6});
      await widget.storage.writeObject('routerMeta', {...widget.storage.readObject('routerMeta'), host: DateTime.now().millisecondsSinceEpoch});
      await widget.storage.saveLogin(host, user, _remember);
      await widget.storage.saveRouter(router.modelName, host, user);
      if (_remember) {
        await widget.storage.writePassword(pass);
        await widget.storage.writePasswordFor(host, pass);
      } else {
        await widget.storage.deletePassword();
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => Shell(router: router, storage: widget.storage),
      ));
    } on RouterException catch (e) {
      // A saved password the router refused must not be retried automatically
      if (auto && e.kind == RouterErrorKind.wrongPasswordOrBusy) {
        await widget.storage.deletePassword();
        _pass.clear();
      }
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = trf('حصل خطأ: {0}', [e]));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _host.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Scaffold(
      backgroundColor: p.bg,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: p.header,
            padding: EdgeInsets.fromLTRB(24, MediaQuery.of(context).padding.top + 20, 24, 0),
            child: Column(children: [
              Row(children: [
                RouterCoreLogo(size: 40),
                SizedBox(width: 10),
                Text('Router Core',
                    style: TextStyle(color: p.onHeader, fontSize: 22, fontWeight: FontWeight.w800)),
              ]),
              SizedBox(height: 18),
              Text(tr('تحكم كامل في شبكتك'),
                  style: TextStyle(fontWeight: FontWeight.w800, color: p.onHeader, fontSize: 30, height: 1.3)),
              SizedBox(height: 4),
              Text(tr('مين متصل، مين يفضل، وإمتى'),
                  style: TextStyle(color: p.onHeader.withValues(alpha: 0.75), fontSize: 14.5)),
              SizedBox(height: 8),
              Image.asset('assets/images/hero_router.png', height: 170),
            ]),
          ),
          Transform.translate(
            offset: Offset(0, -22),
            child: Container(
              decoration: BoxDecoration(
                color: p.bg,
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              ),
              padding: EdgeInsets.fromLTRB(20, 24, 20, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr('ادخل على الراوتر'),
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22, color: p.text)),
                SizedBox(height: 10),
                if (widget.storage.routers.length > 1 ||
                    (widget.storage.routers.length == 1 && widget.storage.routers.first['host'] != _host.text)) ...[
                  Text(tr('الراوترات المحفوظة (دوسة طويلة للمسح)'), style: TextStyle(color: p.muted, fontSize: 12.5)),
                  SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final r in widget.storage.routers)
                      if ((widget.storage.readObject('siteMeta')[r['host']] as Map?)?['archived'] != true)
                      GestureDetector(
                        onLongPress: () async {
                          await widget.storage.removeRouter('${r['host']}');
                          setState(() {});
                        },
                        child: ChoiceChip(
                          selected: _host.text == r['host'],
                          avatar: Icon(Icons.router_rounded, size: 18, color: p.primary),
                          label: Text('${r['name']} • ${r['host']}'),
                          onSelected: (_) async {
                            _host.text = '${r['host']}';
                            _user.text = '${r['user']}';
                            _pass.text = await widget.storage.readPasswordFor('${r['host']}') ?? '';
                            setState(() {});
                          },
                        ),
                      ),
                  ]),
                  SizedBox(height: 12),
                ],
                TextField(
                  controller: _host,
                  keyboardType: TextInputType.url,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: tr('عنوان الراوتر'),
                    prefixIcon: Icon(Icons.lan_rounded),
                    suffixIcon: _scanning
                        ? Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                        : IconButton(tooltip: L('اكتشف الراوتر', 'Find router'), icon: Icon(Icons.radar_rounded), onPressed: _discover),
                  ),
                ),
                if (_found != null) ...[
                  SizedBox(height: 6),
                  Row(children: [
                    Icon(_found!.supported ? Icons.check_circle_rounded : Icons.info_outline_rounded,
                        size: 18, color: _found!.supported ? p.success : p.warning),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _found!.supported
                            ? L('لقينا ${_found!.maker} ${_found!.model} على ${_found!.host}', 'Found ${_found!.maker} ${_found!.model} at ${_found!.host}')
                            : L('لقينا راوتر ${_found!.maker} ${_found!.model} على ${_found!.host}، بس لسه مش مدعوم للتحكم.',
                                'Found a ${_found!.maker} ${_found!.model} router at ${_found!.host}; it is not supported for control yet.'),
                        style: TextStyle(color: p.muted, fontSize: 12.5),
                      ),
                    ),
                  ]),
                ],
                SizedBox(height: 12),
                TextField(
                  controller: _user,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(labelText: tr('اسم المستخدم'), prefixIcon: Icon(Icons.person_rounded)),
                ),
                SizedBox(height: 12),
                TextField(
                  controller: _pass,
                  obscureText: !_showPass,
                  textDirection: TextDirection.ltr,
                  onSubmitted: (_) => _login(),
                  decoration: InputDecoration(
                    labelText: tr('باسورد الراوتر'),
                    prefixIcon: Icon(Icons.lock_rounded),
                    suffixIcon: IconButton(
                      tooltip: _showPass ? tr('إخفاء') : tr('إظهار'),
                      icon: Icon(_showPass ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                      onPressed: () => setState(() => _showPass = !_showPass),
                    ),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _remember,
                  onChanged: (v) => setState(() => _remember = v),
                  title: Text(tr('افتكر الباسورد'), style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(tr('بيتحفظ مشفّر على الجهاز ده بس'), style: TextStyle(color: p.muted, fontSize: 12.5)),
                ),
                if (_error != null) ErrorBox(_error!),
                SizedBox(height: 12),
                PrimaryButton(label: tr('دخول'), icon: Icons.login_rounded, busy: _busy, onPressed: () => _login()),
                const SizedBox(height: 10),
                PrimaryButton(
                  outlined: true,
                  label: L('جرّب التطبيق بدون راوتر (تجريبي)', 'Try without a router (demo)'),
                  icon: Icons.play_circle_outline_rounded,
                  onPressed: () {
                    Prefs.demo.value = true;
                    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => Shell(router: DemoAdapter(), storage: widget.storage)));
                  },
                ),
                if (_found != null && !_found!.supported) ...[
                  const SizedBox(height: 10),
                  PrimaryButton(
                    outlined: true,
                    label: L('افتح صفحة الراوتر ده', 'Open this router\'s page'),
                    icon: Icons.open_in_new_rounded,
                    onPressed: () => launchUrl(Uri.parse('http://${_found!.host}/'), mode: LaunchMode.externalApplication),
                  ),
                ],
                SizedBox(height: 8),
                Center(
                  child: TextButton.icon(
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => DiagnosticsScreen())),
                    icon: Icon(Icons.bug_report_outlined, size: 18, color: p.muted),
                    label: Text(tr('سجل التشخيص'), style: TextStyle(color: p.muted)),
                  ),
                ),
                Text(
                  tr('مدعوم: ZLT S50 (اتصالات). الراوتر بيقفل الدخول بعد 3 محاولات غلط، وبيسمح بجلسة واحدة بس، فاقفل صفحة الراوتر من أي متصفح قبل ما تدخل.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.muted, fontSize: 11.5, height: 1.6),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
