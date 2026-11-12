package __PACKAGE__

import android.app.Activity
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.provider.OpenableColumns
import android.provider.Settings
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.lang.ref.WeakReference

/*
 * Native helpers for Mui (no extra plugins):
 *  - MuiScheduler / MuiAlarmReceiver: exact alarms for scheduled tasks, re-registered
 *    on BOOT_COMPLETED and MY_PACKAGE_REPLACED.
 *  - MuiTaskService: foreground service that runs a headless Flutter engine
 *    (entry point muiScheduledRunMain) to execute scheduled agent runs while the app is closed.
 *  - MuiNotify: result / completion notifications that open a chat when tapped.
 *  - MarkWidgets: home-screen widgets (Cat card, Dot matrix, Mini cat), animated with ViewFlipper
 *    frames served by MarkFramesProvider: the cat sleeps / types / waves / dances.
 *  - MuiBridge: the "termoox/native" MethodChannel of MainActivity (alarms, battery,
 *    autostart, notifications, widget, share / notification / widget intents).
 */

private const val PREFS = "mui_native"

// ------------------------------------------------------------------ scheduler

object MuiScheduler {
    private const val KEY = "alarms"
    const val ACTION_FIRE = "__PACKAGE__.SCHEDULE_FIRE"

    private fun load(ctx: Context): JSONObject =
        try { JSONObject(ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, "{}") ?: "{}") } catch (e: Exception) { JSONObject() }

    private fun save(ctx: Context, o: JSONObject) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, o.toString()).apply()
    }

    private fun pending(ctx: Context, id: String, title: String): PendingIntent {
        val i = Intent(ctx, MuiAlarmReceiver::class.java).apply {
            action = ACTION_FIRE
            data = Uri.parse("mui://task/" + Uri.encode(id))
            putExtra("taskId", id)
            putExtra("title", title)
        }
        return PendingIntent.getBroadcast(ctx, id.hashCode(), i,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    fun canExact(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        return am.canScheduleExactAlarms()
    }

    fun set(ctx: Context, id: String, atMs: Long, title: String, remember: Boolean = true) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = pending(ctx, id, title)
        try {
            if (canExact(ctx)) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pi)
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pi)
            }
        } catch (e: SecurityException) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pi)
        }
        if (remember) {
            val o = load(ctx)
            o.put(id, JSONObject().put("at", atMs).put("title", title))
            save(ctx, o)
        }
    }

    fun cancel(ctx: Context, id: String) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(pending(ctx, id, ""))
        val o = load(ctx)
        o.remove(id)
        save(ctx, o)
    }

    fun forget(ctx: Context, id: String) {
        val o = load(ctx)
        o.remove(id)
        save(ctx, o)
    }

    /** After a reboot or app update: alarms are gone, register them again.
     *  Alarms missed while the phone was off run two minutes from now. */
    fun rescheduleAll(ctx: Context) {
        val o = load(ctx)
        val now = System.currentTimeMillis()
        val keys = o.keys().asSequence().toList()
        for (id in keys) {
            val a = o.optJSONObject(id) ?: continue
            val at = a.optLong("at", 0L)
            if (at <= 0L) continue
            set(ctx, id, if (at < now) now + 120_000L else at, a.optString("title", "Scheduled task"), remember = false)
        }
    }
}

class MuiAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            MuiScheduler.ACTION_FIRE -> {
                val id = intent.getStringExtra("taskId") ?: return
                val title = intent.getStringExtra("title") ?: "Scheduled task"
                MuiScheduler.forget(context, id)
                try {
                    MuiTaskService.enqueue(context, id, title)
                } catch (e: Exception) {
                    // Android 12+ refuses a foreground service from the background
                    // (ForegroundServiceStartNotAllowedException) when the app is not
                    // exempt, e.g. battery optimization on and no exact alarm. Without
                    // this catch the receiver crashes the process and the run is lost
                    // silently; tell the user instead. The next occurrence is armed
                    // again when Mark opens (ScheduleStore.registerAll).
                    MuiNotify.post(context, "$title · did not start",
                        "Android blocked Mark from starting in the background. Open Schedules and allow background running.",
                        null, null)
                }
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
            "android.intent.action.QUICKBOOT_POWERON", "com.htc.intent.action.QUICKBOOT_POWERON" ->
                MuiScheduler.rescheduleAll(context)
        }
    }
}

