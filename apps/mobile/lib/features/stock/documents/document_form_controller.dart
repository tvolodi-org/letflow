/// State of one document form (new or loaded). One request at a time: Save,
/// Discard and Issue are refused while another call is in flight, and no call
/// is retried by itself.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../api/api_error.dart';
import '../../../api/client_key.dart';
import '../../../auth/kv_store.dart';
import '../../../i18n/i18n.dart';
import '../../../offline/install_state.dart' show requestPersistentStorage;
import '../../../offline/offline_queue.dart';
import '../../../renderers/renderer_state.dart';
import '../../codes/codes_resolve.dart';
import '../voice/voice_models.dart';
import 'document_draft.dart';
import 'document_kinds.dart';
import 'document_pickers.dart';
import 'document_refusals.dart';
import 'documents_api.dart';
import 'negative_balance.dart';

class DocFormController extends ChangeNotifier {
  DocFormController({
    required this.api,
    required this.pickers,
    required this.draft,
    this.queue,
    this.replacesQueuedId,
    this.negativeCheck,
    this.choices,
  }) : _saved = draft;

  final KvStore? choices; // the values chosen last, per user
  String? _choiceKey;
  Map<String, String> _last = {};
  bool get hasChoices => _last.isNotEmpty;

  final Set<String> _proposed = {}; // proposals, not the person's choices
  static const _defaulted = {'org_unit', 'location_node', 'org_employee'};
  final Map<String, String> _listErrors = {};
  bool _notLinked = false;
  bool _defaultsDone = false;

  /// Edit and resend: the refused queue entry this draft replaces. It is
  /// removed only after the server accepted the draft or the new local copy
  /// was stored.
  final String? replacesQueuedId;

  /// Web only (PWA M3): a new draft saved without a network goes here. Null on
  /// Android / iOS (today's behaviour).
  final OfflineDraftQueue? queue;

  /// True after a Save was stored in the offline queue instead of sent.
  bool queuedLocally = false;

  /// REQ-840: the advisory negative-balance warning; null switches it off.
  final NegativeBalanceCheck? negativeCheck;

  /// Indexes of the lines that would take a balance below zero (a warning,
  /// never a block).
  Set<int> negativeLines = const {};
  int _negativeSeq = 0;

  final StockDocumentsApi api;
  final PickerLoader pickers;

  DocDraft draft;

  /// The draft as it was loaded, opened with its proposals, or last stored (on
  /// the server or in the offline queue): leaving it then loses nothing.
  DocDraft _saved;
  bool get hasUnsavedChanges =>
      editable &&
      !discarded &&
      jsonEncode(draft.toBody()) != jsonEncode(_saved.toBody());

  bool busy = false;
  bool discarded = false;

  /// A refusal text (stock reasons, 404), shown in the form.
  String? message;

  /// 403, 429, network and server failures (renderer states).
  RendererState<DocDraft>? failure;
  Future<void> Function()? _lastAction;

  /// Voice (REQ-747): items to choose among. While set, Save and Issue stay
  /// off. [voiceEpoch] changes when a draft fills lines, so the line editors
  /// are rebuilt with the new text.
  List<VoiceItem>? voiceChoices;
  String? _voiceQuantity;
  int voiceEpoch = 0;

  bool get hasPendingVoiceChoice => voiceChoices != null;

  final Map<String, List<PickerOption>> _options = {};
  final Map<String, String> labels = {};
  bool _dirty = false;
  bool _disposed = false;

  /// Idempotency key for the current save-new request; cleared on draft change or success.
  String? _saveKey;

  /// Idempotency key for the current issue request; cleared on draft change or success.
  String? _issueKey;

  /// Idempotency key for the current post request (T-3625); cleared on draft change or success.
  String? _postKey;

  void showMessage(String text) {
    message = text;
    _notify();
  }

  bool get editable => draft.isDraft;

  bool get canSend =>
      editable && !busy && draft.problems().isEmpty && !hasPendingVoiceChoice;

  /// A saved draft keeps its org unit (the server refuses a change).
  bool isLocked(String key) => draft.id != null && key == 'org_unit_id';

  /// The shown name of [id]: its cached code and name, else a plain
  /// 'unknown unit' and the like ([entity] picks the kind). Never the raw id.
  String labelOf(String id, String entity) {
    if (id.isEmpty) return '';
    final known = labels[id];
    if (known != null && known.isNotEmpty) return known;
    return tr('stock.doc.unknown.$entity');
  }

