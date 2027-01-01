/// One count on the phone: camera preview with a typed fallback, place,
/// lines and entries, quantity dialog and the surplus line sheet
/// (phone-flows.md sections 2 and 3). State lives in this screen only.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_client.dart' show PutCapableHttpGateway;
import '../../design_system/design_system.dart';
import '../../i18n/i18n.dart';
import '../../i18n/screen_text.dart';
import '../../renderers/renderer_state.dart';
import '../../renderers/renderer_state_view.dart';
import '../codes/codes.dart';
import 'count_api.dart';
import 'count_detail_controller.dart';
import 'count_models.dart';
import 'count_names.dart';
import 'count_refusal.dart';
import 'documents/document_pickers.dart';
import 'stock_bars.dart';
import 'stock_providers.dart';
import 'surplus_line_sheet.dart';
import 'voice/voice_panel.dart';

class CountDetailScreen extends ConsumerStatefulWidget {
  const CountDetailScreen({super.key, required this.countId});

  final String countId;

  @override
  ConsumerState<CountDetailScreen> createState() => _CountDetailScreenState();
}

class _CountDetailScreenState extends ConsumerState<CountDetailScreen> {
  late final ScanSource _source;
  late final CountDetailController _c;
  late final PutCapableHttpGateway _gateway;
  late final PickerLoader _pickers;
  final TextEditingController _typed = TextEditingController();
  bool _showEntries = false;

  /// The refusal the screen has answered already: a refusal opens its step
  /// once, not on every notification of the controller.
  CountRefusal? _answered;

  /// The surplus line form is open. A scan that comes while it is open
  /// answers no second form (REQ-745 AC4).
  bool _surplusOpen = false;

  @override
  void initState() {
    super.initState();
    _source = ref.read(scanSourceProvider)();
    final gateway = ref.read(stockGatewayProvider);
    _gateway = gateway;
    _pickers = PickerLoader(gateway);
    _c = CountDetailController(
      id: widget.countId,
      api: StockCountApi(gateway),
      resolver: CodesResolver(gateway),
      source: _source,
      names: CountNames(_pickers),
    )..addListener(_onChange);
    unawaited(_start());
  }

  Future<void> _start() async {
    await _c.load();
    // Web: the camera waits for the user's tap (PWA M4); native starts now.
    await _c.prepare();
  }

  void _onChange() {
    if (!mounted) return;
    final refusal = _c.refusal;
    if (refusal != _answered) {
      _answered = refusal;
      _answerRefusal(refusal);
    }
    setState(() {});
  }