// ------------------------------------------------------------------ notifications

object MuiNotify {
    const val CH_RESULTS = "mui_results"
    const val CH_RUNNING = "mui_running"

    fun channels(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(NotificationChannel(CH_RESULTS, "Finished tasks", NotificationManager.IMPORTANCE_DEFAULT).apply {
            description = "When a scheduled task or a long agent run finishes"
        })
        nm.createNotificationChannel(NotificationChannel(CH_RUNNING, "Running tasks", NotificationManager.IMPORTANCE_LOW).apply {
            description = "Shown while Mui runs a scheduled task"
            setShowBadge(false)
        })
    }

    fun openIntent(ctx: Context, action: String, sessionId: String?, directory: String?, code: Int): PendingIntent {
        val i = Intent(ctx, MainActivity::class.java).apply {
            this.action = "__PACKAGE__.$action.$code"
            putExtra("mui_action", action)
            if (sessionId != null) putExtra("mui_session", sessionId)
            if (directory != null) putExtra("mui_directory", directory)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(ctx, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    fun post(ctx: Context, title: String, text: String, sessionId: String?, directory: String?) {
        channels(ctx)
        val code = (sessionId ?: title).hashCode()
        val n = NotificationCompat.Builder(ctx, CH_RESULTS)
            .setSmallIcon(R.drawable.ic_stat_mui)
            .setContentTitle(title)
            .setContentText(text.lineSequence().firstOrNull() ?: "")
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setColor(0xFF000000.toInt())
            .setAutoCancel(true)
            .setContentIntent(openIntent(ctx, if (sessionId == null) "open_app" else "open_chat", sessionId, directory, code))
            .build()
        try {
            (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(code, n)
        } catch (e: SecurityException) {
            // Notifications not allowed.
        }
    }
}

// ------------------------------------------------------------------ headless runner service

class MuiTaskService : Service() {
    companion object {
        private const val NOTIF_ID = 4242
        private val queue = ArrayList<String>()
        private val titles = HashMap<String, String>()

        fun enqueue(ctx: Context, id: String, title: String) {
            val i = Intent(ctx, MuiTaskService::class.java).putExtra("taskId", id).putExtra("title", title)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) ctx.startForegroundService(i) else ctx.startService(i)
        }
    }

    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var wake: PowerManager.WakeLock? = null
    private var current = "Scheduled task"

    override fun onBind(intent: Intent?): IBinder? = null

    private fun notification(text: String): Notification =
        NotificationCompat.Builder(this, MuiNotify.CH_RUNNING)
            .setSmallIcon(R.drawable.ic_stat_mui)
            .setContentTitle("Mui is running: $current")
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setColor(0xFF000000.toInt())
            .setContentIntent(MuiNotify.openIntent(this, "open_app", null, null, NOTIF_ID))
            .build()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        MuiNotify.channels(this)
        val id = intent?.getStringExtra("taskId")
        val title = intent?.getStringExtra("title") ?: "Scheduled task"
        if (engine == null) current = title
        val n = notification("Starting…")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(NOTIF_ID, n)
        }
        if (id != null) synchronized(queue) {
            if (!queue.contains(id)) queue.add(id)
            titles[id] = title
        }
        if (wake == null) {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "mui:scheduled").apply { acquire(6 * 60 * 60 * 1000L) /* safety-alarm runs continue long renders */ }
        }
        val e = engine
        if (e == null) startEngine() else channel?.invokeMethod("wake", null)
        return START_NOT_STICKY
    }

