import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/layout.dart' show tapH;

/// Разделите в анкетата: ключ (както го пази сървърът) и име.
const _sections = [
  ('calendar', 'Календар'),
  ('reminders', 'Напомняния и аларма'),
  ('voice', '„Кажи на Кайрос“'),
  ('duties', 'Дежурства'),
  ('leaves', 'Почивки'),
  ('chat', 'Чат'),
  ('cash', 'Каса'),
  ('stock', 'Склад'),
  ('ical', 'Календар в Google и iPhone'),
];

/// Името на раздел по ключа (за резултатите при създателя).
String surveySectionName(String key) => key == 'desktop'
    ? 'Настолна версия'
    : _sections.where((x) => x.$1 == key).map((x) => x.$2).firstOrNull ?? key;

const surveyDeviceNames = {
  'phone': 'На телефона',
  'desktop': 'Настолната версия',
  'both': 'И двете',
};

final surveySectionKeys = [for (final x in _sections) x.$1];

const surveyFrequencyNames = {
  'daily': 'Всеки ден',
  'weekly': 'Няколко пъти седмично',
  'rarely': 'Рядко',
};

const surveySourceNames = {
  'colleague': 'От колега',
  'invite': 'От покана за храма',
  'internet': 'От интернет',
  'other': 'Друго',
};

/// Отваря анкетата. Сама се отваря веднъж (виж shell), иначе – от „Обратна връзка“.
Future<void> openSurvey(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const SurveyScreen()));

class SurveyScreen extends StatefulWidget {
  const SurveyScreen({super.key});

  @override
  State<SurveyScreen> createState() => _SurveyScreenState();
}

