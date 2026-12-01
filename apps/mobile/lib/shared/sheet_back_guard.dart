/// A sheet is no browser history entry: without this, the web's Back left the
/// page under it and dropped the form. (Android's own back pops the sheet.)
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

final List<VoidCallback> _openSheets = [];

Future<T?> showBackClosableSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool isScrollControlled = false,
}) {
  final router = GoRouter.maybeOf(context);
  final navigator = Navigator.of(context);
  void close() {
    navigator.pop();
    // The browser has already stepped back: put the current page on top again.
    final here = router?.routeInformationParser.restoreRouteInformation(
      router.routerDelegate.currentConfiguration,
    );
    if (here != null) {
      SystemNavigator.routeInformationUpdated(uri: here.uri, state: here.state);
    }
  }

  _openSheets.add(close);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    builder: builder,
  ).whenComplete(() => _openSheets.remove(close));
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
    if (_openSheets.isEmpty) return Future.value(false);
    _openSheets.removeLast()();
    return Future.value(true);
  }

  @override
  Widget build(BuildContext _) => widget.child;
}