    private fun startEngine() {
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val e = FlutterEngine(applicationContext)
        engine = e
        val ch = MethodChannel(e.dartExecutor.binaryMessenger, "termoox/schedule_bg")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeTasks" -> synchronized(queue) {
                    val list = ArrayList(queue)
                    queue.clear()
                    if (list.isNotEmpty()) current = titles[list.first()] ?: current
                    result.success(list)
                }
                "progress" -> {
                    call.argument<String>("title")?.takeIf { it.isNotEmpty() }?.let { current = it }
                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    nm.notify(NOTIF_ID, notification(call.argument<String>("text") ?: ""))
                    result.success(null)
                }
                "notify" -> {
                    MuiNotify.post(this, call.argument<String>("title") ?: "Mui",
                        call.argument<String>("text") ?: "", call.argument<String>("sessionId"),
                        call.argument<String>("directory"))
                    result.success(null)
                }
                "setAlarm" -> {
                    MuiScheduler.set(this, call.argument<String>("id")!!, (call.argument<Number>("at")!!).toLong(),
                        call.argument<String>("title") ?: "Scheduled task")
                    result.success(null)
                }
                "cancelAlarm" -> {
                    MuiScheduler.cancel(this, call.argument<String>("id")!!)
                    result.success(null)
                }
                "uiAlive" -> result.success(MuiBridge.uiAlive)
                "finished" -> {
                    val more = synchronized(queue) { queue.isNotEmpty() }
                    result.success(!more)
                    if (more) ch.invokeMethod("wake", null) else Handler(Looper.getMainLooper()).post { shutdown() }
                }
                else -> result.notImplemented()
            }
        }
        val entry = DartExecutor.DartEntrypoint(loader.findAppBundlePath(),
            "package:termoox/services/schedule/schedule_runner.dart", "muiScheduledRunMain")
        e.dartExecutor.executeDartEntrypoint(entry)
    }

    private fun shutdown() {
        // A task may have been queued between "finished" and this post.
        if (synchronized(queue) { queue.isNotEmpty() }) {
            channel?.invokeMethod("wake", null)
            return
        }
        engine?.destroy()
        engine = null
        channel = null
        wake?.let { if (it.isHeld) it.release() }
        wake = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) stopForeground(STOP_FOREGROUND_REMOVE) else @Suppress("DEPRECATION") stopForeground(true)
        stopSelf()
    }

    override fun onDestroy() {
        engine?.destroy()
        engine = null
        wake?.let { if (it.isHeld) it.release() }
        super.onDestroy()
    }
}

// ------------------------------------------------------------------ home-screen widget

/** Cat card: cat + status + chat + New chat / Open / Stop buttons (the combined widget). */
class MuiWidgetProvider : MarkWidgetBase()

/** Dot matrix: the cat and its mood word as LED dots, like a phone's back panel. */
class MarkDotWidget : MarkWidgetBase()

/** Mini cat: just the cat and one word, 2x2. */
class MarkMiniWidget : MarkWidgetBase()

open class MarkWidgetBase : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == MarkWidgets.ACTION_TICK) {
            MarkWidgets.refresh(context)
            return
        }
        super.onReceive(context, intent)
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        MarkWidgets.refresh(context)
    }

    /** Resized: redraw the rounded background at the new size. */
    override fun onAppWidgetOptionsChanged(context: Context, appWidgetManager: AppWidgetManager, appWidgetId: Int,
                                           newOptions: android.os.Bundle) {
        MarkWidgets.refresh(context)
    }
}

/** Serves the frame PNGs Flutter drew (files/widget_frames/<set>/<file>) to the launcher. */
class MarkFramesProvider : android.content.ContentProvider() {
    override fun onCreate() = true
    override fun query(u: Uri, p: Array<out String>?, s: String?, a: Array<out String>?, o: String?): android.database.Cursor? = null
    override fun getType(uri: Uri) = "image/png"
    override fun insert(uri: Uri, values: android.content.ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<out String>?) = 0
    override fun update(uri: Uri, v: android.content.ContentValues?, s: String?, a: Array<out String>?) = 0

    override fun openFile(uri: Uri, mode: String): android.os.ParcelFileDescriptor? {
        val seg = uri.pathSegments
        val ok = Regex("[A-Za-z0-9_.-]+")
        if (seg.size != 2 || !seg.all { ok.matches(it) } || seg.any { it.startsWith("..") }) return null
        val ctx = context ?: return null
        val base = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("widget_frames", null)
            ?.let { File(it).parentFile } ?: return null
        val f = File(File(base, seg[0]), seg[1])
        if (!f.exists()) return null
        return android.os.ParcelFileDescriptor.open(f, android.os.ParcelFileDescriptor.MODE_READ_ONLY)
    }
}

