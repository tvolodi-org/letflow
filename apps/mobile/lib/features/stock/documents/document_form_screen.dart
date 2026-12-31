/// The draft form of one stock document: new (`kind` given) or loaded (`id`
/// given). One data-driven form for the six kinds; state lives in the screen
/// instance only, nothing is written to the device.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../api/api_client.dart' show WriteCapableHttpGateway;
import '../../../api/api_error.dart';
import '../../../i18n/i18n.dart';
import '../../../i18n/screen_text.dart';
import '../../../renderers/renderer_state.dart';
import '../../../renderers/renderer_state_view.dart';
import '../../codes/codes_resolve.dart';
import '../stock_bars.dart';
import 'document_draft.dart';
import 'document_form_controller.dart';
import 'document_kinds.dart';
import 'document_pickers.dart';
import 'documents_api.dart';
import 'documents_providers.dart';
import 'leave_guard.dart';
import '../../../offline/offline_queue.dart' show QueuedDraft;
import 'offline_providers.dart';
import '../voice/field_voice.dart';
import '../voice/post_voice_controller.dart';
import '../voice/post_voice_page.dart';
import '../voice/speech_out.dart';
import '../voice/voice_api.dart';
import '../voice/voice_language.dart';
import '../voice/voice_panel.dart';
import '../voice/voice_source.dart';
import 'negative_balance.dart';
import 'picker_sheet.dart';
import 'scan_fill_sheet.dart';

const String kStockDocumentsPath = '/stock/documents';

/// Between a field (with its hint) and what follows it; a heading gets
/// [_headingGap] more, 20 px in all. The same [_fieldGap] stands between a
/// group heading and the field below it, whose name sits on its top edge.
const double _fieldGap = 12;
const double _headingGap = 8;

String kindTitleKey(DocKind kind) => 'stock.doc.kind.${kind.wire}';

class DocumentFormScreen extends ConsumerStatefulWidget {
  const DocumentFormScreen({super.key, this.kind, this.id, this.queuedId});

  final DocKind? kind;
  final String? id;

  /// Edit and resend: local id of a refused queue entry.
  final String? queuedId;

  @override
  ConsumerState<DocumentFormScreen> createState() => _DocumentFormScreenState();
}

class _DocumentFormScreenState extends ConsumerState<DocumentFormScreen> {
  DocFormController? _controller;
  RendererState<DocDraft> _load = const RendererLoading();
  bool _notFound = false;
  late final StockDocumentsApi _api;
  late final WriteCapableHttpGateway _gateway;
  late final PickerLoader _pickers;

  @override
  void initState() {
    super.initState();
    final gateway = ref.read(stockGatewayProvider);
    _gateway = gateway;
    _api = StockDocumentsApi(gateway);
    _pickers = PickerLoader(gateway);
    final kind = widget.kind;
    if (kind != null) {
      final now = DateTime.now();
      _attach(
        DocDraft(
          kind: kind,
          eventTime: isoWithOffset(now),
          header: {
            if (kind == DocKind.receipt)
              'received_on': receivedOnDefault(now, now.timeZoneOffset),
          },
        ),
      );
      unawaited(_controller!.proposeDefaults());
    } else if (widget.queuedId != null) {
      unawaited(_openQueued());
    } else if (widget.id != null) {
      unawaited(_fetch());
    } else {
      _notFound = true;
    }
  }

  Future<void> _openQueued() async {
    final queue = ref.read(offlineQueueProvider);
    DocDraft? draft;
    try {
      final all = await queue?.all() ?? const <QueuedDraft>[];
      for (final e in all) {
        if (e.localId == widget.queuedId) draft = DocDraft.fromBody(e.body);
      }
    } on Object {
      // Unreadable queue: not-found state below.
    }
    if (!mounted) return;
    if (draft == null) {
      _fail(notFound: true);
      return;
    }
    setState(() {
      _attach(draft!);
      _load = RendererContent(data: draft);
    });
  }

  void _attach(DocDraft draft) {
    _controller = DocFormController(
      api: _api,
      pickers: _pickers,
      draft: draft,
      queue: ref.read(offlineQueueProvider),
      choices: ref.read(lastChoicesProvider),
      replacesQueuedId: widget.queuedId,
      negativeCheck: NegativeBalanceCheck(NegativeBalanceApi(_gateway)),
    )..addListener(_onChange);
    unawaited(_controller!.refreshNegative());
    unawaited(_controller!.resolveNames());
  }

