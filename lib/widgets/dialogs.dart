import 'package:flutter/material.dart';

import '../theme.dart';

/// Simple one-line text prompt. Returns the trimmed text, or null if
/// cancelled.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? initial,
  String hint = '',
  String confirmLabel = 'Save',
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextPromptDialog(
    title: title,
    initial: initial,
    hint: hint,
    confirmLabel: confirmLabel,
  ),
);

class _TextPromptDialog extends StatefulWidget {
  final String title;
  final String? initial;
  final String hint;
  final String confirmLabel;

  const _TextPromptDialog({
    required this.title,
    required this.initial,
    required this.hint,
    required this.confirmLabel,
  });

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  final _focus = FocusNode();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Enter a name.');
      _focus.requestFocus();
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: VaultColors.surfaceRaised,
      title: Text(widget.title),
      content: SizedBox(
        width: 380,
        child: TextField(
          controller: _controller,
          focusNode: _focus,
          autofocus: true,
          decoration: InputDecoration(
            hintText: widget.hint,
            errorText: _error,
          ),
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}

/// Destructive-action confirmation. Returns true only on explicit confirm.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: VaultColors.surfaceRaised,
      scrollable: true,
      title: Text(title),
      content: SizedBox(width: 380, child: Text(message)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Board creation dialog: name plus accent color swatch picker.
class CreateBoardDialog extends StatefulWidget {
  const CreateBoardDialog({super.key});

  @override
  State<CreateBoardDialog> createState() => _CreateBoardDialogState();
}

class _CreateBoardDialogState extends State<CreateBoardDialog> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  int _colorIndex = 0;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name.');
      _focus.requestFocus();
      return;
    }
    Navigator.of(context).pop(
      (name: name, colorValue: VaultColors.boardPalette[_colorIndex].toARGB32()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: VaultColors.surfaceRaised,
      title: const Text('New board'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              focusNode: _focus,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Board name, e.g. "Q3 Launch"',
                errorText: _error,
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 18),
            Text('Accent color',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: VaultColors.textSecondary,
                    )),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              children: [
                for (var i = 0; i < VaultColors.boardPalette.length; i++)
                  Tooltip(
                    message: VaultColors.boardPaletteNames[i],
                    child: Semantics(
                      button: true,
                      selected: _colorIndex == i,
                      // Ink, not Container, so the focus highlight is visible.
                      child: Ink(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: VaultColors.boardPalette[i],
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _colorIndex == i
                                ? VaultColors.textPrimary
                                : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                        child: InkWell(
                          onTap: () => setState(() => _colorIndex = i),
                          customBorder: const CircleBorder(),
                          focusColor: Colors.black45,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Create')),
      ],
    );
  }
}