object MarkWidgets {
    const val ACTION_TICK = "__PACKAGE__.WIDGET_TICK"
    private const val AUTH = "__PACKAGE__.frames"
    private val FRAME_IDS = intArrayOf(R.id.mark_w_f0, R.id.mark_w_f1, R.id.mark_w_f2, R.id.mark_w_f3,
        R.id.mark_w_f4, R.id.mark_w_f5, R.id.mark_w_f6, R.id.mark_w_f7)
    private val FONTS = listOf("clean", "serif", "mono", "condensed", "playful")
    private val TITLE_IDS = intArrayOf(R.id.mark_w_title_clean, R.id.mark_w_title_serif, R.id.mark_w_title_mono,
        R.id.mark_w_title_condensed, R.id.mark_w_title_playful)
    private val SUB_IDS = intArrayOf(R.id.mark_w_sub_clean, R.id.mark_w_sub_serif, R.id.mark_w_sub_mono,
        R.id.mark_w_sub_condensed, R.id.mark_w_sub_playful)

    /** Working with no update for this long = the app is gone; the cat goes back to sleep. */
    private const val STALE_WORK_MS = 4 * 60_000L
    /** "All done" dance lasts this long before the cat curls up again. */
    private const val DONE_MS = 30 * 60_000L

    private val kinds = listOf(MuiWidgetProvider::class.java, MarkDotWidget::class.java, MarkMiniWidget::class.java)

    private fun cls(kind: String?) = when (kind) {
        "dot" -> MarkDotWidget::class.java
        "mini" -> MarkMiniWidget::class.java
        else -> MuiWidgetProvider::class.java
    }

    fun count(ctx: Context): Int {
        val mgr = AppWidgetManager.getInstance(ctx)
        return kinds.sumOf { mgr.getAppWidgetIds(ComponentName(ctx, it)).size }
    }

