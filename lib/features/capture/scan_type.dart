import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';

enum ScanType {
  single(Icons.description_outlined, 'Single page', 'One photo, one page'),
  book(Icons.menu_book_outlined, 'Book or several pages',
      'Keep adding pages. They are combined into one document'),
  idCard(Icons.badge_outlined, 'ID card',
      'NID, driving licence and so on. Front and back on one page');

  const ScanType(this.icon, this.title, this.description);
  final IconData icon;
  final String title;
  final String description;

  DocumentLayout get layout =>
      this == idCard ? DocumentLayout.idCard : DocumentLayout.pages;
}

/// Asks what is being scanned. Returns null if the user backs out.
Future<ScanType?> askScanType(BuildContext context) =>
    showModalBottomSheet<ScanType>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text('What are you scanning?',
                    style: Theme.of(context).textTheme.titleLarge),
              ),
              for (final type in ScanType.values)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: Icon(type.icon),
                  title: Text(type.title),
                  subtitle: Text(type.description),
                  onTap: () => Navigator.pop(context, type),
                ),
            ],
          ),
        ),
      ),
    );
