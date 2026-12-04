/// The two stock voice routes (REQ-741) as the phone calls them. Both only
/// return a draft; the phone never posts anything through them.
library;

import 'dart:typed_data';

import '../../../api/api_client.dart';
import '../count_api.dart' show kStockBase;
import '../count_models.dart' show MalformedStockAnswer;
import 'voice_codec.dart';
import 'voice_models.dart';

const String kVoiceDraftPath = '$kStockBase/voice/draft';
const String kVoiceTranscribePath = '$kStockBase/voice/transcribe';
const String kVoiceDraftTextPath = '$kStockBase/voice/draft-text';

class StockVoiceApi {
  StockVoiceApi(this._client);

  final PostCapableHttpGateway _client;

  /// The file name and content type follow the bytes (MP4 from a phone or
  /// Safari, WebM from Chrome); the server sniffs the bytes itself.
  Future<VoiceDraft> draftAudio(
    Uint8List bytes,
    String lang, {
    String? kind,
  }) async {
    final format = audioUploadFormat(bytes);
    final response = await _client.post(
      kVoiceDraftPath,
      data: buildFileUploadFormData(
        bytes: bytes,
        fileName: format.fileName,
        contentType: format.contentType,
        partName: 'audio',
        fields: {'lang': lang, 'kind': ?kind},
      ),
    );
    return VoiceDraft.fromJson(response.data);
  }

  /// [text] is sent unchanged (no trim, no case change).
  Future<VoiceDraft> draftText(String text, String lang, {String? kind}) async {
    final response = await _client.post(
      kVoiceDraftTextPath,
      data: {'text': text, 'lang': lang, 'kind': ?kind},
    );
    return VoiceDraft.fromJson(response.data);
  }

  /// One field's phrase: the transcript and the matching records. Nothing is
  /// drafted and nothing saved (T-3657). Returns the raw JSON answer.
  Future<Object?> transcribe(
    Uint8List bytes,
    String lang,
    String target,
  ) async {
    final format = audioUploadFormat(bytes);
    final response = await _client.post(
      kVoiceTranscribePath,
      data: buildFileUploadFormData(
        bytes: bytes,
        fileName: format.fileName,
        contentType: format.contentType,
        partName: 'audio',
        fields: {'lang': lang, 'target': target},
      ),
    );
    return response.data;
  }

  /// T-3567 `POST /voice/transcribe` with `target` location: the likely
  /// places when the words match NO one code or name (`match` none); empty
  /// when the server found one place, or none. Never picks one itself.
  Future<List<VoicePlace>> placeCandidates(Uint8List bytes, String lang) async {
    final body = await transcribe(bytes, lang, 'location');
    if (body is! Map || body['match'] != 'none') return const [];
    final list = body['candidates'];
    if (list is! List) return const [];
    return [
      for (final raw in list)
        if (raw is Map && raw['id'] is String)
          VoicePlace(
            id: raw['id'] as String,
            code: raw['code'] is String ? raw['code'] as String : '',
            name: raw['name'] is String ? raw['name'] as String : '',
          ),
    ];
  }

  /// T-3582: the post command again, with the same audio; saves nothing.
  Future<PostIntent> postIntent(String id, Uint8List bytes, String lang) async {
    final format = audioUploadFormat(bytes);
    final response = await _client.post(
      '$kStockBase/voice/documents/$id/post-intent',
      data: buildFileUploadFormData(
        bytes: bytes,
        fileName: format.fileName,
        contentType: format.contentType,
        partName: 'audio',
        fields: {'lang': lang},
      ),
    );
    return PostIntent.fromJson(response.data);
  }

  /// The confirmation word as audio, or the big button when [bytes] is null.
  /// Returns the server's `outcome` (`posted`, `issued_not_posted`,
  /// `cancelled`, `refused`) and its `reason`.
  Future<(String, String?)> postConfirm(
    String id,
    String token,
    String lang, {
    Uint8List? bytes,
  }) async {
    final Object data;
    if (bytes == null) {
      data = {'token': token, 'by': 'button'};
    } else {
      final format = audioUploadFormat(bytes);
      data = buildFileUploadFormData(
        bytes: bytes,
        fileName: format.fileName,
        contentType: format.contentType,
        partName: 'audio',
        fields: {'lang': lang, 'token': token},
      );
    }
    final body = (await _client.post(
      '$kStockBase/voice/documents/$id/post-confirm',
      data: data,
    )).data;
    if (body is! Map || body['outcome'] is! String) {
      throw const MalformedStockAnswer();
    }
    final reason = body['reason'];
    return (body['outcome'] as String, reason is String ? reason : null);
  }
}