  final Set<String> _lookedUp = {};

  /// Every (entity, id) the draft shows: header pickers and line fields.
  Iterable<(String, String)> _shownIds() sync* {
    for (final f in draft.spec.fields) {
      final e = f.entity;
      final v = draft.value(f.key);
      if (f.input == FieldInput.pick && e != null && v.isNotEmpty) yield (e, v);
    }
    for (final l in draft.lines) {
      if (l.item.isNotEmpty) yield ('catalog_item', l.item);
      if (l.uom.isNotEmpty) yield ('catalog_uom', l.uom);
      if (l.lot.isNotEmpty) yield ('catalog_lot', l.lot);
    }
  }

  /// Reads the names of the ids the draft carries that no picker has loaded
  /// (a loaded document, a unit preset from an item's base unit). One lookup
  /// per id; a failed one leaves the 'unknown' text.
  Future<void> resolveNames() async {
    final todo = <(String, String)>[
      for (final (e, id) in _shownIds())
        if ((labels[id] ?? '').isEmpty && _lookedUp.add(id)) (e, id),
    ];
    if (todo.isEmpty) return;
    await Future.wait([
      for (final (e, id) in todo)
        () async {
          try {
            final o = await pickers.loadOne(e, id);
            if (o != null && o.label.isNotEmpty) labels[id] = o.label;
          } on Object {
            // stays unknown
          }
        }(),
    ]);
    _notify();
  }

  /// The server search of a picker; an error reaches the sheet (it shows it).
  Future<List<PickerOption>> searchOptions(
    String entity,
    String text, {
    String? itemId,
  }) async {
    final found = await pickers.search(entity, text, itemId: itemId);
    for (final o in found) {
      labels[o.id] = o.label;
    }
    return found;
  }

  Future<List<PickerOption>> options(String entity, {String? itemId}) async {
    final cacheKey = '$entity|${itemId ?? ''}';
    final cached = _options[cacheKey];
    if (cached != null) return cached;
    try {
      final loaded = await pickers.load(entity, itemId: itemId);
      _options[cacheKey] = loaded;
      for (final o in loaded) {
        labels[o.id] = o.label;
      }
      _listErrors.remove(entity);
      _notify();
      return loaded;
    } on Object catch (error) {
      final text = _readError(error);
      if (_listErrors[entity] != text) {
        _listErrors[entity] = text;
        _notify();
      }
      return const [];
    }
  }

  String _readError(Object error) => tr(switch (error) {
    NetworkUnavailableError() => 'session.noConnection',
    ForbiddenError() => 'renderer.state.permissionDenied',
    _ => 'renderer.state.fetchFailure',
  });

  /// For a new draft, once; never over a filled field. Org unit: last chosen,
  /// else first. Responsible (not To): the linked employee, else last chosen.
  Future<void> proposeDefaults() async {
    String? userId;
    try {
      userId = (await api.currentUserId())?.toLowerCase();
    } on Object catch (error) {
      _listErrors['me'] = _readError(error);
    }
    if (userId != null) await _loadChoices(userId);
    await Future.wait([for (final e in _defaulted) _proposeFor(e, userId)]);
    _defaultsDone = true;
    _notify();
  }

  Future<void> _proposeFor(String entity, String? userId) async {
    final fields = draft.spec.fields.where((f) => f.entity == entity);
    if (fields.isEmpty) return;
    final list = await options(entity);
    String? linked;
    if (entity == 'org_employee' && userId != null) {
      linked = list
          .where((o) => '${o.fields['user_id']}'.toLowerCase() == userId)
          .firstOrNull
          ?.id;
      // A full page may have cut the user's own record off.
      _notLinked = linked == null && list.length < 200;
    }
    for (final f in fields.toList()) {
      var id = list.any((o) => o.id == _last[f.key]) ? _last[f.key] : null;
      if (entity == 'org_unit') id ??= list.firstOrNull?.id;
      if (f.side != Side.to) id = linked ?? id;
      if (id != null) _propose(f.key, id);
    }
  }

