import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';

/// „Кайрос за компютър има нов вид“ – веднъж, при първото отваряне на сайта
/// от компютър. Плочките водят направо в раздела.

const _kDeskNews = 'desk_news_v1';

Future<bool> deskNewsSeen() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_kDeskNews) ?? false;
  } catch (_) {
    return true;
  }
}

Future<void> markDeskNewsSeen() async {
  try {
    await (await SharedPreferences.getInstance()).setBool(_kDeskNews, true);
  } catch (_) {}
}

class _Tile {
  final String id; // раздел, в който води; 'search' – търсенето
  final IconData icon;
  final Color color;
  final String title, text, link;
  const _Tile(this.id, this.icon, this.color, this.title, this.text, this.link);
}

const _tiles = [
  _Tile('calendar', Icons.calendar_month_outlined, Color(0xFF8AB4F8), 'Календар с часове',
      'Ден, седмица и месец. Двойно щракване в празен час – ново събитие точно тогава. Празниците и неделите са в червено.',
      'Към календара'),
  _Tile('cash', Icons.payments_outlined, Color(0xFF5FB87A), 'Каса като таблица',
      'Приходната книга е зелена, разходната – червена, банката – синя. Сборове под таблицата, а вдясно – салдото и прегледите.',
      'Към касата'),
  _Tile('stock', Icons.inventory_2_outlined, Color(0xFFE08A3C), 'Склад като таблица',
      'Всеки артикул е ред с наличността. Зареждане и изписване – направо от реда.', 'Към склада'),
  _Tile('leaves', Icons.web_asset_rounded, Color(0xFF2BA3A3), 'Прозорци вместо цели екрани',
      'Ново събитие, почивка и час се избират в малък прозорец. За почивка – два месеца един до друг. Esc затваря, Enter записва.',
      'Към почивките'),
  _Tile('chat', Icons.chat_bubble_outline_rounded, Color(0xFFD46A9A), 'Чат като програма',
      'Вляво разговорите, вдясно отвореният. Enter изпраща, Shift + Enter – нов ред.', 'Към чата'),
  _Tile('search', Icons.search_rounded, Color(0xFFC4C7CC), 'Търсене с Ctrl K',
      'Събитие, човек, телефон или раздел – пишете и отивате направо там. Профилът е с настройките вдясно.', 'Опитай'),
];

/// Показва прозореца. [available] – разделите в менюто на този човек (без каса/склад/чат,
/// ако ги няма). Връща раздела, към който е щракнал, 'search' или null.
Future<String?> showDeskNews(BuildContext context, Set<String> available) async {
  final r = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DeskNews(available: available),
  );
  await markDeskNewsSeen();
  return r;
}

class _DeskNews extends StatelessWidget {
  final Set<String> available;
  const _DeskNews({required this.available});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final tiles = _tiles.where((t) => t.id == 'search' || available.contains(t.id)).toList();
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.enter): () => Navigator.pop(context)},
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: p.surface,
          insetPadding: const EdgeInsets.all(24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: p.border)),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 900,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.fromLTRB(28, 22, 14, 18),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset('assets/logo-kairos.png', width: 44, height: 44,
                        errorBuilder: (_, __, ___) => Container(
                              width: 44,
                              height: 44,
                              color: p.primary,
                              alignment: Alignment.center,
                              child: Text('К', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.onPrimary)),
                            )),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Кайрос за компютър има нов вид',
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -.2)),
                      const SizedBox(height: 3),
                      Text('Направихме го да работи като програма: с мишка, клавиатура и всичко пред очите. Ето какво е новото.',
                          style: TextStyle(fontSize: 13.5, color: p.textMuted)),
                    ]),
                  ),
                  IconButton(
                    tooltip: 'Затвори',
                    icon: Icon(Icons.close_rounded, size: 20, color: p.textMuted),
                    onPressed: () => Navigator.pop(context),
                  ),
                ]),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
                  child: Column(children: [
                    for (var i = 0; i < tiles.length; i += 3) ...[
                      if (i > 0) const SizedBox(height: 12),
                      IntrinsicHeight(
                        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (var j = i; j < i + 3; j++) ...[
                            if (j > i) const SizedBox(width: 12),
                            Expanded(child: j < tiles.length ? _TileView(tiles[j]) : const SizedBox.shrink()),
                          ],
                        ]),
                      ),
                    ],
                  ]),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(28, 12, 20, 12),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: p.border))),
                child: Row(children: [
                  Expanded(
                    child: Text('Показва се веднъж. Пак е в Профил → Помощ → „Какво е новото на компютъра“.',
                        style: TextStyle(fontSize: 12, color: p.textMuted)),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Започни'),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _TileView extends StatefulWidget {
  final _Tile t;
  const _TileView(this.t);
  @override
  State<_TileView> createState() => _TileViewState();
}

class _TileViewState extends State<_TileView> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = widget.t;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: () => Navigator.pop(context, t.id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _hover ? p.surfaceAlt : p.bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _hover ? t.color.withValues(alpha: .5) : p.border),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: t.color.withValues(alpha: p.dark ? .16 : .14), borderRadius: BorderRadius.circular(8)),
              child: Icon(t.icon, size: 18, color: t.color),
            ),
            const SizedBox(height: 12),
            Text(t.title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            Text(t.text, style: TextStyle(fontSize: 12.8, height: 1.45, color: p.textMuted)),
            const SizedBox(height: 10),
            const Spacer(),
            Row(children: [
              Text(t.link, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.primary)),
              const SizedBox(width: 4),
              AnimatedSlide(
                duration: const Duration(milliseconds: 120),
                offset: Offset(_hover ? .25 : 0, 0),
                child: Icon(Icons.arrow_forward_rounded, size: 15, color: p.primary),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
