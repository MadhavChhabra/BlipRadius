import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import '../util/file_upload.dart';
import '../widgets.dart';

/// Whether a dependency is confirmed, assumed or already broken.
enum Evidence {
  breaking,

  /// A breaking change is in flight, but whether this one uses what changed is not known.
  mayBreak,
  confirmed,
  unknown;

  static Evidence of({required bool atRisk, required bool proven}) => atRisk
      ? (proven ? breaking : mayBreak)
      : (proven ? confirmed : unknown);

  Tag get tag => switch (this) {
        breaking => const Tag('Breaking', tone: Tone.breaking, verdict: true),
        mayBreak => const Tag('May break', tone: Tone.unknown, verdict: true),
        confirmed => const Tag('Confirmed', icon: Icons.check),
        unknown => const Tag('Unknown', tone: Tone.unknown, verdict: true),
      };
}

/// What an edge says it uses, without the server's placeholder for "no detail".
List<String> knownUses(List<String> via) => [
      for (final v in via)
        if (v.trim().isNotEmpty && v.trim() != '*' && v.trim().toLowerCase() != 'whole api') v,
    ];

/// One dependency: who, what they use, whether that is confirmed, and how to reach them.
class ConnectionRow extends StatelessWidget {
  final String name;
  final String layer;
  final Evidence? evidence;

  /// What they use, one line each: "GET /orders/{id} · status, amount".
  final List<String> uses;
  final String? note;
  final String? team;
  final List<String> reviewers;
  final String? slack;
  final String? repo;
  final VoidCallback? onTap;

  /// Shows at most this many lines of [uses].
  final int maxUses;

  /// Leaves the gutter a full-bleed panel needs. Off where the parent already has padding.
  final bool inset;

  const ConnectionRow({
    super.key,
    required this.name,
    this.layer = 'UNKNOWN',
    this.evidence,
    this.uses = const [],
    this.note,
    this.team,
    this.reviewers = const [],
    this.slack,
    this.repo,
    this.onTap,
    this.maxUses = 3,
    this.inset = true,
  });

  @override
  Widget build(BuildContext context) {
    final people = [if (team != null && team != '?') team!, ...reviewers.map(personName)];
    final hasActions = slack != null || repo != null || reviewers.isNotEmpty;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset ? 8 : 0),
      child: Tappable(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: inset ? 10 : 4, vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              LayerMark(layer),
              const SizedBox(width: 10),
              Expanded(
                child: Text(name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.label),
              ),
              if (evidence != null) ...[const SizedBox(width: 8), evidence!.tag],
            ]),
            Padding(
              padding: const EdgeInsets.only(left: 19, top: 2),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final line in uses.take(maxUses))
                  Text(line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.t.monoSmall),
                if (uses.length > maxUses)
                  Text('and ${uses.length - maxUses} more', style: context.t.caption),
                if (note != null) Text(note!, style: context.t.caption),
                if (people.isNotEmpty || hasActions)
                  Row(children: [
                    Expanded(
                      child: Text(people.isEmpty ? 'No owner on record' : people.join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.t.caption.copyWith(
                              color: people.isEmpty
                                  ? context.c.textMuted
                                  : context.c.textSecondary)),
                    ),
                    if (hasActions)
                      _Contact(slack: slack, repo: repo, reviewers: reviewers),
                  ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Contact extends StatelessWidget {
  final String? slack;
  final String? repo;
  final List<String> reviewers;
  const _Contact({required this.slack, required this.repo, required this.reviewers});

  @override
  Widget build(BuildContext context) {
    final mentions = reviewers.map((r) => '@${personName(r)}').join(' ');
    final small = IconButton.styleFrom(
        minimumSize: const Size(28, 26), fixedSize: const Size(28, 26), iconSize: 15);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (slack != null)
        IconButton(
          style: small,
          tooltip: 'Open $slack in Slack',
          icon: const Icon(Icons.forum_outlined),
          onPressed: () => openExternal('https://slack.com/app_redirect?channel='
              '${Uri.encodeComponent(slack!.replaceFirst('#', ''))}'),
        ),
      if (mentions.isNotEmpty)
        IconButton(
          style: small,
          tooltip: 'Copy $mentions',
          icon: const Icon(Icons.alternate_email),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: mentions));
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text('Copied $mentions')));
            }
          },
        ),
      if (repo != null)
        IconButton(
          style: small,
          tooltip: 'Open $repo',
          icon: const Icon(Icons.open_in_new),
          onPressed: () =>
              openExternal(repo!.startsWith('http') ? repo! : 'https://github.com/$repo'),
        ),
    ]);
  }
}

/// "GET /orders/{id}" with the method set apart, or "Whole API" for calls not tied to one.
class EndpointLabel extends StatelessWidget {
  final String endpoint;
  final bool strong;
  final int? maxLines;
  const EndpointLabel(this.endpoint, {super.key, this.strong = false, this.maxLines = 1});

  @override
  Widget build(BuildContext context) {
    final text = endpoint.trim();
    if (text.isEmpty || text == '*') return Text('Whole API', style: context.t.label);
    final split = text.indexOf(' ');
    final base = context.t.mono.copyWith(fontWeight: strong ? FontWeight.w500 : null);
    return Text.rich(
      TextSpan(children: [
        if (split > 0)
          TextSpan(
              text: '${text.substring(0, split)} ',
              style: base.copyWith(color: context.c.textMuted, fontWeight: FontWeight.w500)),
        TextSpan(text: split > 0 ? text.substring(split + 1) : text),
      ]),
      style: base,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}
