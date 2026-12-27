// „Ръководство за касата“ – отваря се от „?“ в касата.
// Всичко тук е по това, което Кайрос наистина прави.
import 'package:flutter/material.dart';

import '../data/models.dart';
import '../theme.dart';

class CashGuideScreen extends StatelessWidget {
  const CashGuideScreen({super.key});

  static final _sections = <(IconData, String, Color, List<String>)>[
    (
      Icons.groups_outlined,
      'Кой води касата',
      const Color(0xFF5B8DEF),
      [
        'Касата водят председателят и касиерът. Само те я виждат.',
        'Другите свещеници „предават приход“ (кръщене, свещи…). Той влиза в Приходната книга, щом касиерът го приеме.',
        'Ако няма касиер, председателят води касата сам и разходите влизат направо.',
      ],
    ),
    (
      Icons.play_circle_outline_rounded,
      'Начално салдо',
      const Color(0xFF2BA3A3),
      [
        'Въвежда се веднъж: колко пари има касата в деня, от който започвате да я водите в Кайрос.',
        'Ако храмът има банкова сметка – веднъж за брой и веднъж за банката.',
        'Ако е сгрешено: натиснете реда „Начално салдо“ в касата → „Сторно“ с причина → въведете ново.',
        'Не се брои като приход.',
      ],
    ),
    (
      Icons.add_rounded,
      'Приходна книга',
      const Color(0xFF3A9D5D),
      [
        'Видове: ${incomeCategories.join(', ')}. Свой вид се добавя от „Вид“ → „Добави свой вид“.',
        'Всеки запис получава номер, дата и кой го е въвел.',
        'Сгрешен запис, въведен днес, се поправя на място („Поправи“); последният в книгата може и да се изтрие. '
            'От следващия ден – само със сторно.',
      ],
    ),
    (
      Icons.remove_rounded,
      'Разходна книга',
      const Color(0xFFE5484D),
      [
        'Видове: ${expenseCategories.join(', ')}.',
        'Разход до 100 € на ден влиза направо. По-голям чака одобрение от другия от двамата.',
      ],
    ),
    (
      Icons.account_balance_outlined,
      'Банка',
      const Color(0xFF5B8DEF),
      [
        'Включва се от настройките на касата (горе вдясно): „Храмът има банкова сметка“.',
        'Брой и банка се водят отделно. „Внасяне в банката“ и „Теглене“ минават през двамата.',
        'Веднъж месечно – „Банка“ → „Банково извлечение за месеца“: преписвате само общите суми от '
            'извлечението (постъпления, плащания, наличност в края), не всеки превод поотделно.',
        'Кайрос вади вече записаното по банката и сам записва остатъка като „Други постъпления“ и '
            '„Други плащания“ (таксите са в плащанията). Ако наличността не съвпадне, нищо не се записва.',
        'Грешно извлечение: натиснете го в „Банка“ → „Сторнирай извлечението“, после го въведете наново.',
      ],
    ),
    (
      Icons.check_circle_outline_rounded,
      'Одобрение и връщане',
      const Color(0xFF3A9D5D),
      [
        'Другият от двамата одобрява записа или го връща с причина. Получава известие.',
        'Върнатите записи не влизат в книгите и не се броят, но се пазят – записите не се трият.',
      ],
    ),
    (
      Icons.undo_rounded,
      'Сгрешен запис – сторно',
      const Color(0xFFE08A3C),
      [
        'Отворете записа и натиснете „Сторнирай (грешен запис)“. Сумата се връща, а следата остава.',
        'После въведете вярната сума с нов запис.',
      ],
    ),
    (
      Icons.flag_outlined,
      'Приключване на месеца',
      const Color(0xFFD46A9A),
      [
        'От „Месеци“: касиерът приключва месеца, председателят одобрява. Първо решете всички чакащи записи.',
        'След това запис с дата в този месец се добавя само със задна дата и с одобрение от другия.',
        'Последния ден от месеца в 18:00 идва напомняне „Приключете касата“. Изключва се от „Профил“ → „Каса и склад“.',
      ],
    ),
    (
      Icons.bar_chart_rounded,
      'Справки',
      const Color(0xFF2BA3A3),
      [
        'За месец или година, по видове и със сравнение.',
        '„Печат“ (и „Запази като PDF“) или „Excel“ – всички записи, сумите и салдото.',
        'Началното салдо и движенията с банката не се броят в справките.',
      ],
    ),
    (
      Icons.lock_outline_rounded,
      'ПИН за касата и склада',
      const Color(0xFF5B8DEF),
      [
        '„Профил“ → „Каса и склад“ → „Задай“ (4–6 цифри).',
        'След 5 минути без движение касата и складът се заключват. Забравен ПИН – нов с паролата на профила.',
      ],
    ),
    (
      Icons.inventory_2_outlined,
      'Склад',
      const Color(0xFFE08A3C),
      [
        'Свещите се водят в килограми, ценните книжа – в брой.',
        '„Зареди“ и „Изпиши“. Изписването чака одобрение, както в касата. Наличността се смята сама.',
        'Под зададения минимум Кайрос предупреждава. Ревизия: въвеждате преброеното и виждате разликата.',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Ръководство за касата')),
      body: SafeArea(
        child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text('Всичко за касата и склада на едно място. Натиснете част, за да я отворите.',
                    style: TextStyle(fontSize: 16, color: p.textMuted, height: 1.4)),
              ),
              Material(
                color: p.surface,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: p.border),
                ),
                child: Column(children: [
                  for (var k = 0; k < _sections.length; k++) ...[
                    if (k > 0) Divider(height: 1, color: p.border),
                    _section(p, _sections[k]),
                  ],
                ]),
              ),
            ],
        ),
      ),
    );
  }

  Widget _section(Palette p, (IconData, String, Color, List<String>) x) {
    final (icon, title, color, lines) = x;
    return ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        childrenPadding: const EdgeInsets.fromLTRB(62, 0, 16, 12),
        iconColor: p.textMuted,
        collapsedIconColor: p.textMuted,
        leading: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: p.chipBg, shape: BoxShape.circle),
          child: Icon(icon, size: 20, color: p.text),
        ),
        title: Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.text)),
        children: [
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('•  ', style: TextStyle(fontSize: 16, color: color, height: 1.45)),
                Expanded(child: Text(l, style: TextStyle(fontSize: 16, height: 1.45, color: p.text))),
              ]),
            ),
        ],
    );
  }
}
