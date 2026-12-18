// „Кажи на Кайрос“: разбира казаното на глас и попълва нова служба.
// Само правила – без изкуствен интелект и без интернет. Каквото не е
// разбрано, свещеникът го попълва на ръка във формата.
import 'models.dart';

class VoiceParse {
  EventKind? kind;
  DateTime? day; // само датата
  int? hour;
  int minute = 0;
  String forWhom = '';
  String phone = '';
  String address = '';
  bool? outside;

  bool get isEmpty =>
      kind == null && day == null && hour == null && forWhom.isEmpty && phone.isEmpty && address.isEmpty;

  /// Попълва празната чернова с разбраното.
  void applyTo(ChurchEvent e) {
    if (kind != null) {
      e.kind = kind!;
      e.durationMinutes = kind!.defaultMinutes;
    }
    final d = day ?? DateTime(e.startsAt.year, e.startsAt.month, e.startsAt.day);
    final h = hour ?? (kind?.defaultStartHour ?? e.startsAt.hour);
    e.startsAt = DateTime(d.year, d.month, d.day, h, hour == null ? 0 : minute);
    if (forWhom.isNotEmpty) e.forWhom = forWhom;
    if (phone.isNotEmpty) e.phone = phone;
    if (address.isNotEmpty) e.address = address;
    e.outsideChurch = outside ?? (kind?.defaultOutside ?? e.outsideChurch);
  }
}

class _T {
  final String orig;
  String low;
  int? n; // число (от цифри или дума)
  bool ord = false; // поредно: „двайсети“, „20-ти“
  bool word = false; // числото е казано с дума
  bool used = false;
  _T(this.orig, this.low);
  bool get digits => RegExp(r'^\+?\d+$').hasMatch(low);
}

const _cardinal = {
  'нула': 0, 'един': 1, 'една': 1, 'едно': 1, 'два': 2, 'две': 2, 'три': 3, 'четири': 4,
  'пет': 5, 'шест': 6, 'седем': 7, 'осем': 8, 'девет': 9, 'десет': 10,
  'единадесет': 11, 'единайсет': 11, 'дванадесет': 12, 'дванайсет': 12,
  'тринадесет': 13, 'тринайсет': 13, 'четиринадесет': 14, 'четиринайсет': 14,
  'петнадесет': 15, 'петнайсет': 15, 'шестнадесет': 16, 'шестнайсет': 16,
  'седемнадесет': 17, 'седемнайсет': 17, 'осемнадесет': 18, 'осемнайсет': 18,
  'деветнадесет': 19, 'деветнайсет': 19, 'двадесет': 20, 'двайсет': 20,
  'тридесет': 30, 'трийсет': 30, 'четиридесет': 40, 'четирийсет': 40, 'петдесет': 50,
  // За телефона: „нула осемстотин осемдесет и осем…“
  'шестдесет': 60, 'шейсет': 60, 'седемдесет': 70, 'осемдесет': 80, 'деветдесет': 90,
  'сто': 100, 'двеста': 200, 'триста': 300, 'четиристотин': 400, 'петстотин': 500,
  'шестстотин': 600, 'седемстотин': 700, 'осемстотин': 800, 'деветстотин': 900,
};

/// Слива ли се числото [b] с групата [a], както се казва на глас:
/// „осемстотин | осемдесет“ → 880, „осемдесет и | осем“ → 88, „сто | двайсет и три“ → 123.
/// Цифри с водеща нула („0888“) и дълги числа остават както са.
bool _phoneJoins(String a, String b, bool viaI) {
  bool literal(String x) => x.startsWith('0') || x.startsWith('+') || x.length > 3;
  if (literal(a) || literal(b)) return false;
  final x = int.parse(a), y = int.parse(b);
  if (x >= 100 && x % 100 == 0 && y < 100) return true;
  if (viaI && x % 10 == 0 && x % 100 >= 20 && y >= 1 && y <= 9) return true;
  return false;
}

