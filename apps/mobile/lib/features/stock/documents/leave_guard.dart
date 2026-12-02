/// Asks before an unsaved form is left: app bar arrow, system back and gesture
/// (PopScope), and the web's Back, which no PopScope sees.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../i18n/i18n.dart';
import '../../../shared/sheet_back_guard.dart';
import 'document_form_controller.dart';
import 'document_form_screen.dart' show kStockDocumentsPath;

class LeaveGuard extends StatefulWidget {
  const LeaveGuard({super.key, required this.controller, required this.child});

  final DocFormController? controller;
  final Widget child;

  @override
  State<LeaveGuard> createState() => _LeaveGuardState();
}

class _LeaveGuardState extends State<LeaveGuard> {
  VoidCallback? _release;
  bool _asking = false;

  bool get _unsaved => widget.controller?.hasUnsavedChanges ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _release ??= takeBrowserBack(
      context,
      () => unawaited(_ask()),
      when: () => _unsaved,
    );
  }

  @override
  void dispose() {
    _release?.call();
    super.dispose();
  }

  /// Stay (also Back or a tap outside) is null, Save draft true, Discard false.
  Future<void> _ask() async {
    final c = widget.controller!;
    if (_asking || c.busy) return;
    _asking = true;
    final release = takeBrowserBack(
      context,
      Navigator.of(context, rootNavigator: true).pop,
    );
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        Widget action(String name, bool? result, {bool enabled = true}) =>
            TextButton(
              key: Key('stock-doc-leave-$name'),
              onPressed: enabled ? () => Navigator.of(ctx).pop(result) : null,
              child: Text(tr('stock.doc.leave.$name')),
            );
        return AlertDialog(
          key: const Key('stock-doc-leave'),
          title: Text(tr('stock.doc.leave.title')),
          content: c.canSend ? null : Text(tr('stock.doc.leave.incomplete')),
          actions: [
            action('stay', null),
            action('discard', false),
            action('save', true, enabled: c.canSend),
          ],
        );
      },
    ).whenComplete(release);
    _asking = false;
    if (save == null || !mounted) return;
    if (save) {
      // Else the web engine throws when the refocused field turns read-only.
      FocusManager.instance.primaryFocus?.unfocus();
      await c.save();
      if (!mounted || c.hasUnsavedChanges) return;
    }
    final router = GoRouter.of(context);
    router.canPop() ? router.pop() : router.go(kStockDocumentsPath);
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !_unsaved,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_ask());
    },
    child: widget.child,
  );
}
