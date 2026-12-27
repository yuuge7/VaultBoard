import 'package:flutter/material.dart';

import '../data/storage.dart';
import '../theme.dart';

/// Shown instead of the app when the vault cannot be opened safely.
class StartupErrorApp extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const StartupErrorApp({
    super.key,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final inUse = error is VaultInUseException;
    return MaterialApp(
      title: 'VaultBoard',
      debugShowCheckedModeBanner: false,
      theme: buildVaultTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      inUse
                          ? 'VaultBoard is already open'
                          : 'Your vault could not be opened',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    SelectableText(
                      inUse
                          ? 'Switch to the open window, or close it and try '
                                'again.'
                          : 'Your boards have not been changed. Check that the '
                                'VaultBoard folder in your documents can be '
                                'read and written, then try again.\n\n$error',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: VaultColors.textSecondary),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: onRetry,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
