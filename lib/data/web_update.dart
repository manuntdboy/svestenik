import 'dart:async';

import 'package:flutter/foundation.dart';

import '../widgets/whats_new.dart' show buildNumber;
import 'print_page.dart';

/// Сайтът проверява на всеки 10 минути (и при връщане в раздела) дали има
/// нова версия; тогава показва „Обнови“ – без чистене на кеша.
class WebUpdate {
  static final available = ValueNotifier<bool>(false);
  static Timer? _t;

  static void start() {
    if (!kIsWeb || buildNumber == 0 || _t != null) return;
    _check();
    _t = Timer.periodic(const Duration(minutes: 10), (_) => _check());
  }

  static Future<void> _check() async {
    final v = await fetchSiteVersion();
    if (v != null && v > buildNumber) available.value = true;
  }

  static void reload() => reloadPage();
}
