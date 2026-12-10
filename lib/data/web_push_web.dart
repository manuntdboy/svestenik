import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

JSObject? get _kp => globalContext.has('kairosPush') ? globalContext['kairosPush'] as JSObject : null;

/// not-configured | ios-install | unsupported | denied | granted | default
String webPushStatus() {
  final k = _kp;
  if (k == null) return 'not-configured';
  try {
    return (k.callMethod<JSString>('status'.toJS)).toDart;
  } catch (_) {
    return 'unsupported';
  }
}

/// Токенът на този браузър; [ask] – пита човека (само след натискане).
Future<String?> webPushToken({bool ask = false}) async {
  final k = _kp;
  if (k == null) return null;
  try {
    final t = (await k.callMethod<JSPromise<JSString>>('token'.toJS, ask.toJS).toDart).toDart;
    return t.isEmpty ? null : t;
  } catch (_) {
    return null;
  }
}

/// Известие, докато сайтът е отворен – Кайрос се обновява.
void onWebPush(void Function() f) {
  web.window.addEventListener('kairos-push', ((web.Event _) => f()).toJS);
}
