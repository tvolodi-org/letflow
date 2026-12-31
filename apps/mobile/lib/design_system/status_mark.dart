/// The status mark: a word in a pill, never a colour alone and never a code
/// (T-5456). The mobile tier has no `StatusPill` of its own yet -- this is
/// the one the process screen and the count list show their state with.
///
/// The colours come from the theme (`colorScheme`), never from a literal:
/// the pill is the app's own paper-raised with the current colour as the
/// border, the word in ink.
library;

import 'package:flutter/material.dart';

class StatusMark extends StatelessWidget {
  const StatusMark({super.key, required this.text, this.textKey});

  /// The word of the state ("Active", "Counting", ...).
  final String text;

  /// The key of the word inside the pill -- a test asserts on the word,
  /// not on the pill.
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: scheme.outline),
      ),
      child: Text(
        text,
        key: textKey,
        style: theme.textTheme.labelLarge?.copyWith(color: scheme.onPrimaryContainer),
      ),
    );
  }
}
