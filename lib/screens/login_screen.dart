import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../router/zlt_adapter.dart';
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
  bool _showPass = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _host = TextEditingController(text: widget.storage.host);
    _user = TextEditingController(text: widget.storage.username);
    _remember = widget.storage.rememberPassword;
    if (widget.autoLogin) _tryAutoLogin();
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
      setState(() => _error = 'اكتب عنوان الراوتر واسم المستخدم والباسورد.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final router = ZltAdapter(host: host);
    try {
      await router.login(user, pass);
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
      if (mounted) setState(() => _error = 'حصل خطأ: $e');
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
                const RouterCoreLogo(size: 40),
                const SizedBox(width: 10),
                Text('Router Core',
                    style: TextStyle(color: p.onHeader, fontSize: 22, fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 18),
              Text('تحكم كامل في شبكتك',
                  style: TextStyle(fontFamily: 'Amiri', color: p.onHeader, fontSize: 30, height: 1.3)),
              const SizedBox(height: 4),
              Text('مين متصل، مين يفضل، وإمتى',
                  style: TextStyle(color: p.onHeader.withValues(alpha: 0.75), fontSize: 14.5)),
              const SizedBox(height: 8),
              Image.asset('assets/images/hero_router.png', height: 170),
            ]),
          ),
          Transform.translate(
            offset: const Offset(0, -22),
            child: Container(
              decoration: BoxDecoration(
                color: p.bg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
              ),
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('ادخل على الراوتر',
                    style: TextStyle(fontFamily: 'Amiri', fontSize: 22, color: p.text)),
                const SizedBox(height: 10),
                if (widget.storage.routers.length > 1 ||
                    (widget.storage.routers.length == 1 && widget.storage.routers.first['host'] != _host.text)) ...[
                  Text('الراوترات المحفوظة (دوسة طويلة للمسح)', style: TextStyle(color: p.muted, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final r in widget.storage.routers)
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
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _host,
                  keyboardType: TextInputType.url,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(labelText: 'عنوان الراوتر', prefixIcon: Icon(Icons.lan_rounded)),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _user,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(labelText: 'اسم المستخدم', prefixIcon: Icon(Icons.person_rounded)),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pass,
                  obscureText: !_showPass,
                  textDirection: TextDirection.ltr,
                  onSubmitted: (_) => _login(),
                  decoration: InputDecoration(
                    labelText: 'باسورد الراوتر',
                    prefixIcon: const Icon(Icons.lock_rounded),
                    suffixIcon: IconButton(
                      tooltip: _showPass ? 'إخفاء' : 'إظهار',
                      icon: Icon(_showPass ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                      onPressed: () => setState(() => _showPass = !_showPass),
                    ),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _remember,
                  onChanged: (v) => setState(() => _remember = v),
                  title: const Text('افتكر الباسورد', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('بيتحفظ مشفّر على الجهاز ده بس', style: TextStyle(color: p.muted, fontSize: 12.5)),
                ),
                if (_error != null) ErrorBox(_error!),
                const SizedBox(height: 12),
                PrimaryButton(label: 'دخول', icon: Icons.login_rounded, busy: _busy, onPressed: () => _login()),
                const SizedBox(height: 8),
                Center(
                  child: TextButton.icon(
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DiagnosticsScreen())),
                    icon: Icon(Icons.bug_report_outlined, size: 18, color: p.muted),
                    label: Text('سجل التشخيص', style: TextStyle(color: p.muted)),
                  ),
                ),
                Text(
                  'مدعوم: ZLT S50 (اتصالات). الراوتر بيقفل الدخول بعد 3 محاولات غلط، '
                  'وبيسمح بجلسة واحدة بس، فاقفل صفحة الراوتر من أي متصفح قبل ما تدخل.',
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
