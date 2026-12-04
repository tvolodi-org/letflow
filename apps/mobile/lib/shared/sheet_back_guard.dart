/// A sheet is no browser history entry: without this, the web's Back left the
/// page under it and dropped the form. (Android's own back pops the sheet.)
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

/// What takes the web's Back before the router: an open sheet or dialog, or a
/// page with unsaved data. The latest is asked first; false passes Back on.
final List<bool Function()> _takers = [];

/// While registered (until the returned call) and [when] holds, the web's Back
/// runs [onBack] and leaves the current page where it is.
VoidCallback takeBrowserBack(
  BuildContext context,
  VoidCallback onBack, {
  bool Function()? when,
}) {
  final router = GoRouter.maybeOf(context);
  bool take() {
    if (!(when?.call() ?? true)) return false;
    onBack();
    // The browser has already stepped back: put the current page on top again.
    final here = router?.routeInformationParser.restoreRouteInformation(
      router.routerDelegate.currentConfiguration,
    );
    if (here != null) {
      SystemNavigator.routeInformationUpdated(uri: here.uri, state: here.state);
    }
    return true;
  }

  _takers.add(take);
  return () => _takers.remove(take);
}

Future<T?> showBackClosableSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool showDragHandle = false,
}) {
  final release = takeBrowserBack(context, Navigator.of(context).pop);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    showDragHandle: showDragHandle,
    builder: builder,
  ).whenComplete(release);
}

/// Must wrap the router: observers are asked in mount order, first taker wins.
class SheetBackScope extends StatefulWidget {
  const SheetBackScope({super.key, required this.child});

  final Widget child;

  @override
  State<SheetBackScope> createState() => _SheetBackScopeState();
}

class _SheetBackScopeState extends State<SheetBackScope>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) {
    return Future.value(_takers.reversed.any((take) => take()));
  }

  @override
  Widget build(BuildContext _) => widget.child;
}
