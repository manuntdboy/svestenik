// „Кажи на Кайрос“: свещеникът казва службата на глас, Кайрос попълва
// формата, а той проверява и записва. Нищо не се записва само.
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/models.dart';
import '../data/voice_parse.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'event_form.dart';

/// Отваря „Кажи на Кайрос“ с празна чернова; накрая отваря формата.
/// [replace] – когато се вика от самата форма, тя се заменя.
Future<void> openVoice(BuildContext context, ChurchEvent draft, {bool replace = false}) {
  final route = MaterialPageRoute<void>(builder: (_) => VoiceScreen(draft: draft));
  return replace ? Navigator.pushReplacement(context, route) : Navigator.push(context, route);
}

/// Телефон на групи: 0888 123 456.
String fmtPhoneGroups(String s) {
  final d = s.replaceAll(' ', '');
  if (d.length == 10 && d.startsWith('0')) return '${d.substring(0, 4)} ${d.substring(4, 7)} ${d.substring(7)}';
  return d;
}

class VoiceScreen extends StatefulWidget {
  final ChurchEvent draft;
  const VoiceScreen({super.key, required this.draft});

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

const _red = Color(0xFFE5484D);

enum _St { starting, listening, done, unavailable }

class _VoiceScreenState extends State<VoiceScreen> {
  final _stt = SpeechToText();
  _St _st = _St.starting;
  String _text = '';
  String _error = '';
  VoiceParse? _parsed;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _stt.cancel();
    super.dispose();
  }

