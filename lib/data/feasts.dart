/// Църковни празници за календара: неподвижните (една и съща дата всяка
/// година, по новоюлианския календар на БПЦ) и подвижните – от Великден,
/// който се смята по Пасхалията (юлиански, +13 дни за 1900–2099).
/// Без всекидневния светия – само големите празници и задушниците.
library;

class Feast {
  final String name;

  /// Голям празник (Господски, Богородичен, Великден) – по-силно отбелязан.
  final bool great;
  const Feast(this.name, {this.great = false});
}

const _fixed = <int, Feast>{
  // ключ: месец * 100 + ден
  101: Feast('Обрезание Господне. Св. Василий Велики'),
  106: Feast('Богоявление', great: true),
  107: Feast('Св. Йоан Кръстител'),
  117: Feast('Св. Антоний Велики'),
  118: Feast('Св. Атанасий Велики'),
  130: Feast('Св. Три Светители'),
  202: Feast('Сретение Господне', great: true),
  309: Feast('Св. 40 мъченици'),
  325: Feast('Благовещение', great: true),
  423: Feast('Св. Георги Победоносец'),
  511: Feast('Св. Кирил и Методий'),
  521: Feast('Св. Константин и Елена'),
  624: Feast('Рождество на св. Йоан Кръстител'),
  629: Feast('Св. Петър и Павел'),
  720: Feast('Св. пророк Илия'),
  806: Feast('Преображение Господне', great: true),
  815: Feast('Успение Богородично', great: true),
  829: Feast('Отсичане главата на св. Йоан Кръстител'),
  908: Feast('Рождество Богородично', great: true),
  914: Feast('Въздвижение на Светия Кръст', great: true),
  1014: Feast('Св. Петка Българска'),
  1019: Feast('Св. Иван Рилски'),
  1026: Feast('Св. Димитър'),
  1108: Feast('Св. Архангел Михаил'),
  1121: Feast('Въведение Богородично', great: true),
  1130: Feast('Св. Андрей Първозвани'),
  1206: Feast('Св. Николай Чудотворец'),
  1220: Feast('Св. Игнатий Богоносец'),
  1224: Feast('Бъдни вечер'),
  1225: Feast('Рождество Христово', great: true),
  1226: Feast('Събор на Пресвета Богородица'),
  1227: Feast('Св. първомъченик Стефан'),
};

/// Православен Великден за годината (по григорианския календар).
DateTime orthodoxEaster(int y) {
  final a = y % 4, b = y % 7, c = y % 19;
  final d = (19 * c + 15) % 30;
  final e = (2 * a + 4 * b - d + 34) % 7;
  final month = (d + e + 114) ~/ 31;
  final day = (d + e + 114) % 31 + 1;
  // Юлианска дата → григорианска (+13 дни за 1900–2099).
  return DateTime(y, month, day).add(const Duration(days: 13));
}

final _movableCache = <int, Map<int, Feast>>{};

Map<int, Feast> _movable(int y) => _movableCache.putIfAbsent(y, () {
      final p = orthodoxEaster(y);
      int k(int off) {
        final d = DateTime(p.year, p.month, p.day + off);
        return d.year == y ? d.month * 100 + d.day : -1;
      }

      // Архангелова задушница – съботата преди 8 ноември.
      final nov8 = DateTime(y, 11, 8);
      final arh = nov8.subtract(Duration(days: (nov8.weekday - DateTime.saturday + 7) % 7 == 0 ? 7 : (nov8.weekday - DateTime.saturday + 7) % 7));
      return {
        k(-57): const Feast('Месни задушница'),
        k(-49): const Feast('Сирни заговезни'),
        k(-48): const Feast('Начало на Великия пост'),
        k(-8): const Feast('Лазаровден'),
        k(-7): const Feast('Цветница'),
        k(-3): const Feast('Велики четвъртък'),
        k(-2): const Feast('Велики петък'),
        k(-1): const Feast('Велика събота'),
        k(0): const Feast('Възкресение Христово', great: true),
        k(1): const Feast('Светли понеделник'),
        k(2): const Feast('Светли вторник'),
        k(39): const Feast('Възнесение Господне', great: true),
        k(48): const Feast('Черешова задушница'),
        k(49): const Feast('Петдесетница', great: true),
        k(50): const Feast('Св. Дух'),
        arh.month * 100 + arh.day: const Feast('Архангелова задушница'),
      }..remove(-1);
    });

/// Празникът в деня, ако има. Подвижният е с предимство пред неподвижния.
Feast? feastOn(DateTime d) => _movable(d.year)[d.month * 100 + d.day] ?? _fixed[d.month * 100 + d.day];

/// Неделя или празник – за червеното в календара.
bool isRedDay(DateTime d) => d.weekday == DateTime.sunday || feastOn(d) != null;
