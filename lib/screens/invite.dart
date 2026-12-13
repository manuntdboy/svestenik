import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Постоянният адрес „Свали Кайрос“ – не се сменя при нова версия.
const kDownloadPage = 'https://manuntdboy.github.io/svestenik/svali/';

/// Кодът на храма от покана („Код на храма: AB12CD“ или 6 знака сами).
String? joinCodeFrom(String? text) {
  if (text == null) return null;
  final t = text.toUpperCase();
  final m = RegExp(r'КОД НА ХРАМА:\s*([A-Z0-9]{6})').firstMatch(t) ??
      RegExp(r'[?&]KOD=([A-Z0-9]{6})').firstMatch(t) ??
      RegExp(r'^\s*([A-Z0-9]{6})\s*$').firstMatch(t);
  return m?.group(1);
}

/// „Покани колега“: QR код и връзка към страницата за сваляне.
/// С [churchId] поканата носи и кода на храма – колегата влиза направо в него
/// (председателят само одобрява).
class InviteScreen extends StatelessWidget {
  final String? churchId;
  const InviteScreen({super.key, this.churchId});

  (String link, String message) _invite(AppState s) {
    final c = churchId == null ? null : s.myChurches.where((x) => x.id == churchId).firstOrNull;
    if (c == null) {
      return (
        kDownloadPage,
        'Кайрос – приложението за свещеници: календар, дежурства, почивки, каса, склад и чат на храма.\n'
            'На Android се сваля, на iPhone се отваря в браузъра – от тази страница:\n\n'
            '$kDownloadPage'
      );
    }
    final link = '$kDownloadPage?kod=${c.joinCode}';
    return (
      link,
      'Каня Ви в Кайрос – храм „${c.name}“.\n'
          'Изтеглете приложението оттук: $link\n'
          'Код на храма: ${c.joinCode}'
    );
  }

  Future<void> _viber(BuildContext context, String message) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse('viber://forward?text=${Uri.encodeComponent(message)}'),
          mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: message));
      if (context.mounted) showMessage(context, 'Viber не се отвори – поканата е копирана.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final (link, message) = _invite(s);
    final withCode = link != kDownloadPage;
    return Scaffold(
      appBar: AppBar(title: Text(withCode ? 'Покани в храма' : 'Покани колега')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: [
            Text(
                withCode
                    ? 'Колегата получава връзка за изтегляне и кода на храма. След регистрацията '
                        'заявката към храма тръгва сама – вие само одобрявате.'
                    : 'Колегата сканира кода с камерата на телефона си. Отваря се страницата „Свали Кайрос“ – '
                        'на Android сваля приложението, на iPhone отваря сайта.',
                style: TextStyle(fontSize: 16, color: p.textMuted)),
            const SizedBox(height: 20),
            Center(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                child: QrImageView(data: link, version: QrVersions.auto, size: 240),
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: SelectableText(link,
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: p.textMuted)),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              icon: const Icon(Icons.send_rounded),
              label: const Text('Изпрати по Viber'),
              onPressed: () => _viber(context, message),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Копирай поканата'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: message));
                if (context.mounted) showMessage(context, 'Поканата е копирана.');
              },
            ),
            const SizedBox(height: 18),
            Text(
                withCode
                    ? 'Кодът важи, докато председателят не го смени. Всеки нов колега пак чака одобрение.'
                    : 'Кодът е винаги един и същ – води към най-новата версия. Можете да го разпечатате.',
                style: TextStyle(fontSize: 14, color: p.textMuted)),
          ]),
        ),
      ),
    );
  }
}
