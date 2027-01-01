import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localscan/features/update/update_banner.dart';
import 'package:localscan/services/updater.dart';

void main() {
  late Directory temp;
  late HttpServer server;
  late int port;
  late Map<String, dynamic> release;
  late List<int> installer, served;
  late DateTime now;
  var requests = 0, status = 200;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('updater_test');
    installer = served = List.generate(300000, (i) => i % 251);
    now = DateTime(2026);
    requests = 0;
    status = 200;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    port = server.port;
    server.listen((request) async {
      if (request.uri.path == '/latest') {
        requests++;
        request.response
          ..statusCode = status
          ..write(jsonEncode(release));
      } else {
        request.response.add(served);
      }
      await request.response.close();
    });
    release = {
      'tag_name': 'v1.2.0',
      'body': 'notes',
      'assets': [
        {'name': 'other.zip', 'state': 'uploaded', 'size': 1},
        {
          'name': 'scaniT-1.2.0-android.apk',
          'state': 'uploaded',
          'size': installer.length,
          'digest': 'sha256:${sha256.convert(installer)}',
          'browser_download_url': 'http://127.0.0.1:$port/file',
        },
      ],
    };
  });
  tearDown(() async {
    await server.close(force: true);
    await temp.delete(recursive: true);
  });

  Updater create(
          [String version = '1.1.0',
          List<String> suffixes = const ['-android.apk']]) =>
      Updater(
      currentVersion: version,
      settings: File('${temp.path}/updates.json'),
      downloads: Directory('${temp.path}/downloads'),
      api: Uri.parse('http://127.0.0.1:$port/latest'),
      suffixes: suffixes,
      now: () => now);

  test('compares versions by number', () {
    expect(isNewer('1.10.0', '1.9.9'), isTrue);
    expect(isNewer('2.0', '1.9.9'), isTrue);
    expect(isNewer('1.2.0', '1.2.0+5'), isFalse);
    expect(isNewer('1.1.9', '1.2.0'), isFalse);
  });

  test('offers a newer version only', () async {
    expect((await create().check())!.version, '1.2.0');
    expect(await create('1.2.0').check(), isNull);
    expect(await create('1.3.0').check(), isNull);
  });

  test('prefers the small file for the processor, if there is one', () async {
    const names = ['-android-arm64.apk', '-android.apk'];
    expect((await create('1.1.0', names).check())!.fileName,
        'scaniT-1.2.0-android.apk');
    final assets = release['assets'] as List;
    for (final kind in ['arm32', 'arm64']) {
      assets.add(<String, Object>{
        ...assets[1] as Map<String, Object>,
        'name': 'scaniT-1.2.0-android-$kind.apk',
      });
    }
    expect((await create('1.1.0', names).check())!.fileName,
        'scaniT-1.2.0-android-arm64.apk');
    // What version 1.0.1 looks for.
    expect((await create().check())!.fileName, 'scaniT-1.2.0-android.apk');
  });

  test('nothing published, or an unfinished upload, is not an error', () async {
    status = 404;
    expect(await create().check(), isNull);
    status = 200;
    (release['assets'] as List)[1]['state'] = 'new';
    expect(await create().check(), isNull);
  });

  test('checks by itself once a day, also after a restart', () async {
    await create().checkInBackground();
    await create().checkInBackground();
    expect(requests, 1);
    now = now.add(const Duration(days: 1));
    final updater = create();
    await updater.checkInBackground();
    expect(requests, 2);
    expect(updater.available!.version, '1.2.0');
  });

  test('does not contact GitHub by itself when turned off', () async {
    await create().setAutomatic(false);
    final updater = create();
    await updater.checkInBackground();
    expect((updater.automatic, requests), (false, 0));
  });

  test('a skipped version stays quiet until a newer one', () async {
    final first = create();
    await first.skip((await first.check())!);
    now = now.add(const Duration(days: 1));
    final second = create();
    await second.checkInBackground();
    expect(second.available, isNull);
    release['tag_name'] = 'v1.3.0';
    now = now.add(const Duration(days: 1));
    final third = create();
    await third.checkInBackground();
    expect(third.available!.version, '1.3.0');
  });

  test('the quiet check hides problems; an asked-for one reports them',
      () async {
    status = 500;
    await create().checkInBackground();
    await expectLater(create().check(), throwsA(isA<UpdateException>()));
    await server.close(force: true);
    await create().checkInBackground();
    await expectLater(create().check(), throwsA(isA<UpdateException>()));
  });

  test('downloads and verifies the file', () async {
    final updater = create();
    var last = 0.0;
    final file =
        await updater.download((await updater.check())!, (f) => last = f);
    expect(await file.readAsBytes(), installer);
    expect(last, 1);
  });

  test('refuses changed, short and oversized downloads', () async {
    final updater = create();
    final found = (await updater.check())!;
    for (final bad in [
      [...installer]..[5] = 99,
      installer.sublist(0, 1000),
      [...installer, 1],
    ]) {
      served = bad;
      await expectLater(updater.download(found, (_) {}),
          throwsA(isA<UpdateException>()));
      expect(Directory('${temp.path}/downloads').listSync(), isEmpty);
    }
  });

  test('changelogs read well as plain text', () {
    expect(
        plainNotes('## New\r\n- **Fast** `scan`\n* See [docs](http://x.y)\n'
            '<!-- hidden -->'),
        'New\n•  Fast scan\n•  See docs');
    expect(plainNotes(' '), 'Improvements and fixes.');
  });
}
