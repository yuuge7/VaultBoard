import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:vaultboard/data/save_file.dart';
import 'package:vaultboard/data/storage.dart';
import 'package:vaultboard/data/updater.dart';
import 'package:vaultboard/main.dart';
import 'package:vaultboard/models/models.dart';
import 'package:vaultboard/providers/providers.dart';
import 'package:vaultboard/providers/update_provider.dart';
import 'package:vaultboard/widgets/card_tile.dart';
import 'package:vaultboard/widgets/list_column.dart';

import 'fixtures.dart';
import 'file_selector_stub.dart';

class FakeUpdateService extends UpdateService {
  final bool installable;
  int checks = 0;
  bool offline = false;
  final downloaded = Completer<Directory>();

  FakeUpdateService({this.installable = true}) : super(tag: 'v1.0.0');

  @override
  Future<bool> canInstall() async => installable;

  @override
  Future<AvailableUpdate?> check() async {
    checks++;
    if (offline) throw const SocketException('offline');
    return AvailableUpdate(
      version: AppVersion.tryParse('v1.1.0')!,
      url: Uri.https('example.invalid'),
      size: 1,
      sha256: '',
    );
  }

  @override
  Future<Directory> download(
    AvailableUpdate update, {
    void Function(double progress)? onProgress,
  }) {
    onProgress?.call(0.42);
    return downloaded.future;
  }
}

