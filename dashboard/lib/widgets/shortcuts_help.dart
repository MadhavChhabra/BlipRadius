import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets.dart';

Future<void> showShortcutsHelp(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _ShortcutsHelpDialog(),
  );
}

class _ShortcutsHelpDialog extends StatelessWidget {
  const _ShortcutsHelpDialog();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        // Only scrolls on windows too short to hold the list.
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(child: Text('Keyboard shortcuts', style: context.t.section)),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ]),
              ..._group(context, 'Anywhere', [
                ([modKey, 'K'], '+', 'Search'),
                ([modKey, '/'], '+', 'Show these shortcuts'),
                (['Esc'], '', 'Close'),
              ]),
              ..._group(context, 'In search', [
                (['Up', 'Down'], '/', 'Move'),
                (['Enter'], '', 'Open'),
              ]),
              ..._group(context, 'On the estate map', [
                (['Drag'], '', 'Pan'),
                (['Scroll'], '', 'Zoom'),
                (['Click'], '', "Show an API's blast radius"),
                (['Double-click'], '', 'Open it in the API hub'),
                (['Esc'], '', 'Back to the whole estate'),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _group(
          BuildContext context, String title, List<(List<String>, String, String)> rows) =>
      [
        const SizedBox(height: 14),
        Text(title, style: context.t.heading),
        const SizedBox(height: 4),
        for (final (keys, join, description) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3.5),
            child: Row(children: [
              SizedBox(
                width: 130,
                child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                  for (final (i, k) in keys.indexed) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(join, style: context.t.caption),
                      ),
                    KeyCap(k),
                  ],
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(description, style: context.t.small)),
            ]),
          ),
      ];
}
