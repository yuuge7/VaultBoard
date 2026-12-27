import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'data/storage.dart';
import 'data/updater.dart';
import 'providers/update_provider.dart';
import 'screens/home_screen.dart';
import 'screens/startup_error_screen.dart';
import 'theme.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (arguments case [UpdateService.installArgument, final app, final vault]) {
    // No frame is drawn here, so the window stays hidden.
    var code = 0;
    try {
      await installUpdate(app, vault);
    } catch (_) {
      code = 1;
    }
    exit(code);
  }
  UpdateService.lastInstallFailed = arguments.contains(
    UpdateService.failedArgument,
  );
  await _start();
}

Future<void> _start() async {
  try {
    // All data lives in a local "VaultBoard" folder inside the platform's
    // application-documents directory.
    final documents = await getApplicationDocumentsDirectory();
    await VaultStorage.init(
      '${documents.path}${Platform.pathSeparator}VaultBoard',
    );
  } catch (error) {
    // The window only appears once Flutter draws a frame, so without this a
    // failed start would leave an invisible process behind.
    runApp(StartupErrorApp(error: error, onRetry: _start));
    return;
  }
  final updates = UpdateService();
  if (updates.current != null) updates.cleanUp().ignore();
  runApp(
    ProviderScope(
      overrides: [updateServiceProvider.overrideWithValue(updates)],
      child: const VaultBoardApp(),
    ),
  );
}

class VaultBoardApp extends StatelessWidget {
  const VaultBoardApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VaultBoard',
      debugShowCheckedModeBanner: false,
      theme: buildVaultTheme(),
      scrollBehavior: const DesktopScrollBehavior(),
      home: const HomeScreen(),
    );
  }
}
