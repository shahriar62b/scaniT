import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';

enum AuthResult { success, failed, notSetUp }

/// Asks the device to confirm its owner: fingerprint, face, or the device's
/// own PIN, pattern or password. LocalScan never sees or stores any of them.
class DeviceAuthenticator {
  const DeviceAuthenticator();

  Future<AuthResult> authenticate(String reason) async {
    final auth = LocalAuthentication();
    try {
      if (!await auth.isDeviceSupported()) return AuthResult.notSetUp;
      return await auth.authenticate(
              localizedReason: reason, persistAcrossBackgrounding: true)
          ? AuthResult.success
          : AuthResult.failed;
    } on LocalAuthException catch (e) {
      return e.code == LocalAuthExceptionCode.noCredentialsSet
          ? AuthResult.notSetUp
          : AuthResult.failed;
    } on PlatformException {
      return AuthResult.failed;
    } on MissingPluginException {
      return AuthResult.notSetUp;
    }
  }
}

/// The optional app lock. The setting is the existence of [_flag], so it can
/// be read before the first frame and a locked library is never shown.
class AppLock extends ChangeNotifier with WidgetsBindingObserver {
  AppLock(this._flag,
      {this.authenticator = const DeviceAuthenticator(),
      DateTime Function()? now})
      : _now = now ?? DateTime.now {
    _enabled = _flag.existsSync();
    _locked = _enabled;
    unawaited(_hideFromRecents());
  }

  /// Time away before the app locks. Long enough to pick a photo or share a
  /// file, which also put LocalScan in the background.
  static const grace = Duration(seconds: 60);

  final File _flag;
  final DeviceAuthenticator authenticator;
  final DateTime Function() _now;
  late bool _enabled;
  late bool _locked;
  bool _busy = false;
  DateTime? _leftAt;

  bool get enabled => _enabled;
  bool get locked => _locked;

  /// Whether this platform has a device lock LocalScan can use.
  static bool get available => !Platform.isLinux;

  Future<void> unlock() async {
    if (!_locked || _busy) return;
    _busy = true;
    try {
      final result = await authenticator.authenticate('Unlock your documents');
      // Removing a device's screen lock takes that same lock, so whoever did
      // it was the owner. Without this they could never open the app again.
      if (result != AuthResult.failed) {
        _locked = false;
        _leftAt = null;
        notifyListeners();
      }
    } finally {
      _busy = false;
    }
  }

  /// Turns the lock on or off after the owner confirms.
  Future<AuthResult> setEnabled(bool value) async {
    if (_busy) return AuthResult.failed;
    _busy = true;
    try {
      final result = await authenticator.authenticate(
          value ? 'Turn on the app lock' : 'Turn off the app lock');
      final allowed = result == AuthResult.success ||
          (!value && result == AuthResult.notSetUp);
      if (!allowed) return result;
      if (value) {
        await _flag.create(recursive: true);
      } else if (await _flag.exists()) {
        await _flag.delete();
      }
      _enabled = value;
      await _hideFromRecents();
      notifyListeners();
      return AuthResult.success;
    } finally {
      _busy = false;
    }
  }

  /// Keeps documents out of Android's recent-apps pictures.
  Future<void> _hideFromRecents() async {
    if (!Platform.isAndroid) return;
    try {
      await const MethodChannel('localscan/privacy')
          .invokeMethod<void>('hideFromRecents', _enabled);
    } on PlatformException {
      // Only the preview picture is affected; the lock itself still works.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _leftAt ??= _now();
      case AppLifecycleState.resumed:
        final leftAt = _leftAt;
        _leftAt = null;
        if (!_enabled || _locked || leftAt == null) return;
        final away = _now().difference(leftAt);
        // Negative means the clock was turned back.
        if (away >= grace || away.isNegative) {
          _locked = true;
          notifyListeners();
        }
      default:
        break;
    }
  }

  // While locked, "back" must not act on the screens underneath.
  @override
  Future<bool> didPopRoute() async => _locked;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) => _locked;
}
