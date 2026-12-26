import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

part 'database.g.dart';

@DataClassName('ScanDocument')
class Documents extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  /// A [DocumentLayout] name. Added in schema version 2.
  TextColumn get layout => text().withDefault(const Constant('pages'))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ScanPage')
class Pages extends Table {
  TextColumn get id => text()();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();

  /// File name inside the document's `originals` folder.
  TextColumn get originalFile => text()();

  /// File name inside the document's `processed` folder.
  TextColumn get processedFile => text()();
  TextColumn get corners => text()();
  TextColumn get filter => text()();

  /// Clockwise quarter turns, 0 to 3.
  IntColumn get rotation => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// A library entry: the document plus what its tile shows.
class DocumentSummary {
  const DocumentSummary(this.document, this.pageCount, this.coverFile);
  final ScanDocument document;
  final int pageCount;
  final String? coverFile;
}

@DriftDatabase(tables: [Documents, Pages])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  factory AppDatabase.open(File file) =>
      AppDatabase(NativeDatabase.createInBackground(file));

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onUpgrade: (m, from, to) async {
          if (from < 2) await m.addColumn(documents, documents.layout);
        },
        beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
      );

  Stream<List<DocumentSummary>> watchLibrary() => customSelect(
        'SELECT d.*, '
        '(SELECT COUNT(*) FROM pages p WHERE p.document_id = d.id) AS page_count, '
        '(SELECT p.processed_file FROM pages p WHERE p.document_id = d.id '
        'ORDER BY p.position LIMIT 1) AS cover '
        'FROM documents d ORDER BY d.updated_at DESC, d.created_at DESC',
        readsFrom: {documents, pages},
      ).watch().map((rows) => [
            for (final row in rows)
              DocumentSummary(
                documents.map(row.data),
                row.read<int>('page_count'),
                row.readNullable<String>('cover'),
              ),
          ]);

  Stream<ScanDocument?> watchDocument(String id) =>
      (select(documents)..where((d) => d.id.equals(id))).watchSingleOrNull();

  SimpleSelectStatement<$PagesTable, ScanPage> _pagesOf(String documentId) =>
      select(pages)
        ..where((p) => p.documentId.equals(documentId))
        ..orderBy([(p) => OrderingTerm.asc(p.position)]);

  Stream<List<ScanPage>> watchPages(String documentId) =>
      _pagesOf(documentId).watch();

  Future<List<ScanPage>> getPages(String documentId) =>
      _pagesOf(documentId).get();

  Future<ScanPage> getPage(String id) =>
      (select(pages)..where((p) => p.id.equals(id))).getSingle();

  Future<void> touch(String documentId) =>
      (update(documents)..where((d) => d.id.equals(documentId)))
          .write(DocumentsCompanion(updatedAt: Value(DateTime.now())));

  Future<void> setPageOrder(String documentId, List<String> pageIds) =>
      transaction(() async {
        for (final (i, id) in pageIds.indexed) {
          await (update(pages)..where((p) => p.id.equals(id)))
              .write(PagesCompanion(position: Value(i)));
        }
        await touch(documentId);
      });
}
