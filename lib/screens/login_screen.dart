import 'package:flutter/material.dart';

import '../main.dart';
import '../router/router_adapter.dart';
import '../router/zlt_adapter.dart';
import '../storage.dart';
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
      // A saved password that the router refused should not be retried automatically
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
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 32),
            const Icon(Icons.router_rounded, size: 64, color: AppColors.accent),
            const SizedBox(height: 16),
            Text('راوتري',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text('شوف مين متصل، واقطع النت عن أي جهاز',
                textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
            const SizedBox(height: 32),
            TextField(
              controller: _host,
              keyboardType: TextInputType.url,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'عنوان الراوتر',
                prefixIcon: Icon(Icons.lan_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _user,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'اسم المستخدم',
                prefixIcon: Icon(Icons.person_outline),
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
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(_showPass ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _showPass = !_showPass),
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _remember,
              onChanged: (v) => setState(() => _remember = v),
              title: const Text('افتكر الباسورد على الموبايل ده'),
              subtitle: const Text('بيتحفظ مشفّر', style: TextStyle(color: AppColors.muted)),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(children: [
                  const Icon(Icons.error_outline, color: AppColors.danger),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_error!)),
                ]),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              height: 54,
              child: FilledButton(
                onPressed: _busy ? null : () => _login(),
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : const Text('دخول', style: TextStyle(fontSize: 18)),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'مدعوم حالياً: ZLT S50 (اتصالات). الراوتر بيقفل الدخول بعد 3 محاولات غلط، '
              'وبيسمح بجلسة واحدة بس، فاقفل صفحة الراوتر من المتصفح قبل ما تدخل من هنا.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
