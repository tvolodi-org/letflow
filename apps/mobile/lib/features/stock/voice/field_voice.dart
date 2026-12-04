/// A microphone beside one field of the document form (D-231): one phrase is
/// one code or one name, sent to `POST /voice/transcribe`. Nothing is saved;
/// the field only takes a value, and Save stays the person's.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/auth.dart' show readVoiceLangPref;
import '../../../bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import '../../../i18n/i18n.dart';
import '../../../shared/sheet_back_guard.dart';
import '../documents/document_pickers.dart';
import '../documents/documents_providers.dart';
import 'voice_language.dart';
import 'voice_source.dart';
import 'voice_api.dart';

/// The form entity of a selection field -> the server `target`.
const Map<String, String> kFieldVoiceTargets = {
  'location_node': 'location',
  'catalog_item': 'item',
  'catalog_counterparty': 'supplier',
};

/// What the server heard and which records fit it (at most five).
class FieldTranscript {
  const FieldTranscript(this.text, this.match, this.options);

  final String text;
  final String match; // code | name | none
  final List<PickerOption> options;

  /// Selected by itself only when ONE record matched by its exact code.
  PickerOption? get autoPick =>
      match == 'code' && options.length == 1 ? options.first : null;

  factory FieldTranscript.fromJson(Object? json) {
    final m = json is Map ? json : const {};
    final raw = m['candidates'];
    return FieldTranscript(
      '${m['transcript'] ?? ''}',
      '${m['match'] ?? 'none'}',
      [
        if (raw is List)
          for (final c in raw)
            if (c is Map && c['id'] is String)
              PickerOption(
                c['id'] as String,
                codeNameLabel('${c['code'] ?? ''}', '${c['name'] ?? ''}'),
                {'code': c['code']},
              ),
      ],
    );
  }
}

class FieldMic extends ConsumerStatefulWidget {
  const FieldMic({
    super.key,
    required this.target,
    this.onPick,
    this.onText,
    this.current,
    this.onUndoPick,
  });

  final String target;

  /// A selection field: called with the chosen record.
  final void Function(PickerOption option)? onPick;

  /// The note field: called with the new full text; [current] is the old one.
  final void Function(String text)? onText;
  final String Function()? current;
  final VoidCallback? Function()? onUndoPick;

  @override
  ConsumerState<FieldMic> createState() => _FieldMicState();
}

class _FieldMicState extends ConsumerState<FieldMic> {
  bool _recording = false;
  bool _sending = false;

