import 'package:material_ui/material_ui.dart';

void showMessage(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

/// Runs [task] behind a progress dialog. Returns null after showing the error
/// if it fails.
Future<T?> runWithProgress<T>(
  BuildContext context,
  String label,
  Future<T> Function(void Function(int done, int total) onProgress) task, {
  bool percent = false,
}) async {
  final text = ValueNotifier(label);
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 24),
          Expanded(
            child: ValueListenableBuilder(
                valueListenable: text, builder: (_, value, _) => Text(value)),
          ),
        ]),
      ),
    ),
  );
  navigator.push(route);
  try {
    return await task((done, total) {
      if (percent) {
        text.value = '$label (${done * 100 ~/ total}%)';
      } else if (total > 1) {
        text.value = '$label (${done + 1} of $total)';
      }
    });
  } catch (error, stack) {
    debugPrint('$label failed: $error\n$stack');
    if (context.mounted) showMessage(context, 'Something went wrong: $error');
    return null;
  } finally {
    if (route.isActive) navigator.removeRoute(route);
  }
}

Future<bool> confirm(BuildContext context,
    {required String title,
    required String message,
    required String action,
    String cancel = 'Cancel'}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(cancel)),
        FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action)),
      ],
    ),
  );
  return result ?? false;
}

Future<String?> askForName(BuildContext context, String current) =>
    showDialog<String>(
        context: context, builder: (_) => _NameDialog(current));

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.current);
  final String current;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.current)
    ..selection =
        TextSelection(baseOffset: 0, extentOffset: widget.current.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Rename document'),
        content: TextField(
          controller: _controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(onPressed: _submit, child: const Text('Rename')),
        ],
      );
}
