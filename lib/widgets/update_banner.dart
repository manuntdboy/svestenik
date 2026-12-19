import 'package:flutter/material.dart';

import '../data/updater.dart';
import '../theme.dart';

/// Жълта лента „Има нова версия – Обнови“ на началния екран.
class UpdateBanner extends StatelessWidget {
  /// true – създателят е задал минимална версия и тази е по-стара.
  final bool required;
  /// Тънка лента на един ред – за календара, където мястото е ценно.
  final bool compact;
  const UpdateBanner({super.key, this.required = false, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Updater.i,
      builder: (context, _) {
        final u = Updater.i;
        if (!u.available && !required) return const SizedBox.shrink();
        final busy = u.progress != null;
        if (compact) return _compact(u, busy);
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Palette.yellow, borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.system_update_rounded, color: Palette.onYellow, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                      busy
                          ? 'Сваля се… не затваряйте Кайрос.'
                          : u.available
                          ? 'Има нова версия на Кайрос${u.latestBuild > 0 ? ' (${u.latestBuild})' : ''}.'
                          : 'Има нова версия на Кайрос. Отворете App Tester и натиснете „Обнови“.',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Palette.onYellow)),
                ),
                if (u.available)
                  FilledButton(
                    // Нормален размер (темата прави бутоните широки колкото екрана).
                    style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        backgroundColor: Palette.onYellow,
                        foregroundColor: Palette.yellow,
                        // Докато се сваля, процентите остават ясни (не бледи).
                        disabledBackgroundColor: Palette.onYellow,
                        disabledForegroundColor: Palette.yellow),
                    onPressed: busy ? null : u.install,
                    child: Text(busy ? '${u.progress}%' : 'Обнови'),
                  ),
              ]),
              if (busy) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(
                    value: (u.progress ?? 0) / 100, color: Palette.onYellow, backgroundColor: Colors.white54),
              ],
              if (u.error != null) ...[
                const SizedBox(height: 8),
                Text(u.error!, style: const TextStyle(fontSize: 14, color: Palette.onYellow)),
              ],
            ]),
          ),
        );
      },
    );
  }

  Widget _compact(Updater u, bool busy) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        decoration: BoxDecoration(color: Palette.yellow, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.system_update_rounded, color: Palette.onYellow, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                  busy
                      ? 'Сваля се… не затваряйте Кайрос'
                      : u.available
                          ? 'Нова версия на Кайрос'
                          : 'Нова версия – отворете App Tester',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Palette.onYellow)),
            ),
            if (u.available)
              FilledButton(
                style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    backgroundColor: Palette.onYellow,
                    foregroundColor: Palette.yellow,
                    disabledBackgroundColor: Palette.onYellow,
                    disabledForegroundColor: Palette.yellow),
                onPressed: busy ? null : u.install,
                child: Text(busy ? '${u.progress}%' : 'Обнови'),
              )
            else
              const SizedBox(height: 38),
          ]),
          if (busy)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 6, 6, 2),
              child: LinearProgressIndicator(
                  value: (u.progress ?? 0) / 100, color: Palette.onYellow, backgroundColor: Colors.white54),
            ),
          if (u.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 6, 4),
              child: Text(u.error!, style: const TextStyle(fontSize: 13, color: Palette.onYellow)),
            ),
        ]),
      ),
    );
  }
}
