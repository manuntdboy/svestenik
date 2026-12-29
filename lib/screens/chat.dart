import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../theme.dart';
import 'diocese.dart' show metroTheme;
import 'metro_chat.dart';
import '../widgets/church_banner.dart';
import '../widgets/common.dart';
import '../widgets/layout.dart';

/// Разделът „Чат“: общият чат на храма и личните разговори с колегите.
class ChatListScreen extends StatelessWidget {
  /// На компютър разговорът се отваря вдясно, вместо на нов екран.
  final ValueChanged<String>? onOpen;
  /// На компютър – кой разговор е отворен вдясно (подсветен в списъка).
  final String? selected;
  const ChatListScreen({super.key, this.onOpen, this.selected});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final church = s.currentChurch!;
    final me = s.currentUser!.id;
    final colleagues = s.priestsOf(church.id).where((x) => x.$1.id != me && x.$2.isActive).map((x) => x.$1).toList();
    // По-скорошните разговори – отгоре.
    DateTime last(String t) {
      final th = s.chatThread(church.id, t);
      return th.isEmpty ? DateTime(2000) : th.last.createdAt;
    }

    colleagues.sort((a, b) => last(b.id).compareTo(last(a.id)));
    final general = s.chatThread(church.id, 'c');

    Widget row({
      required Widget leading,
      required String title,
      required String preview,
      required int unread,
      required bool muted,
      required VoidCallback onTap,
      DateTime? at,
    }) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: p.surface,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: unread > 0 ? p.primary : p.border, width: unread > 0 ? 2 : 1)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Row(children: [
                  leading,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(
                          child: Text(title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        ),
                        if (muted) Icon(Icons.notifications_off_outlined, size: 18, color: p.textMuted),
                        if (at != null)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Text(_when(at), style: TextStyle(fontSize: 12, color: p.textMuted)),
                          ),
                      ]),
                      const SizedBox(height: 2),
                      Text(preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 16,
                              color: unread > 0 ? p.text : p.textMuted,
                              fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w400)),
                    ]),
                  ),
                  if (unread > 0)
                    Container(
                      margin: const EdgeInsets.only(left: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: p.primary, borderRadius: BorderRadius.circular(12)),
                      child: Text('$unread',
                          style: TextStyle(color: p.onPrimary, fontWeight: FontWeight.w700, fontSize: 14)),
                    ),
                ]),
              ),
            ),
          ),
        );

    if (desktopShell.value && onOpen != null) {
      Widget head(String t) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text(t.toUpperCase(),
                style: TextStyle(fontSize: 11, letterSpacing: .6, fontWeight: FontWeight.w700, color: p.textMuted)),
          );
      return ListView(padding: const EdgeInsets.only(bottom: 12), children: [
        if (s.isAdmin) ...[
          head('Митрополия'),
          _DeskChatRow(
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: p.heroBg, borderRadius: BorderRadius.circular(9)),
              alignment: Alignment.center,
              child: const Text('☦', style: TextStyle(fontSize: 18, color: Palette.yellow)),
            ),
            title: 'Чат · Митрополия',
            preview: s.metroUnreadAll > 0 ? '${s.metroUnreadAll} нови съобщения' : 'Отваря се в нов прозорец',
            unread: s.metroUnreadAll,
            external: true,
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => s.isMetropolitan ? metroTheme(const MetroChatScreen()) : const MetroChatScreen())),
          ),
        ],
        for (final (c, n) in s.chatUnreadOther())
          _DeskChatRow(
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: Palette.yellow.withValues(alpha: .2), borderRadius: BorderRadius.circular(9)),
              child: const Icon(Icons.mark_chat_unread_rounded, size: 19, color: Palette.yellow),
            ),
            title: c.name,
            preview: '$n ${n == 1 ? 'ново съобщение' : 'нови съобщения'} · отвори храма',
            unread: n,
            onTap: () => s.selectChurch(c.id),
          ),
        head('Храм'),
        _DeskChatRow(
          leading: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: p.primary.withValues(alpha: .18), borderRadius: BorderRadius.circular(9)),
            child: Icon(Icons.forum_rounded, size: 19, color: p.primary),
          ),
          title: 'Чат на храма',
          preview: general.isEmpty
              ? 'Всички свещеници в храма'
              : '${general.last.senderId == me ? 'Вие' : s.priestName(general.last.senderId)}: ${general.last.body}',
          unread: s.chatUnread(church.id, 'c'),
          muted: s.chatMuted(church.id, 'c'),
          at: general.isEmpty ? null : general.last.createdAt,
          selected: selected == 'c',
          onTap: () => onOpen!('c'),
        ),
        head('Лични съобщения'),
        if (colleagues.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text('В храма още няма други свещеници.', style: TextStyle(fontSize: 13, color: p.textMuted)),
          ),
        for (final u in colleagues)
          Builder(builder: (_) {
            final th = s.chatThread(church.id, u.id);
            return _DeskChatRow(
              leading: PriestBadge(name: u.fullName, color: p.priest(s.priestIndex(church.id, u.id)), size: 36, userId: u.id),
              title: u.fullName,
              preview: th.isEmpty ? 'Напишете съобщение' : '${th.last.senderId == me ? 'Вие: ' : ''}${th.last.body}',
              unread: s.chatUnread(church.id, u.id),
              muted: s.chatMuted(church.id, u.id),
              at: th.isEmpty ? null : th.last.createdAt,
              selected: selected == u.id,
              onTap: () => onOpen!(u.id),
            );
          }),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Text('Само текст. Съобщенията се пазят 6 месеца.', style: TextStyle(fontSize: 11.5, color: p.textMuted)),
        ),
      ]);
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      children: [
        const ChurchBanner(title: 'Чат'),
        const SizedBox(height: 14),
        // Чатът на митрополията – за хората от администрацията.
        if (s.isAdmin)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: p.heroBg,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => s.isMetropolitan ? metroTheme(const MetroChatScreen()) : const MetroChatScreen())),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(children: [
                    const Text('☦', style: TextStyle(fontSize: 22, color: Palette.yellow)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                          s.metroUnreadAll > 0 ? 'Митрополия · ${s.metroUnreadAll} нови' : 'Чат · Митрополия',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: Palette.yellow),
                  ]),
                ),
              ),
            ),
          ),
        // Нови съобщения в другите ми храмове – натискане минава в храма.
        for (final (c, n) in s.chatUnreadOther())
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: Palette.yellow,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => s.selectChurch(c.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(children: [
                    const Icon(Icons.mark_chat_unread_rounded, color: Palette.onYellow),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('${c.name} · $n ${n == 1 ? 'ново съобщение' : 'нови съобщения'}',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Palette.onYellow)),
                    ),
                    const Text('отвори', style: TextStyle(fontWeight: FontWeight.w700, color: Palette.onYellow)),
                    const Icon(Icons.chevron_right_rounded, color: Palette.onYellow),
                  ]),
                ),
              ),
            ),
          ),
        row(
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: p.primary, borderRadius: BorderRadius.circular(12)),
            child: Icon(Icons.forum_rounded, color: p.onPrimary),
          ),
          title: 'Чат на храма',
          preview: general.isEmpty
              ? 'Всички свещеници в храма'
              : '${s.priestName(general.last.senderId)}: ${general.last.body}',
          unread: s.chatUnread(church.id, 'c'),
          muted: s.chatMuted(church.id, 'c'),
          at: general.isEmpty ? null : general.last.createdAt,
          onTap: () => onOpen != null ? onOpen!('c') : openChat(context, 'c'),
        ),
        const SizedBox(height: 10),
        Text('Лични съобщения', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.textMuted)),
        const SizedBox(height: 8),
        if (colleagues.isEmpty)
          Text('В храма още няма други свещеници.', style: TextStyle(fontSize: 16, color: p.textMuted)),
        for (final u in colleagues)
          Builder(builder: (_) {
            final th = s.chatThread(church.id, u.id);
            return row(
              leading: PriestBadge(
                  name: u.fullName, color: p.priest(s.priestIndex(church.id, u.id)), size: 44, userId: u.id),
              title: u.fullName,
              preview: th.isEmpty ? 'Напишете съобщение' : '${th.last.senderId == me ? 'Вие: ' : ''}${th.last.body}',
              unread: s.chatUnread(church.id, u.id),
              muted: s.chatMuted(church.id, u.id),
              at: th.isEmpty ? null : th.last.createdAt,
              onTap: () => onOpen != null ? onOpen!(u.id) : openChat(context, u.id),
            );
          }),
        const SizedBox(height: 8),
        Text('Само текст. Съобщенията се пазят 6 месеца.', style: TextStyle(fontSize: 14, color: p.textMuted)),
      ],
    );
  }
}

