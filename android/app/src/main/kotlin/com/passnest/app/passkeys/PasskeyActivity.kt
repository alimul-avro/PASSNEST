package com.passnest.app.passkeys

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.Base64
import android.view.WindowManager
import androidx.annotation.RequiresApi
import androidx.credentials.CreatePublicKeyCredentialRequest
import androidx.credentials.CreatePublicKeyCredentialResponse
import androidx.credentials.GetCredentialResponse
import androidx.credentials.GetPublicKeyCredentialOption
import androidx.credentials.PublicKeyCredential
import androidx.credentials.exceptions.CreateCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.provider.CallingAppInfo
import androidx.credentials.provider.PendingIntentHandler
import com.passnest.app.R
import com.passnest.app.autofill.AutofillAuthActivity
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

/**
 * Unlocks the vault, and creates or uses a passkey for the app or website that
 * asked. Shares its screen in Dart with autofill.
 */
@RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
class PasskeyActivity : FlutterFragmentActivity() {

    companion object {
        const val EXTRA_NEW = "com.passnest.app.PASSKEY_NEW"
    }

    private val isNew get() = intent.getBooleanExtra(EXTRA_NEW, false)
    private var done = false

    override fun onCreate(savedInstanceState: Bundle?) {
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE,
        )
        super.onCreate(savedInstanceState)
    }

    override fun getInitialRoute(): String = "/autofill"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AutofillAuthActivity.CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPendingRequest" -> result.success(
                        try {
                            request()
                        } catch (_: Exception) {
                            null
                        },
                    )
                    "completePasskey" -> {
                        result.success(true)
                        finishWith(call.arguments as String)
                    }
                    "cancelAutofill" -> {
                        result.success(true)
                        finishWith(null)
                    }
                    "syncSessionState", "clearSessionState", "touchActivity" ->
                        result.success(true)
                    else -> result.notImplemented()
                }
            }
    }

    private fun request(): Map<String, Any?>? {
        val caller: CallingAppInfo
        val json: String
        val hash: ByteArray?
        if (isNew) {
            val request =
                PendingIntentHandler.retrieveProviderCreateCredentialRequest(intent) ?: return null
            val wanted = request.callingRequest as? CreatePublicKeyCredentialRequest ?: return null
            caller = request.callingAppInfo
            json = wanted.requestJson
            hash = wanted.clientDataHash
        } else {
            val request =
                PendingIntentHandler.retrieveProviderGetCredentialRequest(intent) ?: return null
            val wanted = request.credentialOptions
                .filterIsInstance<GetPublicKeyCredentialOption>().firstOrNull() ?: return null
            caller = request.callingAppInfo
            json = wanted.requestJson
            hash = wanted.clientDataHash
        }
        // Only a browser on the list may speak for a website. For any other
        // one that tries, this throws, and the request is refused.
        val origin = if (caller.isOriginPopulated()) {
            caller.getOrigin(
                resources.openRawResource(R.raw.passkey_browsers).bufferedReader()
                    .use { it.readText() },
            ) ?: return null
        } else {
            null
        }
        val certificate = MessageDigest.getInstance("SHA-256")
            .digest(caller.signingInfo.apkContentsSigners[0].toByteArray())
        return mapOf(
            "requestId" to "passkey",
            "packageName" to caller.packageName,
            "displayTarget" to (origin ?: caller.packageName),
            "passkey" to mapOf(
                "isNew" to isNew,
                "options" to json,
                "origin" to origin,
                "appOrigin" to "android:apk-key-hash:" + Base64.encodeToString(
                    certificate, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP,
                ),
                // A browser makes the client data itself and gives its hash.
                "clientDataHash" to if (origin == null) null else hash,
            ),
        )
    }

    private fun finishWith(json: String?) {
        if (done) return
        done = true
        val reply = Intent()
        if (isNew) {
            if (json == null) {
                PendingIntentHandler.setCreateCredentialException(
                    reply, CreateCredentialCancellationException(),
                )
            } else {
                PendingIntentHandler.setCreateCredentialResponse(
                    reply, CreatePublicKeyCredentialResponse(json),
                )
            }
        } else if (json == null) {
            PendingIntentHandler.setGetCredentialException(
                reply, GetCredentialCancellationException(),
            )
        } else {
            PendingIntentHandler.setGetCredentialResponse(
                reply, GetCredentialResponse(PublicKeyCredential(json)),
            )
        }
        setResult(Activity.RESULT_OK, reply)
        finish()
    }
}
