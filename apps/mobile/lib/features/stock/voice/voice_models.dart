/// The answer of the stock voice routes (runbook `stock-voice.md`). The parser
/// is total: a wrong shape throws [MalformedStockAnswer]. The quantity stays a
/// string, never a number.
library;

import 'package:flutter/foundation.dart';

import '../count_models.dart';
import '../documents/document_pickers.dart' show codeNameLabel;

/// The line cap of the voice design: a phrase never adds an 11th line.
const int kVoiceMaxLines = 10;

@immutable
class VoiceItem {
  const VoiceItem({
    required this.id,
    required this.code,
    required this.name,
    required this.baseUnit,
  });

  final String id;
  final String code;
  final String name;
  final String baseUnit;

  String get label => codeNameLabel(code, name);
}

@immutable
class VoicePlace {
  const VoicePlace({required this.id, required this.code, required this.name});

  final String id;
  final String code;
  final String name;

  String get label => codeNameLabel(code, name);
}

@immutable
class VoiceDraft {
  const VoiceDraft({
    required this.kind,
    required this.items,
    this.location,
    this.toLocation,
    this.quantity,
    this.transcript = '',
    this.notice,
    this.lineStatus,
    this.command,
  });

  final String kind;
  final List<VoiceItem> items;
  final VoicePlace? location;
  final VoicePlace? toLocation;
  final String? quantity;
  final String transcript;
  final String? notice;

  /// T-3629 `lines` contract (`lines_version` 1): the status of the ONE line
  /// a «добавь позицию» phrase asks for (`ok`, `choose`, `no_quantity`,
  /// `not_found`); null for an answer of the old shape.
  final String? lineStatus;

  /// T-3582: `post` when the server heard the exact post command.
  final String? command;

  bool get isPostCommand => command == 'post';

  /// T-3627: `save` when the server heard the exact save phrase.
  bool get isSaveCommand => command == 'save';

  bool get addsLine => lineStatus != null;

  bool get modelOff => notice == 'llm_off';

  factory VoiceDraft.fromJson(Object? body) {
    if (body is! Map) throw const MalformedStockAnswer();
    final kind = body['kind'];
    final items = body['items'];
    final quantity = body['quantity'];
    final notice = body['notice'];
    final transcript = body['transcript'];
    if (kind is! String || items is! List) throw const MalformedStockAnswer();
    if (quantity != null && quantity is! String) {
      throw const MalformedStockAnswer();
    }
    if (notice != null && notice is! String) {
      throw const MalformedStockAnswer();
    }
    if (transcript != null && transcript is! String) {
      throw const MalformedStockAnswer();
    }
    return VoiceDraft(
      kind: kind,
      items: [for (final raw in items) _item(raw)],
      location: _place(body['location']),
      toLocation: _place(body['to_location']),
      quantity: quantity as String?,
      transcript: (transcript as String?) ?? '',
      notice: notice as String?,
      lineStatus: _lineStatus(body['lines']),
      command: body['command'] is String ? body['command'] as String : null,
    );
  }

  static String? _lineStatus(Object? lines) {
    if (lines is! List || lines.isEmpty) return null;
    final first = lines.first;
    final status = first is Map ? first['status'] : null;
    return status is String ? status : null;
  }

  static String _text(Object? v) => v is String ? v : '';

  static VoiceItem _item(Object? raw) {
    if (raw is! Map || raw['id'] is! String) {
      throw const MalformedStockAnswer();
    }
    return VoiceItem(
      id: raw['id'] as String,
      code: _text(raw['code']),
      name: _text(raw['name']),
      baseUnit: _text(raw['base_unit']),
    );
  }

  static VoicePlace? _place(Object? raw) {
    if (raw == null) return null;
    if (raw is! Map || raw['id'] is! String) {
      throw const MalformedStockAnswer();
    }
    return VoicePlace(
      id: raw['id'] as String,
      code: _text(raw['code']),
      name: _text(raw['name']),
    );
  }
}

/// T-3582 the answer of `post-intent`: the text to show and read, the one-time
/// token (60 s) and nothing else; the summary comes from the STORED document.
@immutable
class PostIntent {
  const PostIntent({required this.token, required this.spoken});
  final String token;
  final String spoken;

  factory PostIntent.fromJson(Object? body) {
    if (body is! Map || body['token'] is! String || body['spoken'] is! String) {
      throw const MalformedStockAnswer();
    }
    return PostIntent(
      token: body['token'] as String,
      spoken: body['spoken'] as String,
    );
  }
}