/// Ред в списъка с разговори на компютъра: подсветка при посочване и при избор.
class _DeskChatRow extends StatefulWidget {
  final Widget leading;
  final String title, preview;
  final int unread;
  final bool muted, selected, external;
  final DateTime? at;
  final VoidCallback onTap;
  const _DeskChatRow({
    required this.leading,
    required this.title,
    required this.preview,
    required this.unread,
    this.muted = false,
    this.selected = false,
    this.external = false,
    this.at,
    required this.onTap,
  });
  @override
  State<_DeskChatRow> createState() => _DeskChatRowState();
}

class _DeskChatRowState extends State<_DeskChatRow> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final w = widget;
    final bold = w.unread > 0;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: w.onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: w.selected
                ? p.primary.withValues(alpha: p.dark ? .14 : .10)
                : _hover
                    ? p.text.withValues(alpha: .05)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            w.leading,
            const SizedBox(width: 11),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(w.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: w.selected || bold ? FontWeight.w700 : FontWeight.w600)),
                  ),
                  if (w.muted) Icon(Icons.notifications_off_outlined, size: 14, color: p.textMuted),
                  if (w.at != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(_when(w.at!),
                          style: TextStyle(fontSize: 11.5, color: bold ? p.primary : p.textMuted, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
                    ),
                  if (w.external) Icon(Icons.open_in_new_rounded, size: 14, color: p.textMuted),
                ]),
                const SizedBox(height: 1),
                Row(children: [
                  Expanded(
                    child: Text(w.preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: bold ? p.text : p.textMuted, fontWeight: bold ? FontWeight.w600 : FontWeight.w400)),
                  ),
                  if (bold)
                    Container(
                      margin: const EdgeInsets.only(left: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: p.primary, borderRadius: BorderRadius.circular(9)),
                      child: Text('${w.unread}', style: TextStyle(color: p.onPrimary, fontWeight: FontWeight.w700, fontSize: 11)),
                    ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

String _when(DateTime t) {
  final now = DateTime.now();
  if (t.year == now.year && t.month == now.month && t.day == now.day) return DateFormat('HH:mm').format(t);
  final y = now.subtract(const Duration(days: 1));
  if (t.year == y.year && t.month == y.month && t.day == y.day) return 'вчера';
  return DateFormat('d.MM').format(t);
}

void openChat(BuildContext context, String thread, {String draft = ''}) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(thread: thread, draft: draft)));
}

