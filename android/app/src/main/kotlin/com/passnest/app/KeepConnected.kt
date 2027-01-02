package com.passnest.app

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/** The one Flutter engine of the app. It can run without a window, for local sync. */
object AppEngine {
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var network: ConnectivityManager.NetworkCallback? = null

    /** The window that uses the engine now. */
    var window: Activity? = null

    /** Whether the person sees that window. */
    var visible = false

    fun get(context: Context, inBackground: Boolean = false): FlutterEngine {
        engine?.let { return it }
        val app = context.applicationContext
        val made = FlutterEngine(app)
        engine = made
        channel = MethodChannel(made.dartExecutor.binaryMessenger, "com.passnest.app/keep").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "keep" -> result.success(KeepConnected.keep(app, call.arguments as String?))
                    "ask" -> result.success(KeepConnected.ask(app, call.arguments as String?))
                    "unrestricted" -> result.success(
                        app.getSystemService(PowerManager::class.java)
                            .isIgnoringBatteryOptimizations(app.packageName),
                    )
                    "allowBackground" -> result.success(allowBackground(app))
                    else -> result.notImplemented()
                }
            }
        }
        watchNetwork(app)
        made.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault(),
            if (inBackground) listOf("--background") else emptyList(),
        )
        return made
    }

    /** Connects again at once when the phone joins a network. */
    private fun watchNetwork(context: Context) {
        val main = Handler(Looper.getMainLooper())
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                main.post { channel?.invokeMethod("network", null) }
            }
        }
        try {
            context.getSystemService(ConnectivityManager::class.java).registerNetworkCallback(
                NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                    .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build(),
                callback,
            )
            network = callback
        } catch (_: Exception) {
            // It tries again by itself, only later.
        }
    }

    private fun allowBackground(context: Context): Boolean = try {
        (window ?: context).startActivity(
            Intent(
                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                Uri.parse("package:${context.packageName}"),
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        true
    } catch (_: Exception) {
        false
    }

    /** After the last window closed, unless the app stays connected. */
    fun release(context: Context) {
        if (KeepConnected.wanted(context)) return
        network?.let {
            try {
                context.getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(it)
            } catch (_: Exception) {
            }
        }
        network = null
        channel = null
        engine?.destroy()
        engine = null
    }
}

/** Keeps local sync connected while no window is open. */
class KeepConnected : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            ServiceCompat.startForeground(
                this, ID, notification(this),
                if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE else 0,
            )
        } catch (_: Exception) {
            // Android doesn't allow it now. Opening the app connects again.
            stopSelf()
            return START_NOT_STICKY
        }
        running = true
        if (!wanted(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        // After a restart of the phone, the app itself isn't running yet.
        AppEngine.get(this, inBackground = true)
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }

    /** After a restart of the phone or an update of the app. */
    class Restart : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != Intent.ACTION_BOOT_COMPLETED &&
                intent.action != Intent.ACTION_MY_PACKAGE_REPLACED
            ) return
            if (wanted(context)) start(context)
        }
    }

    companion object {
        private const val ID = 21
        private const val ASK_ID = 22
        private const val CHANNEL = "sync"
        private const val ASK_CHANNEL = "ask"
        private var running = false
        private var text = "Local sync"

        private fun settings(context: Context) =
            context.getSharedPreferences("keep_connected", Context.MODE_PRIVATE)

        fun wanted(context: Context) = settings(context).getBoolean("on", false)

        /** Stays connected and shows [text], or stops when it is null. */
        fun keep(context: Context, text: String?): Boolean {
            val before = wanted(context)
            settings(context).edit().putBoolean("on", text != null).apply()
            if (text == null) {
                // One that is still starting stops itself.
                if (running) context.stopService(Intent(context, KeepConnected::class.java))
                return true
            }
            this.text = text
            if (running) {
                manager(context).notify(ID, notification(context))
            } else {
                start(context)
            }
            val window = AppEngine.window
            if (!before && window != null && Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(window, Manifest.permission.POST_NOTIFICATIONS) !=
                android.content.pm.PackageManager.PERMISSION_GRANTED
            ) {
                window.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4712)
            }
            return true
        }

        /** A PC waits for this phone. Null takes the notification away. */
        fun ask(context: Context, text: String?): Boolean {
            if (text == null) {
                manager(context).cancel(ASK_ID)
                return true
            }
            if (Build.VERSION.SDK_INT >= 26) {
                manager(context).createNotificationChannel(
                    NotificationChannel(
                        ASK_CHANNEL, "Unlock your PC", NotificationManager.IMPORTANCE_HIGH,
                    ),
                )
            }
            manager(context).notify(
                ASK_ID,
                NotificationCompat.Builder(context, ASK_CHANNEL)
                    .setSmallIcon(R.drawable.ic_sync_status)
                    .setContentTitle(text)
                    .setContentText("Tap to open PASSNEST and decide.")
                    .setContentIntent(open(context))
                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                    .setTimeoutAfter(120_000)
                    .setAutoCancel(true)
                    .build(),
            )
            return true
        }

        private fun start(context: Context) {
            try {
                ContextCompat.startForegroundService(
                    context, Intent(context, KeepConnected::class.java),
                )
            } catch (_: Exception) {
                // Not allowed from the background. The next start of the app does it.
            }
        }

        private fun manager(context: Context) =
            context.getSystemService(NotificationManager::class.java)

        private fun open(context: Context) = PendingIntent.getActivity(
            context, 1,
            Intent(context, MainActivity::class.java).setAction(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE,
        )

        private fun notification(context: Context): Notification {
            if (Build.VERSION.SDK_INT >= 26) {
                manager(context).createNotificationChannel(
                    NotificationChannel(
                        CHANNEL, "Connection to your devices", NotificationManager.IMPORTANCE_LOW,
                    ).apply { setShowBadge(false) },
                )
            }
            return NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_sync_status)
                .setContentTitle(text)
                .setContentIntent(open(context))
                .setOngoing(true)
                .setShowWhen(false)
                .setSilent(true)
                .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
                .build()
        }
    }
}