  void _say(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(content: Text(text), action: action));
  }

  void _pick(PickerOption option) {
    final callback = widget.onPick;
    if (callback == null) return;
    final undo = widget.onUndoPick?.call();
    callback(option);
    _say(
      tr('stock.fieldvoice.selected'),
      action: SnackBarAction(
        label: tr('stock.voice.undo'),
        onPressed: () => undo?.call(),
      ),
    );
  }

  Future<void> _tap() async {
    if (_sending) return;
    final source = ref.read(voiceSourceProvider);
    if (!_recording) {
      final started = await source.start();
      if (!mounted) return;
      if (started is VoiceStarted) {
        setState(() => _recording = true);
      } else {
        _say(tr('stock.fieldvoice.nomic'));
      }
      return;
    }
    setState(() {
      _recording = false;
      _sending = true;
    });
    try {
      final bytes = await source.stop();
      if (bytes == null) {
        _say(tr('stock.fieldvoice.nomic'));
        return;
      }
      if (!mounted) return;
      final fallback = defaultVoiceLang(ref.read(voiceUiLocaleProvider));
      // Use the document mic's saved speech language, also when the UI is kk/en.
      final saved = await readVoiceLangPref(ref.read(tenantTokenStoreProvider));
      if (!mounted) return;
      final lang = isVoiceLang(saved) ? saved! : fallback;
      final result = await StockVoiceApi(
        ref.read(stockGatewayProvider),
      ).transcribe(bytes, lang, widget.target);
      if (!mounted) return;
      setState(() => _sending = false);
      await _handle(FieldTranscript.fromJson(result));
    } on Object {
      _say(tr('stock.fieldvoice.error'));
    } finally {
      if (mounted && _sending) setState(() => _sending = false);
    }
  }

  Future<void> _handle(FieldTranscript r) async {
    final onText = widget.onText;
    if (onText != null) {
      if (r.text.trim().isEmpty) return _say(tr('stock.fieldvoice.empty'));
      final before = widget.current?.call() ?? '';
      final joined = before.isEmpty
          ? r.text.trim()
          : '$before ${r.text.trim()}';
      final kept = cutToBytes(joined, kNoteMaxBytes);
      onText(kept);
      return _say(
        tr(kept == joined ? 'stock.fieldvoice.added' : 'stock.fieldvoice.cut'),
        action: SnackBarAction(
          label: tr('stock.voice.undo'),
          onPressed: () => onText(before),
        ),
      );
    }
    final pick = r.autoPick;
    if (pick != null) return _pick(pick);
    if (r.options.isEmpty) {
      return _say(tr('stock.fieldvoice.heard').replaceAll('{text}', r.text));
    }
    final chosen = await showBackClosableSheet<PickerOption>(
      context,
      builder: (_) => _NumberedChoices(r.options),
    );
    if (chosen != null) _pick(chosen);
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: Key('stock-field-mic-${widget.target}'),
      iconSize: 32,
      icon: _sending
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(_recording ? Icons.stop_circle : Icons.mic),
      tooltip: tr(
        _recording ? 'stock.fieldvoice.stop' : 'stock.fieldvoice.say',
      ),
      onPressed: _tap,
    );
  }
}

/// The server refuses a note over 500 bytes (Shape @note_max): the dictated
/// text is cut there and the user is told.
const kNoteMaxBytes = 500;

/// [s] cut to at most [max] UTF-8 bytes, on a whole character.
String cutToBytes(String s, int max) {
  if (utf8.encode(s).length <= max) return s;
  final out = StringBuffer();
  var n = 0;
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final b = utf8.encode(c).length;
    if (n + b > max) break;
    out.write(c);
    n += b;
  }
  return out.toString().trimRight();
}

class _NumberedChoices extends StatelessWidget {
  const _NumberedChoices(this.options);

  final List<PickerOption> options;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(12),
        children: [
          Text(tr('stock.fieldvoice.choose')),
          for (var i = 0; i < options.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton(
                key: Key('stock-field-choice-${i + 1}'),
                onPressed: () => Navigator.of(context).pop(options[i]),
                child: Text('${i + 1}. ${options[i].label}'),
              ),
            ),
        ],
      ),
    );
  }
}

/// The note field with its microphone: a phrase is ADDED after the text that
/// is there (Undo in the snackbar); it never runs a command.
class NoteVoiceField extends StatefulWidget {
  const NoteVoiceField({
    super.key,
    required this.fieldKey,
    required this.initial,
    required this.enabled,
    required this.labelText,
    required this.onChanged,
  });

  final Key fieldKey;
  final String initial;
  final bool enabled;
  final String labelText;
  final void Function(String) onChanged;

  @override
  State<NoteVoiceField> createState() => _NoteVoiceFieldState();
}

class _NoteVoiceFieldState extends State<NoteVoiceField> {
  late final TextEditingController _ctl = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextFormField(
            key: widget.fieldKey,
            controller: _ctl,
            enabled: widget.enabled,
            decoration: InputDecoration(labelText: widget.labelText),
            onChanged: widget.onChanged,
          ),
        ),
        if (widget.enabled)
          FieldMic(
            target: 'note',
            current: () => _ctl.text,
            onText: (t) {
              _ctl.text = t;
              widget.onChanged(t);
            },
          ),
      ],
    );
  }
}