  /// A refusal that leads to a step opens that step by itself (REQ-745 AC4):
  /// the surplus line form after `scan_no_line` (with the place and the
  /// scanned item filled), the line list with the typed quantity after
  /// `scan_ambiguous`. The form is not behind a button.
  void _answerRefusal(CountRefusal? refusal) {
    if (refusal == CountRefusal.scanNoLine) {
      // The sheet opens after the frame: the dialog is not built while the
      // screen builds.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openSurplus(context, reason: refusal));
      });
    } else if (refusal == CountRefusal.scanAmbiguous) {
      // The quantity of a line is typed on the line list: the list opens.
      _showEntries = false;
    }
  }

  @override
  void dispose() {
    _c
      ..removeListener(_onChange)
      ..dispose();
    unawaited(_source.stop());
    _source.dispose();
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final state = c.order;
    final number = state is RendererContent<CountOrder>
        ? state.data.number
        : null;
    return StockScaffold(
      screenKey: const Key('stock-count-screen'),
      title: number ?? tr('stock.counts.title'),
      fallback: '/stock/counts',
      body: RendererStateView<CountOrder>(
        state: c.order,
        onRetryBackpressure: c.load,
        contentBuilder: (context, order) => _body(context, order),
      ),
    );
  }

  Widget _body(BuildContext context, CountOrder order) {
    final c = _c;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: StatusMark(
            text: countStatusLabel(order.status),
            textKey: const Key('stock-count-status'),
          ),
        ),
        if (order.status == 'ordered') ...[
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('stock-count-open'),
            onPressed: c.busy ? null : () => unawaited(c.open()),
            child: Text(tr('stock.count.open')),
          ),
        ],
        const SizedBox(height: 8),
        // The place by its name and code (T-5456) — never its id — and the
        // "scan another place" action beside it, so that the code field
        // follows the place without a gap while the camera is off.
        Row(
          key: const Key('stock-count-place-row'),
          children: [
            Expanded(
              child: Text(
                key: const Key('stock-count-place'),
                c.placeId == null
                    ? tr('stock.count.place.none')
                    : '${tr('stock.count.place')}: '
                          '${c.names.nameOf(c.placeId!, kCountLocationType)}',
              ),
            ),
            if (c.placeId != null)
              TextButton(
                key: const Key('stock-count-place-clear'),
                onPressed: c.clearPlace,
                child: Text(tr('stock.count.place.set')),
              ),
          ],
        ),
        if (c.cameraPhase case final phase?)
          CameraStatusView(
            phase: phase,
            keyPrefix: 'stock-count',
            onStart: () => unawaited(c.startScanning()),
          )
        else if (c.scanning)
          SizedBox(height: 200, child: _source.buildPreview()),
        TextField(
          key: const Key('stock-typed'),
          controller: _typed,
          decoration: InputDecoration(hintText: tr('stock.scan.typed.hint')),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('stock-send'),
          onPressed: () => unawaited(c.submitScan(_typed.text)),
          child: Text(tr('stock.scan.send')),
        ),
        if (!c.scanning && c.cameraPhase == null)
          TextButton(
            key: const Key('stock-scan-again'),
            onPressed: () => unawaited(c.scanAgain()),
            child: Text(tr('codes.scanAgain')),
          ),
        ..._messages(context),
        if (order.status == 'counting') ..._voice(context),
        const SizedBox(height: 8),
        Row(
          children: [
            ChoiceChip(
              key: const Key('stock-tab-lines'),
              label: Text(tr('stock.count.lines')),
              selected: !_showEntries,
              onSelected: (_) => setState(() => _showEntries = false),
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              key: const Key('stock-tab-entries'),
              label: Text(tr('stock.count.entries')),
              selected: _showEntries,
              onSelected: (_) {
                setState(() => _showEntries = true);
                unawaited(c.loadEntries());
              },
            ),
          ],
        ),
        if (_showEntries) ..._entries() else ..._lines(context),
        // It ends the work: it stands at the end of the sheet.
        if (order.status == 'counting') ...[
          const SizedBox(height: 16),
          OutlinedButton(
            key: const Key('stock-count-close'),
            onPressed: c.busy ? null : () => unawaited(c.close()),
            child: Text(tr('stock.count.close')),
          ),
        ],
      ],
    );
  }

  List<Widget> _messages(BuildContext context) {
    final c = _c;
    final refusal = c.refusal;
    final failure = c.failure;
    return [
      if (refusal != null)
        Text(key: const Key('stock-refusal'), tr(refusal.messageKey)),
      if (c.noticeKey != null)
        Text(key: const Key('stock-notice'), tr(c.noticeKey!)),
      if (c.lastDuplicate)
        Text(key: const Key('stock-duplicate'), tr('stock.scan.duplicate')),
      if (failure != null && failure is! RendererContent<Object?>)
        SizedBox(
          height: 80,
          child: RendererStateView<Object?>(
            state: failure,
            onRetryBackpressure: c.retry,
            contentBuilder: (context, _) => const SizedBox.shrink(),
          ),
        ),
      if (failure is RendererFetchFailure<Object?>)
        TextButton(
          key: const Key('stock-retry'),
          onPressed: () => unawaited(c.retry()),
          child: Text(tr('stock.scan.retry')),
        ),
    ];
  }

  /// The voice block (REQ-747): shown only while counting is open. The draft
  /// is a proposal; the count is written only by the confirm button.
  List<Widget> _voice(BuildContext context) {
    final c = _c;
    final proposal = c.voiceProposal;
    final choices = c.voiceChoices;
    final notice = c.voiceNoticeKey;
    return [
      const SizedBox(height: 12),
      VoicePanel(
        gateway: _gateway,
        kind: 'count',
        // One filled button: a proposal or a choice takes over from the mic.
        filledMic: proposal == null && choices == null,
        onDraft: (d) => unawaited(c.applyVoiceDraft(d)),
      ),
      const SizedBox(height: 12),
      if (notice != null)
        Text(key: const Key('stock-voice-notice'), tr(notice)),
      if (choices != null)
        Card(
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
                onPressed: c.dismissVoice,
                child: Text(tr('stock.voice.choose.dismiss')),
              ),
            ],
          ),
        ),
      if (proposal != null)
        Card(
          key: const Key('stock-voice-proposal'),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('stock.voice.proposal.title')),
                Text(
                  '${proposal.lineNo} · ${proposal.item.label} · '
                  '${proposal.quantity ?? tr('stock.voice.noQuantity')}',
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      key: const Key('stock-voice-confirm'),
                      onPressed:
                          proposal.quantity != null &&
                              isQuantityText(proposal.quantity!) &&
                              !c.busy
                          ? () => unawaited(c.confirmVoice())
                          : null,
                      child: Text(tr('stock.voice.proposal.confirm')),
                    ),
                    TextButton(
                      key: const Key('stock-voice-dismiss'),
                      onPressed: c.dismissVoice,
                      child: Text(tr('stock.voice.proposal.dismiss')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ];
  }

  List<Widget> _lines(BuildContext context) => [
    for (final l in _c.lines)
      ListTile(
        key: Key('stock-line-${l.lineNo}'),
        leading: _c.voiceProposal?.lineNo == l.lineNo
            ? Icon(Icons.mic, key: Key('stock-voice-mark-${l.lineNo}'))
            : null,
        title: Text(
          '${l.lineNo} · ${_c.names.nameOf(l.catalogItemId, kCountItemType)}'
          '${l.catalogLotId == null || l.catalogLotId!.isEmpty ? '' : ' · ${_c.names.nameOf(l.catalogLotId!, kCountLotType)}'}',
        ),
        subtitle: Text(
          '${_c.names.nameOf(l.locationId, kCountLocationType)} · '
          '${_c.names.nameOf(l.unitRef, kCountUnitType)} · '
          '${_lineNumbers(l)}',
        ),
        onTap: () => unawaited(_askQuantity(context, l)),
      ),
    if (_c.linesCursor != null)
      TextButton(
        key: const Key('stock-lines-more'),
        onPressed: () => unawaited(_c.loadMoreLines()),
        child: Text(tr('stock.counts.more')),
      ),
  ];

  /// What the numbers of a line are. A count that hides the book quantity
  /// (the server sends none) goes on hiding it.
  String _lineNumbers(CountLine l) {
    final book = l.bookQuantity;
    final counted = l.countedQuantity == null
        ? '-'
        : screenQuantityText(l.countedQuantity!);
    return book == null
        ? tr('stock.count.line.counted').replaceAll('{counted}', counted)
        : tr('stock.count.line.numbers')
              .replaceAll('{book}', screenQuantityText(book))
              .replaceAll('{counted}', counted);
  }

  List<Widget> _entries() => [
    for (final e in _c.entries)
      ListTile(
        key: Key('stock-entry-${e.entryNo}'),
        title: Text('${e.entryNo} · ${e.lineNo} · ${e.method ?? ''}'),
        subtitle: Text(
          '${e.quantityBefore ?? '-'} → ${e.quantityAfter ?? '-'}',
        ),
      ),
    if (_c.entriesCursor != null)
      TextButton(
        key: const Key('stock-entries-more'),
        onPressed: () => unawaited(_c.loadEntries(more: true)),
        child: Text(tr('stock.counts.more')),
      ),
  ];

  Future<void> _askQuantity(BuildContext context, CountLine line) async {
    final value = await showDialog<String>(
      context: context,
      // The counted quantity opens as people write it ("2,5" in ru and kk,
      // "2.5" in en), not as the server's "2.500" (T-5501).
      builder: (context) => _QuantityDialog(
        initial: screenQuantityText(line.countedQuantity ?? ''),
      ),
    );
    if (value != null) await _c.setCount(line.lineNo, value);
  }

  /// Opens the surplus line form. [reason] is the refusal that led to it:
  /// the form carries the sentence of the refusal, because the sentence on
  /// the screen is hidden behind the form (REQ-745 AC4).
  ///
  /// One form at a time: a scan that comes while the form is open opens no
  /// second form and puts no code into the quantity of the open one.
  Future<void> _openSurplus(
    BuildContext context, {
    CountRefusal? reason,
  }) async {
    if (_surplusOpen) return;
    _surplusOpen = true;
    try {
      final draft = await _c.prepareSurplus();
      if (!context.mounted) return;
      final result = await showDialog<SurplusResult>(
        context: context,
        builder: (context) => SurplusLineSheet(
          draft: draft,
          pickers: _pickers,
          refusalKey: reason?.messageKey,
        ),
      );
      if (result == null) return;
      await _c.addSurplus(
        locationId: result.locationId,
        catalogItemId: result.catalogItemId,
        unitRef: result.unitRef,
        quantity: result.quantity,
        catalogLotId: result.catalogLotId,
      );
    } finally {
      _surplusOpen = false;
    }
  }
}

/// The typed quantity of a line. The dialog owns its controller: it is
/// disposed with the dialog, after its closing animation, so the field never
/// reads a disposed controller (T-5501).
class _QuantityDialog extends StatefulWidget {
  const _QuantityDialog({required this.initial});

  final String initial;

  @override
  State<_QuantityDialog> createState() => _QuantityDialogState();
}

class _QuantityDialogState extends State<_QuantityDialog> {
  late final TextEditingController controller;

  @override
  void initState() {
    super.initState();
    controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = isQuantityText(controller.text);
    return AlertDialog(
      title: Text(tr('stock.qty.title')),
      content: TextField(
        key: const Key('stock-qty-field'),
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          errorText: controller.text.isEmpty || valid
              ? null
              : tr('stock.qty.invalid'),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('stock-qty-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('stock.doc.cancel')),
        ),
        TextButton(
          key: const Key('stock-qty-save'),
          onPressed: valid
              ? () => Navigator.of(context).pop(controller.text)
              : null,
          child: Text(tr('stock.qty.save')),
        ),
      ],
    );
  }
}
