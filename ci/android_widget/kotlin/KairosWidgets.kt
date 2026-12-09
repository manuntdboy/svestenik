package __PKG__

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.SystemClock
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime

// Създава се от ci/patch_android.py. Уиджетите на Кайрос: „Следващо“,
// „Днес и утре“ и „Месец“. Данните ги записва приложението (widget_data в
// SharedPreferences); тук само се рисуват – при всяко обновяване на Кайрос
// и на 15 минути, за да се сменят часовете и денят.

class KairosEvent(
    val start: ZonedDateTime,
    val end: ZonedDateTime,
    val kind: String,
    val who: String,
    val priest: String,
    val color: Int,
)

class KairosData(
    val church: String,
    val events: List<KairosEvent>,
    val duty: Map<String, String>,
    val mine: Set<String>,
) {
    fun on(day: LocalDate) = events.filter { it.start.toLocalDate() == day }

    companion object {
        /// Двата източника: от отвореното приложение и от фоновото обновяване
        /// (файл) – взема се по-новият.
        fun load(ctx: Context): KairosData? {
            val app = ctx.getSharedPreferences(KairosWidgets.PREFS, Context.MODE_PRIVATE).getString("data", null)
                ?: return null
            var best = try { JSONObject(app) } catch (e: Exception) { null }
            try {
                val f = java.io.File(ctx.filesDir, KairosWidgets.BG_FILE)
                if (f.exists()) {
                    val bg = JSONObject(f.readText())
                    if (best == null || bg.optLong("updated") > best.optLong("updated")) best = bg
                }
            } catch (e: Exception) {
            }
            val o = best ?: return null
            return try {
                val zone = ZoneId.systemDefault()
                val arr = o.getJSONArray("events")
                val list = ArrayList<KairosEvent>()
                for (i in 0 until arr.length()) {
                    val e = arr.getJSONObject(i)
                    val start = Instant.ofEpochMilli(e.getLong("s")).atZone(zone)
                    list.add(
                        KairosEvent(
                            start,
                            start.plusMinutes(e.optLong("m", 60)),
                            e.optString("t"),
                            e.optString("w"),
                            e.optString("p"),
                            e.optLong("c", 0xFF2F5D8CL).toInt(),
                        )
                    )
                }
                list.sortBy { it.start }
                val d = o.optJSONObject("duty")
                val duty = HashMap<String, String>()
                if (d != null) for (k in d.keys()) duty[k] = d.optString(k)
                val m = o.optJSONArray("mine")
                val mine = HashSet<String>()
                if (m != null) for (i in 0 until m.length()) mine.add(m.optString(i))
                KairosData(o.optString("church"), list, duty, mine)
            } catch (e: Exception) {
                null
            }
        }
    }
}

object KairosWidgets {
    const val EXTRA_DAY = "kairos_day"
    const val ACTION_TICK = "bg.kairos.WIDGET_TICK"
    const val PREFS = "kairos_widget"
    const val BG_FILE = "kairos_widget_bg.json"
    private val DUTY get() = DUTY_C
    private var DUTY_C = 0

    /// Данните от приложението (JSON); null – излязъл е от профила.
    fun save(ctx: Context, json: String?) {
        val e = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        if (json == null) e.remove("data") else e.putString("data", json)
        e.apply()
        // Излязъл от профила – махаме и фоновите данни.
        if (json == null) java.io.File(ctx.filesDir, BG_FILE).delete()
    }

    // Цветовете идват от ресурсите – светли или тъмни според телефона.
    private var TEXT = 0
    private var MUTED = 0
    private var ACCENT = 0
    private var OTHER = 0

    private val providers = listOf(NextWidget::class.java, TodayWidget::class.java, MonthWidget::class.java)
    private val wd = arrayOf("пн", "вт", "ср", "чт", "пт", "сб", "нд")
    private val months = arrayOf(
        "януари", "февруари", "март", "април", "май", "юни",
        "юли", "август", "септември", "октомври", "ноември", "декември",
    )

    fun updateAll(ctx: Context) {
        val mgr = AppWidgetManager.getInstance(ctx)
        TEXT = ctx.getColor(R.color.kairos_w_text)
        MUTED = ctx.getColor(R.color.kairos_w_muted)
        ACCENT = ctx.getColor(R.color.kairos_w_accent)
        OTHER = ctx.getColor(R.color.kairos_w_other)
        DUTY_C = ctx.getColor(R.color.kairos_w_duty)
        val data = KairosData.load(ctx)
        var any = false
        for (cls in providers) {
            val ids = mgr.getAppWidgetIds(ComponentName(ctx, cls))
            if (ids.isEmpty()) continue
            any = true
            for (id in ids) {
                val views = try {
                    when (cls) {
                        NextWidget::class.java -> next(ctx, data)
                        TodayWidget::class.java -> today(ctx, data)
                        else -> month(ctx, data)
                    }
                } catch (e: Exception) {
                    continue
                }
                mgr.updateAppWidget(id, views)
            }
        }
        schedule(ctx, any)
    }