  /// Why a defaulted field of a new document is empty; null: nothing to say.
  String? defaultHint(HeaderField f) {
    final entity = f.entity;
    if (!_defaultsDone || !_defaulted.contains(entity)) return null;
    if (draft.value(f.key).isNotEmpty) return null;
    final me = entity == 'org_employee' ? _listErrors['me'] : null;
    final error = _listErrors[entity] ?? me;
    if (error != null) {
      return tr('stock.doc.default.listError').replaceAll('{error}', error);
    }
    return tr(switch (entity) {
      'org_unit' => 'stock.doc.default.noOrgUnit',
      'location_node' => 'stock.doc.default.location',
      _ when _notLinked && f.side != Side.to => 'stock.doc.default.notLinked',
      _ => 'stock.doc.default.responsible',
    });
  }

  Future<void> _loadChoices(String userId) async {
    final key = 'letflow.stock_choices.$userId';
    try {
      final stored = jsonDecode(await choices?.read(key) ?? '{}') as Map;
      _last = {...stored.cast<String, String>(), ..._last};
    } on Object {
      // Unreadable: nothing remembered.
    }
    _choiceKey = key;
    await _storeChoices(); // also choices made during the read (they win)
  }

  Future<void> _storeChoices() async {
    final key = _choiceKey;
    if (key == null) return;
    // Not stored: the form works without it.
    await choices?.write(key, jsonEncode(_last)).catchError((Object _) {});
  }

  Future<void> forgetChoices() async {
    _last = {};
    _notify();
    await _storeChoices();
  }

  void _propose(String key, String id) {
    if (_disposed || draft.value(key).isNotEmpty) return;
    _proposed.add(key);
    _saved = _saved.withField(key, id);
    _set(key, id);
  }

  void setField(String key, String value) {
    _proposed.remove(key);
    if (value.isNotEmpty &&
        draft.spec.fields.any(
          (f) => f.key == key && _defaulted.contains(f.entity),
        )) {
      _last[key] = value;
      unawaited(_storeChoices());
    }
    _set(key, value);
  }

  void _set(String key, String value) {
    draft = draft.withField(key, value);
    _changed();
  }

  void setLine(int index, DocLine line) {
    final lines = [...draft.lines]..[index] = line;
    draft = draft.copyWith(lines: lines);
    _changed();
  }

  /// Picking an item presets the unit to the item's base unit and clears the
  /// lot.
  void chooseItem(int index, PickerOption item) {
    labels[item.id] = item.label;
    final base = item.fields['base_uom_id'];
    setLine(
      index,
      draft.lines[index].copyWith(
        item: item.id,
        uom: base is String ? base : '',
        lot: '',
      ),
    );
  }

  void addLine() {
    draft = draft.copyWith(lines: [...draft.lines, const DocLine()]);
    _changed();
  }

  void removeLine(int index) {
    if (draft.lines.length < 2) return;
    final lines = [...draft.lines]..removeAt(index);
    draft = draft.copyWith(lines: lines);
    final u = _undoLine;
    if (u != null) {
      if (u.$1 == index) {
        _undoLine = null;
      } else if (u.$1 > index) {
        _undoLine = (u.$1 - 1, u.$2);
      }
    }
    _changed();
  }

  /// Fills a location field from a resolved code when it is assigned and a
  /// location. Returns false (and fills nothing) otherwise.
  bool applyLocationScan(CodeResolution result, String fieldKey) {
    final id = result.targetId;
    if (result.status != CodeStatus.assigned ||
        result.objectKind != CodeObjectKind.location ||
        id == null) {
      return false;
    }
    setField(fieldKey, id);
    return true;
  }

  /// A scanned item fills the item and presets its base unit.
  Future<bool> applyItemScan(CodeResolution result, int line) async {
    final id = result.targetId;
    if (result.status != CodeStatus.assigned ||
        result.objectKind != CodeObjectKind.item ||
        id == null) {
      return false;
    }
    return _fillItem(line, id);
  }

  /// Sets the item of [line] and presets its base unit (a read; a failing
  /// read leaves the unit to be picked by hand).
  int? _filledAt; // the line the last _fillItem really wrote

