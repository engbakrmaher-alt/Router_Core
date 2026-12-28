import 'router/router_adapter.dart';
import 'storage.dart';

/// Runs router calls and logs in again once, with the saved password,
/// when the router says the session ended. A refused login is never retried,
/// because the router counts it against its 3-attempt limit.
class SessionGuard {
  final RouterAdapter router;
  final AppStorage storage;

  SessionGuard(this.router, this.storage);

  Future<T> run<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on RouterException catch (e) {
      if (e.kind != RouterErrorKind.notAuthorized) rethrow;
      final pass = await storage.readPassword();
      if (pass == null || pass.isEmpty) rethrow;
      await router.login(storage.username, pass);
      return await action();
    }
  }
}
