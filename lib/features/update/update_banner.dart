import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/dialogs.dart';
import '../../app/providers.dart';
import '../../services/updater.dart';

/// A quiet strip above the library while a new version is waiting.
class UpdateBanner extends ConsumerWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updater = ref.watch(updaterProvider);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final release = updater.available;
        if (release == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Material(
            color: colors.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              dense: true,
              textColor: colors.onSecondaryContainer,
              iconColor: colors.onSecondaryContainer,
              leading: const Icon(Icons.system_update_alt),
              title: Text('scaniT ${release.version} is available'),
              subtitle: const Text("Tap to see what's new"),
              onTap: () => offerUpdate(context, updater, release),
            ),
          ),
        );
      },
    );
  }
}

/// Shows the changelog and installs the update if the user wants it.
Future<void> offerUpdate(
    BuildContext context, Updater updater, Release release) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text("What's new in ${release.version}"),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(child: Text(plainNotes(release.notes))),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, 'skip'),
            child: const Text('Skip this version')),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Later')),
        FilledButton(
            onPressed: () => Navigator.pop(context, 'update'),
            child: const Text('Update')),
      ],
    ),
  );
  if (choice == 'skip') await updater.skip(release);
  if (choice != 'update' || !context.mounted) return;
  await runWithProgress(context, 'Downloading update', (progress) async {
    final file = await updater.download(
        release, (part) => progress((part * 100).floor(), 100));
    await updater.install(file);
  }, percent: true);
}

/// Release notes are Markdown; show them as tidy plain text.
String plainNotes(String markdown) {
  final text = markdown
      .replaceAll('\r', '')
      .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '')
      .replaceAll(RegExp(r'^#+ *', multiLine: true), '')
      .replaceAll(RegExp(r'^[-*] +', multiLine: true), '•  ')
      .replaceAllMapped(
          RegExp(r'\[([^\]]+)\]\([^)]*\)'), (match) => match[1]!)
      .replaceAll(RegExp(r'\*\*|`'), '')
      .trim();
  return text.isEmpty ? 'Improvements and fixes.' : text;
}
