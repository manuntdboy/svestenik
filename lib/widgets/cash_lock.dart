import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../theme.dart';
import 'common.dart';
import 'layout.dart' show tapH;

/// Заключва касата и склада с ПИН: на компютъра (сайта) винаги, щом е
/// зададен; на телефона – ако е включено в профила. Заключва се след 5 мин.
/// без движение и когато се излезе от екрана.
class CashLock extends StatefulWidget {
  final String title;
  final Widget child;
  const CashLock({super.key, required this.title, required this.child});

  @override
  State<CashLock> createState() => _CashLockState();
}

class _CashLockState extends State<CashLock> {
  Timer? _timer;
  late final AppState _s;

  @override
  void initState() {
    super.initState();
    _s = AppScope.read(context);
    // Проверка на всеки 20 секунди – изтекли ли са 5-те минути.
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _s.cashLock();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.cashUnlocked) {
      final body = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => s.cashTouch(),
        onPointerSignal: (_) => s.cashTouch(),
        child: widget.child,
      );
      // На компютъра без ПИН – напомняне да се зададе.
      if (kIsWeb && !s.cashPinSet) {
        final p = Palette.of(context);
        return Column(children: [
          Material(
            color: p.surface,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(children: [
                  Icon(Icons.lock_open_rounded, color: p.textMuted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Задайте ПИН, за да не вижда касата всеки, който седне на този компютър.',
                        style: TextStyle(color: p.textMuted)),
                  ),
                  TextButton(onPressed: () => setCashPinDialog(context), child: const Text('Задай ПИН')),
                ]),
              ),
            ),
          ),
          Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: body)),
        ]);
      }
      return body;
    }
    return _PinScreen(title: widget.title);
  }
}

class _PinScreen extends StatefulWidget {
  final String title;
  const _PinScreen({required this.title});

  @override
  State<_PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<_PinScreen> {
  final _c = TextEditingController();
  String? _error;
  bool _busy = false;

  Future<void> _go() async {
    if (_c.text.length < 4 || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await AppScope.read(context).unlockCash(_c.text);
      if (!ok && mounted) {
        setState(() => _error = 'Грешен ПИН.');
        _c.clear();
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
            Icon(Icons.lock_rounded, size: 56, color: p.primary),
            const SizedBox(height: 12),
            Text('${widget.title} е заключен${widget.title == 'Каса' ? 'а' : ''}',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('Въведете своя ПИН.', textAlign: TextAlign.center, style: TextStyle(color: p.textMuted)),
            const SizedBox(height: 18),
            TextField(
              controller: _c,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 28, letterSpacing: 10),
              decoration: InputDecoration(errorText: _error, hintText: '••••'),
              onSubmitted: (_) => _go(),
            ),
            const SizedBox(height: 14),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: Size.fromHeight(tapH(50))),
              onPressed: _busy ? null : _go,
              child: const Text('Отключи'),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: () => resetCashPinDialog(context), child: const Text('Забравих ПИН-а')),
          ]),
        ),
      ),
    );
  }
}

/// Задаване или смяна на ПИН.
Future<void> setCashPinDialog(BuildContext context) async {
  final s = AppScope.read(context);
  final old = TextEditingController();
  final n1 = TextEditingController();
  final n2 = TextEditingController();
  InputDecoration dec(String l) => InputDecoration(labelText: l);
  final fmt = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)];
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.cashPinSet ? 'Смяна на ПИН' : 'ПИН за касата и склада'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (s.cashPinSet)
          TextField(controller: old, obscureText: true, keyboardType: TextInputType.number, inputFormatters: fmt,
              decoration: dec('Сегашен ПИН')),
        TextField(controller: n1, obscureText: true, keyboardType: TextInputType.number, inputFormatters: fmt,
            decoration: dec('Нов ПИН (4–6 цифри)')),
        TextField(controller: n2, obscureText: true, keyboardType: TextInputType.number, inputFormatters: fmt,
            decoration: dec('Нов ПИН отново')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отказ')),
        FilledButton(
          onPressed: () async {
            if (n1.text.length < 4) return showMessage(ctx, 'ПИН-ът е от 4 до 6 цифри.');
            if (n1.text != n2.text) return showMessage(ctx, 'Двата нови ПИН-а не съвпадат.');
            try {
              await s.setCashPin(s.cashPinSet ? old.text : null, n1.text);
              if (ctx.mounted) {
                Navigator.pop(ctx);
                showMessage(context, 'ПИН-ът е запазен.');
              }
            } on AppError catch (e) {
              if (ctx.mounted) showMessage(ctx, e.message);
            }
          },
          child: const Text('Запази'),
        ),
      ],
    ),
  );
}

/// Забравен ПИН: паролата на профила и нов ПИН.
Future<void> resetCashPinDialog(BuildContext context) async {
  final s = AppScope.read(context);
  final pw = TextEditingController();
  final n1 = TextEditingController();
  final fmt = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)];
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Забравен ПИН'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Въведете паролата на профила си и нов ПИН.'),
        TextField(controller: pw, obscureText: true, decoration: const InputDecoration(labelText: 'Парола')),
        TextField(controller: n1, obscureText: true, keyboardType: TextInputType.number, inputFormatters: fmt,
            decoration: const InputDecoration(labelText: 'Нов ПИН (4–6 цифри)')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отказ')),
        FilledButton(
          onPressed: () async {
            if (n1.text.length < 4) return showMessage(ctx, 'ПИН-ът е от 4 до 6 цифри.');
            try {
              await s.resetCashPin(pw.text, n1.text);
              if (ctx.mounted) {
                Navigator.pop(ctx);
                showMessage(context, 'Новият ПИН е запазен.');
              }
            } on AppError catch (e) {
              if (ctx.mounted) showMessage(ctx, e.message);
            }
          },
          child: const Text('Запази'),
        ),
      ],
    ),
  );
}