class _SurveyScreenState extends State<SurveyScreen> {
  bool _anonymous = false;
  final _stars = <String, int>{};
  final _comments = <String, TextEditingController>{};
  final _missing = TextEditingController();
  int? _recommend;
  String? _frequency;
  String? _device;
  String? _source;
  final _sourceOther = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _comments.values) {
      c.dispose();
    }
    _missing.dispose();
    _sourceOther.dispose();
    super.dispose();
  }

  TextEditingController _comment(String key) => _comments.putIfAbsent(key, TextEditingController.new);

  /// Само разделите, до които човекът има достъп.
  List<(String, String)> _visible(AppState s) {
    final churches = s.myChurches;
    final cash = churches.any((c) => c.cashEnabled && s.canSeeCash(c.id));
    final stock = churches.any((c) => c.stockEnabled);
    return [
      for (final x in _sections)
        if (!(x.$1 == 'chat' && !s.chatOn) && !(x.$1 == 'cash' && !cash) && !(x.$1 == 'stock' && !stock)) x,
    ];
  }

  Future<void> _send(List<(String, String)> visible) async {
    final ratings = <String, Map<String, Object>>{};
    for (final (key, _) in visible) {
      final st = _stars[key];
      final cm = _comments[key]?.text.trim() ?? '';
      if (st == null && cm.isEmpty) continue;
      ratings[key] = {if (st != null) 'stars': st, if (cm.isNotEmpty) 'comment': cm};
    }
    // Оценката на настолната версия – само ако я ползва.
    if (_device == 'desktop' || _device == 'both') {
      final st = _stars['desktop'];
      final cm = _comments['desktop']?.text.trim() ?? '';
      if (st != null || cm.isNotEmpty) ratings['desktop'] = {if (st != null) 'stars': st, if (cm.isNotEmpty) 'comment': cm};
    }
    final missing = _missing.text.trim();
    if (ratings.isEmpty && missing.isEmpty && _recommend == null && _frequency == null && _source == null && _device == null) {
      showMessage(context, 'Оценете поне един раздел или напишете нещо.');
      return;
    }
    setState(() => _busy = true);
    try {
      await AppScope.read(context).submitSurvey(
        anonymous: _anonymous,
        ratings: ratings,
        missing: missing.isEmpty ? null : missing,
        recommend: _recommend,
        frequency: _frequency,
        device: _device,
        source: _source,
        sourceOther: _source == 'other' && _sourceOther.text.trim().isNotEmpty ? _sourceOther.text.trim() : null,
      );
      if (!mounted) return;
      showMessage(context, 'Благодарим за отделеното време.');
      Navigator.pop(context);
    } on AppError catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final visible = _visible(s);
    final hint = TextStyle(fontSize: 14, color: p.textMuted);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Затвори',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          children: [
            const Text('Помогнете ни да подобрим Кайрос',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.2)),
            const SizedBox(height: 8),
            Text('Две минути. Оценете разделите, които ползвате – всяко мнение помага Кайрос да стане по-добър.',
                style: TextStyle(fontSize: 16, color: p.textMuted, height: 1.4)),
            const SizedBox(height: 14),
            SurfaceCard(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _anonymous,
                onChanged: (v) => setState(() => _anonymous = v),
                title: const Text('Анонимно', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                subtitle: Text(_anonymous ? 'Създателят няма да вижда кой е писал' : 'Създателят ще вижда името Ви',
                    style: hint),
              ),
              ),
            ),
            const SizedBox(height: 10),
            for (final (key, name) in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SurfaceCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _Stars(
                        value: _stars[key],
                        onChanged: (v) => setState(() => v == null ? _stars.remove(key) : _stars[key] = v),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _comment(key),
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 1000,
                      buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Коментар (по желание)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ]),
                ),
              ),
            SurfaceCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Какво липсва?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TextField(
                  controller: _missing,
                  minLines: 2,
                  maxLines: 6,
                  maxLength: 2000,
                  buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Напишете какво бихте искали в Кайрос',
                    border: OutlineInputBorder(),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            SurfaceCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Бихте ли препоръчали Кайрос на колега?',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('0 – не, 10 – непременно', style: hint),
                const SizedBox(height: 10),
                Row(children: [
                  for (var i = 0; i <= 10; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(child: _Score(i, selected: _recommend == i, onTap: () => setState(() => _recommend = _recommend == i ? null : i))),
                  ],
                ]),
              ]),
            ),
            const SizedBox(height: 10),
            SurfaceCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Колко често отваряте Кайрос?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final e in surveyFrequencyNames.entries)
                    ChoiceChip(
                      label: Text(e.value),
                      selected: _frequency == e.key,
                      onSelected: (on) => setState(() => _frequency = on ? e.key : null),
                    ),
                ]),
              ]),
            ),
            const SizedBox(height: 10),
            SurfaceCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Къде ползвате Кайрос най-често?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final e in surveyDeviceNames.entries)
                    ChoiceChip(
                      label: Text(e.value),
                      selected: _device == e.key,
                      onSelected: (on) => setState(() => _device = on ? e.key : null),
                    ),
                ]),
              ]),
            ),
            const SizedBox(height: 10),
            // Само ако ползва настолната версия – иначе няма как да я оцени.
            if (_device == 'desktop' || _device == 'both') ...[
              SurfaceCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('Как оценявате настолната версия на Кайрос?',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _Stars(
                      value: _stars['desktop'],
                      onChanged: (v) => setState(() => v == null ? _stars.remove('desktop') : _stars['desktop'] = v),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _comment('desktop'),
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 1000,
                    buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Коментар (по желание)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 10),
            ],
            SurfaceCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Откъде разбрахте за Кайрос?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final e in surveySourceNames.entries)
                    ChoiceChip(
                      label: Text(e.value),
                      selected: _source == e.key,
                      onSelected: (on) => setState(() => _source = on ? e.key : null),
                    ),
                ]),
                if (_source == 'other') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _sourceOther,
                    maxLength: 300,
                    buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Откъде?',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: Size.fromHeight(tapH(54))),
              onPressed: _busy ? null : () => _send(visible),
              icon: const Icon(Icons.send_rounded),
              label: const Text('Изпрати'),
            ),
            const SizedBox(height: 6),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Не сега')),
            const SizedBox(height: 4),
            Text('Анкетата остава в Профил → „Обратна връзка“ и може да се попълни пак.',
                textAlign: TextAlign.center, style: hint),
          ],
        ),
      ),
    );
  }
}

/// Пет звезди; второ натискане на същата звезда маха оценката.
class _Stars extends StatelessWidget {
  final int? value;
  final ValueChanged<int?> onChanged;
  const _Stars({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 1; i <= 5; i++)
        Semantics(
          button: true,
          label: '$i от 5',
          selected: value == i,
          child: InkResponse(
            radius: 22,
            onTap: () => onChanged(value == i ? null : i),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Icon(
                value != null && i <= value! ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 32,
                color: value != null && i <= value! ? p.primary : p.textMuted.withValues(alpha: .6),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Едно число от 0 до 10 (всички в един ред).
class _Score extends StatelessWidget {
  final int n;
  final bool selected;
  final VoidCallback onTap;
  const _Score(this.n, {required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '$n от 10',
      child: Material(
        color: selected ? p.primary : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: selected ? p.primary : p.border, width: 1.2),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: SizedBox(
            height: 42,
            child: Center(
              child: FittedBox(
                child: Text('$n',
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700, color: selected ? p.onPrimary : p.text)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
