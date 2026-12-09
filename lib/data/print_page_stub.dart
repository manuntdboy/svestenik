import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Извън браузъра няма отделен раздел за печат.
bool openPrintPage(String html) => false;

const _ch = MethodChannel('kairos/files');

bool get _android => defaultTargetPlatform == TargetPlatform.android;

/// Android: печат през системния диалог (и „Запази като PDF“).
Future<bool> printHtml(String html, String name) async {
  if (!_android) return false;
  return await _ch.invokeMethod<bool>('print', {'html': html, 'name': name}) ?? false;
}

/// Android: пита къде да запише файла (Изтегляния, Drive…).
Future<bool> saveBytes(String name, String mime, Uint8List bytes) async {
  if (!_android) return false;
  return await _ch.invokeMethod<bool>('save', {'name': name, 'mime': mime, 'bytes': bytes}) ?? false;
}

/// Само в сайта.
Future<int?> fetchSiteVersion() async => null;

void reloadPage() {}
