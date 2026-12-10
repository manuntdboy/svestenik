/// not-configured | ios-install | unsupported | denied | granted | default
String webPushStatus() => 'unsupported';

Future<String?> webPushToken({bool ask = false}) async => null;

void onWebPush(void Function() f) {}
