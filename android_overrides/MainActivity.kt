package __PACKAGE__

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.net.TrafficStats
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.os.Process
import android.os.StatFs
import android.os.SystemClock
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // Home-screen shortcuts with a Library image (App icon screen).
        MethodChannel(messenger, "termoox/app_icon").setMethodCallHandler { call, result ->
            when (call.method) {
                "isPinSupported" -> result.success(ShortcutManagerCompat.isRequestPinShortcutSupported(this))
                "pinShortcut" -> {
                    val path = call.argument<String>("path")
                    val label = call.argument<String>("label") ?: "Mui"
                    if (path == null) {
                        result.error("NO_PATH", "path is required", null)
                    } else {
                        try {
                            result.success(pinShortcut(path, label))
                        } catch (e: Exception) {
                            result.error("PIN_FAILED", e.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Scheduled tasks, notifications, widget, share intake (MuiNative.kt).
        MuiBridge.attach(this, messenger)

        // Device figures for the System monitor that /proc cannot give an app.
        MethodChannel(messenger, "termoox/system").setMethodCallHandler { call, result ->
            when (call.method) {
                "snapshot" -> try {
                    result.success(snapshot())
                } catch (e: Exception) {
                    result.error("SNAPSHOT_FAILED", e.message, null)
                }
                "device" -> result.success(deviceInfo())
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        MuiBridge.handleIntent(this, intent)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        MuiBridge.detach()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // ------------------------------------------------------------------ shortcuts

    /**
     * Android cannot use an arbitrary downloaded image as the real launcher icon,
     * so we pin a home-screen shortcut (opening Mui) that shows the bitmap.
     * Returns false when the launcher does not support pinned shortcuts.
     */
    private fun pinShortcut(path: String, label: String): Boolean {
        if (!ShortcutManagerCompat.isRequestPinShortcutSupported(this)) return false
        val source = BitmapFactory.decodeFile(path) ?: throw IllegalArgumentException("Cannot decode image")
        val intent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val info = ShortcutInfoCompat.Builder(this, "mui_" + path.hashCode().toString())
            .setShortLabel(label.take(24))
            .setLongLabel(label.take(48))
            .setIcon(IconCompat.createWithAdaptiveBitmap(adaptive(source)))
            .setIntent(intent)
            .build()
        return ShortcutManagerCompat.requestPinShortcut(this, info, null)
    }

    /**
     * Adaptive icon bitmap (108dp canvas). The image fills most of the canvas so
     * launcher masks show the art, and the margin is painted with the image's own
     * corner colour so square artwork blends instead of getting a white frame.
     */
    private fun adaptive(src: Bitmap): Bitmap {
        val size = 432
        val out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val corner = src.getPixel(0, 0)
        canvas.drawColor(if (android.graphics.Color.alpha(corner) < 32) android.graphics.Color.WHITE else corner)
        val inner = (size * 84f / 108f).toInt()
        val scaled = Bitmap.createScaledBitmap(src, inner, inner, true)
        val offset = ((size - inner) / 2).toFloat()
        canvas.drawBitmap(scaled, offset, offset, Paint(Paint.FILTER_BITMAP_FLAG))
        return out
    }

    // ------------------------------------------------------------------ system monitor

    private fun snapshot(): Map<String, Any?> {
        val out = HashMap<String, Any?>()

        // Battery (sticky broadcast, no receiver needed)
        val battery = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        if (battery != null) {
            val level = battery.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
            val scale = battery.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
            out["batteryLevel"] = if (level >= 0 && scale > 0) level * 100.0 / scale else null
            out["batteryStatus"] = when (battery.getIntExtra(BatteryManager.EXTRA_STATUS, -1)) {
                BatteryManager.BATTERY_STATUS_CHARGING -> "Charging"
                BatteryManager.BATTERY_STATUS_FULL -> "Full"
                BatteryManager.BATTERY_STATUS_DISCHARGING -> "Discharging"
                BatteryManager.BATTERY_STATUS_NOT_CHARGING -> "Not charging"
                else -> "Unknown"
            }
            out["batteryPlugged"] = when (battery.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)) {
                BatteryManager.BATTERY_PLUGGED_AC -> "AC"
                BatteryManager.BATTERY_PLUGGED_USB -> "USB"
                BatteryManager.BATTERY_PLUGGED_WIRELESS -> "Wireless"
                else -> null
            }
            out["batteryTemp"] = battery.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
                .takeIf { it != Int.MIN_VALUE }?.let { it / 10.0 }
            out["batteryVoltage"] = battery.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1).takeIf { it > 0 }
            out["batteryHealth"] = when (battery.getIntExtra(BatteryManager.EXTRA_HEALTH, -1)) {
                BatteryManager.BATTERY_HEALTH_GOOD -> "Good"
                BatteryManager.BATTERY_HEALTH_OVERHEAT -> "Overheat"
                BatteryManager.BATTERY_HEALTH_DEAD -> "Dead"
                BatteryManager.BATTERY_HEALTH_OVER_VOLTAGE -> "Over voltage"
                BatteryManager.BATTERY_HEALTH_COLD -> "Cold"
                BatteryManager.BATTERY_HEALTH_UNSPECIFIED_FAILURE -> "Failure"
                else -> "Unknown"
            }
            out["batteryTech"] = battery.getStringExtra(BatteryManager.EXTRA_TECHNOLOGY)
        }
        val bm = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        if (bm != null) {
            val current = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)
            if (current != Int.MIN_VALUE && current != 0) out["batteryCurrentUa"] = current
        }

        // Thermal status (Android 10+)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            out["thermalStatus"] = when (pm?.currentThermalStatus) {
                PowerManager.THERMAL_STATUS_NONE -> "Normal"
                PowerManager.THERMAL_STATUS_LIGHT -> "Light"
                PowerManager.THERMAL_STATUS_MODERATE -> "Moderate"
                PowerManager.THERMAL_STATUS_SEVERE -> "Severe"
                PowerManager.THERMAL_STATUS_CRITICAL -> "Critical"
                PowerManager.THERMAL_STATUS_EMERGENCY -> "Emergency"
                PowerManager.THERMAL_STATUS_SHUTDOWN -> "Shutdown"
                else -> null
            }
        }

        // Network counters since boot (bytes)
        out["netRx"] = TrafficStats.getTotalRxBytes().takeIf { it >= 0 }
        out["netTx"] = TrafficStats.getTotalTxBytes().takeIf { it >= 0 }
        val uid = Process.myUid()
        out["appRx"] = TrafficStats.getUidRxBytes(uid).takeIf { it >= 0 }
        out["appTx"] = TrafficStats.getUidTxBytes(uid).takeIf { it >= 0 }

        // Storage (bytes)
        try {
            val data = StatFs(Environment.getDataDirectory().path)
            out["dataTotal"] = data.totalBytes
            out["dataFree"] = data.availableBytes
        } catch (e: Exception) {
            // storage path not available
        }
        try {
            @Suppress("DEPRECATION")
            val ext = StatFs(Environment.getExternalStorageDirectory().path)
            out["extTotal"] = ext.totalBytes
            out["extFree"] = ext.availableBytes
        } catch (e: Exception) {
            // storage path not available
        }

        // Memory (system view)
        val am = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        if (am != null) {
            val mi = ActivityManager.MemoryInfo()
            am.getMemoryInfo(mi)
            out["memTotal"] = mi.totalMem
            out["memAvail"] = mi.availMem
            out["lowMemory"] = mi.lowMemory
        }

        out["uptimeMs"] = SystemClock.elapsedRealtime()
        out["cores"] = Runtime.getRuntime().availableProcessors()
        return out
    }

    private fun deviceInfo(): Map<String, Any?> = mapOf(
        "manufacturer" to Build.MANUFACTURER,
        "brand" to Build.BRAND,
        "model" to Build.MODEL,
        "device" to Build.DEVICE,
        "hardware" to Build.HARDWARE,
        "board" to Build.BOARD,
        "soc" to (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) "${Build.SOC_MANUFACTURER} ${Build.SOC_MODEL}" else null),
        "release" to Build.VERSION.RELEASE,
        "sdk" to Build.VERSION.SDK_INT,
        "securityPatch" to (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) Build.VERSION.SECURITY_PATCH else null),
        "abis" to Build.SUPPORTED_ABIS.joinToString(", "),
        "kernel" to System.getProperty("os.version"),
        "cores" to Runtime.getRuntime().availableProcessors(),
    )
}
