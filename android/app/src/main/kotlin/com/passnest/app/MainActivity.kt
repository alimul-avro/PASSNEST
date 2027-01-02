package com.passnest.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.WindowManager
import android.view.autofill.AutofillManager
import com.passnest.app.autofill.AutofillBridgeState
import com.passnest.app.autofill.CachedLoginSummary
import com.passnest.app.autofill.ResolvedAutofillCredential
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// FlutterFragmentActivity is required by local_auth so Android can show the
/// native BiometricPrompt. Also registers the Android Autofill MethodChannel
/// so the Flutter app can check autofill status, launch system settings, and
/// coordinate session state with [com.passnest.app.autofill.PassNestAutofillService].
class MainActivity : FlutterFragmentActivity() {

    companion object {
        private const val AUTOFILL_CHANNEL = "com.passnest.app/autofill"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var autofillChannel: MethodChannel? = null
    private var systemBridge: SystemBridge? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (systemBridge?.onActivityResult(requestCode, resultCode) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    /// The engine can go on without this window, for local sync.
    override fun provideFlutterEngine(context: Context): FlutterEngine = AppEngine.get(context)

    /// Keeps vault contents out of screenshots, recordings and the recents view.
    override fun onCreate(savedInstanceState: Bundle?) {
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE,
        )
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AppEngine.window = this
        AppUpdates.attach(this, flutterEngine)
        systemBridge = SystemBridge(this, flutterEngine)

        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            AUTOFILL_CHANNEL,
        )
        autofillChannel = channel

        AutofillBridgeState.liveCredentialResolver = { recordId, url, androidPackage, callback ->
            mainHandler.post {
                val activeChannel = autofillChannel
                if (activeChannel == null) {
                    callback(null)
                    return@post
                }
                activeChannel.invokeMethod(
                    "resolveCredential",
                    mapOf(
                        "recordId" to recordId,
                        "url" to url,
                        "androidPackage" to androidPackage,
                    ),
                    object : MethodChannel.Result {
                        override fun success(res: Any?) {
                            val map = res as? Map<*, *>
                            if (map == null) {
                                callback(null)
                                return
                            }
                            callback(
                                ResolvedAutofillCredential(
                                    title = map["title"]?.toString().orEmpty(),
                                    username = map["username"]?.toString().orEmpty(),
                                    email = map["email"]?.toString().orEmpty(),
                                    password = map["password"]?.toString().orEmpty(),
                                ),
                            )
                        }

                        override fun error(code: String, message: String?, details: Any?) {
                            callback(null)
                        }

                        override fun notImplemented() {
                            callback(null)
                        }
                    },
                )
            }
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAutofillStatus" -> {
                    val supported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                    var enabled = false
                    var hasEnabledServices = false
                    if (supported) {
                        val afm = getSystemService(AutofillManager::class.java)
                        if (afm != null && afm.isAutofillSupported) {
                            enabled = afm.hasEnabledAutofillServices()
                            hasEnabledServices = true
                        }
                    }
                    result.success(
                        mapOf(
                            "supported" to (supported && hasEnabledServices),
                            "enabled" to enabled,
                            "apiLevel" to Build.VERSION.SDK_INT,
                        ),
                    )
                }

                "openPasskeySettings" -> {
                    try {
                        startActivity(
                            Intent("android.settings.CREDENTIAL_PROVIDER").apply {
                                data = Uri.parse("package:$packageName")
                            },
                        )
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }

                "openAutofillSettings" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val intent = Intent(Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE).apply {
                            data = Uri.parse("package:$packageName")
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        try {
                            startActivity(Intent(Settings.ACTION_SETTINGS))
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                }

                "syncSessionState" -> {
                    val unlocked = call.argument<Boolean>("unlocked") == true
                    val timeoutMs = (call.argument<Number>("autoLockTimeoutMs")?.toLong()) ?: 300_000L
                    val rawItems = call.argument<List<Map<String, Any?>>>("items").orEmpty()
                    val parsed = rawItems.mapNotNull { item ->
                        val id = item["id"]?.toString() ?: return@mapNotNull null
                        val pkgs = (item["androidPackages"] as? List<*>)
                            ?.mapNotNull { it?.toString() }
                            .orEmpty()
                        CachedLoginSummary(
                            id = id,
                            title = item["title"]?.toString().orEmpty(),
                            username = item["username"]?.toString().orEmpty(),
                            email = item["email"]?.toString().orEmpty(),
                            website = item["website"]?.toString().orEmpty(),
                            normalizedHost = item["normalizedHost"]?.toString(),
                            registrableDomain = item["registrableDomain"]?.toString(),
                            androidPackages = pkgs,
                            favorite = item["favorite"] == true,
                        )
                    }
                    AutofillBridgeState.updateUnlockedState(
                        unlocked = unlocked,
                        autoLockTimeoutMs = timeoutMs,
                        items = parsed,
                    )
                    result.success(true)
                }

                "touchActivity" -> {
                    val timeoutMs = (call.argument<Number>("autoLockTimeoutMs")?.toLong()) ?: 300_000L
                    AutofillBridgeState.touchActivity(timeoutMs)
                    result.success(true)
                }

                "clearSessionState" -> {
                    AutofillBridgeState.clearSession()
                    result.success(true)
                }

                "getPendingRequest" -> {
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onStart() {
        super.onStart()
        AppEngine.visible = true
    }

    override fun onStop() {
        super.onStop()
        if (AppEngine.window === this) AppEngine.visible = false
    }

    override fun onDestroy() {
        // A newer window may have taken over already.
        val last = AppEngine.window === this
        if (last) {
            AutofillBridgeState.liveCredentialResolver = null
            autofillChannel?.setMethodCallHandler(null)
        }
        autofillChannel = null
        super.onDestroy()
        if (last) {
            AppEngine.window = null
            if (!isChangingConfigurations) AppEngine.release(applicationContext)
        }
    }
}