  Future<void> _fetch() async {
    setState(() => _load = const RendererLoading());
    try {
      final draft = await _api.fetch(widget.id!);
      if (!mounted) return;
      setState(() {
        _attach(draft);
        _load = RendererContent(data: draft);
      });
    } on NotFoundError {
      _fail(notFound: true);
    } on ModuleNotAvailableError {
      _fail(notFound: true);
    } on ApiError catch (error) {
      _fail(state: rendererStateForError<DocDraft>(error));
    } on MalformedDocumentAnswer {
      _fail(state: const RendererFetchFailure());
    }
  }

  void _fail({bool notFound = false, RendererState<DocDraft>? state}) {
    if (!mounted) return;
    setState(() {
      _notFound = notFound;
      if (state != null) _load = state;
    });
  }

  void _onChange() {
    final c = _controller;
    if (!mounted || c == null) return;
    if (c.discarded) {
      context.go(kStockDocumentsPath);
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _controller
      ?..removeListener(_onChange)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final title = c != null
        ? tr(kindTitleKey(c.draft.kind))
        : tr('stock.doc.list.title');
    return LeaveGuard(
      controller: c,
      child: StockScaffold(
        screenKey: const Key('stock-doc-form-screen'),
        title: title,
        fallback: kStockDocumentsPath,
        body: _body(c),
      ),
    );
  }

  Widget _body(DocFormController? c) {
    if (_notFound) {
      return Center(
        key: const Key('stock-doc-not-found'),
        child: Text(tr('stock.doc.error.notFound')),
      );
    }
    if (c == null) {
      return Column(
        children: [
          Expanded(
            child: RendererStateView<DocDraft>(
              state: _load,
              contentBuilder: (_, _) => const SizedBox.shrink(),
              onRetryBackpressure: _fetch,
            ),
          ),
          if (_load is! RendererLoading<DocDraft>)
            TextButton(
              key: const Key('stock-doc-load-retry'),
              onPressed: () => unawaited(_fetch()),
              child: Text(tr('stock.doc.retry')),
            ),
        ],
      );
    }
    return _FormBody(controller: c);
  }
}

class _FormBody extends ConsumerWidget {
  const _FormBody({required this.controller});

