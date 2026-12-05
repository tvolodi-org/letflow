/// Calls of the stock document routes the phone uses. There is deliberately
/// no method for `/post`, `/check`, `/reverse` or `/cancel`: the phone never
/// posts.
library;

import '../../../api/api_client.dart';
import 'document_draft.dart';
import 'document_kinds.dart';
import 'negative_balance.dart' show kMeAccessPath;

const String kStockDocumentsApi = '/api/v1/modules/stock/documents';
const String kStockVoiceDocumentsApi = '/api/v1/modules/stock/voice/documents';

class DocSummary {
  const DocSummary({
    required this.id,
    required this.kind,
    required this.state,
    this.number,
    this.eventTime,
  });

  final String id;
  final String kind;
  final String state;
  final String? number;
  final String? eventTime;
}

class DocPage {
  const DocPage({required this.rows, this.nextCursor});

  final List<DocSummary> rows;
  final String? nextCursor;
}

class StockDocumentsApi {
  StockDocumentsApi(this._client);

  final WriteCapableHttpGateway _client;

  /// The caller's tenant user id (`GET /me/access`), which an employee
  /// record links to; null when the answer carries none.
  Future<String?> currentUserId() async {
    final body = (await _client.get(kMeAccessPath)).data;
    final id = body is Map ? body['user_id'] : null;
    return id is String && id.isNotEmpty ? id : null;
  }

  Future<DocPage> list({DocKind? kind, String? cursor}) async {
    final response = await _client.get(
      kStockDocumentsApi,
      queryParameters: {
        'state': 'draft',
        'kind': ?kind?.wire,
        'cursor': ?cursor,
      },
    );
    final body = response.data;
    if (body is! Map || body['rows'] is! List) {
      throw const MalformedDocumentAnswer();
    }
    final rows = <DocSummary>[];
    for (final raw in body['rows'] as List) {
      if (raw is! Map || raw['id'] is! String) {
        throw const MalformedDocumentAnswer();
      }
      String? text(Object? v) => v is String ? v : null;
      rows.add(
        DocSummary(
          id: raw['id'] as String,
          kind: text(raw['kind']) ?? '',
          state: text(raw['state']) ?? '',
          number: text(raw['number']),
          eventTime: text(raw['event_time']),
        ),
      );
    }
    final next = body['next_cursor'];
    return DocPage(rows: rows, nextCursor: next is String ? next : null);
  }

  Future<DocDraft> fetch(String id) async =>
      DocDraft.fromServer((await _client.get(_path(id))).data);

  Future<DocDraft> save(DocDraft draft, {String? key}) async =>
      DocDraft.fromServer(
        (await _client.postWithKey(
          kStockDocumentsApi,
          data: draft.toBody(),
          key: key,
        )).data,
      );

  /// Creates a draft from a queued body (offline queue replay).
  Future<void> createFromBody(Map<String, dynamic> body, String key) async {
    await _client.postWithKey(kStockDocumentsApi, data: body, key: key);
  }

  Future<DocDraft> replace(String id, DocDraft draft) async =>
      DocDraft.fromServer(
        (await _client.put(_path(id), data: draft.toBody())).data,
      );

  Future<void> discard(String id) async {
    await _client.delete(_path(id));
  }

  Future<DocDraft> issue(String id, {String? key}) async => DocDraft.fromServer(
    (await _client.postWithKey('${_path(id)}/issue', key: key)).data,
  );

  /// T-3625: the typed "Провести" (`POST /voice/documents/:id/post-direct`):
  /// issue and complete the caller's own post task in one call, the same
  /// server action as the voice command. Answers `outcome` and `reason`.
  Future<({String outcome, String? reason})> postDirect(
    String id, {
    String? key,
  }) async {
    final body = (await _client.postWithKey(
      '$kStockVoiceDocumentsApi/${Uri.encodeComponent(id)}/post-direct',
      key: key,
    )).data;
    final outcome = body is Map ? body['outcome'] : null;
    if (outcome is! String) throw const MalformedDocumentAnswer();
    final reason = body['reason'];
    return (outcome: outcome, reason: reason is String ? reason : null);
  }

  String _path(String id) => '$kStockDocumentsApi/${Uri.encodeComponent(id)}';
}
