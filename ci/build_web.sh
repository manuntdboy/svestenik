#!/usr/bin/env bash
# Изгражда сайта от папка с кода.  ci/build_web.sh <папка> <base-href> <номер>
# Нужни са SUPABASE_URL и SUPABASE_PUBLISHABLE_KEY в средата.
set -euo pipefail
SRC="$1"; BASE="$2"; NUM="$3"
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$SRC"
flutter create . --platforms=web --org bg.kairos --project-name kairos >/dev/null
rm -f test/widget_test.dart
sed -i 's#<title>[^<]*</title>#<title>Кайрос – приложение за православни храмове</title>#' web/index.html
sed -i 's#<html[^>]*>#<html lang="bg">#' web/index.html
sed -i 's#name="apple-mobile-web-app-title" content="[^"]*"#name="apple-mobile-web-app-title" content="Кайрос"#' web/index.html
sed -i 's#name="apple-mobile-web-app-status-bar-style" content="[^"]*"#name="apple-mobile-web-app-status-bar-style" content="black-translucent"#' web/index.html
sed -i 's#href="icons/Icon-192.png"#href="icons/apple-touch-icon.png"#' web/index.html
# Описание и преглед на връзката (Viber, Facebook и др.).
DESC='Календар на службите, дежурства, почивки, напомняния, каса и склад за храма. Android, iPhone и компютър.'
sed -i "s#name=\"description\" content=\"[^\"]*\"#name=\"description\" content=\"$DESC\"#" web/index.html
sed -i "s#</head>#  <meta property=\"og:title\" content=\"Кайрос – приложение за православни храмове\">\n  <meta property=\"og:description\" content=\"$DESC\">\n  <meta property=\"og:image\" content=\"https://manuntdboy.github.io/svestenik/icons/Icon-512.png\">\n  <meta property=\"og:type\" content=\"website\">\n</head>#" web/index.html
# Иконките на Кайрос (началният екран на телефона, разделът в браузъра)
if [ -d "$HERE/web_icons" ]; then
  cp "$HERE"/web_icons/Icon-*.png "$HERE"/web_icons/apple-touch-icon.png web/icons/
  cp "$HERE"/web_icons/favicon.png web/favicon.png
fi
python3 - <<'PY'
import json
p = 'web/manifest.json'
m = json.load(open(p))
m.update(name='Кайрос', short_name='Кайрос', description='Кайрос – календар, дежурства, каса и чат за храма',
         background_color='#12161C', theme_color='#12161C')
json.dump(m, open(p, 'w'), ensure_ascii=False, indent=2)
PY
flutter pub get >/dev/null
flutter build web --release --base-href "$BASE" \
  --dart-define=SUPABASE_URL="$SUPABASE_URL" \
  --dart-define=SUPABASE_PUBLISHABLE_KEY="$SUPABASE_PUBLISHABLE_KEY" \
  --dart-define=BUILD_NUMBER="$NUM" \
  --dart-define=TEST_BUILD=true
# Известия в браузъра (публичните настройки на Firebase са в web_push/config.js).
if [ -f "$HERE"/web_push/config.js ]; then
  cp "$HERE"/web_push/config.js build/web/kairos_push_config.js
  cp "$HERE"/web_push/kairos_push.js "$HERE"/web_push/firebase-messaging-sw.js build/web/
  sed -i "s#</head>#  <script src=\"kairos_push_config.js?v=$NUM\"></script>\n  <script src=\"kairos_push.js?v=$NUM\"></script>\n</head>#" build/web/index.html
fi
# Номерът на версията – сайтът го проверява и предлага „Обнови“; а файловете
# на приложението се теглят с номера, за да не остава старото в кеша.
echo "$NUM" > build/web/version.txt
# Екран за зареждане с логото (вместо бял/черен екран) + бележка при бавно стартиране.
if [ -f "$HERE/web_loader/loader.html" ]; then
  NUM="$NUM" LOADER="$HERE/web_loader/loader.html" python3 - <<'PY'
import os
p = 'build/web/index.html'
s = open(p, encoding='utf-8').read()
html = open(os.environ['LOADER'], encoding='utf-8').read()
html = '<script>window.KAIROS_BUILD = "%s";</script>\n' % os.environ['NUM'] + html
i = s.index('<body')
j = s.index('>', i) + 1
s = s[:j] + '\n' + html + s[j:]
open(p, 'w', encoding='utf-8').write(s)
PY
fi
sed -i "s#\"main\.dart\.js\"#\"main.dart.js?v=$NUM\"#g" build/web/flutter_bootstrap.js || true
sed -i "s#flutter_bootstrap\.js\"#flutter_bootstrap.js?v=$NUM\"#g" build/web/index.html || true
# Страницата „Свали Кайрос“ (QR кодът води тук)
if [ -d "$HERE/svali" ]; then mkdir -p build/web/svali && cp "$HERE"/svali/* build/web/svali/; fi
