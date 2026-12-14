package com.passnest.app.autofill

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.autofill.AutofillManager

/**
 * Lightweight, non-exported dispatch activity invoked by Android's Autofill
 * Framework when the user taps a PASSNEST suggestion.
 *
 *  * If the vault is already unlocked within the auto-lock timeout AND the user
 *    selected a specific matched account, asks the live Flutter VaultSession to
 *    verify and resolve that single credential immediately (sub-50ms, no extra
 *    engine launch) and returns the filled [android.service.autofill.Dataset].
 *  * Otherwise (vault locked, expired, cold start, or user tapped the vault
 *    picker), forwards the result channel via [Intent.FLAG_ACTIVITY_FORWARD_RESULT]
 *    to [AutofillAuthActivity], which presents PASSNEST's master passphrase and
 *    BiometricPrompt unlock flow + account picker.
 */
class AutofillDispatchActivity : Activity() {

    companion object {
        const val EXTRA_SESSION_ID = "com.passnest.app.EXTRA_AUTOFILL_SESSION_ID"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            setResult(RESULT_CANCELED)
            finish()
            return
        }

        val sessionId = intent?.getStringExtra(EXTRA_SESSION_ID)
        val pending = AutofillBridgeState.getPendingSession(sessionId)
        if (pending == null) {
            setResult(RESULT_CANCELED)
            finish()
            return
        }

        val preselectedId = pending.preselectedRecordId
        val resolver = AutofillBridgeState.liveCredentialResolver
        if (preselectedId != null && resolver != null && AutofillBridgeState.isSessionActive()) {
            resolver.invoke(
                preselectedId,
                pending.form.effectiveUrl,
                pending.form.packageName,
            ) { resolved ->
                runOnUiThread {
                    if (isFinishing || isDestroyed) return@runOnUiThread
                    if (resolved != null) {
                        val dataset = AutofillDatasetFactory.buildFilledDataset(
                            context = this,
                            form = pending.form,
                            credential = resolved,
                        )
                        AutofillBridgeState.removePendingSession(sessionId)
                        if (dataset != null) {
                            val reply = Intent().apply {
                                putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, dataset)
                            }
                            setResult(RESULT_OK, reply)
                        } else {
                            setResult(RESULT_CANCELED)
                        }
                        finish()
                    } else {
                        forwardToFlutterAuth(sessionId!!)
                    }
                }
            }
            return
        }

        forwardToFlutterAuth(sessionId!!)
    }

    private fun forwardToFlutterAuth(sessionId: String) {
        val next = Intent(this, AutofillAuthActivity::class.java).apply {
            putExtra(EXTRA_SESSION_ID, sessionId)
            addFlags(Intent.FLAG_ACTIVITY_FORWARD_RESULT)
        }
        startActivity(next)
        finish()
    }
}
