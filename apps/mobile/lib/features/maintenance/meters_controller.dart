/// Drives the meter readings of an asset card on the phone (REQ-923 part 2,
/// BP-MAINTENANCE-28): the card's meters with the last reading of each, and
/// the entry of one reading. Online only: nothing is cached or queued.
library;

import 'package:flutter/foundation.dart';

import '../../api/api_error.dart';
import '../../api/client_key.dart';
import '../../renderers/renderer_state.dart';
import 'meters_api.dart';
import 'meters_models.dart';
import 'meters_refusal.dart';

/// The outcome of one entry: the created reading, or the refusal of the
/// server (the two answers the caller has to show).
sealed class MeterSubmitOutcome {
  const MeterSubmitOutcome();
}

/// The reading was entered.
final class MeterSubmitOk extends MeterSubmitOutcome {
  const MeterSubmitOk(this.reading);

  final MeterReading reading;
}

/// The server refused the entry (or the client did, before the request).
final class MeterSubmitRefused extends MeterSubmitOutcome {
  const MeterSubmitRefused(this.refusal);

  final MeterRefusal refusal;
}

class MetersController extends ChangeNotifier {
  MetersController(this.api);

  final MetersApi api;

  RendererState<CardMeters> state = const RendererLoading();
  bool _disposed = false;
  int _generation = 0;

  /// The idempotency key of the entry that is open now, and the body it was
  /// made for. One key per open entry: a retry of the same entry reuses it
  /// (the server answers the first one instead of writing twice), a changed
  /// body makes a new one (the server refuses the same key with another
  /// body) and a success clears it.
  String? _entryKey;
  String? _entryBody;

  Future<void> load(String cardId) async {
    final generation = ++_generation;
    state = const RendererLoading();
    _notify();
    RendererState<CardMeters> next;
    try {
      next = RendererContent(data: await api.cardMeters(cardId));
    } on ApiError catch (e) {
      next = rendererStateForError(e);
    } on FormatException {
      next = const RendererFetchFailure();
    } on TypeError {
      next = const RendererFetchFailure();
    }
    if (_disposed || generation != _generation) return;
    state = next;
    _notify();
  }

  /// Enters one reading of [meter]. Answers the created reading or the
  /// refusal; a transport failure or an unreadable answer is raised to the
  /// caller (it is not a refusal of the entry).
  Future<MeterSubmitOutcome> submit(
    MeterRow meter, {
    required String value,
    String? note,
    bool correction = false,
    String? readAt,
  }) async {
    if (!isValidMeterValue(value)) {
      return const MeterSubmitRefused(MeterRefusal.valueInvalid);
    }
    // The meter is part of the entry: the server scopes an idempotency key
    // to the tenant, not to the meter, so a key another meter would carry
    // is refused with `idempotency_key_reuse`.
    final body = '${meter.id}|$value|${note ?? ''}|$correction|${readAt ?? ''}';
    if (_entryKey == null || _entryBody != body) {
      _entryKey = newClientKey();
      _entryBody = body;
    }
    try {
      final reading = await api.enterReading(
        meter.id,
        value: value,
        key: _entryKey!,
        readAt: readAt,
        note: note,
        correction: correction,
      );
      // The entry is done: the next one starts with a new key.
      _entryKey = null;
      _entryBody = null;
      return MeterSubmitOk(reading);
    } on ApiError catch (e) {
      // The key stays: a retry of the same entry reuses it.
      return MeterSubmitRefused(_refusalOf(e));
    }
  }

  /// The refusal an API error stands for. The 404 of a module path is the
  /// client's "module not available" answer, which here is the same
  /// "not found" the route answers for an unknown id (one body, INV-5).
  MeterRefusal _refusalOf(ApiError error) => switch (error) {
    ValidationError(:final reason) => MeterRefusal.fromReason(reason),
    ConflictError(:final reason) => MeterRefusal.fromReason(reason),
    ForbiddenError() => MeterRefusal.forbidden,
    NotFoundError() => MeterRefusal.notFound,
    ModuleNotAvailableError() => MeterRefusal.notFound,
    _ => MeterRefusal.unknown,
  };

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
