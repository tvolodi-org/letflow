// T-5429: the task screen (lib/renderers/task/task.dart) shows the status as a
// word in en, ru and kk, never its code.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/renderers/task/task.dart';

import '../../support/fake_post_capable_http_gateway.dart';
import '../../support/load_test_catalogue.dart';

const _words = {
  'en': ['Pending', 'Completed', 'Cancelled'],
  'ru': ['Ожидает', 'Завершено', 'Отменено'],
  'kk': ['Күтілуде', 'Аяқталды', 'Болдырылмады'],
};

void main() {
  setUpAll(loadTestMessageCatalogue);
  tearDown(() => setUserUiLocale(null));

  for (final locale in _words.keys) {
    for (final (i, status) in ['PENDING', 'COMPLETED', 'CANCELLED'].indexed) {
      testWidgets('$status is a word in $locale', (t) async {
        setUserUiLocale(locale);
        final gateway = FakePostCapableHttpGateway()
          ..getResponses['/api/v1/tasks/task-1'] = ScriptedResponse(
            data: {
              'id': 'task-1',
              'instance_id': 'instance-1',
              'node_id': 'node-1',
              'node_name': 'Review order',
              'status': status,
              'created_at': '2026-01-01T00:00:00Z',
              'updated_at': '2026-01-01T00:00:00Z',
            },
          );
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              taskDetailControllerProvider.overrideWith(
                (ref, id) => TaskDetailController(client: gateway, taskId: id),
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(body: TaskDetailScreen(taskId: 'task-1')),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(
          t.widget<Text>(find.byKey(taskStatusKey)).data,
          _words[locale]![i],
        );
      });
    }
  }
}
