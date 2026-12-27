import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:vaultboard/data/storage.dart';
import 'package:vaultboard/models/models.dart';
import 'package:vaultboard/providers/providers.dart';
import 'package:vaultboard/screens/startup_error_screen.dart';

import 'fixtures.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('vaultboard-storage-');
    await VaultStorage.init(directory.path);
  });
  tearDown(() async {
    await VaultStorage.close();
    await directory.delete(recursive: true);
  });

  Iterable<File> files(String marker) => directory
      .listSync()
      .whereType<File>()
      .where((f) => f.path.contains(marker));

  Future<void> reopenWith(String raw) async {
    await Hive.box<String>('vaultboard').put('boards', raw);
    await VaultStorage.close();
    await VaultStorage.init(directory.path);
  }

  test('unreadable boards are kept in a file before anything is saved', () async {
    await reopenWith('{not json');
    expect(VaultStorage.loadBoards(), isEmpty);
    expect(VaultStorage.recoveryNotice, contains('unreadable'));
    final copy = files('unreadable').single;
    expect(copy.readAsStringSync(), '{not json');

    // The problem is reported once, not on every start.
    await VaultStorage.close();
    await VaultStorage.init(directory.path);
    expect(VaultStorage.recoveryNotice, isNull);
    expect(files('unreadable').length, 1);
  });

  test('one unreadable board does not hide the others', () async {
    final raw = jsonEncode([
      exampleBoard().toJson(),
      {'id': 7},
    ]);
    await reopenWith(raw);
    expect(VaultStorage.loadBoards().single.toJson(), exampleBoard().toJson());
    expect(files('unreadable').single.readAsStringSync(), raw);
  });

  test('a damaged vault file is copied before it is repaired', () async {
    await VaultStorage.saveBoards([exampleBoard()]);
    await VaultStorage.close();
    final file = File('${directory.path}/vaultboard.hive');
    final bytes = file.readAsBytesSync();
    bytes[bytes.length ~/ 2] ^= 0xFF;
    file.writeAsBytesSync(bytes);

    await VaultStorage.init(directory.path);
    expect(VaultStorage.loadBoards(), isEmpty);
    expect(VaultStorage.recoveryNotice, contains('damaged'));
    expect(files('damaged').single.readAsBytesSync(), bytes);
  });

  test('a healthy vault opens without leaving copies behind', () async {
    await VaultStorage.saveBoards([exampleBoard()]);
    await VaultStorage.close();
    await VaultStorage.init(directory.path);
    expect(VaultStorage.loadBoards().length, 1);
    expect(VaultStorage.recoveryNotice, isNull);
    expect(files('damaged'), isEmpty);
  });

  test(
    'a vault that is open elsewhere is refused',
    () async {
      final other = await Directory.systemTemp.createTemp('vaultboard-busy-');
      final lock = await File(
        '${other.path}/vaultboard.instance',
      ).open(mode: FileMode.write);
      await lock.lock();
      await expectLater(
        VaultStorage.init(other.path),
        throwsA(isA<VaultInUseException>()),
      );
      await lock.close();
      await VaultStorage.init(other.path);
      await VaultStorage.close();
      await other.delete(recursive: true);
    },
    // Elsewhere, locks only exclude other processes.
    skip: !Platform.isWindows,
  );

  test('edits made while an import is saving survive it', () async {
    final notifier = BoardsNotifier();
    addTearDown(notifier.dispose);
    final importing = notifier.importBoards([exampleBoard()], null);
    notifier.addBoard('Added meanwhile');
    await importing;
    expect(notifier.state.map((b) => b.name), [
      'Added meanwhile',
      'Release board',
    ]);
    expect(
      VaultStorage.loadBoards().map((b) => b.id),
      notifier.state.map((b) => b.id),
    );
  });

  test('a failed save is reported', () async {
    var failures = 0;
    final notifier = BoardsNotifier(onSaveFailed: () => failures++);
    addTearDown(notifier.dispose);
    await Hive.box<String>('vaultboard').close();
    notifier.addBoard('Unsaved');
    await pumpEventQueue();
    expect(failures, 1);
    expect(notifier.state.single.name, 'Unsaved');
  });

  test('dates are stored as an instant and shown in local time', () {
    final created = DateTime(2026, 7, 9, 12, 30);
    final json = KanbanCard(
      id: 'c',
      title: 'Card',
      createdAt: created,
    ).toJson();
    expect(json['createdAt'], endsWith('Z'));
    final restored = KanbanCard.fromJson(json).createdAt;
    expect(restored, created);
    expect(restored.isUtc, isFalse);
  });

  testWidgets('a failed start explains itself and can be retried', (
    tester,
  ) async {
    var retries = 0;
    for (final (error, title) in [
      (const VaultInUseException(), 'VaultBoard is already open'),
      (const FileSystemException('denied'), 'Your vault could not be opened'),
    ]) {
      await tester.pumpWidget(
        StartupErrorApp(error: error, onRetry: () => retries++),
      );
      expect(find.text(title), findsOneWidget);
      await tester.tap(find.byType(FilledButton));
    }
    expect(retries, 2);
  });
}