    fun pin(act: Activity, kind: String?): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val mgr = act.getSystemService(AppWidgetManager::class.java) ?: return false
        if (!mgr.isRequestPinAppWidgetSupported) return false
        return mgr.requestPinAppWidget(ComponentName(act, cls(kind)), null, null)
    }

    private fun interval(mood: String) = when (mood) {
        "work" -> 175; "ask" -> 200; "done" -> 150; else -> 400
    }

    /** Settles stale states (app killed mid-run, dance over) before drawing. */
    private fun effectiveMood(ctx: Context): String {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val mood = p.getString("widget_mood", "sleep") ?: "sleep"
        val at = p.getLong("widget_at", 0L)
        val now = System.currentTimeMillis()
        val stale = when (mood) {
            "work", "ask" -> now - at > STALE_WORK_MS
            "done" -> now - p.getLong("widget_done_at", at) > DONE_MS
            else -> false
        }
        if (!stale) return mood
        p.edit().putString("widget_mood", "sleep")
            .putString("widget_title", p.getString("widget_idle_title", null) ?: "Sleeping")
            .putString("widget_sub", p.getString("widget_idle_sub", null) ?: "Tap to start a chat")
            .putInt("widget_interval", interval("sleep")).apply()
        return "sleep"
    }

    private fun armTick(ctx: Context, mood: String) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val i = Intent(ctx, MuiWidgetProvider::class.java).setAction(ACTION_TICK)
        val pi = PendingIntent.getBroadcast(ctx, 7100, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        am.cancel(pi)
        val delay = when (mood) { "work", "ask" -> STALE_WORK_MS + 30_000L; "done" -> DONE_MS + 30_000L; else -> return }
        am.set(AlarmManager.RTC, System.currentTimeMillis() + delay, pi)
    }

    private fun bgRes(bg: String) = when (bg) {
        "dark" -> R.drawable.mark_w_bg_dark
        "light" -> R.drawable.mark_w_bg_light
        "clear" -> R.drawable.mark_w_bg_clear
        "sunset" -> R.drawable.mark_w_bg_sunset
        "ocean" -> R.drawable.mark_w_bg_ocean
        "mint" -> R.drawable.mark_w_bg_mint
        "rose" -> R.drawable.mark_w_bg_rose
        else -> R.drawable.mark_w_bg_mark
    }

    /**
     * The widget's rounded background as a bitmap: a gradient [a] → [b] (top-left
     * to bottom-right) or, when [clear], only a hairline edge. Drawn at the
     * widget's real size so the corners stay round with any colour the user
     * picked in the widget studio. Null when the size or memory is not there.
     */
    private fun bgBitmap(ctx: Context, mgr: AppWidgetManager, id: Int, defW: Int, defH: Int,
                         a: Int, b: Int, clear: Boolean, fg: Int): Bitmap? = try {
        val o = mgr.getAppWidgetOptions(id)
        val portrait = ctx.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE
        var wDp = o.getInt(if (portrait) AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH)
        var hDp = o.getInt(if (portrait) AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        if (wDp <= 0) wDp = defW
        if (hDp <= 0) hDp = defH
        // Kept small: widget bitmaps count against the launcher's memory budget.
        val scale = minOf(ctx.resources.displayMetrics.density, 560f / maxOf(wDp, hDp))
        val w = (wDp * scale).toInt().coerceAtLeast(16)
        val h = (hDp * scale).toInt().coerceAtLeast(16)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        val r = 28f * scale
        val edge = 0.8f * scale
        val rect = RectF(edge, edge, w - edge, h - edge)
        if (!clear) {
            val fill = Paint(Paint.ANTI_ALIAS_FLAG)
            fill.shader = LinearGradient(0f, 0f, w.toFloat(), h.toFloat(), a, b, Shader.TileMode.CLAMP)
            c.drawRoundRect(rect, r, r, fill)
        }
        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = edge
            color = if (isDark(fg)) 0x14000000 else if (clear) 0x33FFFFFF else 0x22FFFFFF
        }
        c.drawRoundRect(rect, r, r, stroke)
        bmp
    } catch (e: Throwable) {
        null
    }

    private fun isDark(c: Int): Boolean {
        val l = (0.299 * ((c shr 16) and 0xFF) + 0.587 * ((c shr 8) and 0xFF) + 0.114 * (c and 0xFF)) / 255.0
        return l < 0.45
    }

    /** Background of one widget: the drawn bitmap, else the bundled drawable. */
    private fun applyBg(ctx: Context, v: RemoteViews, mgr: AppWidgetManager, id: Int, defW: Int, defH: Int,
                        p: android.content.SharedPreferences, bg: String, fg: Int) {
        val bmp = if (p.contains("widget_bg_a")) bgBitmap(ctx, mgr, id, defW, defH,
            p.getInt("widget_bg_a", 0), p.getInt("widget_bg_b", 0), p.getBoolean("widget_bg_clear", false), fg) else null
        if (bmp != null) {
            v.setInt(R.id.mark_w_root, "setBackgroundResource", 0)
            v.setImageViewBitmap(R.id.mark_w_bg, bmp)
        } else {
            v.setInt(R.id.mark_w_root, "setBackgroundResource", bgRes(bg))
            v.setImageViewResource(R.id.mark_w_bg, android.R.color.transparent)
        }
    }

    /** Points the 8 flipper images at the frames for [prefix]<mood>_i (Flutter's files, else bundled). */
    private fun frames(ctx: Context, v: RemoteViews, framesDir: String?, prefix: String, mood: String) {
        val set = framesDir?.let { File(it) }
        for (i in FRAME_IDS.indices) {
            val f = set?.let { File(it, "$prefix${mood}_$i.png") }
            if (f != null && f.exists()) {
                v.setImageViewUri(FRAME_IDS[i], Uri.parse("content://$AUTH/${set.name}/${f.name}"))
            } else {
                val res = ctx.resources.getIdentifier(
                    (if (prefix == "dot_") "mark_dot_" else "mark_cat_") + "${mood}_$i", "drawable", ctx.packageName)
                if (res != 0) v.setImageViewResource(FRAME_IDS[i], res)
            }
        }
    }

    fun refresh(ctx: Context) {
        val mgr = AppWidgetManager.getInstance(ctx)
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val mood = effectiveMood(ctx)
        val sleeping = mood == "sleep"
        val idleTitle = p.getString("widget_idle_title", null) ?: "Sleeping"
        val idleSub = p.getString("widget_idle_sub", null) ?: "Tap to start a chat"
        val title = if (sleeping) idleTitle else p.getString("widget_title", null) ?: "Mark"
        val sub = p.getString("widget_sub", null) ?: idleSub
        val label = p.getString("widget_label", null)?.takeIf { it.isNotBlank() } ?: "MARK"
        val sid = p.getString("widget_session", null)
        val dir = p.getString("widget_dir", null)
        val bg = p.getString("widget_bg", "mark") ?: "mark"
        val font = FONTS.indexOf(p.getString("widget_font", "clean")).coerceAtLeast(0)
        val framesDir = p.getString("widget_frames", null)
        val flip = p.getInt("widget_interval", interval(mood))
        // Text colour from the studio (custom or auto); older payloads: by preset.
        val fg = if (p.contains("widget_fg")) p.getInt("widget_fg", 0xFFFFFFFF.toInt())
            else if (bg == "light" || bg == "mint") 0xFF141416.toInt() else 0xFFFFFFFF.toInt()
        val light = isDark(fg)
        val dim = (fg and 0x00FFFFFF) or 0xB8000000.toInt()
        val newChat = MuiNotify.openIntent(ctx, "new_chat", null, null, 7001)
        val open = if (sid != null) MuiNotify.openIntent(ctx, "open_chat", sid, dir, 7002) else newChat
        // Sleeping: tap wakes Mark into a new chat. Otherwise (working, needs you,
        // done): open the chat the widget talks about, never the settings.
        val tap = if (sleeping || sid == null) newChat else open

        for (id in mgr.getAppWidgetIds(ComponentName(ctx, MuiWidgetProvider::class.java))) {
            val v = RemoteViews(ctx.packageName, R.layout.mui_widget)
            applyBg(ctx, v, mgr, id, 250, 150, p, bg, fg)
            frames(ctx, v, framesDir, "", mood)
            v.setInt(R.id.mark_w_cat, "setFlipInterval", flip)
            v.setTextViewText(R.id.mark_w_label, label)
            v.setTextColor(R.id.mark_w_label, (fg and 0x00FFFFFF) or 0x8C000000.toInt())
            for (i in FONTS.indices) {
                val on = if (i == font) android.view.View.VISIBLE else android.view.View.GONE
                v.setViewVisibility(TITLE_IDS[i], on)
                v.setViewVisibility(SUB_IDS[i], on)
                v.setTextViewText(TITLE_IDS[i], title)
                v.setTextViewText(SUB_IDS[i], sub)
                v.setTextColor(TITLE_IDS[i], fg)
                v.setTextColor(SUB_IDS[i], dim)
            }
            for (b in intArrayOf(R.id.mark_w_new, R.id.mark_w_open, R.id.mark_w_stop)) {
                v.setInt(b, "setBackgroundResource", if (light) R.drawable.mark_w_pill_dark else R.drawable.mark_w_pill)
                v.setTextColor(b, fg)
            }
            v.setViewVisibility(R.id.mark_w_open, if (sid != null && !sleeping) android.view.View.VISIBLE else android.view.View.GONE)
            v.setViewVisibility(R.id.mark_w_stop, if (mood == "work" && sid != null) android.view.View.VISIBLE else android.view.View.GONE)
            v.setOnClickPendingIntent(R.id.mark_w_root, tap)
            v.setOnClickPendingIntent(R.id.mark_w_new, newChat)
            v.setOnClickPendingIntent(R.id.mark_w_open, open)
            if (sid != null) {
                v.setOnClickPendingIntent(R.id.mark_w_stop, MuiNotify.openIntent(ctx, "stop_run", sid, dir, 7004))
            }
            mgr.updateAppWidget(id, v)
        }
        for (id in mgr.getAppWidgetIds(ComponentName(ctx, MarkDotWidget::class.java))) {
            val v = RemoteViews(ctx.packageName, R.layout.mark_dot_widget)
            frames(ctx, v, framesDir, "dot_", mood)
            v.setInt(R.id.mark_w_cat, "setFlipInterval", flip)
            v.setTextViewText(R.id.mark_w_sub_mono, if (sleeping) idleSub.lowercase() else sub)
            v.setOnClickPendingIntent(R.id.mark_w_root, tap)
            mgr.updateAppWidget(id, v)
        }
        for (id in mgr.getAppWidgetIds(ComponentName(ctx, MarkMiniWidget::class.java))) {
            val v = RemoteViews(ctx.packageName, R.layout.mark_mini_widget)
            applyBg(ctx, v, mgr, id, 110, 110, p, bg, fg)
            frames(ctx, v, framesDir, "", mood)
            v.setInt(R.id.mark_w_cat, "setFlipInterval", flip)
            v.setTextViewText(R.id.mark_w_title_clean, title)
            v.setTextColor(R.id.mark_w_title_clean, fg)
            v.setOnClickPendingIntent(R.id.mark_w_root, tap)
            mgr.updateAppWidget(id, v)
        }
        armTick(ctx, mood)
    }
}

