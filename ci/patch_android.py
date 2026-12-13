"""Донастройва Android частта, която `flutter create` създава в GitHub.

- известия: разрешения и приемници за планирани напомняния и след рестарт;
- desugaring и compileSdk, нужни на flutter_local_notifications.
Скриптът може да се пуска многократно – не добавя нищо два пъти.
"""
import pathlib
import re
import shutil
import sys

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
manifest = root / "android/app/src/main/AndroidManifest.xml"
gradle = root / "android/app/build.gradle.kts"

# ---------------------------------------------------------------- manifest
m = manifest.read_text(encoding="utf-8")
m = re.sub(r'android:label="[^"]*"', 'android:label="Кайрос"', m, count=1)

permissions = """
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.RECORD_AUDIO"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-permission android:name="android.permission.USE_EXACT_ALARM"/>
    <uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT"/>
    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>
    <uses-permission android:name="android.permission.WAKE_LOCK"/>
    <uses-permission android:name="android.permission.VIBRATE"/>
    <uses-permission android:name="android.permission.ACCESS_NOTIFICATION_POLICY"/>
    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>
"""
receivers = """
        <receiver android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>
        <receiver android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver"/>
        <receiver android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
"""
if "RECEIVE_BOOT_COMPLETED" not in m:
    m = re.sub(r"(<manifest[^>]*>)", r"\1" + permissions.replace("\\", "\\\\"), m, count=1)
if "ScheduledNotificationReceiver" not in m:
    m = m.replace("</application>", receivers + "    </application>", 1)
# Алармата може да се покаже върху заключения екран.
if "showWhenLocked" not in m:
    m = re.sub(r'(<activity\b)', r'\1\n            android:showWhenLocked="true"\n            android:turnScreenOn="true"', m, count=1)
# Видимост към Viber и телефона (бутоните „Viber“ и „Обади се“), Android 11+.
if 'android:scheme="viber"' not in m:
    m = m.replace("</manifest>", """    <queries>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="viber"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.DIAL"/>
            <data android:scheme="tel"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="https"/>
        </intent>
        <intent>
            <action android:name="android.speech.RecognitionService"/>
        </intent>
        <package android:name="com.viber.voip"/>
        <package android:name="com.whatsapp"/>
        <package android:name="com.google.android.apps.maps"/>
        <package android:name="com.waze"/>
    </queries>
</manifest>""", 1)
# Обновяване от приложението (ota_update): разрешение и FileProvider за .apk.
if "REQUEST_INSTALL_PACKAGES" not in m:
    m = re.sub(r"(<manifest[^>]*>)", r"\1\n    <uses-permission android:name=\"android.permission.REQUEST_INSTALL_PACKAGES\"/>", m, count=1)
if "OtaUpdateFileProvider" not in m:
    m = m.replace("</application>", """        <provider
            android:name="sk.fourq.otaupdate.OtaUpdateFileProvider"
            android:authorities="${applicationId}.ota_update_provider"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/filepaths"/>
        </provider>
    </application>""", 1)
manifest.write_text(m, encoding="utf-8")
xml = root / "android/app/src/main/res/xml"
xml.mkdir(parents=True, exist_ok=True)
(xml / "filepaths.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<paths xmlns:android="http://schemas.android.com/apk/res/android">
    <files-path name="internal_apk_storage" path="ota_update/"/>
</paths>
""", encoding="utf-8")

# ---------------------------------------------------------------- икона
# Иконите (обикновена, адаптивна и едноцветна) са в ci/icons/res и заменят
# тези от шаблона на Flutter.
icons = pathlib.Path(__file__).parent / "icons" / "res"
if icons.is_dir():
    shutil.copytree(icons, root / "android/app/src/main/res", dirs_exist_ok=True)

# ---------------------------------------------------------------- уиджети
# Уиджетите на началния екран: Kotlin кодът и изгледите са в ci/android_widget.
# MainActivity се заменя с наша – добавя канала „kairos/widget“.
widget = pathlib.Path(__file__).parent / "android_widget"
main_kt = next((root / "android/app/src/main").rglob("MainActivity.kt"))
pkg = re.search(r"^package\s+([\w.]+)", main_kt.read_text(encoding="utf-8"), re.M).group(1)
for kt in (widget / "kotlin").glob("*.kt"):
    (main_kt.parent / kt.name).write_text(kt.read_text(encoding="utf-8").replace("__PKG__", pkg), encoding="utf-8")
shutil.copytree(widget / "res", root / "android/app/src/main/res", dirs_exist_ok=True)
m = manifest.read_text(encoding="utf-8")
if "NextWidget" not in m:
    rec = ""
    for cls, name, info in (("NextWidget", "Кайрос · Следващо", "next"),
                            ("TodayWidget", "Кайрос · Днес и утре", "today"),
                            ("MonthWidget", "Кайрос · Месец", "month")):
        rec += f"""        <receiver android:name=".{cls}" android:exported="false" android:label="{name}">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE"/>
            </intent-filter>
            <meta-data android:name="android.appwidget.provider"
                android:resource="@xml/kairos_widget_{info}_info"/>
        </receiver>
"""
    m = m.replace("</application>", rec + "    </application>", 1)
    manifest.write_text(m, encoding="utf-8")

# ---------------------------------------------------------------- gradle
g = gradle.read_text(encoding="utf-8")
if "isCoreLibraryDesugaringEnabled" not in g:
    g, n = re.subn(r"compileOptions\s*\{", "compileOptions {\n        isCoreLibraryDesugaringEnabled = true", g, count=1)
    if n == 0:
        g = g.replace("android {", "android {\n    compileOptions {\n        isCoreLibraryDesugaringEnabled = true\n    }", 1)
if "multiDexEnabled" not in g:
    g = re.sub(r"defaultConfig\s*\{", "defaultConfig {\n        multiDexEnabled = true", g, count=1)
# Постоянно име на пакета (по него Android и Firebase познават приложението).
g = re.sub(r'applicationId\s*=\s*"[^"]*"', 'applicationId = "bg.kairos.app"', g)
# Известията искат поне compileSdk 37.
g = re.sub(r"compileSdk\s*=\s*flutter\.compileSdkVersion",
           "compileSdk = maxOf(flutter.compileSdkVersion, 37)", g)
if "desugar_jdk_libs" not in g:
    g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
gradle.write_text(g, encoding="utf-8")

print("---- AndroidManifest.xml ----")
print(m)
print("---- build.gradle.kts ----")
print(g)
