// „Кажи на Кайрос“: свещеникът казва службата на глас, Кайрос попълва
// формата, а той проверява и записва. Нищо не се записва само.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../data/voice_parse.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'event_form.dart';
import '../widgets/layout.dart' show tapH;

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
  String _done = ''; // казаното в предишните „парчета“ (Android спира при всяка пауза)
  String _now = ''; // текущото парче
  String _error = '';
  VoiceParse? _parsed;
  bool _want = false; // свещеникът още говори – пускаме слушането отново след пауза
  bool _restarting = false;
  int _fails = 0;
  DateTime _lastSpeech = DateTime.now();
  Timer? _silence;

  // Пълна тишина толкова време → спираме сами.
  static const _maxSilence = Duration(seconds: 8);

  String get _text => [_done, _now].where((x) => x.trim().isNotEmpty).join(' ').trim();

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _want = false;
    _silence?.cancel();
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

  /// Ново слушане от нулата („Кажи отново“ или първото).
  void _listen() {
    AppScope.read(context).count('voice');
    setState(() {
      _st = _St.listening;
      _done = '';
      _now = '';
      _lastCommitted = '';
      _error = '';
      _parsed = null;
      _fails = 0;
    });
    _want = true;
    _lastSpeech = DateTime.now();
    _silence?.cancel();
    _silence = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_want && DateTime.now().difference(_lastSpeech) > _maxSilence) _finish();
    });
    _session();
  }

  Future<void> _session() async {
    if (!_want || !mounted) return;
    try {
      await _stt.listen(
        onResult: _onResult,
        localeId: 'bg_BG',
        listenFor: const Duration(seconds: 60),
        pauseFor: _maxSilence,
        // ignore: deprecated_member_use
        partialResults: true,
      );
    } catch (_) {
      _fails++;
      if (_fails > 3 && mounted) _stopWith('Нещо прекъсна слушането. Опитайте пак.');
    }
  }

  /// Android спря сам (пауза за въздух) – пускаме го пак, текстът се пази.
  void _again() {
    if (!_want || _restarting || !mounted) return;
    _restarting = true;
    _commit();
    Future.delayed(const Duration(milliseconds: 250), () async {
      _restarting = false;
      if (!_want || !mounted || _stt.isListening) return;
      await _session();
    });
  }

  void _onResult(SpeechRecognitionResult r) {
    if (!mounted) return;
    final w = r.recognizedWords.trim();
    // Закъснял краен резултат от вече запазено парче – да не се повтаря.
    if (w.isNotEmpty && w == _lastCommitted && _now.isEmpty) return;
    // Празен междинен резултат (при пауза) не трие казаното.
    if (w.isEmpty && !r.finalResult) return;
    setState(() {
      // Някои телефони след пауза започват ново парче в същото слушане и
      // забравят старото – тогава старото се запазва, преди да се смени.
      if (_now.isNotEmpty && w.isNotEmpty && _isNewPiece(_now, w)) _commit();
      if (w.isNotEmpty) _now = w;
      if (w.isNotEmpty) {
        _lastSpeech = DateTime.now();
        _fails = 0;
      }
      if (r.finalResult) _commit();
    });
  }

  String _lastCommitted = '';

  void _commit() {
    if (_now.trim().isEmpty) return;
    _lastCommitted = _now.trim();
    _done = _text;
    _now = '';
  }

  static String _first(String x) {
    final parts = x.toLowerCase().split(RegExp(r'\s+'));
    return parts.isEmpty ? '' : parts.first;
  }

  /// Новото не е продължение на досегашното парче.
  static bool _isNewPiece(String old, String w) =>
      _first(old) != _first(w) || w.length < old.length ~/ 2;

  void _onStatus(String s) {
    if (!mounted) return;
    if ((s == 'done' || s == 'notListening') && _want) _again();
  }

  void _onError(SpeechRecognitionError e) {
    if (!mounted) return;
    final msg = e.errorMsg;
    if (msg.contains('permission')) {
      _stopWith('Кайрос няма разрешение за микрофона. Разрешете го от настройките на телефона.');
      return;
    }
    // „Не чух нищо“ при пауза е нормално – продължаваме да слушаме.
    if (msg.contains('no_match') || msg.contains('speech_timeout')) {
      _again();
      return;
    }
    _fails++;
    if (_fails > 3) {
      _stopWith('Нещо прекъсна слушането. Опитайте пак.');
    } else {
      _again();
    }
  }

  void _stopWith(String error) {
    _want = false;
    _silence?.cancel();
    _stt.cancel();
    setState(() {
      _error = error;
      _done = _text;
      _now = '';
      _st = _St.done;
      _parsed = _done.isEmpty ? null : parseVoice(_done, DateTime.now());
    });
  }

  void _finish() {
    if (_st != _St.listening) return;
    _want = false;
    _silence?.cancel();
    _stt.stop();
    setState(() {
      _done = _text;
      _now = '';
      _st = _St.done;
      if (_done.isEmpty) _error = 'Не чух нищо. Натиснете микрофона и опитайте пак.';
      _parsed = _done.isEmpty ? null : parseVoice(_done, DateTime.now());
    });
  }

  void _continue() {
    final e = widget.draft;
    _parsed?.applyTo(e);
    if (_text.isNotEmpty && e.note.trim().isEmpty) e.note = 'Казано: „$_text“';
    Navigator.pushReplacement(
        context,
        MaterialPageRoute(
            builder: (_) => EventFormScreen(draft: e, phoneFromVoice: (_parsed?.phone ?? '').isNotEmpty)));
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
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                  'На телефон с Android работи винаги. В браузъра – само в Chrome. '
                  'Можете да попълните службата на ръка.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: p.textMuted, height: 1.4)),
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: Size.fromHeight(tapH(52))),
                onPressed: _continue,
                child: const Text('Попълни на ръка', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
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
                    ? 'Слушам… Може с паузи. Натиснете, когато сте готови.'
                    : _st == _St.starting
                        ? 'Включвам микрофона…'
                        : 'Натиснете микрофона, за да кажете пак.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: listening ? _red : p.text),
              ),
              const SizedBox(height: 16),
              if (_text.isEmpty && _error.isEmpty && _st != _St.done)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Ключовите думи „адрес“ и „телефон“ помагат на Кайрос да разбере по-лесно – '
                    'кажете ги преди самия адрес и номер.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: p.textMuted, height: 1.4),
                  ),
                ),
              if (_text.isNotEmpty)
                SurfaceCard(
                  child: Text('„$_text“', style: const TextStyle(fontSize: 18, height: 1.35)),
                ),
              if (_st == _St.listening || _st == _St.starting) ...[
                const SizedBox(height: 12),
                _checklist(p, _text.isEmpty ? VoiceParse() : parseVoice(_text, DateTime.now())),
              ],
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(_error,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, color: _red, fontWeight: FontWeight.w600)),
              ],
              if (_st == _St.done) ...[
                const SizedBox(height: 14),
                if (_parsed != null && !_parsed!.isEmpty) _checklist(p, _parsed!),
                if (_parsed != null && _parsed!.isEmpty)
                  Text('Не разбрах подробностите – ще ги попълните във формата.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: p.textMuted)),
                const SizedBox(height: 18),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: Size.fromHeight(tapH(54))),
                  onPressed: _continue,
                  child: Text(_text.isEmpty ? 'Попълни на ръка' : 'Продължи към формата',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: Size.fromHeight(tapH(50))),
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

  /// Какво е разбрано досега: зелено ✓ с разбраното, сиво – какво още може да се каже.
  Widget _checklist(Palette p, VoiceParse v) {
    final e = ChurchEvent(
      id: '',
      ownerId: widget.draft.ownerId,
      churchId: widget.draft.churchId,
      kind: widget.draft.kind,
      startsAt: widget.draft.startsAt,
    );
    v.applyTo(e);
    const green = Color(0xFF3A9D5D);
    Widget row(String label, String? value, String hint, {bool big = false}) {
      final ok = value != null && value.isNotEmpty;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              size: 24, color: ok ? green : p.textMuted.withValues(alpha: .6)),
          const SizedBox(width: 10),
          SizedBox(
              width: 78,
              child: Text(label,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ok ? p.text : p.textMuted))),
          Expanded(
            child: Text(ok ? (value ?? '') : hint,
                style: ok
                    ? TextStyle(fontSize: big ? 24 : 17, fontWeight: FontWeight.w700, letterSpacing: big ? 1 : 0)
                    : TextStyle(fontSize: 14, color: p.textMuted.withValues(alpha: .85))),
          ),
        ]),
      );
    }

    return SurfaceCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        row('Вид', v.kind?.label, 'кръщене, водосвет, опело…'),
        row('Ден', v.day == null ? null : fmtDayLong(e.startsAt), 'утре, в събота, на 20 декември'),
        row('Час', v.hour == null ? null : fmtTime(e.startsAt), 'в 10, в 12 и 45'),
        row('За кого', v.forWhom, 'име, „семейство …“, възраст'),
        row('Адрес', v.address.isNotEmpty ? v.address : (v.outside == true ? 'извън храма' : null),
            '„адрес …“ – ако е извън храма'),
        row('Телефон', v.phone.isEmpty ? null : fmtPhoneGroups(v.phone), '„телефон …“', big: true),
      ]),
    );
  }
}
