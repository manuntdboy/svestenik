import 'dart:convert';
import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';
import '../widgets/layout.dart' show calendarOpenDay;
import 'app_state.dart';
import 'models.dart';

/// Уиджетите на началния екран (само Android): „Следващо“, „Днес и утре“ и
/// „Месец“. Кайрос записва данните за тях при всяко обновяване, а Android ги
/// рисува сам (и ги преначертава на 15 мин., за да се сменят часовете и деня).
class HomeWidgets {
  static const _ch = MethodChannel('kairos/widget');
  static const kHideNames = 'widget_hide_names';
  static const _kDir = 'widget_files_dir';
  static const _bgFile = 'kairos_widget_bg.json';

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Докосване на уиджета отваря деня в календара.
  static Future<void> init() async {
    if (!supported) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'openDay') _open(call.arguments);
    });
    try {
      _open(await _ch.invokeMethod<String>('initialDay'));
      // Папката, където фоновото обновяване оставя данните за уиджетите.
      final dir = await _ch.invokeMethod<String>('filesDir');
      if (dir != null) await (await SharedPreferences.getInstance()).setString(_kDir, dir);
    } catch (_) {}
  }

  static void _open(Object? day) {
    final d = DateTime.tryParse('${day ?? ''}');
    if (d != null) calendarOpenDay.value = DateTime(d.year, d.month, d.day);
  }

  static String _day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Записва данните за уиджетите и ги преначертава. [background] – от
  /// известие при затворен Кайрос: данните отиват във файл, а уиджетът ги
  /// взема при следващото си преначертаване (до 15 мин.).
  static Future<void> publish(AppState s, {bool background = false}) async {
    if (!supported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final hide = prefs.getBool(kHideNames) ?? false;
      final church = s.currentChurch;
      Map<String, dynamic>? data;
      if (s.currentUser != null && church != null) {
        final now = DateTime.now();
        final from = DateTime(now.year, now.month, 1).subtract(const Duration(days: 7));
        final to = DateTime(now.year, now.month + 2, 1);
        final events = [
          for (final e in s.visibleEvents)
            if (e.status != EventStatus.cancelled && !e.startsAt.isBefore(from) && e.startsAt.isBefore(to))
              {
                's': e.startsAt.millisecondsSinceEpoch,
                'm': e.durationMinutes,
                't': e.kind.label,
                'w': hide ? '' : e.forWhom,
                'p': s.priestName(e.assigneeId),
                'c': Palette.light.priest(s.priestIndex(church.id, e.assigneeId)).toARGB32(),
                'me': s.isMine(e),
              },
        ];
        // Дежурните за целия период; „mine“ – дните, в които дежуря аз.
        final duty = <String, String>{};
        final mine = <String>[];
        for (var d = from; d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1)) {
          final x = s.dutyOn(church.id, d);
          if (x == null) continue;
          duty[_day(d)] = s.priestName(x.userId);
          if (x.userId == s.currentUser?.id) mine.add(_day(d));
        }
        data = {
          'church': church.name,
          'updated': now.millisecondsSinceEpoch,
          'events': events,
          'duty': duty,
          'mine': mine,
        };
      }
      if (background) {
        final dir = prefs.getString(_kDir);
        if (dir == null || data == null) return;
        await File('$dir/$_bgFile').writeAsString(jsonEncode(data), flush: true);
        return;
      }
      // Данните отиват направо в Android (там се пазят за уиджетите).
      await _ch.invokeMethod('update', data == null ? null : jsonEncode(data));
    } catch (e) {
      debugPrint('Уиджетите не се обновиха: $e');
    }
  }
}
