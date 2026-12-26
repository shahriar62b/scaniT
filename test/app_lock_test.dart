import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localscan/services/app_lock.dart';

class FakeAuthenticator extends DeviceAuthenticator {
  AuthResult result = AuthResult.success;
  int asked = 0;

  @override
  Future<AuthResult> authenticate(String reason) async {
    asked++;
    return result;
  }
}

void main() {
  late Directory temp;
  late File flag;
  late FakeAuthenticator auth;
  late DateTime now;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    temp = await Directory.systemTemp.createTemp('lock_test');
    flag = File('${temp.path}/app_lock');
    auth = FakeAuthenticator();
    now = DateTime(2026);
  });
  tearDown(() => temp.delete(recursive: true));

  AppLock create() => AppLock(flag, authenticator: auth, now: () => now);

  void leaveFor(AppLock lock, Duration time) {
    lock.didChangeAppLifecycleState(AppLifecycleState.hidden);
    lock.didChangeAppLifecycleState(AppLifecycleState.paused);
    now = now.add(time);
    lock.didChangeAppLifecycleState(AppLifecycleState.hidden);
    lock.didChangeAppLifecycleState(AppLifecycleState.resumed);
  }

  test('is off at first and never locks', () {
    final lock = create();
    leaveFor(lock, const Duration(days: 1));
    expect((lock.enabled, lock.locked), (false, false));
  });

  test('stays on after a restart, and starts locked', () async {
    expect(await create().setEnabled(true), AuthResult.success);
    final lock = create();
    expect((lock.enabled, lock.locked), (true, true));

    auth.result = AuthResult.failed;
    await lock.unlock();
    expect(lock.locked, isTrue);
    auth.result = AuthResult.success;
    await lock.unlock();
    expect(lock.locked, isFalse);
  });

  test('changing the setting needs the owner', () async {
    final lock = create();
    auth.result = AuthResult.failed;
    await lock.setEnabled(true);
    expect((lock.enabled, flag.existsSync()), (false, false));
    auth.result = AuthResult.success;
    await lock.setEnabled(true);
    auth.result = AuthResult.failed;
    await lock.setEnabled(false);
    expect((lock.enabled, flag.existsSync()), (true, true));
  });

  test('cannot be turned on without a screen lock', () async {
    auth.result = AuthResult.notSetUp;
    final lock = create();
    expect(await lock.setEnabled(true), AuthResult.notSetUp);
    expect(lock.enabled, isFalse);
  });

  test('locks after a minute away, not after a short trip', () async {
    final lock = create();
    await lock.setEnabled(true);
    leaveFor(lock, const Duration(seconds: 59));
    expect(lock.locked, isFalse);
    leaveFor(lock, const Duration(seconds: 60));
    expect(lock.locked, isTrue);
    await lock.unlock();
    leaveFor(lock, const Duration(hours: -1));
    expect(lock.locked, isTrue, reason: 'the clock was turned back');
  });

  test('two requests at once ask only once', () async {
    await create().setEnabled(true);
    final lock = create();
    auth.asked = 0;
    await Future.wait([lock.unlock(), lock.unlock()]);
    expect(auth.asked, 1);
  });
}
