import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Ctrl+[key], or Cmd+[key] on Apple platforms.
SingleActivator primaryKey(LogicalKeyboardKey key) {
  final apple = defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS;
  return SingleActivator(key, control: !apple, meta: apple);
}

/// Keyboard shortcuts for a screen. Takes the focus so they work at once.
class ScreenShortcuts extends StatelessWidget {
  const ScreenShortcuts(
      {super.key, required this.bindings, required this.child});
  final Map<ShortcutActivator, VoidCallback> bindings;
  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: bindings,
        child: Focus(autofocus: true, child: child),
      );
}
