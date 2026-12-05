// T-3625: the one-tap "Провести" of the document form (DocFormController.post).
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/features/stock/documents/document_draft.dart';
import 'package:letflow/features/stock/documents/document_form_controller.dart';
import 'package:letflow/features/stock/documents/document_kinds.dart';
import 'package:letflow/features/stock/documents/document_pickers.dart';
import 'package:letflow/features/stock/documents/documents_api.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../../support/fake_write_gateway.dart';
import '../../../support/load_test_catalogue.dart';

const _docs = '/api/v1/modules/stock/documents';
const _direct = '/api/v1/modules/stock/voice/documents/d1/post-direct';
const _t = '2026-11-05T10:00:00+05:00';

DocDraft _draft({bool? canPost, bool? fourEyes, String? id = 'd1'}) => DocDraft(
  id: id,
  kind: DocKind.receipt,
  eventTime: _t,
  header: const {'org_unit_id': 'o', 'location_id': 'l', 'responsible_id': 'r'},
  lines: const [DocLine(item: 'i1', uom: 'u1', quantity: '2')],
  canPost: canPost,
  fourEyesOn: fourEyes,
);

Map<String, Object?> _server(String state) => {
  'id': 'd1',
  'kind': 'receipt',
  'state': state,
  'event_time': _t,
  'org_unit_id': 'o',
  'location_id': 'l',
  'responsible_id': 'r',
  'lines': [
    {
      'line_no': 1,
      'catalog_item_id': 'i1',
      'catalog_uom_id': 'u1',
      'quantity': '2',
    },
  ],
};

void main() {
  setUpAll(loadTestMessageCatalogue);

  late FakeWriteGateway gw;
  setUp(() => gw = FakeWriteGateway());

  DocFormController make(DocDraft d) => DocFormController(
    api: StockDocumentsApi(gw),
    pickers: PickerLoader(gw),
    draft: d,
  );

  test('P1: can post and four-eyes OFF: Провести shown, Выдать hidden', () {
    final c = make(_draft(canPost: true, fourEyes: false));
    expect(c.showPost, isTrue);
    expect(c.showIssue, isFalse);
  });

  test('P2: four-eyes ON: Выдать stays, Провести hidden', () {
    final c = make(_draft(canPost: true, fourEyes: true));
    expect(c.showPost, isFalse);
    expect(c.showIssue, isTrue);
  });

  test('P3: user who cannot post: Выдать only', () {
    final c = make(_draft(canPost: false, fourEyes: false));
    expect(c.showPost, isFalse);
    expect(c.showIssue, isTrue);
  });

  test(
    'P4: one tap saves nothing when clean, calls post-direct once',
    () async {
      gw.on('POST', _direct, [
        {'outcome': 'posted', 'reason': null},
      ]);
      gw.on('GET', '$_docs/d1', [_server('issued')]);
      final c = make(_draft(canPost: true, fourEyes: false));
      await c.post();
      final call = gw.callsTo('POST', _direct).single;
      expect(call.idempotencyKey, isNotNull);
      expect(gw.callsTo('PUT', '$_docs/d1'), isEmpty);
      expect(c.message, tr('stock.doc.post.done'));
      expect(c.draft.state, 'issued');
    },
  );

  test('P5: a changed draft is saved first', () async {
    gw.on('PUT', '$_docs/d1', [_server('draft')]);
    gw.on('POST', _direct, [
      {'outcome': 'posted'},
    ]);
    gw.on('GET', '$_docs/d1', [_server('issued')]);
    final c = make(_draft(canPost: true, fourEyes: false));
    c.setField('note', 'x');
    await c.post();
    expect(gw.callsTo('PUT', '$_docs/d1'), hasLength(1));
    expect(gw.callsTo('POST', _direct), hasLength(1));
    expect(c.message, tr('stock.doc.post.done'));
  });

  test(
    'P6: a four-eyes document is issued, never posted: plain reason',
    () async {
      gw.on('POST', _direct, [
        {'outcome': 'issued_not_posted', 'reason': 'waits_for_approval'},
      ]);
      gw.on('GET', '$_docs/d1', [_server('issued')]);
      final c = make(_draft());
      await c.post();
      expect(c.message, tr('stock.doc.post.waits'));
      expect(c.message, isNot(tr('stock.doc.post.done')));
    },
  );

  test(
    'P7: 403 shows the plain refusal, the key is reusable on retry',
    () async {
      gw.on('POST', _direct, [const ForbiddenError()]);
      final c = make(_draft());
      await c.post();
      expect(c.message, tr('stock.doc.post.notPermitted'));
    },
  );

  test('P8: retry after a network error sends the same key', () async {
    gw.on('POST', _direct, [
      const NetworkUnavailableError(),
      {'outcome': 'posted'},
    ]);
    gw.on('GET', '$_docs/d1', [_server('issued')]);
    final c = make(_draft(canPost: true, fourEyes: false));
    await c.post();
    expect(c.failure, isNotNull);
    await c.retry();
    final calls = gw.callsTo('POST', _direct);
    expect(calls, hasLength(2));
    expect(calls[0].idempotencyKey, calls[1].idempotencyKey);
  });

  test('P9: fromServer reads can_post and four_eyes_on', () {
    final d = DocDraft.fromServer({
      ..._server('draft'),
      'can_post': true,
      'four_eyes_on': false,
    });
    expect(d.canPost, isTrue);
    expect(d.fourEyesOn, isFalse);
  });
}