void registerAppScenarios({bool screenshots = false}) {
  late Directory directory;
  late TestFileSelector picker;
  late FileSelectorPlatform originalPicker;
  final boundaryKey = GlobalKey();

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('vaultboard-ui-test-');
    // Headless widget tests run on a fake clock, where real disk writes never
    // complete, so back the box with memory. Windowed runs use a real file.
    if (!screenshots) {
      await Hive.openBox<String>('vaultboard', bytes: Uint8List(0));
    }
    await VaultStorage.init(directory.path);
  });
  setUp(() async {
    originalPicker = FileSelectorPlatform.instance;
    picker = TestFileSelector();
    FileSelectorPlatform.instance = picker;
    await VaultStorage.saveBoards([exampleBoard()]);
    await VaultStorage.saveSelectedBoardId('board-1');
  });
  tearDown(() => FileSelectorPlatform.instance = originalPicker);
  tearDownAll(() async {
    await VaultStorage.close();
    await directory.delete(recursive: true);
  });

  Future<void> openApp(
    WidgetTester tester,
    Size size, {
    List<Override> overrides = const [],
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: RepaintBoundary(key: boundaryKey, child: const VaultBoardApp()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (!screenshots) return;
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final output = Directory('build/verification');
      await output.create(recursive: true);
      await File(
        '${output.path}/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(VaultBoardApp)));

  // File I/O finishes on the real clock, its continuations on the test clock.
  // The busy spinner never settles, so alternate between the two.
  Future<void> settleIo(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> menu(WidgetTester tester, String action) async {
    await tester.tap(find.byTooltip('Import / export save file'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await settleIo(tester);
  }

  for (final size in [
    const Size(1440, 900),
    const Size(1280, 720),
    const Size(1100, 700),
    const Size(1024, 768),
    const Size(900, 600),
    const Size(640, 480),
    const Size(420, 700),
    const Size(1000, 360),
  ]) {
    testWidgets(
      'complete columns fit ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        await tester.runAsync(
          () => VaultStorage.saveBoards([exampleBoard(cardCount: 12)]),
        );
        await openApp(tester, size);
        final columns = find.byType(ListColumn);
        expect(columns, findsNWidgets(3));
        final rects = [
          for (var i = 0; i < 3; i++) tester.getRect(columns.at(i)),
        ];
        for (final rect in rects) {
          expect(rect.left, greaterThanOrEqualTo(size.width < 1100 ? 80 : 268));
          expect(rect.right, lessThanOrEqualTo(size.width - 15));
          expect(rect.width, closeTo(rects.first.width, 0.01));
          expect(rect.height, greaterThanOrEqualTo(240));
        }
        if (size.width >= 900) {
          expect(rects.map((r) => r.top).toSet().length, 1);
        }
        expect(tester.takeException(), isNull);
        await capture(
          tester,
          'layout-${size.width.toInt()}x${size.height.toInt()}',
        );
      },
    );
  }

  testWidgets(
    'additional lists wrap and remain reachable after live resizing',
    (tester) async {
      await tester.runAsync(
        () => VaultStorage.saveBoards([
          exampleBoard(listCount: 8, cardCount: 15),
        ]),
      );
      await openApp(tester, const Size(1280, 720));
      expect(find.byType(ListColumn), findsNWidgets(8));
      await capture(tester, 'eight-lists');
      tester.view.physicalSize = const Size(640, 480);
      await tester.pumpAndSettle();
      final columns = find.byType(ListColumn);
      for (var i = 0; i < 8; i++) {
        final rect = tester.getRect(columns.at(i));
        expect(rect.right, lessThanOrEqualTo(625));
        expect(rect.left, greaterThanOrEqualTo(80));
      }
      await tester.ensureVisible(columns.last);
      await tester.pumpAndSettle();
      expect(find.text('Review 7').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture(tester, 'eight-lists-narrow');
    },
  );

  testWidgets('search, quick add, inner scrolling, and new list work', (
    tester,
  ) async {
    await tester.runAsync(
      () => VaultStorage.saveBoards([exampleBoard(cardCount: 18)]),
    );
    await openApp(tester, const Size(900, 600));
    await tester.enterText(find.byType(TextField).first, 'save files');
    await tester.pumpAndSettle();
    expect(container(tester).read(searchQueryProvider), 'save files');
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(container(tester).read(searchQueryProvider), '');
    await tester.tap(find.text('Add card').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'New responsive task');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      container(
        tester,
      ).read(currentBoardProvider)!.lists.first.cards.last.title,
      'New responsive task',
    );
    // Scroll the card stack independently from the surrounding board.
    final inner = find
        .descendant(
          of: find.byType(ListColumn).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(inner),
        scrollDelta: const Offset(0, 5000),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('New responsive task').hitTestable(), findsOneWidget);
    await tester.tap(find.text('New list'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Quality review');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.byType(ListColumn), findsNWidgets(4));
    expect(find.text('Quality review'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('card and list dragging survive responsive layout', (
    tester,
  ) async {
    await openApp(tester, const Size(900, 600));
    final to = tester.getCenter(find.byType(ListColumn).at(1));
    await tester.dragFrom(
      tester.getCenter(find.byType(CardTile).first),
      to - tester.getCenter(find.byType(CardTile).first),
    );
    await tester.pumpAndSettle();
    expect(
      container(tester).read(currentBoardProvider)!.lists[1].cards.length,
      1,
    );
    final start = tester.getCenter(find.text('To Do'));
    final end = tester.getCenter(find.text('Done'));
    await tester.dragFrom(start, end - start);
    await tester.pumpAndSettle();
    expect(
      container(tester).read(currentBoardProvider)!.lists.first.title,
      'In Progress',
    );
    expect(
      container(tester).read(currentBoardProvider)!.lists.last.title,
      'To Do',
    );
    final back = tester.getCenter(find.text('To Do'));
    await tester.dragFrom(
      back,
      tester.getCenter(find.text('In Progress')) - back,
    );
    await tester.pumpAndSettle();
    expect(
      container(tester).read(currentBoardProvider)!.lists.first.title,
      'To Do',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('save export and previewed import round-trip in the app', (
    tester,
  ) async {
    await openApp(tester, const Size(1280, 720));
    picker.savePath = '${directory.path}/app-backup.vaultboard';
    await menu(tester, 'Export save file');
    expect(
      await tester.runAsync(() => File(picker.savePath!).exists()),
      isTrue,
    );
    final saved = VaultSaveFile.decode(
      (await tester.runAsync(() => File(picker.savePath!).readAsString()))!,
    );
    expect(saved.cardCount, 2);
    expect(find.textContaining('Save file exported'), findsOneWidget);
    picker.selected = XFile(picker.savePath!);
    await menu(tester, 'Import save file');
    expect(find.text('1 board · 3 lists · 2 cards'), findsOneWidget);
    await capture(tester, 'import-preview');
    await tester.tap(find.text('Import boards'));
    await settleIo(tester);
    expect(container(tester).read(boardsProvider).length, 2);
    expect(container(tester).read(currentBoardProvider)!.id, isNot('board-1'));
    expect(VaultStorage.loadBoards().length, 2);
    expect(find.textContaining('Imported 1 board and 2 cards'), findsOneWidget);
    await capture(tester, 'import-complete');
  });

  testWidgets('canceling save dialogs and import preview keeps boards intact', (
    tester,
  ) async {
    await openApp(tester, const Size(900, 600));
    await menu(tester, 'Export save file');
    await menu(tester, 'Import save file');
    expect(container(tester).read(boardsProvider).length, 1);
    final file = File('${directory.path}/cancel.vaultboard');
    await tester.runAsync(
      () =>
          file.writeAsString(VaultSaveFile(boards: [exampleBoard()]).encode()),
    );
    picker.selected = XFile(file.path);
    await menu(tester, 'Import save file');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(container(tester).read(boardsProvider).length, 1);
  });

  testWidgets('invalid and empty files show useful feedback without changes', (
    tester,
  ) async {
    await openApp(tester, const Size(900, 600));
    final file = File('${directory.path}/invalid.vaultboard');
    picker.selected = XFile(file.path);
    for (final contents in ['{bad', const VaultSaveFile(boards: []).encode()]) {
      await tester.runAsync(() => file.writeAsString(contents));
      await menu(tester, 'Import save file');
      expect(
        find.textContaining(
          contents == '{bad' ? 'not a valid' : 'no boards to import',
        ),
        findsOneWidget,
      );
      expect(container(tester).read(boardsProvider).length, 1);
      await capture(tester, contents == '{bad' ? 'invalid-file' : 'empty-file');
    }
  });

  testWidgets('empty vault can import from the compact sidebar', (
    tester,
  ) async {
    await tester.runAsync(() => VaultStorage.saveBoards([]));
    await openApp(tester, const Size(640, 480));
    expect(find.text('Your vault is empty'), findsOneWidget);
    await tester.tap(find.byTooltip('Import / export save file'));
    await tester.pumpAndSettle();
    expect(find.text('Import save file'), findsOneWidget);
    await capture(tester, 'save-file-menu');
    expect(tester.takeException(), isNull);
  });

  testWidgets('file read and write failures show feedback and allow retry', (
    tester,
  ) async {
    await openApp(tester, const Size(900, 600));
    picker.savePath = '${directory.path}/missing/backup.vaultboard';
    await menu(tester, 'Export save file');
    expect(
      find.textContaining('Could not write the save file'),
      findsOneWidget,
    );
    picker.selected = XFile('${directory.path}/missing.vaultboard');
    await menu(tester, 'Import save file');
    expect(find.textContaining('Could not read the save file'), findsOneWidget);
    expect(container(tester).read(boardsProvider).length, 1);
    picker.selected = null;
    await menu(tester, 'Import save file');
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty board can add its first responsive list', (tester) async {
    await tester.runAsync(
      () => VaultStorage.saveBoards([exampleBoard(listCount: 0)]),
    );
    await openApp(tester, const Size(640, 480));
    await tester.tap(find.text('Add your first list'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'First list');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.byType(ListColumn), findsOneWidget);
    expect(tester.getSize(find.byType(ListColumn)).width, closeTo(544, 0.01));
    expect(tester.takeException(), isNull);
  });

  Board named(String id, String name) =>
      Board.fromJson(exampleBoard().toJson()..addAll({'id': id, 'name': name}));

  testWidgets('deleting another board keeps the open board open', (
    tester,
  ) async {
    await tester.runAsync(
      () => VaultStorage.saveBoards([
        named('a', 'Alpha'),
        named('b', 'Beta'),
        named('c', 'Gamma'),
      ]),
    );
    await tester.runAsync(() => VaultStorage.saveSelectedBoardId('c'));
    await openApp(tester, const Size(1280, 720));
    await tester.tap(find.byTooltip('Board options').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(container(tester).read(boardsProvider).map((b) => b.id), ['a', 'c']);
    expect(container(tester).read(currentBoardProvider)!.id, 'c');
  });

  testWidgets('re-selecting the open board clears the visible search text', (
    tester,
  ) async {
    await openApp(tester, const Size(1280, 720));
    await tester.enterText(find.byType(TextField).first, 'ship');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Release board').first);
    await tester.pumpAndSettle();
    expect(container(tester).read(searchQueryProvider), '');
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      '',
    );
  });

  testWidgets('board names starting with an emoji keep it whole when compact', (
    tester,
  ) async {
    await tester.runAsync(
      () => VaultStorage.saveBoards([named('a', '🚀 Launch')]),
    );
    await openApp(tester, const Size(900, 600));
    expect(find.text('🚀'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the drag preview of a long list title stays compact', (
    tester,
  ) async {
    final board = exampleBoard();
    await tester.runAsync(
      () => VaultStorage.saveBoards([
        board.copyWith(
          lists: [
            board.lists.first.copyWith(title: 'Long title ' * 40),
            ...board.lists.skip(1),
          ],
        ),
      ]),
    );
    await openApp(tester, const Size(900, 600));
    final gesture = await tester.startGesture(
      tester.getCenter(find.textContaining('Long title').first),
    );
    await gesture.moveBy(const Offset(60, 60));
    await tester.pump();
    final preview = find.textContaining('· 2');
    expect(tester.getSize(preview).width, lessThan(284));
    expect(tester.takeException(), isNull);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('progress only reads 100% when every card is done', (
    tester,
  ) async {
    final board = exampleBoard(listCount: 1, cardCount: 200);
    await tester.runAsync(
      () => VaultStorage.saveBoards([
        board.copyWith(
          lists: [
            board.lists.first.copyWith(
              cards: [
                for (final card in board.lists.first.cards)
                  card.copyWith(isDone: card.id != 'card-0'),
              ],
            ),
          ],
        ),
      ]),
    );
    await openApp(tester, const Size(1280, 720));
    expect(find.text('199/200 done · 99%'), findsOneWidget);
  });

  testWidgets('dismissing the card editor asks before dropping edits', (
    tester,
  ) async {
    await openApp(tester, const Size(1280, 720));
    await tester.tap(find.text('Task 1'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Task 1'), 'Edited');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Edited'), findsOneWidget);
    // Nothing changed, so nothing to confirm.
    await tester.tap(find.text('Edited'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Edit card'), findsNothing);
  });

  testWidgets('clearing done cards asks first', (tester) async {
    await openApp(tester, const Size(1280, 720));
    int cards() => container(
      tester,
    ).read(currentBoardProvider)!.lists.first.cards.length;
    for (final answer in ['Cancel', 'Clear']) {
      await tester.tap(find.byTooltip('List options').first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Clear 1 done'));
      await tester.pumpAndSettle();
      expect(cards(), 2);
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();
    }
    expect(cards(), 1);
  });

  testWidgets('boards can be deleted from the compact sidebar', (tester) async {
    await openApp(tester, const Size(900, 600));
    await tester.tap(find.text('R'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Your vault is empty'), findsOneWidget);
  });

  testWidgets('cards can be completed with the keyboard', (tester) async {
    await openApp(tester, const Size(1280, 720));
    bool done() => container(
      tester,
    ).read(currentBoardProvider)!.lists.first.cards[1].isDone;
    expect(done(), isFalse);
    final toggle = find.descendant(
      of: find.byType(CardTile).at(1),
      matching: find.byIcon(Icons.radio_button_unchecked_rounded),
    );
    Focus.of(tester.element(toggle)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(done(), isTrue);
  });

  testWidgets('an empty name is explained instead of silently ignored', (
    tester,
  ) async {
    await openApp(tester, const Size(1280, 720));
    await tester.tap(find.text('New list'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name.'), findsOneWidget);
    expect(container(tester).read(currentBoardProvider)!.lists.length, 3);
  });

  testWidgets('failed saves and recovered data are reported', (tester) async {
    VaultStorage.recoveryNotice = 'The original was kept.';
    await openApp(tester, const Size(1280, 720));
    expect(find.text('The original was kept.'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    container(tester).read(saveFailuresProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save'), findsOneWidget);
  });

  testWidgets('an update is found, downloaded and offered for restart', (
    tester,
  ) async {
    final service = FakeUpdateService();
    await openApp(
      tester,
      const Size(1280, 720),
      overrides: [updateServiceProvider.overrideWithValue(service)],
    );
    await tester.tap(find.text('Update available'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Version 1.1.0 is available'), findsOneWidget);
    await capture(tester, 'update-available');
    await tester.tap(find.text('Download update'));
    await tester.pumpAndSettle();
    expect(find.text('Downloading 42%'), findsOneWidget);
    service.downloaded.complete(directory);
    await tester.pumpAndSettle();
    expect(find.text('Restart and update'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Restart to update'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed download can be tried again', (tester) async {
    final service = FakeUpdateService();
    await openApp(
      tester,
      const Size(1280, 720),
      overrides: [updateServiceProvider.overrideWithValue(service)],
    );
    await tester.tap(find.text('Update available'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download update'));
    await tester.pumpAndSettle();
    service.downloaded.completeError(const FormatException());
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not download'), findsOneWidget);
    expect(find.text('Download update'), findsOneWidget);
  });

  testWidgets('packaged installs are sent to the download page', (
    tester,
  ) async {
    await openApp(
      tester,
      const Size(1000, 360),
      overrides: [
        updateServiceProvider.overrideWithValue(
          FakeUpdateService(installable: false),
        ),
      ],
    );
    await tester.tap(find.byTooltip('Update available'));
    await tester.pumpAndSettle();
    expect(find.text('Open download page'), findsOneWidget);
    expect(find.text('Download update'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('update checks can be turned off and stay off', (tester) async {
    final service = FakeUpdateService()..offline = true;
    final overrides = [updateServiceProvider.overrideWithValue(service)];
    await openApp(tester, const Size(1280, 720), overrides: overrides);
    expect(service.checks, 1);
    await tester.tap(find.text('Version 1.0.0'));
    await tester.pumpAndSettle();
    // Being offline at startup is not worth an error; asking and failing is.
    expect(find.textContaining('Could not check'), findsNothing);
    await tester.tap(find.text('Check now'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not check'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await openApp(tester, const Size(1280, 720), overrides: overrides);
    expect(service.checks, 2);
    await tester.runAsync(() => VaultStorage.saveAutomaticUpdateCheck(true));
  });

  testWidgets('builds without a release tag never look for updates', (
    tester,
  ) async {
    await openApp(tester, const Size(1280, 720));
    expect(find.textContaining('Version'), findsNothing);
  });
}