  Future<bool> _fillItem(
    int line,
    String id, {
    String? quantity,
    bool preserve = false,
  }) async {
    final original = line < draft.lines.length ? draft.lines[line] : null;
    PickerOption? item;
    try {
      item = await pickers.loadOne('catalog_item', id);
    } on ApiError {
      // The id is still valid; the unit is picked by hand.
    }
    if (line >= draft.lines.length) return false;
    if (preserve && !identical(draft.lines[line], original)) {
      draft = draft.copyWith(lines: [...draft.lines, const DocLine()]);
      line = draft.lines.length - 1;
    }
    if (item != null) labels[id] = item.label;
    _filledAt = line;
    final base = item?.fields['base_uom_id'];
    setLine(
      line,
      draft.lines[line].copyWith(
        item: id,
        uom: base is String ? base : '',
        lot: '',
        quantity: quantity,
      ),
    );
    return true;
  }

  // -- voice (REQ-747) -----------------------------------------------------------

  /// Fills the form from a voice draft for the user to check. Reads only: no
  /// save, issue or post is made here.
  Future<String?> applyVoiceDraft(VoiceDraft d) async {
    voiceChoices = null;
    if (d.kind != draft.kind.wire) {
      _notify();
      return d.kind == 'unknown'
          ? 'stock.voice.status.noKind'
          : 'stock.voice.status.otherKind';
    }
    if (d.addsLine && usedLineCount >= kVoiceMaxLines) {
      _notify();
      return 'stock.voice.status.lineCap'; // T-3629: nothing is added
    }
    _undoPlaces.clear();
    _undoLine = null;
    voiceApplied = [];
    message = null;
    void place(String key, VoicePlace? p) {
      if (p == null) return;
      final wasProposed = _proposed.contains(key);
      final previous = draft.value(key);
      if (previous == p.id) return;
      _proposed.remove(key);
      _undoPlaces[key] = (previous, wasProposed, p.id);
      labels[p.id] = p.label;
      draft = draft.withField(key, p.id);
      if (!voiceApplied.contains('place')) voiceApplied.add('place');
    }

    if (draft.kind == DocKind.transfer) {
      place('from_location_id', d.location);
      place('to_location_id', d.toLocation);
    } else {
      place('location_id', d.location);
    }
    voiceEpoch++;
    _dirty = true;
    unawaited(refreshNegative());
    if (d.items.length > 1) {
      voiceChoices = d.items;
      _voiceQuantity = d.quantity;
      _notify();
      return 'stock.voice.status.choose'; // nothing is filled until one is picked
    }
    _notify();
    if (d.items.length == 1) {
      await _fillVoiceLine(d.items.first, d.quantity);
      return null;
    }
    return voiceApplied.isEmpty ? 'stock.voice.status.noChange' : null;
  }

  List<String> voiceApplied = [];

  /// The lines that carry an item (the empty first line is not counted).
  int get usedLineCount => draft.lines.where((l) => l.item.isNotEmpty).length;

  final Map<String, (String, bool, String)> _undoPlaces = {};
  (int, DocLine?)? _undoLine;

  int voiceChosenEpoch = 0;

  bool voiceNeedsChoice(VoiceDraft d) {
    final keys = draft.kind == DocKind.transfer
        ? ['from_location_id', 'to_location_id']
        : ['location_id'];
    final given = draft.kind == DocKind.transfer
        ? [d.location, d.toLocation]
        : [d.location];
    for (var i = 0; i < keys.length; i++) {
      if (draft.value(keys[i]).isEmpty && given[i] == null) return true;
    }
    return false;
  }

  void undoVoice() {
    _undoPlaces.forEach((key, u) {
      if (draft.value(key) == u.$3) {
        draft = draft.withField(key, u.$1);
        if (u.$2) {
          _proposed.add(key);
        } else {
          _proposed.remove(key);
        }
      }
    });
    _undoPlaces.clear();
    final l = _undoLine;
    _undoLine = null;
    if (l != null && l.$1 < draft.lines.length) {
      final lines = [...draft.lines];
      if (l.$2 == null) {
        lines.removeAt(l.$1);
        if (lines.isEmpty) lines.add(const DocLine());
      } else {
        lines[l.$1] = l.$2!;
      }
      draft = draft.copyWith(lines: lines);
    }
    voiceChoices = null;
    voiceEpoch++;
    _notify();
    unawaited(refreshNegative());
  }

  Future<void> chooseVoiceItem(VoiceItem item) async {
    final q = _voiceQuantity;
    voiceChoices = null;
    _voiceQuantity = null;
    _notify();
    await _fillVoiceLine(item, q);
    voiceChosenEpoch++;
    _notify();
  }

