package __PKG__

import android.app.Activity
import android.content.Intent
import android.print.PrintAttributes
import android.print.PrintManager
import android.webkit.WebView
import android.webkit.WebViewClient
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

        // „kairos/files“: печат (системният диалог, и „Запази като PDF“) и
        // запис на файл там, където човекът избере.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kairos/files").setMethodCallHandler { call, result ->
            when (call.method) {
                "print" -> {
                    printHtml(call.argument<String>("html") ?: "", call.argument<String>("name") ?: "Кайрос")
                    result.success(true)
                }
                "save" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null || pendingSave != null) {
                        result.success(false)
                    } else {
                        pendingSave = Pair(bytes, result)
                        val i = Intent(Intent.ACTION_CREATE_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .setType(call.argument<String>("mime") ?: "application/octet-stream")
                            .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "Кайрос")
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(i, SAVE_REQUEST)
                        } catch (e: Exception) {
                            pendingSave = null
                            result.success(false)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private var pendingSave: Pair<ByteArray, MethodChannel.Result>? = null
    private var printView: WebView? = null

    private fun printHtml(html: String, name: String) {
        val wv = WebView(this)
        wv.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView, url: String?) {
                val pm = getSystemService(PRINT_SERVICE) as PrintManager
                pm.print(name, view.createPrintDocumentAdapter(name), PrintAttributes.Builder().build())
                printView = null
            }
        }
        printView = wv // пазим го жив, докато страницата се зареди
        wv.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != SAVE_REQUEST) return
        val p = pendingSave ?: return
        pendingSave = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            p.second.success(false)
            return
        }
        try {
            contentResolver.openOutputStream(uri)?.use { it.write(p.first) }
            p.second.success(true)
        } catch (e: Exception) {
            p.second.success(false)
        }
    }

    companion object {
        private const val SAVE_REQUEST = 4711
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val day = intent.getStringExtra(KairosWidgets.EXTRA_DAY) ?: return
        channel?.invokeMethod("openDay", day)
    }
}
