import 'package:flutter/material.dart';

import '../router/router_adapter.dart';
import '../router/zlt_adapter.dart';
import '../storage.dart';
import '../ui.dart';
import 'diagnostics_screen.dart';
import 'home_screen.dart';

class LoginScreen extends StatefulWidget {
  final AppStorage storage;
  const LoginScreen({super.key, required this.storage});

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
    _tryAutoLogin();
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
      if (_remember) {
        await widget.storage.writePassword(pass);
      } else {
        await widget.storage.deletePassword();
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => HomeScreen(router: router, storage: widget.storage),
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
    return Scaffold(
      body: LuxBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
            children: [
              const SizedBox(height: 28),
              const Center(child: RouterCoreLogo(size: 118)),
              const SizedBox(height: 14),
              const GoldText(
                'Router Core',
                align: TextAlign.center,
                style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 0.5),
              ),
              const SizedBox(height: 6),
              const Text(
                'تحكم كامل في شبكتك: مين متصل، ومين يفضل',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted, fontSize: 14.5),
              ),
              const SizedBox(height: 34),
              TextField(
                controller: _host,
                keyboardType: TextInputType.url,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'عنوان الراوتر',
                  prefixIcon: Icon(Icons.lan_rounded),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _user,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'اسم المستخدم',
                  prefixIcon: Icon(Icons.person_rounded),
                ),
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
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _remember,
                onChanged: (v) => setState(() => _remember = v),
                title: const Text('افتكر الباسورد', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('بيتحفظ مشفّر على الموبايل ده بس',
                    style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                GlassCard(
                  margin: EdgeInsets.zero,
                  borderColor: AppColors.danger.withValues(alpha: 0.45),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.error_outline_rounded, color: AppColors.danger),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_error!, style: const TextStyle(height: 1.5))),
                  ]),
                ),
              ],
              const SizedBox(height: 20),
              GoldButton(
                label: 'دخول',
                icon: Icons.login_rounded,
                busy: _busy,
                onPressed: () => _login(),
              ),
              const SizedBox(height: 12),
              Center(
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const DiagnosticsScreen())),
                  icon: const Icon(Icons.bug_report_outlined, size: 18, color: AppColors.muted),
                  label: const Text('سجل التشخيص', style: TextStyle(color: AppColors.muted)),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'مدعوم: ZLT S50 (اتصالات). الراوتر بيقفل الدخول بعد 3 محاولات غلط، '
                'وبيسمح بجلسة واحدة بس، فاقفل صفحة الراوتر من أي متصفح قبل ما تدخل.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted.withValues(alpha: 0.8), fontSize: 11.5, height: 1.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
