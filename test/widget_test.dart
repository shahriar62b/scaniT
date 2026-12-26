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
import 'package:material_ui/material_ui.dart';

import 'app_lock_test.dart' show FakeAuthenticator;

class _FakeRepository extends Fake implements DocumentRepository {}

DocumentSummary _summary(String name, int pages) {
  final time = DateTime(2026, 1, 2);
  return DocumentSummary(
      ScanDocument(id: name, name: name, createdAt: time, updatedAt: time, layout: 'pages'),
      pages,
      null);
}

Future<void> _pumpLibrary(WidgetTester tester, List<DocumentSummary> items,
    {AppLock? lock}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(_FakeRepository()),
      appLockProvider
          .overrideWithValue(lock ?? AppLock(File('no_such_folder/app_lock'))),
      libraryProvider.overrideWith((ref) => Stream.value(items)),
    ],
    child: const LocalScanApp(),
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
    expect(find.text('LocalScan is locked'), findsOneWidget);
    expect(find.text('My NID'), findsNothing);
    expect(await lock.didPopRoute(), isTrue);

    auth.result = AuthResult.success;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('LocalScan is locked'), findsNothing);
    expect(find.text('My NID'), findsOneWidget);
    expect(await lock.didPopRoute(), isFalse);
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