/// Един разговор: общият чат ('c') или с колега (неговото id).
class ChatScreen extends StatefulWidget {
  final String thread;
  final String draft;
  const ChatScreen({super.key, required this.thread, this.draft = ''});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final _text = TextEditingController(text: widget.draft);
  final _scroll = ScrollController();
  Timer? _poll;
  bool _busy = false;
  int _lastCount = -1;

  @override
  void initState() {
    super.initState();
    // Докато разговорът е отворен – нови съобщения на всеки 5 секунди.
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      final s = AppScope.read(context);
      s.pollChat(s.currentChurchId!);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _busy) return;
    final s = AppScope.read(context);
    setState(() => _busy = true);
    try {
      await s.sendChat(s.currentChurchId!, widget.thread == 'c' ? null : widget.thread, t);
      _text.clear();
    } on AppError catch (e) {
      if (mounted) showMessage(context, e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _actions(ChatMessage m) async {
    final s = AppScope.read(context);
    final mine = m.senderId == s.currentUser?.id;
    final canDelete = mine || (m.recipientId == null && s.isManagerOf(m.churchId));
    if (!canDelete) return;
    final ok = await confirm(context, 'Изтриване на съобщението', m.body, 'Изтрий');
    if (!ok || !mounted) return;
    try {
      await s.deleteChat(m);
    } on AppError catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _mutedList() async {
    final s = AppScope.read(context);
    final ids = s.chatMutedBy(s.currentChurchId!);
    await showAppSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Заглушили чата на храма', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (ids.isEmpty) const Text('Никой – всички получават известия.', style: TextStyle(fontSize: 16)),
            for (final id in ids)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.notifications_off_outlined),
                title: Text(s.priestName(id)),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final church = s.currentChurchId!;
    final me = s.currentUser!.id;
    final general = widget.thread == 'c';
    final msgs = s.chatThread(church, widget.thread);
    final muted = s.chatMuted(church, widget.thread);
    if (msgs.length != _lastCount) {
      _lastCount = msgs.length;
      _toBottom();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) s.markChatRead(church, widget.thread);
      });
    }
    final title = general ? 'Чат на храма' : s.priestName(widget.thread);
    final dayF = DateFormat('EEEE, d MMMM', 'bg');