const _ordinal = {
  'първи': 1, 'втори': 2, 'трети': 3, 'четвърти': 4, 'пети': 5, 'шести': 6,
  'седми': 7, 'осми': 8, 'девети': 9, 'десети': 10,
  'единадесети': 11, 'единайсети': 11, 'дванадесети': 12, 'дванайсети': 12,
  'тринадесети': 13, 'тринайсети': 13, 'четиринадесети': 14, 'четиринайсети': 14,
  'петнадесети': 15, 'петнайсети': 15, 'шестнадесети': 16, 'шестнайсети': 16,
  'седемнадесети': 17, 'седемнайсети': 17, 'осемнадесети': 18, 'осемнайсети': 18,
  'деветнадесети': 19, 'деветнайсети': 19, 'двадесети': 20, 'двайсети': 20,
  'тридесети': 30, 'трийсети': 30,
};

const _months = [
  ('януари', 1), ('февруари', 2), ('март', 3), ('април', 4), ('май', 5), ('юни', 6),
  ('юли', 7), ('август', 8), ('септември', 9), ('октомври', 10), ('ноември', 11), ('декември', 12),
];

const _weekdays = [
  ('понеделн', 1), ('вторн', 2), ('сряд', 3), ('четвъртък', 4), ('петък', 5), ('събот', 6), ('недел', 7),
];

// По реда на проверка: по-точните първо.
const _kinds = [
  (EventKind.arhiereyska, ['архиере', 'владик', 'митрополит']),
  (EventKind.krashtene, ['кръщ', 'кръст']),
  (EventKind.venchavka, ['венча', 'сватб', 'брак']),
  (EventKind.pogrebenie, ['погреб', 'опело', 'опяло', 'опяван']),
  (EventKind.panihida, ['панихид', 'помен']),
  (EventKind.maslosvet, ['маслосвет', 'елеосвещ']),
  (EventKind.vodosvet, ['водосвет', 'освещ']),
  (EventKind.izpoved, ['изповед', 'причаст']),
  (EventKind.kurban, ['курбан']),
  (EventKind.sluzhba, ['литурги', 'вечерн', 'утрен', 'бдени', 'акатист', 'молебен', 'служб']),
];

const _phoneWords = {'телефон', 'телефона', 'тел', 'номер', 'номера', 'gsm', 'мобилен'};
const _streetWords = {'улица', 'ул', 'булевард', 'бул', 'квартал', 'кв', 'село', 'град', 'гр', 'жк', 'ж.к', 'площад', 'пл'};
const _addrStop = {'телефон', 'телефона', 'тел', 'номер', 'номера', 'семейство', 'семейството', 'за', 'в', 'във', 'от', 'на'};
const _placeWords = {
  'зала', 'залата', 'ресторант', 'ресторанта', 'хотел', 'хотела', 'параклис', 'параклиса',
  'манастир', 'манастира', 'болница', 'болницата', 'читалище', 'читалището', 'кметство', 'кметството',
};
const _placeAdj = {
  'ритуална', 'ритуалната', 'траурна', 'траурната', 'нови', 'новите', 'стари', 'старите',
  'централни', 'централните', 'голямата', 'малката', 'градските', 'селските',
};
const _timePrep = {'в', 'във', 'от', 'към', 'около'};
const _whomLead = {
  'детето', 'бебето', 'починалия', 'починалата', 'покойния', 'покойната', 'младоженците',
  'семейството', 'господин', 'госпожа', 'г-н', 'г-жа', 'баба', 'дядо',
};

int? _monthOf(String s) {
  for (final (m, n) in _months) {
    if (m == 'май' ? s == 'май' : s.startsWith(m)) return n;
  }
  return null;
}

bool _isUpper(String s) {
  if (s.isEmpty) return false;
  final c = s[0];
  return c != c.toLowerCase() && c == c.toUpperCase();
}

