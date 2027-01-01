import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localscan/app/app.dart';
import 'package:localscan/app/providers.dart';
import 'package:localscan/data/database.dart';
import 'package:localscan/data/document_repository.dart';
import 'package:localscan/data/models.dart';
import 'package:localscan/features/editor/corner_editor.dart';
import 'package:localscan/services/app_lock.dart';
import 'package:localscan/services/storage_manager.dart';
import 'package:localscan/services/updater.dart';
import 'package:material_ui/material_ui.dart';

import 'app_lock_test.dart' show FakeAuthenticator;

class _FakeUpdater extends Fake with ChangeNotifier implements Updater {
  @override
  Release? available;
  @override
  bool get automatic => true;
  @override
  String get currentVersion => '1.0.0';
  @override
  Future<void> skip(Release release) async {
    available = null;
    notifyListeners();
  }
}

class _FakeStorage extends StorageManager {
  _FakeStorage()
      : super(root: Directory('none'), settings: File('none/settings.json'));
  int temporary = 12400000;
  @override
  Future<StorageUse> measure() async =>
      (scans: 85000000, temporary: temporary);
  @override
  Future<void> cleanNow() async => temporary = 0;
}

class _FakeRepository extends Fake implements DocumentRepository {}

DocumentSummary _summary(String name, int pages) {
  final time = DateTime(2026, 1, 2);
  return DocumentSummary(
      ScanDocument(id: name, name: name, createdAt: time, updatedAt: time, layout: 'pages'),
      pages,
      null);
}

Future<void> _pumpLibrary(WidgetTester tester, List<DocumentSummary> items,
    {AppLock? lock, Updater? updater, StorageManager? space}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(_FakeRepository()),
      appLockProvider
          .overrideWithValue(lock ?? AppLock(File('no_such_folder/app_lock'))),
      updaterProvider.overrideWithValue(updater ?? _FakeUpdater()),
      storageManagerProvider.overrideWithValue(space ?? _FakeStorage()),
      libraryProvider.overrideWith((ref) => Stream.value(items)),
    ],
    child: const ScanitApp(),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an empty library explains how to start', (tester) async {
    await _pumpLibrary(tester, []);
    expect(find.text('No documents yet'), findsOneWidget);
  });

  testWidgets('importing first asks what it is', (tester) async {
    await _pumpLibrary(tester, []);
    await tester.tap(find.byTooltip('Import images'));
    await tester.pumpAndSettle();
    expect(find.text('Single page'), findsOneWidget);
    expect(find.text('Book or several pages'), findsOneWidget);
    expect(find.text('ID card'), findsOneWidget);
  });

  testWidgets('a locked app shows nothing until unlocked', (tester) async {
    final temp = Directory.systemTemp.createTempSync('gate_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    final auth = FakeAuthenticator()..result = AuthResult.failed;
    final lock = AppLock(
        File('${temp.path}/app_lock')..createSync(), authenticator: auth);
    await _pumpLibrary(tester, [_summary('My NID', 2)], lock: lock);
    expect(auth.asked, 1, reason: 'asks without a tap');
    expect(find.text('scaniT is locked'), findsOneWidget);
    expect(find.text('My NID'), findsNothing);
    expect(await lock.didPopRoute(), isTrue);

    auth.result = AuthResult.success;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('scaniT is locked'), findsNothing);
    expect(find.text('My NID'), findsOneWidget);
    expect(await lock.didPopRoute(), isFalse);
  });

  testWidgets('an update is offered quietly, with its changelog',
      (tester) async {
    final updater = _FakeUpdater()
      ..available = Release(
          version: '1.1.0',
          notes: '- Faster scans',
          fileName: 'x',
          url: Uri(),
          size: 1,
          sha256: '');
    await _pumpLibrary(tester, [_summary('Passport', 1)], updater: updater);
    expect(find.text('Passport'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('scaniT 1.1.0 is available'));
    await tester.pumpAndSettle();
    expect(find.text('•  Faster scans'), findsOneWidget);
    expect(find.text('Update'), findsOneWidget);
    await tester.tap(find.text('Skip this version'));
    await tester.pumpAndSettle();
    expect(find.text('scaniT 1.1.0 is available'), findsNothing);
  });

  testWidgets('settings show and free up storage', (tester) async {
    await _pumpLibrary(tester, []);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('App lock'), findsOneWidget);
    expect(find.text('85.0 MB'), findsOneWidget);
    expect(find.text('12.4 MB'), findsOneWidget);
    await tester.tap(find.text('Free up space'));
    await tester.pumpAndSettle();
    expect(find.text('12.4 MB freed. Your scans are untouched.'), findsOneWidget);
    expect(find.text('0 MB'), findsOneWidget);
    expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Free up space'))
            .onPressed,
        isNull);
  });

  testWidgets('search filters by name', (tester) async {
    await _pumpLibrary(
        tester, [_summary('Rent receipt', 1), _summary('Passport', 3)]);
    expect(find.textContaining('1 page ·'), findsOneWidget);
    expect(find.textContaining('3 pages ·'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'RENT');
    await tester.pumpAndSettle();
    expect(find.text('Rent receipt'), findsOneWidget);
    expect(find.text('Passport'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
  });

  testWidgets('dragging a handle moves its corner, within limits',
      (tester) async {
    final image = (await tester.runAsync(() {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.white, BlendMode.src);
      return recorder.endRecording().toImage(100, 100);
    }))!;
    addTearDown(image.dispose);
    var corners = Corners.full;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox.square(
          dimension: 456, // 400 for the photo and 28 of padding on each side
          child: StatefulBuilder(
            builder: (_, setState) => CornerEditor(
                image: image,
                corners: corners,
                onChanged: (c) => setState(() => corners = c)),
          ),
        ),
      ),
    ));
    final origin =
        tester.getTopLeft(find.byType(CornerEditor)) + const Offset(28, 28);

    // Grabbing slightly off the handle must not make it jump.
    final gesture = await tester.startGesture(origin + const Offset(10, 10));
    await gesture.moveBy(const Offset(40, 80));
    await tester.pump();
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(corners.points[0].x, closeTo(0.2, 0.001));
    expect(corners.points[0].y, closeTo(0.2, 0.001));

    // Past the opposite corner would turn the shape inside out.
    await gesture.moveBy(const Offset(400, 400));
    await gesture.up();
    await tester.pump();
    expect(corners.isValid, isTrue);
    expect(corners.points[0].x, closeTo(0.2, 0.001));
  });
}