    final actions = <Widget>[
          if (general && s.isManagerOf(church))
            IconButton(
              tooltip: 'Кой е заглушил чата',
              onPressed: _mutedList,
              icon: Badge(
                isLabelVisible: s.chatMutedBy(church).isNotEmpty,
                label: Text('${s.chatMutedBy(church).length}'),
                child: const Icon(Icons.groups_outlined),
              ),
            ),
          IconButton(
            tooltip: muted ? 'Включи известията' : 'Заглуши',
            onPressed: () async {
              try {
                await s.muteChat(church, widget.thread, !muted);
                if (context.mounted) {
                  showMessage(context, muted ? 'Известията са включени.' : 'Разговорът е заглушен – без известия.');
                }
              } on AppError catch (e) {
                if (context.mounted) showMessage(context, e.message);
              }
            },
            icon: Icon(muted ? Icons.notifications_off_rounded : Icons.notifications_active_outlined),
          ),
    ];
    final content = Column(children: [
          if (muted)
            Container(
              width: double.infinity,
              color: p.chipBg,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                  general
                      ? 'Заглушили сте чата – няма да получавате известия. Председателят вижда това.'
                      : 'Заглушили сте разговора – няма да получавате известия.',
                  style: TextStyle(fontSize: 14, color: p.chipText)),
            ),
          Expanded(
            child: msgs.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(general ? 'Още няма съобщения в чата на храма.' : 'Още няма съобщения.',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: p.textMuted)),
                    ),
                  )
                : ListView(
                    controller: _scroll,
                    padding: desktopShell.value ? const EdgeInsets.fromLTRB(22, 14, 22, 14) : const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    children: [
                      for (final (i, m) in msgs.indexed) ...[
                        if (i == 0 || dayF.format(msgs[i - 1].createdAt) != dayF.format(m.createdAt))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Center(
                              child: Text(capitalize(dayF.format(m.createdAt)),
                                  style: TextStyle(fontSize: 14, color: p.textMuted)),
                            ),
                          ),
                        _Bubble(
                          msg: m,
                          mine: m.senderId == me,
                          showName: m.senderId != me,
                          onLongPress: () => _actions(m),
                        ),
                      ],
                    ],
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(color: p.surface, border: Border(top: BorderSide(color: p.border))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                // На компютър: Enter изпраща, Shift + Enter – нов ред.
                child: Focus(
                  onKeyEvent: (node, e) {
                    if (desktopShell.value &&
                        e is KeyDownEvent &&
                        (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) &&
                        !HardwareKeyboard.instance.isShiftPressed) {
                      _send();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(fontSize: desktopShell.value ? 14.5 : 18),
                  decoration: InputDecoration(
                      hintText: desktopShell.value ? 'Съобщение · Enter – изпрати, Shift + Enter – нов ред' : 'Съобщение',
                      counterText: ''),
                ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                tooltip: 'Изпрати',
                iconSize: desktopShell.value ? 19 : 26,
                onPressed: _busy ? null : _send,
                icon: const Icon(Icons.send_rounded),
              ),
            ]),
          ),
        ]);
    if (desktopShell.value) {
      // Компютър: горна лента в панела – кой е разговорът и действията.
      final n = s.priestsOf(church).where((x) => x.$2.isActive).length;
      return Material(
        color: p.surface,
        child: Column(children: [
          Container(
            height: 58,
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
            child: Row(children: [
              general
                  ? Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: p.primary.withValues(alpha: .18), borderRadius: BorderRadius.circular(9)),
                      child: Icon(Icons.forum_rounded, size: 18, color: p.primary),
                    )
                  : PriestBadge(name: title, color: p.priest(s.priestIndex(church, widget.thread)), size: 34, userId: widget.thread),
              const SizedBox(width: 11),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  Text(general ? '$n ${n == 1 ? 'свещеник' : 'свещеници'} · ${s.currentChurch?.name ?? ''}' : 'Личен разговор',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.textMuted)),
                ]),
              ),
              ...actions,
            ]),
          ),
          Expanded(child: content),
        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: actions,
      ),
      body: SafeArea(child: content),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage msg;
  final bool mine;
  final bool showName;
  final VoidCallback onLongPress;
  const _Bubble({required this.msg, required this.mine, required this.showName, required this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    // Всеки свещеник – в своя цвят: снимка/инициали, име и лента на балончето.
    final who = p.priest(s.priestIndex(msg.churchId, msg.senderId));
    final name = msg.senderId.isEmpty ? 'Изтрит потребител' : s.priestName(msg.senderId);
    final bg = mine ? p.primary : Color.alphaBlend(who.withValues(alpha: p.dark ? .22 : .12), p.surface);
    final onColor = mine ? p.onPrimary : p.text;
    final seen = mine ? s.chatSeenBy(msg) : const <String>[];
    final bubble = GestureDetector(
      onLongPress: onLongPress,
      onSecondaryTap: onLongPress, // десен бутон на мишката – същото меню
      onTap: mine ? () => _showSeen(context, s, msg, seen) : null,
      child: Container(
        constraints: BoxConstraints(maxWidth: desktopShell.value ? 520 : (MediaQuery.of(context).size.width * .74).clamp(0, 560)),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(mine ? 16 : 4),
            bottomRight: Radius.circular(mine ? 4 : 16),
          ),
          border: mine ? null : Border(left: BorderSide(color: who, width: 5)),
        ),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (showName)
            Text(name, style: TextStyle(fontSize: desktopShell.value ? 12.5 : 14, fontWeight: FontWeight.w700, color: who)),
          SelectableText(msg.body, style: TextStyle(fontSize: desktopShell.value ? 14 : 16, color: onColor, height: 1.35)),
          Align(alignment: Alignment.centerRight, child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (mine && seen.isNotEmpty) ...[
              Icon(Icons.done_all_rounded, size: 15, color: onColor.withValues(alpha: .85)),
              const SizedBox(width: 3),
              for (final u in seen.take(6))
                Container(
                  width: 11,
                  height: 11,
                  margin: const EdgeInsets.only(right: 2),
                  decoration: BoxDecoration(
                    color: p.priest(s.priestIndex(msg.churchId, u)),
                    shape: BoxShape.circle,
                    border: Border.all(color: onColor.withValues(alpha: .9), width: 1.2),
                  ),
                ),
              if (seen.length > 6)
                Text('+${seen.length - 6}', style: TextStyle(fontSize: 12, color: onColor.withValues(alpha: .8))),
              const SizedBox(width: 6),
            ],
            Text(DateFormat('HH:mm').format(msg.createdAt),
                style: TextStyle(fontSize: 12, color: onColor.withValues(alpha: .7))),
          ])),
        ]),
      ),
    );
    // На компютър – бутон ⋮ до балончето (ляв бутон на мишката), вместо задържане.
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final dots = Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: IconButton(
        tooltip: 'Действия',
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        color: p.textMuted,
        icon: const Icon(Icons.more_vert_rounded),
        onPressed: onLongPress,
      ),
    );
    if (mine) {
      return Align(
        alignment: Alignment.centerRight,
        child: wide
            ? Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
                dots,
                Flexible(child: bubble),
              ])
            : bubble,
      );
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 8),
        child: PriestBadge(name: name, color: who, size: 34, userId: msg.senderId.isEmpty ? null : msg.senderId),
      ),
      Flexible(child: bubble),
      if (wide) dots,
    ]);
  }
}


