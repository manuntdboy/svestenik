import 'package:flutter/material.dart';

import '../theme.dart';

/// Общите части на изгледа за компютър: заглавие на страница, бутони,
/// плочки с числа, панели, табове. Телефонът не ги ползва.

/// Страница: заглавие с подред вляво, действия вдясно, после съдържанието.
class DeskPage extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget child;
  final bool scroll;
  const DeskPage({super.key, required this.title, this.subtitle, this.actions = const [], required this.child, this.scroll = false});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final head = Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
            if (subtitle != null && subtitle!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(subtitle!, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
              ),
          ]),
        ),
        for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 8), actions[i]],
      ]),
    );
    if (scroll) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
        children: [head, child],
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, Expanded(child: child)]),
    );
  }
}

/// Бутон: обикновен (с рамка) или главен (син).
class DeskButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool primary;
  final VoidCallback? onTap;
  final String? tooltip;
  const DeskButton(this.label, {super.key, this.icon, this.primary = false, this.onTap, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 13)),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(7))),
      textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
      visualDensity: VisualDensity.compact,
    );
    final text = Text(label, maxLines: 1);
    final b = primary
        ? FilledButton.icon(
            onPressed: onTap,
            style: style.copyWith(
                backgroundColor: WidgetStatePropertyAll(p.primary), foregroundColor: WidgetStatePropertyAll(p.onPrimary)),
            icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 17),
            label: text)
        : OutlinedButton.icon(
            onPressed: onTap,
            style: style.copyWith(
              foregroundColor: WidgetStatePropertyAll(p.text),
              side: WidgetStatePropertyAll(BorderSide(color: p.border)),
              backgroundColor: WidgetStatePropertyAll(p.surface),
            ),
            icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 17, color: p.textMuted),
            label: text);
    return tooltip == null ? b : Tooltip(message: tooltip!, child: b);
  }
}

/// Малък квадратен бутон с иконка (стрелки, „още“).
class DeskIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  const DeskIconButton(this.icon, this.tooltip, this.onTap, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7), side: BorderSide(color: p.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(width: 34, height: 34, child: Icon(icon, size: 19, color: p.textMuted)),
        ),
      ),
    );
  }
}

/// Превключвател с няколко възможности (Ден · Седмица · Месец).
class DeskSegmented<T> extends StatelessWidget {
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  const DeskSegmented({super.key, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: p.border)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (v, l) in options)
          Material(
            color: v == value ? p.primary.withValues(alpha: p.dark ? .22 : .14) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              hoverColor: p.text.withValues(alpha: .07),
              onTap: () => onChanged(v),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                child: Text(l,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: v == value ? FontWeight.w700 : FontWeight.w500,
                        color: v == value ? p.text : p.textMuted)),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Табове над таблица: „Приходна 41 · Разходна 12 …“. По желание всеки таб
/// има свой цвят и иконка (книгите в касата); при посочване с мишката
/// табът изсветлява и се показва бледа чертичка.
class DeskTabs<T> extends StatelessWidget {
  final T value;
  final List<(T, String, int?)> tabs;
  final ValueChanged<T> onChanged;
  final List<Widget> trailing;
  final Map<T, Color> colors;
  final Map<T, IconData> icons;
  const DeskTabs(
      {super.key,
      required this.value,
      required this.tabs,
      required this.onChanged,
      this.trailing = const [],
      this.colors = const {},
      this.icons = const {}});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
      child: Row(children: [
        for (final (v, l, n) in tabs)
          _DeskTab(
            label: l,
            count: n,
            selected: v == value,
            color: colors[v] ?? p.primary,
            tinted: colors.containsKey(v),
            icon: icons[v],
            onTap: () => onChanged(v),
          ),
        const Spacer(),
        ...trailing,
      ]),
    );
  }
}

class _DeskTab extends StatefulWidget {
  final String label;
  final int? count;
  final bool selected;
  final Color color;
  final bool tinted;
  final IconData? icon;
  final VoidCallback onTap;
  const _DeskTab(
      {required this.label,
      required this.count,
      required this.selected,
      required this.color,
      required this.tinted,
      required this.icon,
      required this.onTap});

  @override
  State<_DeskTab> createState() => _DeskTabState();
}

class _DeskTabState extends State<_DeskTab> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final w = widget;
    final c = w.color;
    final on = w.selected;
    final text = on ? (w.tinted ? c : p.text) : _hover ? p.text : p.textMuted;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: w.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.fromLTRB(11, 7, 11, 8),
          decoration: BoxDecoration(
            color: on && w.tinted
                ? c.withValues(alpha: p.dark ? .14 : .10)
                : _hover
                    ? p.text.withValues(alpha: .05)
                    : Colors.transparent,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
            border: Border(
              bottom: BorderSide(
                  color: on ? c : _hover ? c.withValues(alpha: .45) : Colors.transparent, width: on ? 2.5 : 2),
            ),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (w.icon != null) ...[
              Icon(w.icon, size: 16, color: on || _hover ? (w.tinted ? c : text) : p.textMuted),
              const SizedBox(width: 6),
            ],
            Text(w.label, style: TextStyle(fontSize: 13.5, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: text)),
            if (w.count != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                    color: (on && w.tinted ? c : p.textMuted).withValues(alpha: .16), borderRadius: BorderRadius.circular(8)),
                child: Text('${w.count}',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: on && w.tinted ? c : p.textMuted)),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Панел: бяла/тъмна карта с малко заглавие с главни букви.
