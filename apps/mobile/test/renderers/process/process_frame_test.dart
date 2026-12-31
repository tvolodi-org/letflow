// T-5456: the process screen has a frame: a title bar with the name of the
// process and a Back button, 16 px at the sides, the state as a mark, the
// current step by its NAME and the events in words (an unknown event shows
// the general word, never its code).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/design_system/design_system.dart';
import 'package:letflow/i18n/ui_locale.dart';
import 'package:letflow/renderers/process/process.dart';

import '../../support/fake_http_gateway.dart';
import '../../support/load_test_catalogue.dart';

const String _instancePath = '/api/v1/instances/i1';
const String _definitionPath = '/api/v1/definitions/d1';

FakeHttpGateway _gateway({String eventType = 'NODE_ENTERED'}) {
  return FakeHttpGateway()
    ..getResponses[_instancePath] = ScriptedResponse(
      data: {
        'instance_id': 'i1',
        'definition_id': 'd1',
        'status': 'ACTIVE',
        'started_at': '2026-01-01T00:00:00Z',
      },
    )
    ..getResponses['$_instancePath/timeline'] = ScriptedResponse(
      data: {
        'items': [
          {
            'event_id': 'ev-1',
            'event_type': eventType,
            'node_id': 'review',
            'timestamp': '2026-01-01T00:00:00Z',
            'actor_display_name': 'Aida',
          },
        ],
        'next_cursor': null,
      },
    )
    ..getResponses[_definitionPath] = ScriptedResponse(
      data: {
        'id': 'd1',
        'name': 'Onboarding',
        'graph': {
          'nodes': [
            {'id': 'review', 'label': 'Review order'},
          ],
        },
      },
    );
}

void main() {
  setUpAll(loadTestMessageCatalogue);
  tearDown(() => setUserUiLocale(null));

  testWidgets(
    'the screen has a title bar with the name of the process and a Back button',
    (t) async {
      setUserUiLocale('ru');
      final gateway = _gateway();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            instanceDetailControllerProvider.overrideWith(
              (ref, id) =>
                  InstanceDetailController(client: gateway, instanceId: id),
            ),
          ],
          child: const MaterialApp(home: ProcessInstanceScreen(instanceId: 'i1')),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      final title = find.byKey(const Key('process-instance-title'));
      expect(title, findsOneWidget);
      expect(t.widget<Text>(title).data, 'Onboarding');
      expect(find.byKey(const Key('process-instance-back')), findsOneWidget);
    },
  );

  testWidgets('the state is a mark and the sides have 16 px', (t) async {
    setUserUiLocale('ru');
    final gateway = _gateway();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          instanceDetailControllerProvider.overrideWith(
            (ref, id) =>
                InstanceDetailController(client: gateway, instanceId: id),
          ),
        ],
        child: const MaterialApp(home: ProcessInstanceScreen(instanceId: 'i1')),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    // The state is a mark (a pill), not a line of text at the edge.
    expect(find.byType(StatusMark), findsOneWidget);
    expect(t.widget<Text>(find.byKey(instanceStatusKey)).data, 'Активно');

    final body = t.widget<Padding>(find.byKey(const Key('process-instance-body')));
    expect(body.padding, const EdgeInsets.symmetric(horizontal: 16));
  });

  testWidgets('the current step is shown by its name, not by its id', (t) async {
    setUserUiLocale('ru');
    final gateway = _gateway();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          instanceDetailControllerProvider.overrideWith(
            (ref, id) =>
                InstanceDetailController(client: gateway, instanceId: id),
          ),
        ],
        child: const MaterialApp(home: ProcessInstanceScreen(instanceId: 'i1')),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    expect(
      t.widget<Text>(find.byKey(instanceCurrentStepKey)).data,
      'Review order',
    );
    expect(find.text('review'), findsNothing);
  });

  testWidgets('an event is shown in words', (t) async {
    setUserUiLocale('ru');
    final gateway = _gateway();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          instanceDetailControllerProvider.overrideWith(
            (ref, id) =>
                InstanceDetailController(client: gateway, instanceId: id),
          ),
        ],
        child: const MaterialApp(home: ProcessInstanceScreen(instanceId: 'i1')),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    expect(find.text('Шаг начат'), findsOneWidget);
    expect(find.text('NODE_ENTERED'), findsNothing);
  });

  testWidgets('an unknown event shows the general word, never its code', (t) async {
    setUserUiLocale('ru');
    final gateway = _gateway(eventType: 'SOMETHING_NEW');
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          instanceDetailControllerProvider.overrideWith(
            (ref, id) =>
                InstanceDetailController(client: gateway, instanceId: id),
          ),
        ],
        child: const MaterialApp(home: ProcessInstanceScreen(instanceId: 'i1')),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    expect(find.text('Событие'), findsOneWidget);
    expect(find.text('SOMETHING_NEW'), findsNothing);
  });
}
