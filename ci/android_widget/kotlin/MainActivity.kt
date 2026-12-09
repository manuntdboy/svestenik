package __PKG__

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Създава се от ci/patch_android.py. Канал „kairos/widget“: Кайрос казва на
// уиджетите да се преначертаят, а докосване на уиджет отваря деня.
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var initialDay: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialDay = intent?.getStringExtra(KairosWidgets.EXTRA_DAY)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kairos/widget")
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    KairosWidgets.save(applicationContext, call.arguments as? String)
                    KairosWidgets.updateAll(applicationContext)
                    result.success(null)
                }
                "filesDir" -> result.success(applicationContext.filesDir.absolutePath)
                "initialDay" -> {
                    result.success(initialDay)
                    initialDay = null
                }
                else -> result.notImplemented()
            }
        }
        channel = ch
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val day = intent.getStringExtra(KairosWidgets.EXTRA_DAY) ?: return
        channel?.invokeMethod("openDay", day)
    }
}
