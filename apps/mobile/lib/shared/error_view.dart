/// The one error view of the phone app (T-5456): the text centred, 16 px
/// at the sides, and "Try again" as an outlined button.
///
/// Every error of the app shows through this view -- the four bootstrap
/// failures (`bootstrap/error_screens.dart`) and the states of the
/// renderer (`renderers/renderer_state_view.dart`). One view, one place
/// where the frame of an error is decided.
library;

import 'package:flutter/material.dart';

import '../i18n/i18n.dart';

/// The container of the view -- the key a widget test asserts on.
const Key errorViewKey = Key('error-view');

/// The outlined "Try again" button.
const Key errorViewRetryKey = Key('error-view-retry');

/// The padding of the view — 16 px at the sides.
const Key errorViewPaddingKey = Key('error-view-padding');

class ErrorView extends StatelessWidget {
  const ErrorView({
    super.key,
    required this.title,
    this.message,
    this.onRetry,
    this.action,
  });

  /// The headline of the error (a word, never a code).
  final String title;

  /// The sentence under the headline; null when the error has none.
  final String? message;

  /// The "Try again" action; null when the error cannot be retried (the
  /// offered [action] is used then, if any).
  final VoidCallback? onRetry;

  /// The action of an error that is not a retry (the sign-in screen of the
  /// bootstrap failure "company not found").
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      key: errorViewKey,
      child: SingleChildScrollView(
        child: Padding(
          key: errorViewPaddingKey,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
              if (onRetry != null) ...[
                const SizedBox(height: 24),
                OutlinedButton(
                  key: errorViewRetryKey,
                  onPressed: onRetry,
                  child: Text(tr('error.view.tryAgain')),
                ),
              ] else if (action != null) ...[
                const SizedBox(height: 24),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
