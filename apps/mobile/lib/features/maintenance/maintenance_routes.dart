import 'package:go_router/go_router.dart';

import 'meters_screen.dart';
import 'work_orders_screen.dart';

const String kMaintenanceOrdersPath = '/maintenance/my-orders';

/// The path prefix of the card-scoped screens of the module: the meters of
/// one asset card (`<prefix>/:cardId/meters`). The prefix is named so the
/// next slice (the equipment picker) can link to a card's meters without
/// repeating the literal path.
const String kMaintenanceMeterRoutePrefix = '/maintenance/cards';

/// The path of the meters of one asset card.
const String kMaintenanceMetersPath =
    '$kMaintenanceMeterRoutePrefix/:cardId/meters';

/// The routes of the `maintenance` module; registered only when the tenant
/// has the module installed (see `kFeatureRegistry` in
/// `navigation_bootstrap.dart`).
List<RouteBase> maintenanceRoutes() => [
  GoRoute(
    path: kMaintenanceOrdersPath,
    builder: (context, state) => const WorkOrdersScreen(),
  ),
  GoRoute(
    path: kMaintenanceMetersPath,
    builder: (context, state) =>
        MetersScreen(cardId: state.pathParameters['cardId'] ?? ''),
  ),
];