/// „Видяно от“ – кой е видял моето съобщение и кога.
void _showSeen(BuildContext context, AppState s, ChatMessage m, List<String> seen) {
  final p = Palette.of(context);
  final all = m.recipientId == null
      ? s.priestsOf(m.churchId).where((x) => x.$1.id != m.senderId && x.$2.isActive).map((x) => x.$1.id).toList()
      : [m.recipientId!];
  final notYet = all.where((u) => !seen.contains(u)).toList();
  showAppSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
        Text('Видяно от ${seen.length} от ${all.length}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        for (final u in seen)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: PriestBadge(name: s.priestName(u), color: p.priest(s.priestIndex(m.churchId, u)), size: 34, userId: u),
            title: Text(s.priestName(u)),
            trailing: Builder(builder: (_) {
              final at = s.chatSeenAt(u, m);
              return at == null ? const SizedBox.shrink() : Text(_when(at), style: TextStyle(color: p.textMuted));
            }),
          ),
        if (notYet.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Още не са видели', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.textMuted)),
          for (final u in notYet)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Opacity(
                opacity: .45,
                child: PriestBadge(name: s.priestName(u), color: p.priest(s.priestIndex(m.churchId, u)), size: 34, userId: u),
              ),
              title: Text(s.priestName(u), style: TextStyle(color: p.textMuted)),
            ),
        ],
      ]),
    ),
  );
}