VoiceParse parseVoice(String text, DateTime now) {
  final r = VoiceParse();
  final today = DateTime(now.year, now.month, now.day);

  // ---- думи → парчета
  var src = text.replaceAll(RegExp(r'[,;!?„“"()]'), ' ');
  src = src.replaceAllMapped(RegExp(r'(\d)[-–](\d)'), (m) => '${m[1]} ${m[2]}'); // 0888-123-456
  final toks = <_T>[];
  for (final w in src.split(RegExp(r'\s+'))) {
    if (w.isEmpty) continue;
    var low = w.toLowerCase();
    if (low.endsWith('.') && !RegExp(r'^\d+\.\d+\.?$').hasMatch(low)) low = low.substring(0, low.length - 1);
    if (low.isEmpty) continue;
    final t = _T(w.replaceAll(RegExp(r'\.$'), ''), low);
    final ordM = RegExp(r'^(\d{1,2})-?(ти|ви|ри|ми)$').firstMatch(low);
    if (ordM != null) {
      t.n = int.parse(ordM[1]!);
      t.ord = true;
      t.low = ordM[1]!;
    } else if (RegExp(r'^\d+$').hasMatch(low)) {
      t.n = int.parse(low.length > 6 ? low.substring(0, 6) : low);
    } else if (_cardinal.containsKey(low)) {
      t.n = _cardinal[low];
      t.word = true;
      t.low = '${t.n}';
    } else if (_ordinal.containsKey(low)) {
      t.n = _ordinal[low];
      t.word = true;
      t.ord = true;
      t.low = '${t.n}';
    }
    toks.add(t);
  }
  // „двайсет и пет“ → 25, „двайсет и първи“ → 21
  for (var i = 0; i + 2 < toks.length; i++) {
    final a = toks[i], b = toks[i + 1], c = toks[i + 2];
    if (a.word && !a.ord && const {20, 30, 40, 50}.contains(a.n) && b.low == 'и' &&
        c.word && c.n != null && c.n! >= 1 && c.n! <= 9) {
      final m = _T('${a.orig} и ${c.orig}', '${a.n! + c.n!}')
        ..n = a.n! + c.n!
        ..word = true
        ..ord = c.ord;
      toks.replaceRange(i, i + 3, [m]);
    }
  }
  String low(int i) => i >= 0 && i < toks.length ? toks[i].low : '';
  void use(int i) {
    if (i >= 0 && i < toks.length) toks[i].used = true;
  }

  // ---- телефон
  for (var i = 0; i < toks.length && r.phone.isEmpty; i++) {
    final t = toks[i];
    if (!t.digits) continue;
    final afterWord = _phoneWords.contains(low(i - 1));
    final plus = t.low.startsWith('+') || t.low.startsWith('359');
    if (!(t.low.startsWith('0') || plus || afterWord)) continue;
    final want = plus ? 13 : 10;
    // Числата се събират по групи, както се казват; „80 и 8“ е 88, не „80“ и край.
    final groups = <String>[];
    var j = i, end = i; // end – първото невзето парче
    while (j < toks.length) {
      var k = j;
      var viaI = false;
      if (toks[j].low == 'и' && groups.isNotEmpty && j + 1 < toks.length && toks[j + 1].digits) {
        viaI = true;
        k = j + 1;
      }
      if (!toks[k].digits) break;
      final x = toks[k].low;
      if (groups.isNotEmpty && _phoneJoins(groups.last, x, viaI)) {
        groups[groups.length - 1] = '${int.parse(groups.last) + int.parse(x)}';
      } else {
        if (viaI || groups.join().length >= want) break;
        groups.add(x);
      }
      j = k + 1;
      end = j;
    }
    final s = groups.join();
    final len = s.replaceAll('+', '').length;
    if (len >= 9) {
      r.phone = s;
      for (var k = i; k < end; k++) {
        use(k);
      }
      if (afterWord) use(i - 1);
    }
  }
  for (var i = 0; i < toks.length; i++) {
    if (_phoneWords.contains(toks[i].low) && (i + 1 >= toks.length || toks[i + 1].used)) use(i);
  }

  // ---- вид
  outer:
  for (final (k, stems) in _kinds) {
    for (var i = 0; i < toks.length; i++) {
      if (toks[i].used) continue;
      if (stems.any((s) => toks[i].low.startsWith(s))) {
        r.kind = k;
        use(i);
        break outer;
      }
    }
  }

  // ---- дата
  for (var i = 0; i < toks.length; i++) {
    final t = toks[i];
    if (t.used) continue;
    DateTime? d;
    if (t.low == 'днес') {
      d = today;
    } else if (t.low == 'утре') {
      d = today.add(const Duration(days: 1));
    } else if (t.low == 'вдругиден' || t.low == 'другиден') {
      d = today.add(const Duration(days: 2));
    } else {
      for (final (stem, wd) in _weekdays) {
        if (t.low.startsWith(stem)) {
          var diff = (wd - today.weekday) % 7;
          if (diff == 0) diff = 7;
          d = today.add(Duration(days: diff));
          break;
        }
      }
    }
    if (d == null && t.n != null && t.n! >= 1 && t.n! <= 31) {
      final m = _monthOf(low(i + 1));
      if (m != null) {
        var year = today.year;
        final yTok = i + 2 < toks.length ? toks[i + 2] : null;
        if (yTok != null && yTok.n != null && yTok.n! >= 2024 && yTok.n! <= 2100) {
          year = yTok.n!;
          use(i + 2);
          if (low(i + 3).startsWith('г')) use(i + 3);
        } else if (DateTime(year, m, t.n!).isBefore(today)) {
          year++;
        }
        d = DateTime(year, m, t.n!);
        use(i + 1);
      } else if (t.ord && !_timePrep.contains(low(i - 1))) {
        // „на двайсети“ – този месец, или следващия, ако денят е минал
        var dd = DateTime(today.year, today.month, t.n!);
        if (dd.isBefore(today)) dd = DateTime(today.year, today.month + 1, t.n!);
        d = dd;
        if (low(i + 1) == 'число') use(i + 1);
      }
    }
    if (d == null) {
      final m = RegExp(r'^(\d{1,2})\.(\d{1,2})\.?(\d{2,4})?$').firstMatch(t.low);
      if (m != null && !_timePrep.contains(low(i - 1))) {
        final dd = int.parse(m[1]!), mm = int.parse(m[2]!);
        if (dd >= 1 && dd <= 31 && mm >= 1 && mm <= 12) {
          var year = m[3] == null ? today.year : int.parse(m[3]!);
          if (year < 100) year += 2000;
          if (m[3] == null && DateTime(year, mm, dd).isBefore(today)) year++;
          d = DateTime(year, mm, dd);
        }
      }
    }
    if (d != null) {
      r.day = d;
      use(i);
      if (const {'на', 'в', 'във', 'този', 'тази', 'следващата', 'следващия', 'идната', 'идния'}.contains(low(i - 1))) use(i - 1);
      break;
    }
  }

  // ---- час
  bool am = false, pm = false;
  int? spoken; // часът, както е казан (за „в 2“ → 14:00)
  for (var i = 0; i < toks.length; i++) {
    final l = toks[i].low;
    if (l.startsWith('сутрин')) {
      am = true;
      use(i);
    } else if (l.startsWith('следобед') || l.startsWith('следобяд') || l.startsWith('вечер')) {
      pm = true;
      use(i);
    }
  }
  for (var i = 0; i < toks.length && r.hour == null; i++) {
    final t = toks[i];
    if (t.used) continue;
    final c = RegExp(r'^(\d{1,2})[:.](\d{2})$').firstMatch(t.low);
    // 12:45 винаги е час; 12.45 – час, ако след точката не е месец (или е казано „в“)
    if (c != null && (t.low.contains(':') || int.parse(c[2]!) > 12 || _timePrep.contains(low(i - 1)))) {
      final h = int.parse(c[1]!), m = int.parse(c[2]!);
      if (h <= 23 && m <= 59) {
        r.hour = h;
        spoken = h;
        r.minute = m;
        use(i);
        if (_timePrep.contains(low(i - 1))) use(i - 1);
        if (low(i + 1).startsWith('час') || low(i + 1) == 'ч') use(i + 1);
      }
      continue;
    }
    if (t.n == null || t.ord || t.n! > 24) continue;
    final prep = _timePrep.contains(low(i - 1));
    final hours = low(i + 1).startsWith('час') || low(i + 1) == 'ч';
    // „2 и 35“, „12 и половина“ – час и без „в“
    final andMin = low(i + 1) == 'и' &&
        i + 2 < toks.length &&
        (toks[i + 2].low.startsWith('половин') ||
            toks[i + 2].low.startsWith('четвърт') ||
            (toks[i + 2].n != null && !toks[i + 2].ord && toks[i + 2].n! <= 59));
    if (!prep && !hours && !andMin) continue;
    if (_monthOf(low(i + 1)) != null) continue;
    r.hour = t.n! == 24 ? 0 : t.n!;
    spoken = t.n;
    use(i);
    if (prep) use(i - 1);
    var j = i + 1;
    if (hours) {
      use(j);
      j++;
    }
    if (low(j) == 'и' && j + 1 < toks.length) {
      final nx = toks[j + 1];
      if (nx.low.startsWith('половин')) {
        r.minute = 30;
      } else if (nx.low.startsWith('четвърт')) {
        r.minute = 15;
      } else if (nx.n != null && nx.n! <= 59 && !nx.used) {
        r.minute = nx.n!;
      }
      if (r.minute > 0) {
        use(j);
        use(j + 1);
        if (low(j + 2).startsWith('минут')) use(j + 2);
      }
    } else if (low(j) == 'без' && j + 1 < toks.length) {
      final nx = toks[j + 1];
      final less = nx.low.startsWith('четвърт') ? 15 : (nx.n != null && nx.n! < 60 ? nx.n! : 0);
      if (less > 0) {
        r.hour = (r.hour! + 23) % 24;
        r.minute = 60 - less;
        use(j);
        use(j + 1);
        if (low(j + 2).startsWith('минут')) use(j + 2);
      }
    } else if (j < toks.length && toks[j].n != null && !toks[j].used && !toks[j].ord &&
        toks[j].n! <= 59 && _monthOf(low(j + 1)) == null) {
      r.minute = toks[j].n!; // „в 12 45“
      use(j);
      if (low(j + 1).startsWith('минут')) use(j + 1);
      use(j);
    }
  }
  if (r.hour == null) {
    for (var i = 0; i < toks.length; i++) {
      if (toks[i].low == 'обед' || toks[i].low == 'обяд') {
        r.hour = 12;
        use(i);
        if (low(i - 1) == 'на') use(i - 1);
        break;
      }
    }
  }
  if (r.hour != null) {
    if (pm && r.hour! < 12) r.hour = r.hour! + 12;
    if (!am && !pm && spoken != null && spoken >= 1 && spoken <= 6) r.hour = (r.hour! + 12) % 24;
  }

  // ---- място
  for (var i = 0; i < toks.length; i++) {
    final l = toks[i].low;
    if (l == 'вкъщи' || ((l == 'дома' || l == 'дом' || l == 'къщи') && const {'в', 'у', 'на'}.contains(low(i - 1)))) {
      r.outside = true;
      use(i);
      if (const {'в', 'у', 'на'}.contains(low(i - 1))) use(i - 1);
    } else if ((l == 'храма' || l == 'църквата') && r.outside == null) {
      r.outside = false;
      use(i);
      if (const {'в', 'във'}.contains(low(i - 1))) use(i - 1);
    }
  }

  // ---- адрес: „адрес …“, „улица …“, „село …“
  for (var i = 0; i < toks.length; i++) {
    final l = toks[i].low;
    final isAddr = l.startsWith('адрес');
    if (!isAddr && !_streetWords.contains(l)) continue;
    final parts = <String>[];
    var j = isAddr ? i + 1 : i;
    if (isAddr && low(j) == 'е') j++;
    for (; j < toks.length && parts.length < 10; j++) {
      final t = toks[j];
      if (t.used) break;
      // „номер 12“ / „№ 12“ в адреса не е телефон
      final houseNo = (t.low == 'номер' || t.low == '№') && j + 1 < toks.length && toks[j + 1].n != null;
      if (parts.isNotEmpty && !houseNo && _addrStop.contains(t.low)) break;
      parts.add(t.orig);
      t.used = true;
    }
    if (parts.isNotEmpty) {
      use(i);
      if (const {'на', 'в', 'във'}.contains(low(i - 1))) use(i - 1);
      r.address = parts.join(' ');
      r.outside = true;
    }
    break;
  }

  // ---- място без улица: „на Нови гробища“, „в ритуалната зала“, „в зала Европа“
  for (var i = 0; i < toks.length; i++) {
    final t = toks[i];
    if (t.used) continue;
    final cemetery = t.low.startsWith('гробищ');
    if (!cemetery && !_placeWords.contains(t.low)) continue;
    r.outside = true;
    if (r.address.isNotEmpty) break;
    var start = i;
    if (i > 0 && !toks[i - 1].used && _placeAdj.contains(toks[i - 1].low)) start = i - 1;
    final parts = <String>[for (var k = start; k <= i; k++) toks[k].orig];
    var j = i + 1;
    // име на залата / ресторанта: „зала Европа“, „хотел Верея 2“
    while (!cemetery && j < toks.length && parts.length < 6 && !toks[j].used &&
        (_isUpper(toks[j].orig) || (toks[j].n != null && !toks[j].ord)) &&
        _monthOf(toks[j].low) == null) {
      parts.add(toks[j].orig);
      j++;
    }
    for (var k = start; k < j; k++) {
      use(k);
    }
    if (const {'на', 'в', 'във', 'до'}.contains(low(start - 1))) use(start - 1);
    r.address = parts.join(' ');
    break;
  }
  if (r.address.isNotEmpty) r.address = r.address[0].toUpperCase() + r.address.substring(1);

  // ---- възраст (при кръщене): „Мария 6 месеца“, „Иванка на 2 годинки“
  var age = '';
  bool isUnit(String l) =>
      l.startsWith('месе') || l.startsWith('годин') || l.startsWith('годиш') || l.startsWith('седмиц');
  for (var i = 0; i < toks.length && age.isEmpty; i++) {
    final t = toks[i];
    if (t.used || !isUnit(t.low)) continue;
    final prev = i > 0 ? toks[i - 1] : null;
    final hasNum = prev != null && !prev.used && (prev.n != null || prev.low == 'половин');
    if (!hasNum && !t.low.startsWith('годин')) continue;
    age = hasNum ? '${prev.orig} ${t.orig}' : t.orig;
    use(i);
    if (hasNum) {
      use(i - 1);
      if (const {'на', 'от'}.contains(low(i - 2))) use(i - 2);
    }
    if (low(i + 1) == 'и' && low(i + 2).startsWith('половин')) {
      age += ' и ${toks[i + 2].orig}';
      use(i + 1);
      use(i + 2);
    }
  }

  // ---- за кого
  String takeNames(int j, List<String> into) {
    for (; j < toks.length && into.length < 4; j++) {
      final t = toks[j];
      if (t.used || t.n != null) break;
      if (_isUpper(t.orig) && _monthOf(t.low) == null) {
        into.add(t.orig);
        t.used = true;
      } else {
        break;
      }
    }
    return into.join(' ');
  }

  for (var i = 0; i < toks.length && r.forWhom.isEmpty; i++) {
    if (toks[i].used) continue;
    if (toks[i].low.startsWith('семейств')) {
      final names = takeNames(i + 1, ['семейство']);
      if (names != 'семейство') {
        use(i);
        r.forWhom = names;
      }
    }
  }
  for (var i = 0; i + 1 < toks.length && r.forWhom.isEmpty; i++) {
    if (toks[i].used || !const {'за', 'на'}.contains(toks[i].low)) continue;
    final lead = <String>[];
    var j = i + 1;
    while (j < toks.length && _whomLead.contains(toks[j].low) && !toks[j].used) {
      lead.add(toks[j].low);
      j++;
    }
    final names = takeNames(j, []);
    if (names.isNotEmpty) {
      r.forWhom = [...lead, names].join(' ');
      for (var k = i; k < j; k++) {
        use(k);
      }
    }
  }
  if (r.forWhom.isEmpty) {
    // Имена, казани без „за“/„на“ – „Мария 6 месеца“.
    for (var i = 0; i < toks.length && r.forWhom.isEmpty; i++) {
      if (toks[i].used || !_isUpper(toks[i].orig)) continue;
      if (_monthOf(toks[i].low) != null) continue;
      r.forWhom = takeNames(i, []);
    }
  }
  if (age.isNotEmpty) r.forWhom = r.forWhom.isEmpty ? age : '${r.forWhom}, $age';
  return r;
}