  final DocFormController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = controller;
    final d = c.draft;
    final spec = d.spec;
    final enabled = c.editable && !c.busy;
    final problems = d.problems();
    final canSend = c.canSend;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!c.editable)
          Text(
            key: const Key('stock-doc-readonly'),
            '${tr('stock.doc.readonly')} ${d.number ?? ''}'.trim(),
          ),
        if (c.message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(key: const Key('stock-doc-error'), c.message!),
          ),
        if (c.failure != null)
          RendererStateView<DocDraft>(
            state: c.failure!,
            contentBuilder: (_, _) => const SizedBox.shrink(),
            onRetryBackpressure: c.retry,
          ),
        if (c.failure is RendererFetchFailure<DocDraft>)
          TextButton(
            key: const Key('stock-doc-retry'),
            onPressed: () => unawaited(c.retry()),
            child: Text(tr('stock.doc.retry')),
          ),
        if (_hasVoice(c)) ...[
          VoicePanel(
            gateway: ref.read(stockGatewayProvider),
            kind: c.draft.kind.wire,
            // Save is the one filled button of a form.
            filledMic: false,
            onDraft: (d) => unawaited(c.applyVoiceDraft(d)),
            tryApply: c.applyVoiceDraft,
            onUndo: c.undoVoice,
            appliedFields: () => c.voiceApplied,
            needsChoice: c.voiceNeedsChoice,
            chosenEpoch: c.voiceChosenEpoch,
            onTrainingOn: c.dismissVoiceChoice,
            onSaveCommand: () => unawaited(_saveByVoice(context, ref, c)),
            onPostCommand: (audio, lang) =>
                unawaited(_postByVoice(context, ref, c, audio, lang)),
          ),
          if (c.voiceChoices != null) _voiceChoices(c),
          const SizedBox(height: _fieldGap),
        ],
        if (spec.isTwoSide) ...[
          for (final side in [Side.from, Side.to]) ...[
            const SizedBox(height: _headingGap),
            Text(
              tr('stock.doc.side.${side.name}'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: _fieldGap),
            for (final f in spec.sideFields(side))
              _field(context, ref, f, enabled),
          ],
          for (final f in spec.sideFields(Side.single))
            _field(context, ref, f, enabled),
          if (problems.contains('sides'))
            Text(
              key: const Key('stock-doc-sides-equal'),
              tr(
                'stock.doc.error.sides_equal',
              ).replaceAll('{field}', '').replaceAll('{side}', ''),
            ),
        ] else
          for (final f in spec.fields) _field(context, ref, f, enabled),
        const Divider(height: _headingGap),
        Text(
          tr('stock.doc.lines'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: _fieldGap),
        for (var i = 0; i < d.lines.length; i++)
          _LineEditor(
            key: ValueKey(
              'stock-doc-line-$i-${d.lines.length}-${c.voiceEpoch}',
            ),
            index: i,
            controller: c,
            enabled: enabled,
          ),
        if (c.editable)
          TextButton(
            key: const Key('stock-doc-add-line'),
            onPressed: enabled ? c.addLine : null,
            child: Text(tr('stock.doc.addLine')),
          ),
        const SizedBox(height: 16),
        if (c.editable) ...[
          FilledButton(
            key: const Key('stock-doc-save'),
            onPressed: canSend ? () => unawaited(c.save()) : null,
            child: Text(tr('stock.doc.save')),
          ),
          const SizedBox(height: 8),
          if (c.showPost) ...[
            OutlinedButton(
              key: const Key('stock-doc-post'),
              onPressed: canSend
                  ? () => unawaited(_confirmPost(context))
                  : null,
              child: Text(tr('stock.doc.post')),
            ),
            const SizedBox(height: 8),
          ],
          if (c.showIssue) ...[
            OutlinedButton(
              key: const Key('stock-doc-issue'),
              onPressed: canSend ? () => unawaited(c.issue()) : null,
              child: Text(tr('stock.doc.issue')),
            ),
            const SizedBox(height: 8),
          ],
          if (d.id != null)
            OutlinedButton(
              key: const Key('stock-doc-discard'),
              onPressed: enabled
                  ? () => unawaited(_confirmDiscard(context))
                  : null,
              child: Text(tr('stock.doc.discard')),
            ),
          if (c.hasChoices)
            TextButton(
              key: const Key('stock-doc-forget'),
              onPressed: () => unawaited(c.forgetChoices()),
              child: Text(tr('stock.doc.default.forget')),
            ),
        ],
      ],
    );
  }

  /// Voice (REQ-747) is offered on an editable draft of the three kinds the
  /// voice routes understand.
  bool _hasVoice(DocFormController c) =>
      c.editable &&
      (c.draft.kind == DocKind.receipt ||
          c.draft.kind == DocKind.issue ||
          c.draft.kind == DocKind.transfer);

  /// T-3582: the confirmation dialogue is a page above the form, so back = pop.
  /// T-3627: the same path as the Save button (`c.save`), no confirmation;
  /// it never posts. The screen and the voice say the result.
  Future<void> _saveByVoice(
    BuildContext context,
    WidgetRef ref,
    DocFormController c,
  ) async {
    // Read before the await: `ref` is unusable once the form is left.
    final speech = ref.read(speechPortProvider);
    final reason = _saveRefusal(c);
    if (reason == null) await c.save();
    final text =
        reason ??
        c.message ??
        (c.failure != null || c.hasUnsavedChanges
            ? tr('stock.doc.error.generic')
            : tr('stock.voice.save.done'));
    final lang = defaultVoiceLang();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
    if (speech == null) return;
    // Read aloud only where a voice for the language exists (never a Russian
    // voice for Kazakh); a failure of speech never breaks the save.
    try {
      if (await speech.hasVoice(lang)) await speech.speak(text, lang);
    } on Object {
      // The SnackBar is the fallback.
    }
  }

  /// The plain-words reason the draft cannot be saved now, null when it can.
  String? _saveRefusal(DocFormController c) {
    if (!c.editable) return tr('stock.doc.error.document_not_draft');
    // The Save button's own guard (`canSend`): never claim a save not sent.
    if (c.busy) return tr('stock.voice.status.stillWorking');
    if (c.hasPendingVoiceChoice) return tr('stock.voice.status.choose');
    final problems = c.draft.problems();
    if (problems.isEmpty) return null;
    final p = problems.first;
    if (p == 'sides') {
      return tr(
        'stock.doc.error.sides_equal',
      ).replaceAll('{field}', '').replaceAll('{side}', '');
    }
    final key = p.startsWith('header.') ? p.substring(7) : null;
    final field = key == null
        ? tr('stock.doc.lines')
        : tr('stock.doc.field.$key');
    return tr('stock.voice.save.missing').replaceAll('{field}', field);
  }

  Future<void> _postByVoice(
    BuildContext context,
    WidgetRef ref,
    DocFormController c,
    Uint8List audio,
    String lang,
  ) async {
    ref.read(speechPortProvider)?.prime(); // iPhone: unlock inside the press
    final pc = PostVoiceController(
      api: StockVoiceApi(ref.read(stockGatewayProvider)),
      source: ref.read(voiceSourceProvider),
      saveFirst: c.saveForVoice,
      lang: lang,
      speech: ref.read(speechPortProvider),
      cue: ref.read(cuePortProvider),
      practiceSummary: ref.read(stockTrainingProvider)
          ? tr('stock.voice.post.practiceSummary')
          : null,
    );
    unawaited(pc.start(audio));
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => PostVoicePage(controller: pc)),
    );
    pc.dispose();
  }

  Widget _voiceChoices(DocFormController c) {
    final choices = c.voiceChoices!;
    return Card(
      key: const Key('stock-voice-choices'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('stock.voice.choose.title')),
          for (var i = 0; i < choices.length; i++)
            VoiceOffer(
              key: Key('stock-voice-choice-$i'),
              label: choices[i].label,
              onPressed: () => unawaited(c.chooseVoiceItem(choices[i])),
            ),
          TextButton(
            key: const Key('stock-voice-choice-dismiss'),
            onPressed: c.dismissVoiceChoice,
            child: Text(tr('stock.voice.choose.dismiss')),
          ),
        ],
      ),
    );
  }

  /// T-3625: the plain confirm of the one-tap "Провести"; the result line is
  /// the controller's `message`.
  Future<void> _confirmPost(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(tr('stock.doc.post.confirm')),
        actions: [
          TextButton(
            key: const Key('stock-doc-post-no'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('stock.doc.cancel')),
          ),
          FilledButton(
            key: const Key('stock-doc-post-yes'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('stock.doc.post')),
          ),
        ],
      ),
    );
    if (yes == true) unawaited(controller.post());
  }

  Future<void> _confirmDiscard(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(tr('stock.doc.discard.confirm')),
        actions: [
          TextButton(
            key: const Key('stock-doc-discard-no'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('stock.doc.cancel')),
          ),
          FilledButton(
            key: const Key('stock-doc-discard-yes'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('stock.doc.discard')),
          ),
        ],
      ),
    );
    if (yes == true) unawaited(controller.discard());
  }

  Widget _field(
    BuildContext context,
    WidgetRef ref,
    HeaderField f,
    bool enabled,
  ) {
    final c = controller;
    final label = tr('stock.doc.field.${f.key}');
    final required = c.draft.spec.requiredKeys.contains(f.key);
    final labelText = required ? '$label *' : label;
    switch (f.input) {
      case FieldInput.pick:
        final value = c.draft.value(f.key);
        final canEdit = enabled && !c.isLocked(f.key);
        return Padding(
          padding: const EdgeInsets.only(bottom: _fieldGap),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  key: Key('stock-doc-field-${f.key}'),
                  onTap: canEdit
                      ? () async {
                          final o = await showEntityPicker(
                            context,
                            c,
                            f.entity!,
                          );
                          if (o != null) {
                            c.labels[o.id] = o.label;
                            c.setField(f.key, o.id);
                          }
                        }
                      : null,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: labelText,
                      helperText: c.defaultHint(f),
                      helperMaxLines: 3,
                    ),
                    child: Text(
                      value.isEmpty
                          ? tr('stock.doc.pick')
                          : c.labelOf(value, f.entity!),
                    ),
                  ),
                ),
              ),
              if (canEdit && kFieldVoiceTargets[f.entity] != null)
                FieldMic(
                  target: kFieldVoiceTargets[f.entity]!,
                  onUndoPick: () {
                    final previous = c.draft.value(f.key);
                    return () => c.setField(f.key, previous);
                  },
                  onPick: (o) {
                    c.labels[o.id] = o.label;
                    c.setField(f.key, o.id);
                  },
                ),
              if (f.isLocation && canEdit)
                IconButton(
                  key: Key('stock-doc-scan-location-${_sideName(f)}'),
                  icon: const Icon(Icons.qr_code_scanner),
                  tooltip: tr('stock.doc.scan'),
                  onPressed: () => unawaited(_scanLocation(context, f)),
                ),
            ],
          ),
        );
      case FieldInput.reason:
        final value = c.draft.value(f.key);
        return Padding(
          padding: const EdgeInsets.only(bottom: _fieldGap),
          child: InkWell(
            key: Key('stock-doc-field-${f.key}'),
            onTap: enabled
                ? () async {
                    final o = await showFixedPicker(context, [
                      for (final r in kWriteOffReasons)
                        PickerOption(r, tr('stock.doc.reason.$r'), const {}),
                    ]);
                    if (o != null) c.setField(f.key, o.id);
                  }
                : null,
            child: InputDecorator(
              decoration: InputDecoration(labelText: labelText),
              child: Text(
                value.isEmpty
                    ? tr('stock.doc.pick')
                    : tr('stock.doc.reason.$value'),
              ),
            ),
          ),
        );
      case FieldInput.text || FieldInput.date:
        return Padding(
          padding: const EdgeInsets.only(bottom: _fieldGap),
          child: f.key == 'note'
              ? NoteVoiceField(
                  fieldKey: Key('stock-doc-field-${f.key}'),
                  initial: c.draft.value(f.key),
                  enabled: enabled,
                  labelText: labelText,
                  onChanged: (v) => c.setField(f.key, v),
                )
              : TextFormField(
                  key: Key('stock-doc-field-${f.key}'),
                  initialValue: f.input == FieldInput.date
                      ? screenDateInput(c.draft.value(f.key))
                      : c.draft.value(f.key),
                  enabled: enabled,
                  decoration: InputDecoration(
                    labelText: labelText,
                    hintText: f.input == FieldInput.date
                        ? screenDateMask()
                        : null,
                  ),
                  onChanged: (v) => c.setField(
                    f.key,
                    f.input == FieldInput.date ? storedDate(v) : v,
                  ),
                ),
        );
    }
  }

  String _sideName(HeaderField f) => f.side.name;

  Future<void> _scanLocation(BuildContext context, HeaderField f) async {
    final result = await showScanFill(context);
    if (result == null) return;
    if (!controller.applyLocationScan(result, f.key)) {
      controller.showMessage(scanRefusal(result));
    }
  }
}

