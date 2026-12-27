import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultboard/data/updater.dart';

void main() {
  late Directory root;
  late Directory install;
  late HttpServer server;
  late List<int> archive;
  late Map<String, dynamic> release;
  final asset = Platform.isWindows
      ? 'vaultboard-1.1.0-windows-x64.zip'
      : 'vaultboard-1.1.0-linux-x86_64.tar.gz';

  File file(Directory directory, String name) =>
      File('${directory.path}/$name');

  void write(Directory directory, Map<String, String> files) {
    for (final MapEntry(:key, :value) in files.entries) {
      file(directory, key)
        ..createSync(recursive: true)
        ..writeAsStringSync(value);
    }
  }

  Map<String, String> read(Directory directory) => {
    for (final f in directory.listSync(recursive: true).whereType<File>())
      f.path.substring(directory.path.length + 1).replaceAll(r'\', '/'):
          f.readAsStringSync(),
  };

  UpdateService service({String tag = 'v1.0.0'}) => UpdateService(
    tag: tag,
    latestRelease: Uri.parse('http://127.0.0.1:${server.port}/latest'),
    downloadPrefix: 'http://127.0.0.1:${server.port}/files/',
    installDirectory: install,
  );

  Map<String, dynamic> firstAsset() =>
      (release['assets'] as List).first as Map<String, dynamic>;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('vaultboard-updater-');
    install = await Directory('${root.path}/my app').create();
    final build = Directory('${root.path}/build');
    write(build, {
      UpdateService.executableName: 'new app',
      'data/app.so': 'new data',
      'extra.dll': 'added',
    });
    final packed = file(root, asset);
    final result = await Process.run(
      Platform.isWindows ? r'C:\Windows\System32\tar.exe' : 'tar',
      ['-a', '-cf', packed.path, '-C', build.path, '.'],
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    archive = packed.readAsBytesSync();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    release = {
      'tag_name': 'v1.1.0',
      'assets': [
        {
          'name': asset,
          'size': archive.length,
          'digest': 'sha256:${sha256.convert(archive)}',
          'browser_download_url':
              'http://127.0.0.1:${server.port}/files/$asset',
        },
      ],
    };
    server.listen((request) async {
      if (request.uri.path == '/latest') {
        request.response.write(jsonEncode(release));
      } else {
        request.response.add(archive);
      }
      await request.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  test('versions are ordered, and other tags are ignored', () {
    final tags = [
      'v1.0.0',
      'v1.0.0-build.3',
      'v1.0.0-build.12',
      'v1.0.1',
      'v1.10.0',
      'v2.0.0',
    ];
    for (var i = 1; i < tags.length; i++) {
      final older = AppVersion.tryParse(tags[i - 1])!;
      expect(AppVersion.tryParse(tags[i])!.compareTo(older), 1);
    }
    for (final tag in ['', '1.0.0', 'v1.0', 'v1.0.0-beta', 'v1.0.0 ']) {
      expect(AppVersion.tryParse(tag), isNull, reason: tag);
    }
  });

  test('only a newer release is offered', () async {
    expect('${(await service().check())!.version}', '1.1.0');
    expect(await service(tag: 'v1.1.0').check(), isNull);
    expect(await service(tag: 'v1.2.0').check(), isNull);
    expect(await service(tag: '').check(), isNull);
  });

  test('a release that cannot be trusted or used is not offered', () async {
    for (final change in <void Function()>[
      () => firstAsset().remove('digest'),
      () => firstAsset()['digest'] = 'md5:abc',
      () => firstAsset()['name'] = 'vaultboard.deb',
      () => firstAsset()['browser_download_url'] =
          'http://example.invalid/files/$asset',
      () => firstAsset()['size'] = 1 << 40,
    ]) {
      final original = jsonEncode(release);
      change();
      expect(await service().check(), isNull);
      release = jsonDecode(original) as Map<String, dynamic>;
    }
    expect(await service().check(), isNotNull);
  });

  test('a download is verified, unpacked and installed', () async {
    write(install, {
      UpdateService.executableName: 'old app',
      'data/app.so': 'old data',
      'data/notes.txt': 'not ours',
      'holiday.jpg': 'not ours',
    });
    final updates = service();
    expect(await updates.canInstall(), isTrue);
    final progress = <double>[];
    final app = await updates.download(
      (await updates.check())!,
      onProgress: progress.add,
    );
    expect(progress.last, 1);
    await replaceFiles(app, install);
    await updates.cleanUp();
    expect(read(install), {
      UpdateService.executableName: 'new app',
      'data/app.so': 'new data',
      'extra.dll': 'added',
      'data/notes.txt': 'not ours',
      'holiday.jpg': 'not ours',
    });
  });

  test('a download that was altered or cut short is refused', () async {
    final updates = service();
    final update = (await updates.check())!;
    final original = archive;
    for (final bad in [
      [...original]..[original.length ~/ 2] ^= 1,
      original.sublist(1),
      [...original, 0],
    ]) {
      archive = bad;
      await expectLater(updates.download(update), throwsFormatException);
      expect(install.listSync(), isEmpty);
    }
  });

  test('a failed install puts every old file back', () async {
    final before = {
      UpdateService.executableName: 'old app',
      'data/app.so': 'old data',
    };
    write(install, before);
    // A folder where a file has to go makes the copy fail partway through.
    await Directory('${install.path}/extra.dll').create();
    await expectLater(
      replaceFiles(Directory('${root.path}/build'), install),
      throwsA(isA<FileSystemException>()),
    );
    expect(read(install), before);
  });

  test('a folder without the app is never treated as an install', () async {
    expect(await service().canInstall(), isFalse);
  });
}