  void dismissVoiceChoice() {
    voiceChoices = null;
    _voiceQuantity = null;
    _notify();
  }

  Future<void> _fillVoiceLine(VoiceItem item, String? quantity) async {
    final first = draft.lines.isEmpty ? null : draft.lines.first;
    final firstEmpty =
        first != null &&
        first.item.isEmpty &&
        first.quantity.isEmpty &&
        first.uom.isEmpty &&
        first.lot.isEmpty &&
        first.unitPrice.isEmpty &&
        first.lineValue.isEmpty;
    var index = 0;
    if (!firstEmpty) {
      draft = draft.copyWith(lines: [...draft.lines, const DocLine()]);
      index = draft.lines.length - 1;
    }
    labels[item.id] = item.label;
    _undoLine = (index, firstEmpty ? first : null);
    _filledAt = null;
    final ok = await _fillItem(
      index,
      item.id,
      quantity: quantity ?? '',
      preserve: true,
    );
    final at = _filledAt;
    if (!ok || at == null) {
      _undoLine = null;
    } else if (at != index) {
      _undoLine = (at, null);
    }
    if (!voiceApplied.contains('item')) voiceApplied.add('item');
    if (quantity != null && !voiceApplied.contains('quantity')) {
      voiceApplied.add('quantity');
    }
    voiceEpoch++;
    _notify();
    unawaited(refreshNegative());
  }

  /// A scanned lot fills the lot and, from the lot record, its item and the
  /// item's base unit. Returns false when the code is not an assigned lot.
  Future<bool> applyLotScan(CodeResolution result, int line) async {
    final id = result.targetId;
    if (result.status != CodeStatus.assigned ||
        result.objectKind != CodeObjectKind.lot ||
        id == null) {
      return false;
    }
    PickerOption? lot;
    PickerOption? item;
    try {
      lot = await pickers.loadOne('catalog_lot', id);
      final itemId = lot?.fields['item_id'];
      if (itemId is String && itemId != draft.lines[line].item) {
        item = await pickers.loadOne('catalog_item', itemId);
      }
    } on ApiError {
      // The lot id is still valid; the item stays as it was.
    }
    if (line >= draft.lines.length) return false;
    var next = draft.lines[line].copyWith(lot: id);
    if (lot != null) labels[id] = lot.label;
    final lotItem = lot?.fields['item_id'];
    if (item != null && lotItem is String) {
      labels[item.id] = item.label;
      final base = item.fields['base_uom_id'];
      next = next.copyWith(item: lotItem, uom: base is String ? base : '');
    }
    setLine(line, next);
    return true;
  }

  Future<void> save() => _run(() async {
    await _save();
  });

  /// POST BY VOICE (T-3582): the open document is saved when changed, as the
  /// buttons do; the stored id, or null when the save failed (the error shows).
  Future<String?> saveForVoice() async {
    if (_dirty || draft.id == null) await save();
    return message == null && failure == null && !_dirty ? draft.id : null;
  }

  Future<void> issue() => _run(() async {
    if (_dirty || draft.id == null) {
      if (!await _save()) return;
    }
    _issueKey ??= newClientKey();
    final saved = await api.issue(draft.id!, key: _issueKey);
    draft = saved;
    _dirty = false;
    _issueKey = null;
  });

  /// T-3625: "Провести" is offered to a user who may post, when no second
  /// person is needed; "Выдать в работу" stays where four-eyes is ON or the
  /// user cannot post. While the server has not said (a new draft), both show
  /// and the server's refusal is the rule.
  bool get showPost => canPostNow && draft.fourEyesOn != true;
  bool get showIssue => draft.canPost != true || draft.fourEyesOn == true;
  bool get canPostNow => draft.canPost != false;