class DeskPanel extends StatelessWidget {
  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;
  const DeskPanel({super.key, this.title, this.trailing, required this.child, this.padding = const EdgeInsets.all(14)});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.border)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (title != null)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border.withValues(alpha: .7)))),
            child: Row(children: [
              Expanded(
                child: Text(title!.toUpperCase(),
                    style: TextStyle(fontSize: 11, letterSpacing: .6, fontWeight: FontWeight.w700, color: p.textMuted)),
              ),
              if (trailing != null) trailing!,
            ]),
          ),
        Padding(padding: padding, child: child),
      ]),
    );
  }
}

/// Плочка с число: „В брой в храма · 1 284,30 €“.
class DeskKpi extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  final Color? color;
  final VoidCallback? onTap;
  const DeskKpi({super.key, required this.label, required this.value, this.sub, this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: p.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.textMuted)),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: color ?? p.text,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            if (sub != null && sub!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Ред от плочки с еднаква ширина.
class DeskKpiRow extends StatelessWidget {
  final List<Widget> children;
  const DeskKpiRow(this.children, {super.key});

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: children[i])],
      ]);
}

/// Състояние: точка + текст на лек фон.
class DeskPill extends StatelessWidget {
  final String label;
  final Color color;
  const DeskPill(this.label, this.color, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: p.dark ? .16 : .12), borderRadius: BorderRadius.circular(6)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Flexible(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.dark ? color : Color.lerp(color, Colors.black, .35))),
        ),
      ]),
    );
  }
}

/// Ред „етикет … стойност“ в панел.
class DeskRow extends StatelessWidget {
  final String label;
  final Widget value;
  final bool last;
  const DeskRow(this.label, this.value, {super.key, this.last = false});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: last ? null : BoxDecoration(border: Border(bottom: BorderSide(color: p.border.withValues(alpha: .5)))),
      child: Row(children: [
        Expanded(child: Text(label, style: TextStyle(fontSize: 13, color: p.textMuted))),
        Flexible(child: Align(alignment: Alignment.centerRight, child: value)),
      ]),
    );
  }
}

/// Лента с число (по видове).
class DeskBar extends StatelessWidget {
  final String label;
  final double value; // 0..1
  final String right;
  final Color? color;
  const DeskBar(this.label, this.value, this.right, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(width: 112, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
                value: value.clamp(0, 1), minHeight: 6, backgroundColor: p.surfaceAlt, color: color ?? p.primary),
          ),
        ),
        const SizedBox(width: 10),
        Text(right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
      ]),
    );
  }
}

/// Казва на екрана, че е вграден в десния панел на страница за компютър
/// (напр. „Профил“) – тогава той не рисува своя горна лента.
class DeskPaneScope extends InheritedWidget {
  const DeskPaneScope({super.key, required super.child});
  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<DeskPaneScope>() != null;
  @override
  bool updateShouldNotify(DeskPaneScope oldWidget) => false;
}

/// Ред в лявото меню на страница с настройки: икона в цвят, заглавие, пояснение,
/// подсветка при посочване и при избор.
class DeskNavTile extends StatefulWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final bool external;
  const DeskNavTile(
      {super.key,
      required this.icon,
      required this.color,
      required this.title,
      this.subtitle,
      this.selected = false,
      required this.onTap,
      this.external = false});
  @override
  State<DeskNavTile> createState() => _DeskNavTileState();
}

class _DeskNavTileState extends State<DeskNavTile> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final w = widget;
    final on = w.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: w.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: on
                ? p.primary.withValues(alpha: p.dark ? .14 : .10)
                : _hover
                    ? p.text.withValues(alpha: .05)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: w.color.withValues(alpha: p.dark ? .18 : .14), borderRadius: BorderRadius.circular(7)),
              child: Icon(w.icon, size: 17, color: w.color),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(w.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w700 : FontWeight.w600, color: on ? p.text : p.text.withValues(alpha: _hover ? 1 : .9))),
                if (w.subtitle != null && w.subtitle!.isNotEmpty)
                  Text(w.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.textMuted)),
              ]),
            ),
            if (w.external) Icon(Icons.open_in_new_rounded, size: 15, color: p.textMuted),
          ]),
        ),
      ),
    );
  }
}