  Future<void> _init() async {
    bool ok = false;
    try {
      ok = await _stt.initialize(onStatus: _onStatus, onError: _onError);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (!ok) {
      setState(() => _st = _St.unavailable);
      return;
    }
    _listen();
  }

  Future<void> _listen() async {
    setState(() {
      _st = _St.listening;
      _text = '';
      _error = '';
      _parsed = null;
    });
    try {
      await _stt.listen(
        onResult: _onResult,
        localeId: 'bg_BG',
        listenFor: const Duration(seconds: 45),
        pauseFor: const Duration(seconds: 4),
        // ignore: deprecated_member_use
        partialResults: true,
      );
    } catch (_) {
      if (mounted) setState(() => _st = _St.unavailable);
    }
  }

  void _onResult(SpeechRecognitionResult r) {
    if (!mounted) return;
    setState(() => _text = r.recognizedWords);
    if (r.finalResult) _finish();
  }

  void _onStatus(String s) {
    if (!mounted) return;
    if ((s == 'done' || s == 'notListening') && _st == _St.listening) _finish();
  }

  void _onError(SpeechRecognitionError e) {
    if (!mounted) return;
    final msg = e.errorMsg;
    setState(() {
      _error = msg.contains('no_match') || msg.contains('speech_timeout')
          ? 'Не чух нищо. Натиснете микрофона и опитайте пак.'
          : msg.contains('permission')
              ? 'Кайрос няма разрешение за микрофона. Разрешете го от настройките на телефона.'
              : 'Нещо прекъсна слушането. Опитайте пак.';
      _st = _St.done;
    });
  }

  void _finish() {
    if (_st != _St.listening) return;
    _stt.stop();
    setState(() {
      _st = _St.done;
      _parsed = _text.trim().isEmpty ? null : parseVoice(_text, DateTime.now());
    });
  }

  void _continue() {
    final e = widget.draft;
    _parsed?.applyTo(e);
    if (_text.trim().isNotEmpty && e.note.trim().isEmpty) e.note = 'Казано: „${_text.trim()}“';
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => EventFormScreen(draft: e)));
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final listening = _st == _St.listening;
    return Scaffold(
      appBar: AppBar(title: const Text('Кажи на Кайрос')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            if (_st == _St.unavailable) ...[
              const SizedBox(height: 30),
              Icon(Icons.mic_off_rounded, size: 64, color: p.textMuted),
              const SizedBox(height: 16),
              const Text('Гласовото въвеждане не работи тук',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(
                  'На телефон с Android работи винаги. В браузъра – само в Chrome. '
                  'Можете да попълните службата на ръка.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: p.textMuted, height: 1.4)),
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _continue,
                child: const Text('Попълни на ръка', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
            ] else ...[
              const SizedBox(height: 8),
              Center(
                child: GestureDetector(
                  onTap: _st == _St.starting ? null : (listening ? _finish : _listen),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: listening ? 120 : 100,
                    height: listening ? 120 : 100,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: listening ? _red : p.primary,
                      boxShadow: listening
                          ? [BoxShadow(color: _red.withValues(alpha: .4), blurRadius: 30, spreadRadius: 6)]
                          : null,
                    ),
                    child: Icon(listening ? Icons.stop_rounded : Icons.mic_rounded,
                        size: 52, color: listening ? Colors.white : p.onPrimary),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                listening
                    ? 'Слушам… Кажете службата.'
                    : _st == _St.starting
                        ? 'Включвам микрофона…'
                        : 'Натиснете микрофона, за да кажете пак.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: listening ? _red : p.text),
              ),
              const SizedBox(height: 16),
              if (_text.isEmpty && _error.isEmpty)
                SurfaceCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Кажете вида, деня и часа, и за кого е.',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.35)),
                    const SizedBox(height: 6),
                    Text(
                        'Ключовите думи „адрес“ и „телефон“ помагат на Кайрос да разбере по-лесно – '
                        'кажете ги преди самия адрес и номер.',
                        style: TextStyle(fontSize: 16, color: p.text, height: 1.4)),
                    const SizedBox(height: 10),
                    Text(
                      'Например:\n'
                      '„Кръщене в събота в 11, Мария 6 месеца, телефон 0888 123 456“\n\n'
                      '„Водосвет утре в 10, семейство Петрови, адрес улица Васил Левски 200, телефон 0888 123 456“\n\n'
                      '„Опело в понеделник в 13 часа на Нови гробища“',
                      style: TextStyle(fontSize: 15.5, color: p.textMuted, height: 1.4),
                    ),
                  ]),
                ),
              if (_text.isNotEmpty)
                SurfaceCard(
                  child: Text('„$_text“', style: const TextStyle(fontSize: 19, height: 1.35)),
                ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(_error,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, color: _red, fontWeight: FontWeight.w600)),
              ],
              if (_st == _St.done) ...[
                const SizedBox(height: 14),
                if (_parsed != null && !_parsed!.isEmpty) _summary(p, _parsed!),
                if (_parsed != null && _parsed!.isEmpty)
                  Text('Не разбрах подробностите – ще ги попълните във формата.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: p.textMuted)),
                const SizedBox(height: 18),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                  onPressed: _continue,
                  child: Text(_text.isEmpty ? 'Попълни на ръка' : 'Продължи към формата',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: _listen,
                  icon: const Icon(Icons.mic_rounded),
                  label: const Text('Кажи отново', style: TextStyle(fontSize: 16)),
                ),
                const SizedBox(height: 10),
                Text('Нищо не е записано. Във формата проверявате и натискате „Запази“.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: p.textMuted)),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _summary(Palette p, VoiceParse v) {
    final e = ChurchEvent(
      id: '',
      ownerId: widget.draft.ownerId,
      churchId: widget.draft.churchId,
      kind: widget.draft.kind,
      startsAt: widget.draft.startsAt,
    );
    v.applyTo(e);
    Widget row(IconData icon, String label, String value, {bool big = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Icon(icon, size: 22, color: p.primary),
            const SizedBox(width: 12),
            SizedBox(width: 86, child: Text(label, style: TextStyle(fontSize: 15, color: p.textMuted))),
            Expanded(
              child: Text(value,
                  style: TextStyle(
                      fontSize: big ? 26 : 17, fontWeight: big ? FontWeight.w800 : FontWeight.w700, letterSpacing: big ? 1 : 0)),
            ),
          ]),
        );
    return SurfaceCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Разбрах:', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        row(Icons.church_outlined, 'Вид', v.kind?.label ?? '—'),
        row(Icons.event_outlined, 'Кога',
            '${v.day != null ? fmtDayLong(e.startsAt) : 'ден – не разбрах'}${v.hour != null ? ', ${fmtTime(e.startsAt)}' : ''}'),
        if (v.forWhom.isNotEmpty) row(Icons.person_outline_rounded, 'За кого', v.forWhom),
        if (v.phone.isNotEmpty) row(Icons.phone_outlined, 'Телефон', fmtPhoneGroups(v.phone), big: true),
        if (v.address.isNotEmpty) row(Icons.place_outlined, 'Адрес', v.address),
      ]),
    );
  }
}
