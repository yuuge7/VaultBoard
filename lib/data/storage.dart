import 'dart:convert';
import 'dart:io';

import 'package:hive_flutter/hive_flutter.dart';

import '../models/models.dart';

/// Thrown when another VaultBoard process already has the vault open.
class VaultInUseException implements Exception {
  const VaultInUseException();

  @override
  String toString() => 'The vault is already open in another window.';
}

/// Thin persistence layer over a single Hive box.
///
/// Everything is stored locally on disk and never sent anywhere. Boards are
/// serialized as one JSON string so the whole app state survives restarts
/// atomically.
class VaultStorage {
  static const _boxName = 'vaultboard';
  static const _boardsKey = 'boards';
  static const _selectedKey = 'selectedBoardId';
  static const _updateCheckKey = 'automaticUpdateCheck';

  static late Box<String> _box;
  static RandomAccessFile? _lock;
  static String? _lockedDirectory;

  /// Set when [init] had to set damaged data aside, for the UI to report.
  static String? recoveryNotice;

  /// Where the open vault is stored.
  static String get directory => _lockedDirectory!;

  /// Opens the vault stored in [directory].
  ///
  /// Throws rather than continuing whenever going on could overwrite data that
  /// was not loaded.
  static Future<void> init(String directory) async {
    recoveryNotice = null;
    await Directory(directory).create(recursive: true);
    await acquireLock(directory);
    Hive.init(directory);
    await _openBox(directory);
    await _setAsideUnreadableBoards(directory);
  }

  /// Closes the vault and lets another process open it.
  static Future<void> close() async {
    await Hive.close();
    await _lock?.close();
    _lock = null;
    _lockedDirectory = null;
  }

  /// Keeps other processes out of the vault in [directory] until [close], or
  /// throws [VaultInUseException].
  ///
  /// Hive's own lock is not enough: a second process that fails to get it
  /// deletes the lock file on Linux, which lets a third one write alongside
  /// the first.
  static Future<void> acquireLock(String directory) async {
    if (_lockedDirectory == directory) return;
    final file = await File(
      '$directory${Platform.pathSeparator}$_boxName.instance',
    ).open(mode: FileMode.write);
    try {
      await file.lock();
    } on FileSystemException {
      await file.close();
      throw const VaultInUseException();
    }
    await _lock?.close();
    _lock = file;
    _lockedDirectory = directory;
  }

  /// Hive recovers from a damaged file by cutting it off at the first bad
  /// record, so keep a copy of the original whenever that happens.
  static Future<void> _openBox(String directory) async {
    final path = '$directory${Platform.pathSeparator}$_boxName';
    final file = File('$path.hive');
    File? copy;
    var size = 0;
    if (!Hive.isBoxOpen(_boxName) && await file.exists()) {
      size = await file.length();
      copy = await file.copy('$path-damaged-${_timestamp()}.hive');
    }
    var damaged = false;
    try {
      _box = await Hive.openBox<String>(_boxName);
      damaged = copy != null && await file.length() < size;
    } finally {
      if (copy != null && !damaged) await copy.delete();
    }
    if (damaged) {
      recoveryNotice =
          'The vault file was damaged, so some recent changes may be missing. '
          'The original was kept at ${copy.path}';
    }
  }

  static Future<void> _setAsideUnreadableBoards(String directory) async {
    final raw = _box.get(_boardsKey);
    if (raw == null) return;
    final (:boards, :complete) = _parse(raw);
    if (complete) return;
    final copy = File(
      '$directory${Platform.pathSeparator}'
      '$_boxName-unreadable-${_timestamp()}.json',
    );
    await copy.writeAsString(raw, flush: true);
    await saveBoards(boards);
    recoveryNotice =
        'Some boards could not be read and were left out. '
        'The original data was kept at ${copy.path}';
  }

  static int _timestamp() => DateTime.now().microsecondsSinceEpoch;

  static ({List<Board> boards, bool complete}) _parse(String raw) {
    final boards = <Board>[];
    try {
      var complete = true;
      for (final value in jsonDecode(raw) as List<dynamic>) {
        try {
          boards.add(Board.fromJson(value as Map<String, dynamic>));
        } catch (_) {
          complete = false;
        }
      }
      return (boards: boards, complete: complete);
    } catch (_) {
      return (boards: boards, complete: false);
    }
  }

  static List<Board> loadBoards() {
    final raw = _box.get(_boardsKey);
    return raw == null ? [] : _parse(raw).boards;
  }

  static Future<void> saveBoards(List<Board> boards) async => _box.put(
        _boardsKey,
        jsonEncode(boards.map((b) => b.toJson()).toList()),
      );

  static String? loadSelectedBoardId() => _box.get(_selectedKey);

  static Future<void> saveSelectedBoardId(String? id) async =>
      id == null ? _box.delete(_selectedKey) : _box.put(_selectedKey, id);

  static bool loadAutomaticUpdateCheck() => _box.get(_updateCheckKey) != 'off';

  static Future<void> saveAutomaticUpdateCheck(bool value) async =>
      _box.put(_updateCheckKey, value ? 'on' : 'off');
}
