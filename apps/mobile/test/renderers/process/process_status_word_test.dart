// T-5429: the process screen (lib/renderers/process/process.dart) shows the
// instance status as a word, never its code.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/renderers/process/process.dart';

import '../../support/fake_http_gateway.dart';
import '../../support/load_test_catalogue.dart';

void main() {
  setUpAll(loadTestMessageCatalogue);
  tearDown(() => setUserUiLocale(null));

  testWidgets('the status is a word', (t) async {
    setUserUiLocale('ru');
    const path = '/api/v1/instances/i1';
    final gateway = FakeHttpGateway()
      ..getResponses[path] = ScriptedResponse(
        data: {
          'instance_id': 'i1',
          'status': 'ACTIVE',
          'started_at': '2026-01-01T00:00:00Z',
        },
      )
      ..getResponses['$path/timeline'] = ScriptedResponse(
        data: {'items': <Object>[], 'next_cursor': null},
      );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          instanceDetailControllerProvider.overrideWith(
            (ref, id) =>
                InstanceDetailController(client: gateway, instanceId: id),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: ProcessInstanceScreen(instanceId: 'i1')),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(instanceStatusKey)).data, 'Выполняется');
  });
}
