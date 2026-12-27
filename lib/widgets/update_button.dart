import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/updater.dart';
import '../providers/update_provider.dart';
import '../theme.dart';

/// Shows the running version and turns into a prompt when there is a newer
/// one. Hidden in builds that do not update themselves.
class UpdateButton extends ConsumerWidget {
  final bool collapsed;

  const UpdateButton({super.key, required this.collapsed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(updateServiceProvider).current;
    if (version == null) return const SizedBox.shrink();
    final state = ref.watch(updateProvider);
    final (label, highlight) = switch (state.stage) {
      UpdateStage.available => ('Update available', true),
      UpdateStage.downloading => (
        'Downloading ${(state.progress * 100).floor()}%',
        true,
      ),
      UpdateStage.ready => ('Restart to update', true),
      _ => ('Version $version', false),
    };
    final color = highlight ? VaultColors.accent : VaultColors.textSecondary;
    void open() => showDialog<void>(
      context: context,
      builder: (_) => const _UpdateDialog(),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      child: collapsed
          ? IconButton(
              tooltip: label,
              onPressed: open,
              color: color,
              icon: const Icon(Icons.system_update_alt_rounded, size: 18),
            )
          : TextButton.icon(
              onPressed: open,
              style: TextButton.styleFrom(foregroundColor: color),
              icon: const Icon(Icons.system_update_alt_rounded, size: 18),
              label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
    );
  }
}

class _UpdateDialog extends ConsumerWidget {
  const _UpdateDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(updateServiceProvider).current;
    final state = ref.watch(updateProvider);
    final notifier = ref.read(updateProvider.notifier);
    final next = state.update?.version;
    final message = switch (state.stage) {
      UpdateStage.idle => 'You have version $version.',
      UpdateStage.checking => 'Checking for updates…',
      UpdateStage.upToDate => 'You have the latest version, $version.',
      UpdateStage.available when state.installable =>
        'Version $next is available. You have $version.',
      UpdateStage.available =>
        'Version $next is available. You have $version. This copy cannot '
            'replace itself, so install the new version from the download '
            'page.',
      UpdateStage.downloading =>
        'Downloading version $next. You can keep working.',
      UpdateStage.ready =>
        'Version $next is ready. VaultBoard will close and open again. '
            'Your boards are kept.',
    };
    final (String, VoidCallback?) action = switch (state.stage) {
      UpdateStage.idle ||
      UpdateStage.upToDate => ('Check now', notifier.check),
      UpdateStage.checking => ('Check now', null),
      UpdateStage.available when state.installable => (
        'Download update',
        notifier.download,
      ),
      UpdateStage.available => (
        'Open download page',
        () => UpdateService.openDownloadPage().ignore(),
      ),
      UpdateStage.downloading => ('Restart and update', null),
      UpdateStage.ready => ('Restart and update', notifier.restart),
    };

    return AlertDialog(
      backgroundColor: VaultColors.surfaceRaised,
      scrollable: true,
      title: const Text('Updates'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(liveRegion: true, child: Text(message)),
            if (state.stage == UpdateStage.downloading) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: state.progress),
            ],
            if (state.error case final error?) ...[
              const SizedBox(height: 12),
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Check when VaultBoard starts'),
              subtitle: const Text(
                'Asks GitHub for the latest version. Your boards are never '
                'sent.',
              ),
              value: state.automatic,
              onChanged: notifier.setAutomatic,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(onPressed: action.$2, child: Text(action.$1)),
      ],
    );
  }
}
