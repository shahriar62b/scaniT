import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';

/// Covers the whole app while it is locked. The screens underneath are kept,
/// so unfinished work is still there after unlocking.
class LockGate extends ConsumerWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider);
    return ListenableBuilder(
      listenable: lock,
      builder: (_, _) => Stack(children: [
        // Not painted, focused or read out while locked.
        Offstage(
          offstage: lock.locked,
          child: ExcludeFocus(excluding: lock.locked, child: child),
        ),
        if (lock.locked) const Positioned.fill(child: _LockScreen()),
      ]),
    );
  }
}

class _LockScreen extends ConsumerStatefulWidget {
  const _LockScreen();

  @override
  ConsumerState<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<_LockScreen> {
  @override
  void initState() {
    super.initState();
    // Ask straight away; the button is for trying again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(appLockProvider).unlock());
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.lock_outline,
                size: 64, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text('LocalScan is locked',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 24),
            FilledButton(
                onPressed: () => ref.read(appLockProvider).unlock(),
                child: const Text('Unlock')),
          ]),
        ),
      );
}
