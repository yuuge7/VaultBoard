import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'storage.dart';

/// A release tag as published by `.github/workflows/release.yml`: `v1.2.3`, or
/// `v1.2.3-build.45` when the same version is released again.
class AppVersion implements Comparable<AppVersion> {
  static final _pattern = RegExp(
    r'^v(\d{1,9})\.(\d{1,9})\.(\d{1,9})(?:-build\.(\d{1,9}))?$',
  );

  final List<int> _parts;

  const AppVersion._(this._parts);

  static AppVersion? tryParse(String tag) {
    final match = _pattern.firstMatch(tag);
    if (match == null) return null;
    return AppVersion._([
      for (var i = 1; i <= 4; i++) int.parse(match.group(i) ?? '0'),
    ]);
  }

  @override
  int compareTo(AppVersion other) {
    for (var i = 0; i < _parts.length; i++) {
      final order = _parts[i].compareTo(other._parts[i]);
      if (order != 0) return order;
    }
    return 0;
  }

  @override
  String toString() =>
      _parts.take(3).join('.') + (_parts[3] == 0 ? '' : ' (build ${_parts[3]})');
}

class AvailableUpdate {
  final AppVersion version;
  final Uri url;
  final int size;
  final String sha256;

  const AvailableUpdate({
    required this.version,
    required this.url,
    required this.size,
    required this.sha256,
  });
}

/// Finds, downloads and installs new releases from GitHub.
///
/// This is the only part of the app that uses the network. It sends nothing
/// about the user or their boards.
class UpdateService {
  static const _repository = 'yuuge7/VaultBoard';
  static const installArgument = '--install-update';
  static const failedArgument = '--update-failed';
  static const _stagingName = '.vaultboard-update';
  static const _maxDownload = 500 * 1024 * 1024;
  static const _timeout = Duration(seconds: 30);

  /// Set when the app was reopened after an update that did not install.
  static bool lastInstallFailed = false;

  /// Null in local and distribution builds, which do not update themselves.
  final AppVersion? current;
  final Uri latestRelease;
  final String downloadPrefix;
  final Directory installDirectory;

  UpdateService({
    String tag = const String.fromEnvironment('VAULTBOARD_TAG'),
    Uri? latestRelease,
    this.downloadPrefix =
        'https://github.com/$_repository/releases/download/',
    Directory? installDirectory,
  }) : current = AppVersion.tryParse(tag),
       latestRelease =
           latestRelease ??
           Uri.https('api.github.com', '/repos/$_repository/releases/latest'),
       installDirectory =
           installDirectory ?? File(Platform.resolvedExecutable).parent;

  static String get executableName =>
      Platform.isWindows ? 'vaultboard.exe' : 'vaultboard';

  /// The release file this platform can unpack over itself.
  static String? get _assetSuffix => switch (Abi.current()) {
    Abi.windowsX64 => '-windows-x64.zip',
    Abi.linuxX64 => '-linux-x86_64.tar.gz',
    _ => null,
  };

  Directory get _staging => Directory(_join(installDirectory.path, _stagingName));

