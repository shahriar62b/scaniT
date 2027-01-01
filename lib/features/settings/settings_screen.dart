import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/dialogs.dart';
import '../../app/providers.dart';
import '../../app/shortcuts.dart';
import '../../services/app_lock.dart';
import '../../services/storage_manager.dart';
import '../../services/updater.dart';
import '../update/update_banner.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final AppLock _lock = ref.read(appLockProvider);
  late final Updater _updater = ref.read(updaterProvider);
  late final StorageManager _storage = ref.read(storageManagerProvider);
  StorageUse? _use;

  @override
  void initState() {
    super.initState();
    unawaited(_measure());
  }

  Future<void> _measure() async {
    final use = await _storage.measure();
    if (mounted) setState(() => _use = use);
  }

  Future<void> _freeUpSpace() async {
    final before = _use?.temporary ?? 0;
    await _storage.cleanNow();
    await _measure();
    if (!mounted) return;
    final freed = before - (_use?.temporary ?? 0);
    showMessage(
        context,
        freed > 0
            ? '${describeSize(freed)} freed. Your scans are untouched.'
            : 'Nothing to clean up');
  }

  Future<void> _toggleLock() async {
    final result = await _lock.setEnabled(!_lock.enabled);
    if (!mounted) return;
    showMessage(
        context,
        switch (result) {
          AuthResult.success => _lock.enabled
              ? 'App lock is on. scaniT locks after a minute away.'
              : 'App lock is off',
          AuthResult.notSetUp =>
            "Set up a screen lock or fingerprint in your device's settings "
                'first',
          AuthResult.failed => 'Not confirmed, so nothing was changed',
        });
  }

  Future<void> _checkForUpdates() async {
    final result = await runWithProgress(context, 'Checking for updates',
        (_) async => (release: await _updater.check()));
    if (result == null || !mounted) return;
    if (result.release case final release?) {
      await offerUpdate(context, _updater, release);
    } else {
      showMessage(context, 'You have the latest version');
    }
  }

  void _showAbout() => showAboutDialog(
        context: context,
        applicationName: 'scaniT',
        applicationVersion: 'Version ${_updater.currentVersion}',
        applicationIcon: Image.asset('assets/logo.png', width: 56),
        applicationLegalese: 'Free and open source under the MIT License\n'
            'github.com/shahriar62b/scaniT',
      );

  @override
  Widget build(BuildContext context) => ScreenShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.maybePop(context),
        },
        child: Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListenableBuilder(
            listenable: Listenable.merge([_lock, _updater, _storage]),
            builder: (context, _) => Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: _items(),
                ),
              ),
            ),
          ),
        ),
      );

  List<Widget> _items() {
    final use = _use;
    return [
      if (AppLock.available) ...[
        const _Heading('Security'),
        SwitchListTile(
            secondary: const Icon(Icons.lock_outline),
            title: const Text('App lock'),
            subtitle: const Text('Ask for your fingerprint, face or PIN'),
            value: _lock.enabled,
            onChanged: (_) => _toggleLock()),
      ],
      const _Heading('Storage'),
      ListTile(
          leading: const Icon(Icons.folder_outlined),
          title: const Text('Your scans'),
          trailing: Text(use == null ? '…' : describeSize(use.scans))),
      ListTile(
          leading: const Icon(Icons.cleaning_services_outlined),
          title: const Text('Temporary files'),
          subtitle: Text(use == null ? '…' : describeSize(use.temporary)),
          trailing: TextButton(
              onPressed: use == null || use.temporary == 0 ? null : _freeUpSpace,
              child: const Text('Free up space'))),
      SwitchListTile(
          secondary: const Icon(Icons.autorenew),
          title: const Text('Clean up automatically'),
          subtitle: const Text(
              'Removes temporary files after a day. Never your scans.'),
          value: _storage.automatic,
          onChanged: (value) async {
            await _storage.setAutomatic(value);
            await _measure();
          }),
      SwitchListTile(
          secondary: const Icon(Icons.compress),
          title: const Text('Store new photos smaller'),
          subtitle: const Text(
              'Saves space, but very small print may be less sharp'),
          value: _storage.compactOriginals,
          onChanged: _storage.setCompactOriginals),
      if (Updater.supported) ...[
        const _Heading('Updates'),
        SwitchListTile(
            secondary: const Icon(Icons.update),
            title: const Text('Check for updates daily'),
            value: _updater.automatic,
            onChanged: _updater.setAutomatic),
        ListTile(
            leading: const Icon(Icons.system_update_alt),
            title: const Text('Check for updates now'),
            onTap: _checkForUpdates),
      ],
      const _Heading('About'),
      ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('About scaniT'),
          subtitle: Text('Version ${_updater.currentVersion}'),
          onTap: _showAbout),
    ];
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      child: Text(text,
          style: theme.textTheme.titleSmall
              ?.copyWith(color: theme.colorScheme.primary)),
    );
  }
}
