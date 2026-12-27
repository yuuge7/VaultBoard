import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/storage.dart';
import '../data/updater.dart';
import '../providers/providers.dart';
import '../theme.dart';
import '../widgets/board_canvas.dart';
import '../widgets/sidebar.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  @override
  void initState() {
    super.initState();
    if (UpdateService.lastInstallFailed) {
      UpdateService.lastInstallFailed = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'The update could not be installed. You still have the previous '
              'version.',
            ),
            duration: Duration(seconds: 10),
          ),
        );
      });
    }
    final notice = VaultStorage.recoveryNotice;
    if (notice == null) return;
    VaultStorage.recoveryNotice = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: VaultColors.surfaceRaised,
          scrollable: true,
          title: const Text('Some data could not be read'),
          content: SizedBox(width: 420, child: SelectableText(notice)),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(currentBoardProvider);
    ref.listen(saveFailuresProvider, (_, _) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save your last change. Check free disk space and '
              'folder access, then export a save file before closing.',
            ),
            duration: Duration(seconds: 10),
          ),
        );
    });

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            Sidebar(compact: constraints.maxWidth < 1100),
            Expanded(
              child: board == null
                  ? const _EmptyVault()
                  : BoardCanvas(key: ValueKey(board.id), board: board),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyVault extends StatelessWidget {
  const _EmptyVault();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: VaultColors.surfaceRaised,
                shape: BoxShape.circle,
                border: Border.all(color: VaultColors.border),
              ),
              child: const Icon(
                Icons.lock_open_rounded,
                size: 44,
                color: VaultColors.accent,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'Your vault is empty',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Create a board to start organizing tasks.\n'
              'Everything stays on this machine — no cloud, no account.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: VaultColors.textSecondary,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => createBoardFlow(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Create your first board'),
            ),
          ],
        ),
      ),
    );
  }
}