  /// One tap: save when changed, then `post-direct` (issue + the user's own
  /// post task, the server's checks). The result line is `message`.
  Future<void> post() => _run(() async {
    if (_dirty || draft.id == null) {
      if (!await _save()) return;
    }
    final id = draft.id!;
    _postKey ??= newClientKey();
    final ({String outcome, String? reason}) result;
    try {
      result = await api.postDirect(id, key: _postKey);
    } on ForbiddenError {
      _postKey = null;
      message = tr('stock.doc.post.notPermitted');
      return;
    }
    _postKey = null;
    try {
      draft = await api.fetch(id);
    } on ApiError {
      // The result line below still tells what happened.
    } on MalformedDocumentAnswer {
      // The read-back only refreshes the buttons.
    }
    _dirty = false;
    message = switch (result.outcome) {
      'posted' => tr('stock.doc.post.done'),
      'issued_not_posted' =>
        result.reason == 'waits_for_approval'
            ? tr('stock.doc.post.waits')
            : tr('stock.doc.post.issuedOnly'),
      'refused' when result.reason == 'post_not_permitted' => tr(
        'stock.doc.post.notPermitted',
      ),
      _ => tr('stock.doc.post.refused'),
    };
  });

  Future<void> discard() => _run(() async {
    final id = draft.id;
    if (id != null) await api.discard(id);
    discarded = true;
  });

  Future<bool> _save() async {
    if (!draft.isSaveable) return false;
    final id = draft.id;
    final (before, kept) = (draft.canPost, draft.fourEyesOn);
    if (id == null) {
      _saveKey ??= newClientKey();
      try {
        draft = (await api.save(
          draft,
          key: _saveKey,
        )).copyWith(canPost: before, fourEyesOn: kept);
        _saveKey = null;
        await _dropReplaced(queue);
      } on NetworkUnavailableError {
        final q = queue;
        if (q == null) rethrow;
        return _enqueue(q);
      }
    } else {
      draft = (await api.replace(
        id,
        draft,
      )).copyWith(canPost: before, fourEyesOn: kept);
    }
    _saved = draft;
    _dirty = false;
    return true;
  }

  /// Stores the new draft locally. Returns false: nothing was sent, so Issue
  /// stops here.
  Future<bool> _enqueue(OfflineDraftQueue q) async {
    final result = await q.enqueue(
      draft.toBody(),
      label: _label(),
      summary: _summary(),
    );
    if (result == EnqueueResult.stored) {
      await _dropReplaced(q);
      queuedLocally = true;
      _saved = draft;
      _dirty = false;
      message = tr('offline.saved');
      unawaited(requestPersistentStorage());
    } else {
      message = tr('offline.full');
    }
    return false;
  }

  Future<void> _dropReplaced(OfflineDraftQueue? q) async {
    final old = replacesQueuedId;
    if (old == null || q == null) return;
    try {
      await q.remove(old);
    } on Object {
      // The old copy stays; the person can discard it from the list.
    }
  }

  /// "2 lines: Cement x2, Sand x1" (at most three names, then "+N").
  String _summary() {
    final lines = draft.lines;
    final shown = [
      for (final l in lines.take(3))
        '${labelOf(l.item, 'catalog_item')} x${l.quantity}'.trim(),
    ].join(', ');
    final more = lines.length > 3 ? ' +${lines.length - 3}' : '';
    return tr('offline.summary')
        .replaceAll('{count}', '${lines.length}')
        .replaceAll('{items}', '$shown$more');
  }

  String _label() => tr('stock.doc.kind.${draft.kind.wire}');

  Future<void> retry() async {
    final action = _lastAction;
    if (action != null) await action();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy || !editable) return;
    busy = true;
    message = null;
    failure = null;
    _notify();
    _lastAction = () => _run(action);
    try {
      await action();
    } on ApiError catch (error) {
      final text = refusalMessage(error);
      if (text != null) {
        message = text;
      } else {
        failure = rendererStateForError<DocDraft>(error);
      }
    } on MalformedDocumentAnswer {
      failure = const RendererFetchFailure();
    }
    busy = false;
    _notify();
  }

  void _changed() {
    _dirty = true;
    _saveKey = null;
    _issueKey = null;
    _postKey = null;
    _notify();
    unawaited(refreshNegative());
    unawaited(resolveNames());
  }

  /// Evaluates the warning again for the current draft; a slower earlier
  /// answer never overwrites a later one.
  Future<void> refreshNegative() async {
    final check = negativeCheck;
    if (check == null || !editable) return;
    final seq = ++_negativeSeq;
    final result = await check.evaluate(draft);
    if (seq != _negativeSeq || _disposed) return;
    if (setEquals(result, negativeLines)) return;
    negativeLines = result;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