// ------------------------------------------------------------------ MainActivity bridge

object MuiBridge {
    /** True while MainActivity (the UI engine) exists. */
    @Volatile var uiAlive = false
    private var activity: WeakReference<Activity>? = null
    private var channel: MethodChannel? = null
    private val pending = ArrayList<Map<String, Any?>>()
    private val main = Handler(Looper.getMainLooper())

    fun attach(act: Activity, messenger: BinaryMessenger) {
        uiAlive = true
        activity = WeakReference(act)
        val ch = MethodChannel(messenger, "termoox/native")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            val ctx = act.applicationContext
            try {
                when (call.method) {
                    "setAlarm" -> {
                        MuiScheduler.set(ctx, call.argument<String>("id")!!, (call.argument<Number>("at")!!).toLong(),
                            call.argument<String>("title") ?: "Scheduled task")
                        result.success(null)
                    }
                    "cancelAlarm" -> { MuiScheduler.cancel(ctx, call.argument<String>("id")!!); result.success(null) }
                    "runNow" -> {
                        MuiTaskService.enqueue(ctx, call.argument<String>("id")!!, call.argument<String>("title") ?: "Scheduled task")
                        result.success(null)
                    }
                    "canScheduleExact" -> result.success(MuiScheduler.canExact(ctx))
                    "requestExactAlarm" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            act.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:" + ctx.packageName)))
                        }
                        result.success(null)
                    }
                    "isIgnoringBattery" -> {
                        val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(ctx.packageName))
                    }
                    "openAutostart" -> result.success(openAutostart(act))
                    "manufacturer" -> result.success(Build.MANUFACTURER)
                    "notify" -> {
                        MuiNotify.post(ctx, call.argument<String>("title") ?: "Mui", call.argument<String>("text") ?: "",
                            call.argument<String>("sessionId"), call.argument<String>("directory"))
                        result.success(null)
                    }
                    "updateWidget" -> {
                        val e = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                            .putString("widget_mood", call.argument<String>("mood") ?: "sleep")
                            .putString("widget_title", call.argument<String>("title"))
                            .putString("widget_sub", call.argument<String>("sub"))
                            .putString("widget_session", call.argument<String>("sessionId"))
                            .putString("widget_dir", call.argument<String>("directory"))
                            .putString("widget_bg", call.argument<String>("bg") ?: "mark")
                            .putString("widget_font", call.argument<String>("font") ?: "clean")
                            .putString("widget_label", call.argument<String>("label"))
                            .putString("widget_idle_title", call.argument<String>("idleTitle"))
                            .putString("widget_idle_sub", call.argument<String>("idleSub"))
                            .putString("widget_pet", call.argument<String>("pet") ?: "cat")
                            .putString("widget_frames", call.argument<String>("frames"))
                            .putInt("widget_interval", (call.argument<Number>("interval") ?: 300).toInt())
                            .putLong("widget_at", System.currentTimeMillis())
                        call.argument<Number>("doneAt")?.let { e.putLong("widget_done_at", it.toLong()) }
                        // Studio colours (ARGB). Missing = an older payload: use the preset drawables.
                        val bgA = call.argument<Number>("bgA")
                        val bgB = call.argument<Number>("bgB")
                        if (bgA != null && bgB != null) {
                            e.putInt("widget_bg_a", bgA.toLong().toInt()).putInt("widget_bg_b", bgB.toLong().toInt())
                                .putBoolean("widget_bg_clear", call.argument<Boolean>("bgClear") ?: false)
                        } else {
                            e.remove("widget_bg_a").remove("widget_bg_b").remove("widget_bg_clear")
                        }
                        call.argument<Number>("fg")?.let { e.putInt("widget_fg", it.toLong().toInt()) } ?: e.remove("widget_fg")
                        e.apply()
                        MarkWidgets.refresh(ctx)
                        result.success(null)
                    }
                    "pinWidget" -> result.success(MarkWidgets.pin(act, call.argument<String>("kind")))
                    "widgetCount" -> result.success(MarkWidgets.count(ctx))
                    "takeIntents" -> synchronized(pending) {
                        val list = ArrayList(pending)
                        pending.clear()
                        result.success(list)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("NATIVE_FAILED", e.message, null)
            }
        }
        handleIntent(act, act.intent)
    }

    fun detach() {
        uiAlive = false
        channel = null
        activity = null
    }

    /** Share sheet, notification taps and widget buttons. Files are copied to the cache on a worker thread. */
    fun handleIntent(act: Activity, intent: Intent?) {
        if (intent == null || intent.getBooleanExtra("mui_handled", false)) return
        val action = intent.action ?: return
        val muiAction = intent.getStringExtra("mui_action")
        if (muiAction != null) {
            intent.putExtra("mui_handled", true)
            push(mapOf("type" to muiAction, "sessionId" to intent.getStringExtra("mui_session"),
                "directory" to intent.getStringExtra("mui_directory")))
            return
        }
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return
        intent.putExtra("mui_handled", true)
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
        val uris = ArrayList<Uri>()
        @Suppress("DEPRECATION")
        if (action == Intent.ACTION_SEND) {
            (intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))?.let { uris.add(it) }
        } else {
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let { uris.addAll(it) }
        }
        val resolver = act.contentResolver
        val cache = File(act.cacheDir, "shared").apply { mkdirs() }
        Thread {
            val files = ArrayList<Map<String, Any?>>()
            for (u in uris) {
                try {
                    var name = "shared-${System.currentTimeMillis()}"
                    resolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                        if (c.moveToFirst() && !c.isNull(0)) name = c.getString(0)
                    }
                    name = name.replace(Regex("[/\\\\:]"), "_")
                    val out = File(cache, "${System.nanoTime()}_$name")
                    resolver.openInputStream(u)?.use { input -> out.outputStream().use { input.copyTo(it) } }
                    files.add(mapOf("path" to out.absolutePath, "name" to name, "mime" to resolver.getType(u)))
                } catch (e: Exception) {
                    // Unreadable item: skip it.
                }
            }
            main.post { push(mapOf("type" to "share", "text" to text, "subject" to subject, "files" to files)) }
        }.start()
    }

    private fun push(item: Map<String, Any?>) {
        synchronized(pending) { pending.add(item) }
        channel?.invokeMethod("intentsReady", null)
    }

    /** Vendor autostart screens (Xiaomi, Oppo, Vivo, Huawei...). Falls back to app details. */
    private fun openAutostart(act: Activity): Boolean {
        val candidates = listOf(
            ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"),
            ComponentName("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
            ComponentName("com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity"),
            ComponentName("com.oppo.safe", "com.oppo.safe.permission.startup.StartupAppListActivity"),
            ComponentName("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"),
            ComponentName("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity"),
            ComponentName("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
            ComponentName("com.letv.android.letvsafe", "com.letv.android.letvsafe.AutobootManageActivity"),
        )
        for (c in candidates) {
            try {
                act.startActivity(Intent().setComponent(c).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (e: Exception) {
                // Not this vendor.
            }
        }
        return try {
            act.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + act.packageName)))
            false
        } catch (e: Exception) {
            false
        }
    }
}