  /// Whether the app may replace its own files. Copies installed by a Linux
  /// package manager must be updated by it.
  Future<bool> canInstall() async {
    if (_assetSuffix == null) return false;
    if (Platform.isLinux && installDirectory.path.startsWith('/usr/')) {
      return false;
    }
    if (!await File(_join(installDirectory.path, executableName)).exists()) {
      return false;
    }
    try {
      await _staging.create();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// Returns the latest release when it is newer than this build.
  Future<AvailableUpdate?> check() async {
    final installed = current;
    if (installed == null) return null;
    final client = _client();
    try {
      final response = await _get(client, latestRelease);
      final body = await response
          .timeout(_timeout)
          .transform(utf8.decoder)
          .join();
      final release = jsonDecode(body) as Map<String, dynamic>;
      final version = AppVersion.tryParse(release['tag_name'] as String);
      if (version == null || version.compareTo(installed) <= 0) return null;
      final suffix = _assetSuffix ?? '-linux-x86_64.tar.gz';
      for (final value in release['assets'] as List<dynamic>) {
        final asset = value as Map<String, dynamic>;
        final url = asset['browser_download_url'] as String;
        final digest = asset['digest'] as String? ?? '';
        final size = asset['size'] as int;
        if ((asset['name'] as String).endsWith(suffix) &&
            url.startsWith(downloadPrefix) &&
            RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest) &&
            size > 0 &&
            size <= _maxDownload) {
          return AvailableUpdate(
            version: version,
            url: Uri.parse(url),
            size: size,
            sha256: digest.substring('sha256:'.length),
          );
        }
      }
      return null; // Still uploading, or not built for this platform.
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads, verifies and unpacks [update] next to the app.
  Future<Directory> download(
    AvailableUpdate update, {
    void Function(double progress)? onProgress,
  }) async {
    await _cleaning; // It would delete the new download.
    if (await _staging.exists()) await _staging.delete(recursive: true);
    await _staging.create();
    final client = _client();
    try {
      final archive = File(_join(_staging.path, 'download'));
      final response = await _get(client, update.url);
      final digest = _DigestSink();
      final hash = sha256.startChunkedConversion(digest);
      final output = archive.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.timeout(_timeout)) {
          received += chunk.length;
          if (received > update.size) break;
          hash.add(chunk);
          output.add(chunk);
          onProgress?.call(received / update.size);
        }
        await output.flush();
      } finally {
        await output.close();
      }
      hash.close();
      if (received != update.size || '${digest.value}' != update.sha256) {
        throw const FormatException('The download does not match the release.');
      }

      final app = Directory(_join(_staging.path, 'app'));
      await app.create();
      // Windows 10 and later ship a tar that also reads zip files. Use the
      // full path so that another tar on PATH is never picked up.
      final result = await Process.run(
        Platform.isWindows
            ? '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}'
                  r'\System32\tar.exe'
            : 'tar',
        ['-xf', archive.path, '-C', app.path],
      );
      if (result.exitCode != 0 ||
          !await File(_join(app.path, executableName)).exists()) {
        throw const FormatException('The download could not be unpacked.');
      }
      await archive.delete();
      return app;
    } catch (_) {
      await cleanUp();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  /// Starts the downloaded version, which takes over once this process exits.
  Future<void> startInstaller(Directory app) => Process.start(
    _join(app.path, executableName),
    [installArgument, installDirectory.path, VaultStorage.directory],
    workingDirectory: installDirectory.path,
    mode: ProcessStartMode.detached,
  );

  /// Removes what a finished or abandoned update left behind.
  Future<void> cleanUp() => _cleaning = _cleanUp();

  Future<void>? _cleaning;

  Future<void> _cleanUp() async {
    // The installer that reopened the app may still be shutting down.
    for (var attempt = 0; attempt < 10; attempt++) {
      try {
        if (await _staging.exists()) await _staging.delete(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }

  static Future<void> openDownloadPage() {
    const url = 'https://github.com/$_repository/releases/latest';
    return Platform.isWindows
        ? Process.start('rundll32', ['url.dll,FileProtocolHandler', url])
        : Process.start('xdg-open', [url]);
  }

  static HttpClient _client() => HttpClient()
    ..connectionTimeout = _timeout
    ..userAgent = 'VaultBoard';

  static Future<HttpClientResponse> _get(HttpClient client, Uri url) async {
    final request = await client.getUrl(url).timeout(_timeout);
    final response = await request.close().timeout(_timeout);
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}', uri: url);
    }
    return response;
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

String _join(String directory, String name) =>
    '$directory${Platform.pathSeparator}$name';

/// Runs in the downloaded version: waits for the old one to exit, copies this
/// version over it and opens the result.
Future<void> installUpdate(String installPath, String vaultPath) async {
  // Holding the vault also keeps the app from being opened halfway through.
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  while (true) {
    try {
      await VaultStorage.acquireLock(vaultPath);
      break;
    } on VaultInUseException {
      if (DateTime.now().isAfter(deadline)) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }
  var failed = false;
  try {
    await replaceFiles(
      File(Platform.resolvedExecutable).parent,
      Directory(installPath),
    );
  } catch (_) {
    failed = true;
  }
  await VaultStorage.close();
  await Process.start(
    _join(installPath, UpdateService.executableName),
    [if (failed) UpdateService.failedArgument],
    workingDirectory: installPath,
    mode: ProcessStartMode.detached,
  );
}

/// Copies every file in [from] over [into], or changes nothing if that fails.
///
/// Works file by file because the app may have been unpacked into a folder
/// that also holds the user's own files.
Future<void> replaceFiles(Directory from, Directory into) async {
  final backup = Directory(_join(into.path, '.vaultboard-previous'));
  if (await backup.exists()) await backup.delete(recursive: true);
  final names = [
    await for (final entity in from.list(recursive: true, followLinks: false))
      if (entity is File) entity.path.substring(from.path.length + 1),
  ];
  final undo = <Future<void> Function()>[];
  try {
    for (final name in names) {
      final target = File(_join(into.path, name));
      if (await target.exists()) {
        final saved = File(_join(backup.path, name));
        await saved.parent.create(recursive: true);
        await _renameWhenFree(target, saved.path);
        undo.add(() => saved.rename(target.path));
      }
      await target.parent.create(recursive: true);
      undo.add(() async {
        if (await target.exists()) await target.delete();
      });
      await File(_join(from.path, name)).copy(target.path);
    }
  } catch (_) {
    for (final step in undo.reversed) {
      await step();
    }
    if (await backup.exists()) await backup.delete(recursive: true);
    rethrow;
  }
  try {
    if (await backup.exists()) await backup.delete(recursive: true);
  } on FileSystemException {
    // Harmless leftovers; the next update removes them.
  }
}

/// Windows keeps files locked for a moment after their process exits.
Future<void> _renameWhenFree(File file, String path) async {
  for (var attempt = 0; ; attempt++) {
    try {
      await file.rename(path);
      return;
    } on FileSystemException {
      if (attempt == 20) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }
}
