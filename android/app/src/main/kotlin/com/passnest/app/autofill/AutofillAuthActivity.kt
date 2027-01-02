package com.passnest.app.autofill

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import android.view.autofill.AutofillManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Full FlutterFragmentActivity launched inside the caller's task when Android
 * Autofill requires user authentication (master passphrase or BiometricPrompt)
 * or interactive account selection.
 *
 * Uses the exact same Dart VaultSession, Argon2id/AES-256-GCM cryptography,
 * BiometricService, and AutofillMatcher as the main app, then returns the
 * selected credential to Android via [AutofillManager.EXTRA_AUTHENTICATION_RESULT].
 */
class AutofillAuthActivity : FlutterFragmentActivity() {

    companion object {
        const val CHANNEL = "com.passnest.app/autofill"
    }

    private var sessionId: String? = null
    private var completed = false

    override fun onCreate(savedInstanceState: Bundle?) {
        sessionId = intent?.getStringExtra(AutofillDispatchActivity.EXTRA_SESSION_ID)
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE,
        )
        super.onCreate(savedInstanceState)
    }

    override fun getInitialRoute(): String = "/autofill"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPendingRequest" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        val pending = AutofillBridgeState.getPendingSession(sessionId)
                        if (pending == null) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        result.success(
                            mapOf(
                                "requestId" to pending.requestId,
                                "packageName" to pending.form.packageName,
                                "webDomain" to pending.form.webDomain,
                                "effectiveUrl" to pending.form.effectiveUrl,
                                "displayTarget" to pending.form.displayTarget,
                                "hasUsernameField" to pending.form.usernameIds.isNotEmpty(),
                                "hasEmailField" to pending.form.emailIds.isNotEmpty(),
                                "hasPasswordField" to pending.form.passwordIds.isNotEmpty(),
                                "preselectedRecordId" to pending.preselectedRecordId,
                                "saveUsername" to pending.typed?.username,
                                "savePassword" to pending.typed?.password,
                            ),
                        )
                    }

                    "completeAutofill" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                            finishCancelled()
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val pending = AutofillBridgeState.getPendingSession(sessionId)
                        if (pending == null) {
                            finishCancelled()
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val title = call.argument<String>("title").orEmpty()
                        val username = call.argument<String>("username").orEmpty()
                        val email = call.argument<String>("email").orEmpty()
                        val password = call.argument<String>("password").orEmpty()

                        val dataset = AutofillDatasetFactory.buildFilledDataset(
                            context = this,
                            form = pending.form,
                            credential = ResolvedAutofillCredential(
                                title = title,
                                username = username,
                                email = email,
                                password = password,
                            ),
                        )
                        AutofillBridgeState.removePendingSession(sessionId)
                        if (dataset != null) {
                            completed = true
                            val reply = Intent().apply {
                                putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, dataset)
                            }
                            setResult(Activity.RESULT_OK, reply)
                            result.success(true)
                            finish()
                        } else {
                            finishCancelled()
                            result.success(false)
                        }
                    }

                    "cancelAutofill" -> {
                        AutofillBridgeState.removePendingSession(sessionId)
                        finishCancelled()
                        result.success(true)
                    }

                    "syncSessionState" -> {
                        // Allow the auth screen to sync non-secret state if needed.
                        result.success(true)
                    }

                    "clearSessionState" -> {
                        AutofillBridgeState.clearSession()
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun finishCancelled() {
        if (!completed) {
            completed = true
            setResult(Activity.RESULT_CANCELED)
        }
        finish()
    }

    override fun onDestroy() {
        if (!completed) {
            AutofillBridgeState.removePendingSession(sessionId)
        }
        super.onDestroy()
    }
}