/// The text shown when a scan fills nothing.
String scanRefusal(CodeResolution result) => switch (result.status) {
  CodeStatus.assigned => tr('stock.doc.scan.wrongKind'),
  CodeStatus.notAssigned => tr('codes.status.notAssigned'),
  CodeStatus.retired => tr('codes.status.retired'),
  CodeStatus.assignmentConflict => tr('codes.status.conflict'),
  CodeStatus.notKnown => tr('codes.status.notKnown'),
};

class _LineEditor extends ConsumerWidget {
  const _LineEditor({
    super.key,
    required this.index,
    required this.controller,
    required this.enabled,
  });

  final int index;
  final DocFormController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = controller;
    final line = c.draft.lines[index];
    final spec = c.draft.spec;
    return Card(
      key: Key('stock-doc-line-$index'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    key: Key('stock-doc-line-$index-item'),
                    onTap: enabled
                        ? () async {
                            final o = await showEntityPicker(
                              context,
                              c,
                              'catalog_item',
                            );
                            if (o != null) c.chooseItem(index, o);
                          }
                        : null,
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: tr('stock.doc.item'),
                      ),
                      child: Text(
                        line.item.isEmpty
                            ? tr('stock.doc.pick')
                            : c.labelOf(line.item, 'catalog_item'),
                      ),
                    ),
                  ),
                ),
                if (enabled) ...[
                  FieldMic(
                    target: 'item',
                    onUndoPick: () {
                      final previous = c.draft.lines[index];
                      return () => c.setLine(index, previous);
                    },
                    onPick: (o) {
                      c.labels[o.id] = o.label;
                      c.chooseItem(index, o);
                    },
                  ),
                  IconButton(
                    key: Key('stock-doc-scan-line-$index'),
                    icon: const Icon(Icons.qr_code_scanner),
                    tooltip: tr('stock.doc.scan'),
                    onPressed: () => unawaited(_scan(context)),
                  ),
                  if (c.draft.lines.length > 1)
                    IconButton(
                      key: Key('stock-doc-remove-line-$index'),
                      icon: const Icon(Icons.delete_outline),
                      tooltip: tr('stock.doc.removeLine'),
                      onPressed: () => c.removeLine(index),
                    ),
                ],
              ],
            ),
            const SizedBox(height: _fieldGap),
            InkWell(
              key: Key('stock-doc-line-$index-uom'),
              onTap: enabled
                  ? () async {
                      final o = await showEntityPicker(
                        context,
                        c,
                        'catalog_uom',
                      );
                      if (o != null) c.setLine(index, line.copyWith(uom: o.id));
                    }
                  : null,
              child: InputDecorator(
                decoration: InputDecoration(labelText: tr('stock.doc.unit')),
                child: Text(
                  line.uom.isEmpty
                      ? tr('stock.doc.pick')
                      : c.labelOf(line.uom, 'catalog_uom'),
                ),
              ),
            ),
            if (line.item.isNotEmpty) const SizedBox(height: _fieldGap),
            if (line.item.isNotEmpty)
              InkWell(
                key: Key('stock-doc-line-$index-lot'),
                onTap: enabled
                    ? () async {
                        final o = await showEntityPicker(
                          context,
                          c,
                          'catalog_lot',
                          itemId: line.item,
                        );
                        if (o != null) {
                          c.labels[o.id] = o.label;
                          c.setLine(index, line.copyWith(lot: o.id));
                        }
                      }
                    : null,
                child: InputDecorator(
                  decoration: InputDecoration(labelText: tr('stock.doc.lot')),
                  child: Text(
                    line.lot.isEmpty
                        ? tr('stock.doc.pick')
                        : c.labelOf(line.lot, 'catalog_lot'),
                  ),
                ),
              ),
            const SizedBox(height: _fieldGap),
            TextFormField(
              key: Key('stock-doc-line-$index-quantity'),
              initialValue: line.quantity,
              enabled: enabled,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: '${tr('stock.doc.quantity')} *',
              ),
              onChanged: (v) =>
                  c.setLine(index, c.draft.lines[index].copyWith(quantity: v)),
            ),
            if (c.negativeLines.contains(index))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  key: Key('stock-doc-line-$index-negative'),
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: Theme.of(context).colorScheme.tertiary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tr('stock.doc.negativeBalance'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.tertiary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (spec.hasPrice) ...[
              const SizedBox(height: _fieldGap),
              TextFormField(
                key: Key('stock-doc-line-$index-unit_price'),
                initialValue: line.unitPrice,
                enabled: enabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: tr('stock.doc.field.unit_price'),
                ),
                onChanged: (v) => c.setLine(
                  index,
                  c.draft.lines[index].copyWith(unitPrice: v),
                ),
              ),
              const SizedBox(height: _fieldGap),
              TextFormField(
                key: Key('stock-doc-line-$index-line_value'),
                initialValue: line.lineValue,
                enabled: enabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: tr('stock.doc.field.line_value'),
                ),
                onChanged: (v) => c.setLine(
                  index,
                  c.draft.lines[index].copyWith(lineValue: v),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// One scan button per line: an item code fills the item, a lot code fills
  /// the lot (and the item from the lot record).
  Future<void> _scan(BuildContext context) async {
    final result = await showScanFill(context);
    if (result == null) return;
    final c = controller;
    var ok = false;
    switch (result.objectKind) {
      case CodeObjectKind.item:
        ok = await c.applyItemScan(result, index);
      case CodeObjectKind.lot:
        ok = await c.applyLotScan(result, index);
      case CodeObjectKind.location || CodeObjectKind.other:
        ok = false;
    }
    if (!ok) {
      c.showMessage(scanRefusal(result));
    }
  }
}
