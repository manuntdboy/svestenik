import 'package:flutter_test/flutter_test.dart';
import 'package:kairos/data/models.dart';
import 'package:kairos/data/voice_parse.dart';

void main() {
  // Неделя, 13 декември 2026, 15:00
  final now = DateTime(2026, 12, 13, 15);

  test('кръщене в събота, семейство, телефон', () {
    final r = parseVoice('Кръщене в събота в 11 часа семейство Петрови телефон 0888 123 456', now);
    expect(r.kind, EventKind.krashtene);
    expect(r.day, DateTime(2026, 12, 19));
    expect(r.hour, 11);
    expect(r.minute, 0);
    expect(r.forWhom, 'семейство Петрови');
    expect(r.phone, '0888123456');
  });

  test('опело утре в 2 и половина', () {
    final r = parseVoice('опело утре в 2 и половина на Иван Георгиев', now);
    expect(r.kind, EventKind.pogrebenie);
    expect(r.day, DateTime(2026, 12, 14));
    expect(r.hour, 14);
    expect(r.minute, 30);
    expect(r.forWhom, 'Иван Георгиев');
  });

  test('водосвет с дата, час и адрес', () {
    final r = parseVoice('Водосвет на 20 декември в 10:30 адрес улица Раковски 12', now);
    expect(r.kind, EventKind.vodosvet);
    expect(r.day, DateTime(2026, 12, 20));
    expect(r.hour, 10);
    expect(r.minute, 30);
    expect(r.address, contains('Раковски 12'));
    expect(r.outside, true);
  });

  test('думи вместо цифри, без четвърт, следващата година', () {
    final r = parseVoice(
        'панихида на 5 януари в единайсет без четвърт телефон нула осем осем осем едно две три четири пет шест', now);
    expect(r.kind, EventKind.panihida);
    expect(r.day, DateTime(2027, 1, 5));
    expect(r.hour, 10);
    expect(r.minute, 45);
    expect(r.phone, '0888123456');
  });

  test('литургия в неделя сутринта', () {
    final r = parseVoice('Литургия в неделя в 8 сутринта', now);
    expect(r.kind, EventKind.sluzhba);
    expect(r.day, DateTime(2026, 12, 20));
    expect(r.hour, 8);
  });

  test('попълва черновата', () {
    final e = ChurchEvent(id: 'x', ownerId: 'a', churchId: 'c', kind: EventKind.krashtene, startsAt: DateTime(2026, 12, 13, 16));
    parseVoice('Водосвет утре в 9 за семейство Иванови 0899 111 222', now).applyTo(e);
    expect(e.kind, EventKind.vodosvet);
    expect(e.startsAt, DateTime(2026, 12, 14, 9));
    expect(e.durationMinutes, EventKind.vodosvet.defaultMinutes);
    expect(e.outsideChurch, true);
    expect(e.forWhom, 'семейство Иванови');
    expect(e.phone, '0899111222');
  });

  test('часове с минути – всякакъв запис', () {
    (int?, int) t(String x) {
      final r = parseVoice(x, now);
      return (r.hour, r.minute);
    }

    expect(t('кръщене в 12:45'), (12, 45));
    expect(t('кръщене 12:35'), (12, 35));
    expect(t('кръщене в 2:35'), (14, 35));
    expect(t('кръщене в 14:35'), (14, 35));
    expect(t('кръщене 12.45'), (12, 45));
    expect(t('кръщене в 12 45'), (12, 45));
    expect(t('кръщене в 12 и 47'), (12, 47));
    expect(t('кръщене 2 и 35'), (14, 35));
    expect(t('кръщене в 14 часа и 35 минути'), (14, 35));
    expect(t('кръщене в дванайсет и четирийсет и пет'), (12, 45));
    expect(t('кръщене в два и трийсет и пет'), (14, 35));
    expect(t('кръщене в 1 без 20'), (12, 40));
  });

  test('кръщене: име и възраст', () {
    expect(parseVoice('кръщене Мария 6 месеца', now).forWhom, 'Мария, 6 месеца');
    final r = parseVoice('Кръщене в събота в 11 Иванка на 2 години', now);
    expect(r.forWhom, 'Иванка, 2 години');
    expect(r.hour, 11);
    expect(parseVoice('кръщене Петър една годинка', now).forWhom, 'Петър, една годинка');
    expect(parseVoice('кръщене на Георги година и половина', now).forWhom, 'Георги, година и половина');
    expect(parseVoice('кръщене в събота в 12:30 Мария на шест месеца', now).forWhom, 'Мария, шест месеца');
    expect(parseVoice('Мария на шест месеца', now).forWhom, 'Мария, шест месеца');
  });

  test('адреси и места', () {
    var r = parseVoice('Опело на Нови гробища в 13 часа', now);
    expect(r.kind, EventKind.pogrebenie);
    expect(r.hour, 13);
    expect(r.address, 'Нови гробища');
    expect(r.outside, true);
    expect(r.forWhom, '');

    r = parseVoice('Водосвет на улица Васил Левски 200', now);
    expect(r.address, 'Улица Васил Левски 200');
    expect(r.forWhom, '');

    r = parseVoice('Панихида в ритуалната зала утре в 10', now);
    expect(r.address, 'Ритуалната зала');
    expect(r.day, DateTime(2026, 12, 14));
    expect(r.hour, 10);

    r = parseVoice('Водосвет вкъщи адрес улица Раковски номер 12 семейство Петрови', now);
    expect(r.outside, true);
    expect(r.address, 'Улица Раковски номер 12');
    expect(r.forWhom, 'семейство Петрови');
    expect(r.phone, '');

    r = parseVoice('Водосвет в събота в 10 Мария адрес улица Васил Левски 200 телефон 0888 123 456', now);
    expect(r.forWhom, 'Мария');
    expect(r.address, 'Улица Васил Левски 200');
    expect(r.phone, '0888123456');
    expect(r.hour, 10);

    r = parseVoice('опело в 11 на гробищата', now);
    expect(r.address, 'Гробищата');
  });

  test('телефон по групи, както се казва на глас', () {
    var r = parseVoice(
        'кръщене в събота телефон нула осемстотин осемдесет и осем сто двайсет и три четиристотин петдесет и шест', now);
    expect(r.phone, '0888123456');
    // Google понякога пише „80 и 8“ – „и“ не бива да реже номера.
    r = parseVoice('кръщене в събота телефон 0 800 80 и 8 123 4 50 и 6', now);
    expect(r.phone, '0888123456');
    // Последните цифри не се губят: „50 и 6“ е 56, не 50.
    r = parseVoice('водосвет в неделя телефон 0888 123 4 50 и 6', now);
    expect(r.phone, '0888123456');
    // „и“ след пълния номер не го разваля.
    r = parseVoice('опело утре телефон 0888 123 456 и в 11 часа', now);
    expect(r.phone, '0888123456');
    expect(r.hour, 11);
  });

  test('нищо разбрано', () {
    expect(parseVoice('добър ден', now).isEmpty, true);
  });
}