    private fun schedule(ctx: Context, on: Boolean) {
        val am = ctx.getSystemService(AlarmManager::class.java) ?: return
        val pi = PendingIntent.getBroadcast(
            ctx, 0,
            Intent(ctx, TodayWidget::class.java).setAction(ACTION_TICK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        if (on) {
            am.setInexactRepeating(
                AlarmManager.ELAPSED_REALTIME,
                SystemClock.elapsedRealtime() + AlarmManager.INTERVAL_FIFTEEN_MINUTES,
                AlarmManager.INTERVAL_FIFTEEN_MINUTES, pi,
            )
        } else {
            am.cancel(pi)
        }
    }

    private fun open(ctx: Context, day: LocalDate, req: Int): PendingIntent {
        val i = Intent(ctx, MainActivity::class.java).apply {
            action = "bg.kairos.OPEN_DAY_$day"
            putExtra(EXTRA_DAY, day.toString())
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            ctx, req, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    private fun two(n: Int) = if (n < 10) "0$n" else "$n"
    private fun hm(t: ZonedDateTime) = "${t.hour}:${two(t.minute)}"
    private fun dayName(d: LocalDate) = wd[d.dayOfWeek.value - 1]
    private fun short(d: LocalDate) = "${dayName(d)} ${d.dayOfMonth}.${two(d.monthValue)}"

    private fun title(e: KairosEvent) = if (e.who.isBlank()) e.kind else "${e.kind} · ${e.who}"

    /// Цветна точка/черта + текст.
    private fun colored(text: String, color: Int): CharSequence {
        val b = SpannableStringBuilder(text)
        b.setSpan(ForegroundColorSpan(color), 0, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        return b
    }

    // ------------------------------------------------------------ Следващо
    private fun next(ctx: Context, data: KairosData?): RemoteViews {
        val v = RemoteViews(ctx.packageName, R.layout.kairos_widget_next)
        val today = LocalDate.now()
        v.setOnClickPendingIntent(R.id.kw_root, open(ctx, today, 1))
        if (data == null) {
            v.setTextViewText(R.id.kw_when, "Кайрос")
            v.setTextViewText(R.id.kw_title, "Отворете Кайрос, за да се покаже")
            v.setViewVisibility(R.id.kw_priest, View.GONE)
            return v
        }
        val now = ZonedDateTime.now()
        val e = data.events.firstOrNull { it.end.isAfter(now) }
        if (e == null) {
            v.setTextViewText(R.id.kw_when, "Няма предстоящи")
            v.setTextViewText(R.id.kw_title, data.church)
            v.setViewVisibility(R.id.kw_priest, View.GONE)
            return v
        }
        val d = e.start.toLocalDate()
        val whenText = when {
            !e.start.isAfter(now) -> "Сега · до ${hm(e.end)}"
            d == today -> "Днес ${hm(e.start)}"
            d == today.plusDays(1) -> "Утре ${hm(e.start)}"
            else -> "${short(d)} · ${hm(e.start)}"
        }
        v.setTextViewText(R.id.kw_when, whenText)
        v.setTextViewText(R.id.kw_title, title(e))
        v.setViewVisibility(R.id.kw_priest, if (e.priest.isBlank()) View.GONE else View.VISIBLE)
        val p = SpannableStringBuilder()
        p.append(colored("● ", e.color)).append(e.priest)
        v.setTextViewText(R.id.kw_priest, p)
        v.setOnClickPendingIntent(R.id.kw_root, open(ctx, d, 1))
        return v
    }

    // --------------------------------------------------------- Днес и утре
    private fun rows(ctx: Context, v: RemoteViews, list: Int, events: List<KairosEvent>, max: Int, empty: String) {
        // Лаунчерът може да приложи изгледа върху стария – първо чистим.
        v.removeAllViews(list)
        val now = ZonedDateTime.now()
        if (events.isEmpty()) {
            val r = RemoteViews(ctx.packageName, R.layout.kairos_widget_more)
            r.setTextViewText(R.id.kw_more, empty)
            v.addView(list, r)
            return
        }
        for (e in events.take(max)) {
            val r = RemoteViews(ctx.packageName, R.layout.kairos_widget_row)
            val past = !e.end.isAfter(now)
            r.setInt(R.id.kw_bar, "setBackgroundColor", e.color)
            r.setTextViewText(R.id.kw_time, hm(e.start))
            r.setTextColor(R.id.kw_time, if (past) MUTED else TEXT)
            val t = SpannableStringBuilder(title(e))
            if (e.priest.isNotBlank()) t.append(colored("  ${e.priest}", if (past) MUTED else e.color))
            r.setTextViewText(R.id.kw_text, t)
            r.setTextColor(R.id.kw_text, if (past) MUTED else TEXT)
            v.addView(list, r)
        }
        if (events.size > max) {
            val r = RemoteViews(ctx.packageName, R.layout.kairos_widget_more)
            r.setTextViewText(R.id.kw_more, "+ още ${events.size - max}")
            v.addView(list, r)
        }
    }

    private fun today(ctx: Context, data: KairosData?): RemoteViews {
        val v = RemoteViews(ctx.packageName, R.layout.kairos_widget_today)
        val today = LocalDate.now()
        val tomorrow = today.plusDays(1)
        v.setTextViewText(R.id.kw_today_title, "ДНЕС · ${short(today).uppercase()}")
        v.setTextViewText(R.id.kw_tomorrow_title, "УТРЕ · ${short(tomorrow).uppercase()}")
        v.setOnClickPendingIntent(R.id.kw_root, open(ctx, today, 2))
        v.setOnClickPendingIntent(R.id.kw_tomorrow, open(ctx, tomorrow, 3))
        if (data == null) {
            v.setTextViewText(R.id.kw_duty, "")
            rows(ctx, v, R.id.kw_today_list, emptyList(), 0, "Отворете Кайрос, за да се покаже")
            v.setViewVisibility(R.id.kw_tomorrow, View.GONE)
            return v
        }
        val duty = data.duty[today.toString()]
        v.setTextViewText(R.id.kw_duty, if (duty.isNullOrBlank()) "" else "Дежурен: $duty")
        rows(ctx, v, R.id.kw_today_list, data.on(today), 4, "Няма събития")
        rows(ctx, v, R.id.kw_tomorrow_list, data.on(tomorrow), 3, "Няма събития")
        return v
    }

    // --------------------------------------------------------------- Месец
    private fun month(ctx: Context, data: KairosData?): RemoteViews {
        val v = RemoteViews(ctx.packageName, R.layout.kairos_widget_month)
        val today = LocalDate.now()
        val first = today.withDayOfMonth(1)
        v.setTextViewText(R.id.kw_month_title, "${months[today.monthValue - 1].uppercase()} ${today.year}")
        v.setOnClickPendingIntent(R.id.kw_month_title, open(ctx, today, 4))
        v.removeAllViews(R.id.kw_grid)
        var day = first.minusDays((first.dayOfWeek.value - 1).toLong())
        var req = 100
        while (!day.isAfter(first.plusMonths(1).minusDays(1))) {
            val week = RemoteViews(ctx.packageName, R.layout.kairos_widget_week)
            week.removeAllViews(R.id.kw_week)
            for (c in 0 until 7) {
                val cell = RemoteViews(ctx.packageName, R.layout.kairos_widget_cell)
                val inMonth = day.monthValue == today.monthValue
                cell.setTextViewText(R.id.kw_day, "${day.dayOfMonth}")
                if (day == today) {
                    cell.setInt(R.id.kw_day, "setBackgroundResource", R.drawable.kairos_widget_today)
                    cell.setTextColor(R.id.kw_day, ctx.getColor(R.color.kairos_w_on_accent))
                } else {
                    cell.setTextColor(R.id.kw_day, if (inMonth) TEXT else OTHER)
                }
                val colors = data?.on(day)?.map { it.color }?.distinct()?.take(3) ?: emptyList()
                val dots = SpannableStringBuilder()
                if (data?.mine?.contains(day.toString()) == true) dots.append(colored("▬", DUTY))
                for (col in colors) dots.append(colored("●", col))
                cell.setTextViewText(R.id.kw_dots, dots)
                cell.setOnClickPendingIntent(R.id.kw_cell, open(ctx, day, req++))
                week.addView(R.id.kw_week, cell)
                day = day.plusDays(1)
            }
            v.addView(R.id.kw_grid, week)
        }
        return v
    }
}

open class KairosWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        KairosWidgets.updateAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == KairosWidgets.ACTION_TICK) KairosWidgets.updateAll(context)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context, appWidgetManager: AppWidgetManager, appWidgetId: Int, newOptions: Bundle,
    ) {
        KairosWidgets.updateAll(context)
    }

    override fun onDisabled(context: Context) {
        KairosWidgets.updateAll(context)
    }
}

class NextWidget : KairosWidgetProvider()
class TodayWidget : KairosWidgetProvider()
class MonthWidget : KairosWidgetProvider()
