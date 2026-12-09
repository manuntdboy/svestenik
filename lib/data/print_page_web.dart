import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Отваря документа в нов раздел; оттам „Печат / PDF“.
bool openPrintPage(String html) {
  final blob = web.Blob([html.toJS].toJS, web.BlobPropertyBag(type: 'text/html;charset=utf-8'));
  final url = web.URL.createObjectURL(blob);
  final w = web.window.open(url, '_blank');
  return w != null;
}

/// Печат: страницата се отваря в нов раздел и сама вика печата.
Future<bool> printHtml(String html, String name) async => openPrintPage(html);

/// Сваля файла в „Изтегляния“.
Future<bool> saveBytes(String name, String mime, Uint8List bytes) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = name;
  web.document.body?.append(a);
  a.click();
  a.remove();
  return true;
}
